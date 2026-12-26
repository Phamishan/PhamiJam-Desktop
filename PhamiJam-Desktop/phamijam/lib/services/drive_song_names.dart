import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:phamijam/models/play_event.dart';
import 'package:phamijam/services/artist_name.dart';
import 'package:phamijam/services/audio_tags.dart';
import 'package:phamijam/services/drive_song_name.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _drivePrefix = 'drive:';

class DriveSongNames extends ChangeNotifier {
  @visibleForTesting
  DriveSongNames();

  static final DriveSongNames instance = DriveSongNames();

  static const String _storeKeyPrefix = 'phamijam.drive_song_names.v1.';
  static const String _editsField = 'driveSongNames';
  static const Duration _editsMaxAge = Duration(minutes: 5);
  static const Duration _syncTimeout = Duration(seconds: 6);

  final Map<String, String> _files = {};
  final Map<String, SongNames> _tags = {};
  final Map<String, SongNames> _edits = {};
  final ArtistDirectory _heard = {};
  ArtistDirectory? _known;
  ArtistDirectory? _repeated;

  Future<void>? _loading;
  String? _loadedFor;
  DateTime? _editsAt;
  Future<void>? _editsLoading;
  Timer? _saveTimer;

  static String? get _uid {
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  static DocumentReference<Map<String, dynamic>>? get _settingsDoc {
    final uid = _uid;
    if (uid == null) return null;
    return FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('private')
        .doc('settings');
  }

  Future<void> _ensureLoaded() {
    final uid = _uid ?? '';
    if (_loading == null || _loadedFor != uid) {
      _loadedFor = uid;
      _editsAt = null;
      _saveTimer?.cancel();
      for (final map in [_files, _tags, _edits, _heard]) {
        map.clear();
      }
      _forgetDirectories();
      _loading = _loadStored(uid);
    }
    return _loading!;
  }

  Future<void> load() async {
    await _ensureLoaded();
    final at = _editsAt;
    if (at != null && DateTime.now().difference(at) < _editsMaxAge) return;
    await (_editsLoading ??= _loadEdits().whenComplete(() {
      _editsLoading = null;
    }));
  }

  Future<void> _loadStored(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_storeKeyPrefix$uid');
      if (raw == null || _loadedFor != uid) return;
      final data = jsonDecode(raw);
      if (data is! Map) return;
      _readStrings(data['files'], _files);
      _readStrings(data['heard'], _heard);
      _readNames(data['tags'], _tags);
      _readNames(data['edits'], _edits);
      _forgetDirectories();
    } catch (error) {
      Log.w('drive', 'could not read the stored song names', error);
    }
  }

  Future<void> _loadEdits() async {
    final doc = _settingsDoc;
    if (doc == null) return;
    final uid = _loadedFor;
    try {
      final snapshot = await doc.get().timeout(_syncTimeout);
      if (uid != _loadedFor) return;
      final edits = <String, SongNames>{};
      _readNames(snapshot.data()?[_editsField], edits);
      _editsAt = DateTime.now();
      if (mapEquals(edits, _edits)) return;
      _edits
        ..clear()
        ..addAll(edits);
      _changed();
    } catch (error) {
      Log.w('drive', 'could not load the edited song names', error);
      _editsAt = DateTime.now();
    }
  }

  static void _readStrings(Object? raw, Map<String, String> into) {
    if (raw is! Map) return;
    raw.forEach((key, value) {
      if (key is String && value is String) into[key] = value;
    });
  }

  static void _readNames(Object? raw, Map<String, SongNames> into) {
    if (raw is! Map) return;
    raw.forEach((key, value) {
      if (key is! String || value is! Map) return;
      into[key] = (title: '${value['t'] ?? ''}', artist: '${value['a'] ?? ''}');
    });
  }

  static Map<String, dynamic> _namesToJson(Map<String, SongNames> names) => {
    for (final MapEntry(:key, :value) in names.entries)
      key: {'t': value.title, 'a': value.artist},
  };

  void _forgetDirectories() {
    _known = null;
    _repeated = null;
  }

  void _changed() {
    _forgetDirectories();
    _saveSoon();
    notifyListeners();
  }

  void _saveSoon() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), () => unawaited(_save()));
  }

  Future<void> _save() async {
    final uid = _loadedFor;
    if (uid == null) return;
    final data = jsonEncode({
      'files': _files,
      'heard': _heard,
      'tags': _namesToJson(_tags),
      'edits': _namesToJson(_edits),
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_storeKeyPrefix$uid', data);
    } catch (error) {
      Log.w('drive', 'could not store the song names', error);
    }
  }

  void rememberFiles(Map<String, String> names) {
    var isNew = false;
    names.forEach((id, name) {
      if (_files[id] == name) return;
      _files[id] = name;
      isNew = true;
    });
    if (!isNew) return;
    _forgetDirectories();
    _saveSoon();
  }

  Future<void> learnArtists(
    Iterable<({String videoId, String artist})> songs,
  ) async {
    await _ensureLoaded();
    var isNew = false;
    for (final song in songs) {
      if (song.videoId.isEmpty || song.videoId.startsWith(_drivePrefix)) {
        continue;
      }
      if (isUnknownArtist(song.artist)) continue;
      final name = cleanArtistName(song.artist);
      final key = artistKey(name);
      final current = _heard[key];
      if (current == null || (!current.contains(' ') && name.contains(' '))) {
        _heard[key] = name;
        isNew = true;
      }
    }
    if (isNew) _saveSoon();
  }

  bool hasReadTags(String fileId) => _tags.containsKey(fileId);

  void setTags(String fileId, AudioTags tags) {
    _tags[fileId] = tags;
    if (tags.title.isEmpty && tags.artist.isEmpty) {
      _saveSoon();
    } else {
      _changed();
    }
  }

  bool isEdited(String fileId) => _edits.containsKey(fileId);

  Future<void> edit(String fileId, SongNames names) => _setEdit(fileId, names);

  Future<void> resetEdit(String fileId) => _setEdit(fileId, null);

  Future<void> _setEdit(String fileId, SongNames? names) async {
    await _ensureLoaded();
    final before = _edits[fileId];
    void put(SongNames? value) {
      if (value == null) {
        _edits.remove(fileId);
      } else {
        _edits[fileId] = value;
      }
      _changed();
    }

    put(names);
    final doc = _settingsDoc;
    if (doc == null) return;
    try {
      await doc
          .set({
            _editsField: {
              fileId: names == null
                  ? FieldValue.delete()
                  : {'t': names.title, 'a': names.artist},
            },
          }, SetOptions(merge: true))
          .timeout(_syncTimeout);
    } on TimeoutException {
    } catch (error) {
      put(before);
      rethrow;
    }
  }

  DriveSongName nameOf(String fileId, {String fallbackName = 'Unknown song'}) {
    return resolveDriveSongName(
      fileName: _files[fileId] ?? fallbackName,
      edit: _edits[fileId],
      tags: _tags[fileId],
      heard: _heard,
      known: _known ??= _knownArtists(),
      repeated: _repeated ??= _repeatedArtists(),
    );
  }

  bool renameSong(Map<String, dynamic> song) {
    final videoId = song['videoId'];
    if (videoId is! String || !videoId.startsWith(_drivePrefix)) return false;
    final title = '${song['title'] ?? ''}';
    final artist = '${song['artist'] ?? ''}';
    final name = nameOf(
      videoId.substring(_drivePrefix.length),
      fallbackName: _joined(title, artist),
    );
    if (name.title == title && name.artist == artist) return false;
    song['title'] = name.title;
    song['artist'] = name.artist;
    return true;
  }

  static String _joined(String title, String artist) =>
      isUnknownArtist(artist) ? title : '$artist - $title';

  ArtistDirectory _knownArtists() {
    final artists = <String, String>{};
    for (final names in _edits.values.followedBy(_tags.values)) {
      if (isUnknownArtist(names.artist)) continue;
      final name = cleanArtistName(names.artist);
      artists.putIfAbsent(artistKey(name), () => name);
    }
    return artists;
  }

  ArtistDirectory _repeatedArtists() {
    final names = <String, String>{};
    final repeated = <String, String>{};
    for (final file in _files.values) {
      final parts = splitName(tidyFileName(file));
      if (parts.length < 2) continue;
      final key = artistKey(parts.first);
      if (names.containsKey(key)) {
        repeated[key] = names[key]!;
      } else {
        names[key] = parts.first;
      }
    }
    return repeated;
  }

  Future<List<PlayEvent>> nameEvents(List<PlayEvent> events) async {
    if (events.isEmpty) return events;
    await learnArtists(
      events.map((e) => (videoId: e.videoId, artist: e.artist)),
    );
    if (!events.any((e) => e.videoId.startsWith(_drivePrefix))) return events;
    await load();
    return [
      for (final event in events)
        event.videoId.startsWith(_drivePrefix) ? _named(event) : event,
    ];
  }

  PlayEvent _named(PlayEvent event) {
    final name = nameOf(
      event.videoId.substring(_drivePrefix.length),
      fallbackName: _joined(event.title, event.artist),
    );
    return event.withNames(
      title: name.title,
      artist: name.artist,
      mainArtist: name.mainArtist,
    );
  }
}
