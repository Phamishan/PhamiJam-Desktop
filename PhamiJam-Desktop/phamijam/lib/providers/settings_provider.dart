import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:phamijam/services/hidden_playlists_service.dart';
import 'package:phamijam/services/profile_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:phamijam/services/log_service.dart';

const String _suggestRemovingSkippedSongsKey =
    'phamijam.suggest_removing_skipped_songs';
const String _searchEngineKey = 'phamijam.search_engine';
const String _hiddenPlaylistIdsKey = 'phamijam.hidden_playlist_ids';
const String _autoplayEnabledKey = 'phamijam.autoplay_enabled';
const String _discordRichPresenceEnabledKey =
    'phamijam.discord_rich_presence_enabled';
const String _crossfadeEnabledKey = 'phamijam.crossfade_enabled';
const String _crossfadeDurationMsKey = 'phamijam.crossfade_duration_ms';
const String _showActivityEnabledKey = 'phamijam.show_activity_enabled';
const String _artworkColorsKey = 'phamijam.artwork_colors';

enum SearchEngine {
  youtubeMusic,
  youtube;

  static SearchEngine fromName(String? name) => SearchEngine.values.firstWhere(
    (e) => e.name == name,
    orElse: () => youtubeMusic,
  );
}

class SettingsProvider extends ChangeNotifier {
  bool _suggestRemovingSkippedSongs = true;
  SearchEngine _searchEngine = SearchEngine.youtubeMusic;
  Set<String> _hiddenPlaylistIds = {};
  bool _autoplayEnabled = false;
  bool _discordRichPresenceEnabled = false;
  bool _crossfadeEnabled = false;
  int _crossfadeDurationMs = 4000;
  bool _showActivityEnabled = true;
  bool _artworkColors = true;
  bool get suggestRemovingSkippedSongs => _suggestRemovingSkippedSongs;
  SearchEngine get searchEngine => _searchEngine;
  bool get autoplayEnabled => _autoplayEnabled;
  bool get discordRichPresenceEnabled => _discordRichPresenceEnabled;
  bool get crossfadeEnabled => _crossfadeEnabled;
  bool get showActivityEnabled => _showActivityEnabled;
  bool get artworkColors => _artworkColors;
  int get crossfadeDurationMs => _crossfadeDurationMs;
  Duration get crossfadeDuration =>
      Duration(milliseconds: _crossfadeDurationMs);
  bool isPlaylistHidden(String playlistId) =>
      _hiddenPlaylistIds.contains(playlistId);

  SettingsProvider() {
    _restore();
  }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getBool(_suggestRemovingSkippedSongsKey);
    if (saved != null && saved != _suggestRemovingSkippedSongs) {
      _suggestRemovingSkippedSongs = saved;
    }
    _searchEngine = SearchEngine.fromName(prefs.getString(_searchEngineKey));
    final savedHiddenPlaylistIds = prefs.getStringList(_hiddenPlaylistIdsKey);
    if (savedHiddenPlaylistIds != null) {
      _hiddenPlaylistIds = savedHiddenPlaylistIds.toSet();
    }
    final savedAutoplay = prefs.getBool(_autoplayEnabledKey);
    if (savedAutoplay != null) {
      _autoplayEnabled = savedAutoplay;
    }
    final savedDiscordRichPresence = prefs.getBool(
      _discordRichPresenceEnabledKey,
    );
    if (savedDiscordRichPresence != null) {
      _discordRichPresenceEnabled = savedDiscordRichPresence;
    }
    final savedCrossfade = prefs.getBool(_crossfadeEnabledKey);
    if (savedCrossfade != null) {
      _crossfadeEnabled = savedCrossfade;
    }
    final savedCrossfadeDurationMs = prefs.getInt(_crossfadeDurationMsKey);
    if (savedCrossfadeDurationMs != null) {
      _crossfadeDurationMs = savedCrossfadeDurationMs.clamp(1000, 12000);
    }
    final savedShowActivity = prefs.getBool(_showActivityEnabledKey);
    if (savedShowActivity != null) {
      _showActivityEnabled = savedShowActivity;
    }
    _artworkColors = prefs.getBool(_artworkColorsKey) ?? true;
    notifyListeners();
  }

  Future<void> refreshShowActivityEnabled() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    try {
      final profile = await ProfileService.fetchProfile(uid);
      _showActivityEnabled = profile.showActivityEnabled;
      notifyListeners();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_showActivityEnabledKey, _showActivityEnabled);
    } catch (error) {
      Log.e('settings', 'refresh show activity enabled failed', error);
      debugPrint('SettingsProvider: refreshShowActivityEnabled failed: $error');
    }
  }

  Future<void> setShowActivityEnabled(bool value) async {
    if (value == _showActivityEnabled) return;
    final previous = _showActivityEnabled;
    _showActivityEnabled = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_showActivityEnabledKey, value);
    try {
      await ProfileService.setShowActivity(value);
    } catch (error) {
      Log.e('settings', 'set show activity enabled failed', error);
      _showActivityEnabled = previous;
      notifyListeners();
      await prefs.setBool(_showActivityEnabledKey, previous);
      rethrow;
    }
  }

  Future<void> setArtworkColors(bool value) async {
    if (value == _artworkColors) return;
    Log.i('settings', 'artwork colors -> $value');
    _artworkColors = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_artworkColorsKey, value);
  }

  Future<void> setAutoplayEnabled(bool value) async {
    if (value == _autoplayEnabled) return;
    _autoplayEnabled = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoplayEnabledKey, value);
  }

  Future<void> setCrossfadeEnabled(bool value) async {
    if (value == _crossfadeEnabled) return;
    _crossfadeEnabled = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_crossfadeEnabledKey, value);
  }

  Future<void> setCrossfadeDurationMs(int value) async {
    final clamped = value.clamp(1000, 12000);
    if (clamped == _crossfadeDurationMs) return;
    _crossfadeDurationMs = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_crossfadeDurationMsKey, clamped);
  }

  Future<void> setDiscordRichPresenceEnabled(bool value) async {
    if (value == _discordRichPresenceEnabled) return;
    _discordRichPresenceEnabled = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_discordRichPresenceEnabledKey, value);
  }

  Future<void> setSuggestRemovingSkippedSongs(bool value) async {
    if (value == _suggestRemovingSkippedSongs) return;
    _suggestRemovingSkippedSongs = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_suggestRemovingSkippedSongsKey, value);
  }

  Future<void> setSearchEngine(SearchEngine value) async {
    if (value == _searchEngine) return;
    _searchEngine = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_searchEngineKey, value.name);
  }

  Future<void> refreshHiddenPlaylists() async {
    try {
      final remote = await HiddenPlaylistsService.fetchAll();
      _hiddenPlaylistIds = remote.toSet();
      notifyListeners();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _hiddenPlaylistIdsKey,
        _hiddenPlaylistIds.toList(),
      );
    } catch (error) {
      Log.e('settings', 'refresh hidden playlists failed', error);
      debugPrint('SettingsProvider: refreshHiddenPlaylists failed: $error');
    }
  }

  Future<void> setPlaylistHidden(String playlistId, bool hidden) async {
    final isHidden = _hiddenPlaylistIds.contains(playlistId);
    if (hidden == isHidden) return;
    _hiddenPlaylistIds = {..._hiddenPlaylistIds};
    if (hidden) {
      _hiddenPlaylistIds.add(playlistId);
    } else {
      _hiddenPlaylistIds.remove(playlistId);
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _hiddenPlaylistIdsKey,
      _hiddenPlaylistIds.toList(),
    );

    try {
      if (hidden) {
        await HiddenPlaylistsService.hide(playlistId);
      } else {
        await HiddenPlaylistsService.unhide(playlistId);
      }
    } catch (error) {
      Log.e('settings', 'set playlist hidden failed', error);
      _hiddenPlaylistIds = {..._hiddenPlaylistIds};
      if (hidden) {
        _hiddenPlaylistIds.remove(playlistId);
      } else {
        _hiddenPlaylistIds.add(playlistId);
      }
      notifyListeners();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _hiddenPlaylistIdsKey,
        _hiddenPlaylistIds.toList(),
      );
      rethrow;
    }
  }
}
