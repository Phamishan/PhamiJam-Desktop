import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:phamijam/services/drive_song_names.dart';
import 'package:phamijam/services/google_drive_service.dart';
import 'package:phamijam/services/playlist_cover_service.dart';
import 'package:phamijam/services/log_service.dart';

const String mixedAddedAtField = 'addedAtMs';

class MixedPlaylistService {
  MixedPlaylistService._();

  static CollectionReference<Map<String, dynamic>>? get _collection {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return null;
    return FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('mixedPlaylists');
  }

  static Map<String, dynamic> _parse(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    final rawTracks = data['tracks'];
    final tracks = rawTracks is List
        ? rawTracks
              .whereType<Map>()
              .map((t) => Map<String, dynamic>.from(t))
              .toList()
        : <Map<String, dynamic>>[];
    tracks.forEach(DriveSongNames.instance.renameSong);
    final createdAt = data['createdAt'];
    return <String, dynamic>{
      'id': doc.id,
      'title': (data['title'] as String?) ?? 'Untitled playlist',
      'description': (data['description'] as String?) ?? '',
      'tracks': tracks,
      'createdAt': createdAt is Timestamp ? createdAt.toDate() : null,
    };
  }

  static List<Map<String, dynamic>> _parseAll(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) {
    final playlists = snapshot.docs.map(_parse).toList();
    playlists.sort((a, b) {
      final da = a['createdAt'] as DateTime? ?? DateTime.now();
      final db = b['createdAt'] as DateTime? ?? DateTime.now();
      return da.compareTo(db);
    });
    return playlists;
  }

  static Stream<List<Map<String, dynamic>>> watchAll() {
    final collection = _collection;
    if (collection == null) return const Stream.empty();
    return collection.snapshots().map(_parseAll);
  }

  static Stream<Map<String, dynamic>?> watchOne(String id) {
    final collection = _collection;
    if (collection == null) return const Stream.empty();
    return collection
        .doc(id)
        .snapshots()
        .map((doc) => doc.exists ? _parse(doc) : null);
  }

  static Future<List<Map<String, dynamic>>> fetchAll() async {
    final collection = _collection;
    if (collection == null) return [];
    return _parseAll(await collection.get());
  }

  static Future<String> create(String title) async {
    final collection = _collection;
    if (collection == null) throw StateError('Not signed in.');
    final doc = await collection.add({
      'title': title.trim(),
      'description': '',
      'tracks': <Map<String, dynamic>>[],
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return doc.id;
  }

  static Future<void> rename(String id, String title) async {
    final collection = _collection;
    if (collection == null) return;
    await collection.doc(id).update({
      'title': title.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  static Future<void> updateDetails(
    String id, {
    required String title,
    String? description,
  }) async {
    final collection = _collection;
    if (collection == null) return;
    await collection.doc(id).update({
      'title': title.trim(),
      if (description != null) 'description': description.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  static String coverKey(String id) => 'mixed-$id';

  static Future<void> delete(String id) async {
    final collection = _collection;
    if (collection == null) return;
    await collection.doc(id).delete();
    try {
      await PlaylistCoverService.remove(coverKey(id));
    } catch (error) {
      Log.w('library', 'delete failed', error);
    }
  }

  static String trackKey(Map<String, dynamic> track) {
    final source = (track['source'] as String?) ?? 'youtube';
    if (source == 'local') return 'local:${track['path'] ?? ''}';
    return 'id:${track['videoId'] ?? ''}';
  }

  static Map<String, dynamic> trackFromSong(Map<String, dynamic> song) {
    final videoId = (song['videoId'] as String?) ?? '';
    final path = (song['path'] as String?) ?? '';
    final String source;
    if (videoId.isEmpty && path.isNotEmpty) {
      source = 'local';
    } else if (videoId.startsWith(driveTrackIdPrefix)) {
      source = 'drive';
    } else {
      source = 'youtube';
    }
    final durationSeconds = (song['durationSeconds'] as int?) ?? 0;
    final durationMs = (song['durationMs'] as int?) ?? durationSeconds * 1000;
    return <String, dynamic>{
      'source': source,
      'videoId': source == 'local' ? '' : videoId,
      'title': ((song['title'] ?? song['songName'] ?? '') as Object).toString(),
      'artist': ((song['artist'] ?? song['artistName'] ?? '') as Object)
          .toString(),
      'thumbnailUrl': (song['thumbnailUrl'] as String?) ?? '',
      'durationMs': durationMs,
      'path': source == 'local' ? path : '',
      'artistId': (song['artistId'] as String?) ?? '',
    };
  }

  static Future<int> addTracks(
    String id,
    List<Map<String, dynamic>> tracks, {
    bool allowDuplicates = false,
  }) async {
    final collection = _collection;
    if (collection == null) throw StateError('Not signed in.');
    final doc = collection.doc(id);
    final snapshot = await doc.get();
    if (!snapshot.exists) throw StateError('Playlist no longer exists.');
    final existing = _parse(snapshot)['tracks'] as List<Map<String, dynamic>>;
    final seen = existing.map(trackKey).toSet();
    final added = <Map<String, dynamic>>[];
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final track in tracks) {
      final key = trackKey(track);
      if (key == 'id:' || key == 'local:') continue;
      if (seen.add(key) || allowDuplicates) {
        added.add({...track, mixedAddedAtField: now + added.length});
      }
    }
    if (added.isEmpty) return 0;
    await doc.update({
      'tracks': [...existing, ...added],
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return added.length;
  }

  static Future<int> repairMissingMetadata(
    String id,
    Map<String, Map<String, dynamic>> details,
  ) async {
    final collection = _collection;
    if (collection == null || details.isEmpty) return 0;
    final doc = collection.doc(id);
    final snapshot = await doc.get();
    if (!snapshot.exists) return 0;
    final tracks = List<Map<String, dynamic>>.from(
      _parse(snapshot)['tracks'] as List<Map<String, dynamic>>,
    );
    var fixed = 0;
    for (var i = 0; i < tracks.length; i++) {
      final track = Map<String, dynamic>.from(tracks[i]);
      final videoId = (track['videoId'] as String?) ?? '';
      final info = details[videoId];
      if (info == null) continue;
      var changed = false;
      final currentMs = (track['durationMs'] as int?) ?? 0;
      final nextMs = (info['durationMs'] as int?) ?? 0;
      if (currentMs <= 0 && nextMs > 0) {
        track['durationMs'] = nextMs;
        changed = true;
      }
      for (final key in const ['artist', 'artistId', 'thumbnailUrl']) {
        final current = (track[key] as String?) ?? '';
        final next = (info[key] as String?) ?? '';
        if (current.isEmpty && next.isNotEmpty) {
          track[key] = next;
          changed = true;
        }
      }
      if (changed) {
        tracks[i] = track;
        fixed++;
      }
    }
    if (fixed == 0) return 0;
    await doc.update({
      'tracks': tracks,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    Log.i(
      'library',
      'repaired details for $fixed songs in a PhamiJam playlist',
    );
    return fixed;
  }

  static Future<void> removeTrackAt(String id, int index) async {
    final collection = _collection;
    if (collection == null) return;
    final doc = collection.doc(id);
    final snapshot = await doc.get();
    if (!snapshot.exists) return;
    final existing = List<Map<String, dynamic>>.from(
      _parse(snapshot)['tracks'] as List<Map<String, dynamic>>,
    );
    if (index < 0 || index >= existing.length) return;
    existing.removeAt(index);
    await doc.update({
      'tracks': existing,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  static Future<Map<int, Map<String, dynamic>>> removeTracksAt(
    String id,
    Set<int> indices,
  ) async {
    final collection = _collection;
    if (collection == null || indices.isEmpty) return {};
    final doc = collection.doc(id);
    final snapshot = await doc.get();
    if (!snapshot.exists) return {};
    final existing = List<Map<String, dynamic>>.from(
      _parse(snapshot)['tracks'] as List<Map<String, dynamic>>,
    );
    final removed = <int, Map<String, dynamic>>{};
    final kept = <Map<String, dynamic>>[];
    for (var i = 0; i < existing.length; i++) {
      if (indices.contains(i)) {
        removed[i] = existing[i];
      } else {
        kept.add(existing[i]);
      }
    }
    if (removed.isEmpty) return {};
    await doc.update({
      'tracks': kept,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return removed;
  }

  static Future<void> restoreTracksAt(
    String id,
    Map<int, Map<String, dynamic>> removed,
  ) async {
    final collection = _collection;
    if (collection == null || removed.isEmpty) return;
    final doc = collection.doc(id);
    final snapshot = await doc.get();
    if (!snapshot.exists) return;
    final existing = List<Map<String, dynamic>>.from(
      _parse(snapshot)['tracks'] as List<Map<String, dynamic>>,
    );
    final indices = removed.keys.toList()..sort();
    for (final index in indices) {
      existing.insert(
        index > existing.length ? existing.length : index,
        removed[index]!,
      );
    }
    await doc.update({
      'tracks': existing,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  static Future<void> moveTrack(String id, int from, int to) async {
    final collection = _collection;
    if (collection == null) return;
    final doc = collection.doc(id);
    final snapshot = await doc.get();
    if (!snapshot.exists) return;
    final existing = List<Map<String, dynamic>>.from(
      _parse(snapshot)['tracks'] as List<Map<String, dynamic>>,
    );
    if (from < 0 || from >= existing.length) return;
    final entry = existing.removeAt(from);
    existing.insert(to.clamp(0, existing.length), entry);
    await doc.update({
      'tracks': existing,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  static Future<Map<String, dynamic>?> exportPlaylist(String id) async {
    final collection = _collection;
    if (collection == null) return null;
    final snapshot = await collection.doc(id).get();
    if (!snapshot.exists) return null;
    final parsed = _parse(snapshot);
    return {
      'title': parsed['title'],
      'description': parsed['description'],
      'tracks': parsed['tracks'],
    };
  }

  static Future<String> restorePlaylist(Map<String, dynamic> export) async {
    final collection = _collection;
    if (collection == null) throw StateError('Not signed in.');
    final ref = await collection.add({
      'title': export['title'] ?? 'Untitled playlist',
      'description': export['description'] ?? '',
      'tracks': export['tracks'] ?? <Map<String, dynamic>>[],
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }
}
