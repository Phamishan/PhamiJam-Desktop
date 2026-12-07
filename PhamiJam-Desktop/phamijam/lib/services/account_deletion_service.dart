import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:phamijam/services/google_auth_service.dart';
import 'package:phamijam/services/log_service.dart';
import 'package:phamijam/services/presence_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AccountDeletionCancelled implements Exception {
  const AccountDeletionCancelled();
}

class AccountDeletionService {
  AccountDeletionService._();

  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  static const List<String> _userCollections = [
    'plays',
    'likedSongs',
    'fcmTokens',
    'private',
    'profilePlaylists',
    'savedPlaylists',
    'mixedPlaylists',
    'pinnedPlaylists',
    'hiddenPlaylists',
    'editedSongs',
    'playlistCovers',
    'friends',
    'friendRequestsSent',
    'friendRequestsReceived',
    'status',
  ];

  static Future<void> deleteAccount() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Not signed in.');
    final uid = user.uid;
    Log.i('account', 'account deletion started');

    await _reauthenticate(user);
    Log.i('account', 'sign-in confirmed, deleting data');

    PresenceService.stopHeartbeat();
    await _clearLocalHistory();
    await _removeFromOtherUsers(uid);
    await _deleteUsernames(uid);
    final userDoc = _db.collection('users').doc(uid);
    for (final name in _userCollections) {
      await _deleteCollection(userDoc.collection(name));
    }
    await _deletePlaybackSessions(userDoc);
    await userDoc.delete();
    await _deleteCoverFiles(uid);
    Log.i('account', 'account data deleted');

    await user.delete();
    Log.i('account', 'account deleted');
  }

  static Future<void> _reauthenticate(User user) async {
    final providers = user.providerData.map((p) => p.providerId).toSet();
    if (!providers.contains('google.com')) {
      throw StateError(
        'This account uses Sign in with Apple. Please delete it from the '
        'PhamiJam app on an iPhone or iPad.',
      );
    }
    final credentials = await GoogleAuthService.signIn();
    if (credentials == null) throw const AccountDeletionCancelled();
    final idToken = credentials.idToken;
    await user.reauthenticateWithCredential(
      GoogleAuthProvider.credential(
        idToken: (idToken ?? '').isEmpty ? null : idToken,
        accessToken: credentials.accessToken,
      ),
    );
  }

  static Future<void> _removeFromOtherUsers(String uid) async {
    final me = _db.collection('users').doc(uid);

    final friends = await me.collection('friends').get();
    for (final doc in friends.docs) {
      await _db
          .collection('users')
          .doc(doc.id)
          .collection('friends')
          .doc(uid)
          .delete();
    }

    final sent = await me.collection('friendRequestsSent').get();
    for (final doc in sent.docs) {
      await _db
          .collection('users')
          .doc(doc.id)
          .collection('friendRequestsReceived')
          .doc(uid)
          .delete();
    }

    final received = await me.collection('friendRequestsReceived').get();
    for (final doc in received.docs) {
      await _db
          .collection('users')
          .doc(doc.id)
          .collection('friendRequestsSent')
          .doc(uid)
          .delete();
    }
  }

  static Future<void> _deleteUsernames(String uid) async {
    while (true) {
      final owned = await _db
          .collection('usernames')
          .where('uid', isEqualTo: uid)
          .limit(20)
          .get();
      if (owned.docs.isEmpty) return;
      final batch = _db.batch();
      for (final doc in owned.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    }
  }

  static Future<void> _deleteCollection(
    CollectionReference<Map<String, dynamic>> collection,
  ) async {
    while (true) {
      final page = await collection.limit(400).get();
      if (page.docs.isEmpty) return;
      final batch = _db.batch();
      for (final doc in page.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    }
  }

  static Future<void> _deletePlaybackSessions(
    DocumentReference<Map<String, dynamic>> userDoc,
  ) async {
    final sessions = await userDoc.collection('playbackSession').get();
    for (final session in sessions.docs) {
      await _deleteCollection(session.reference.collection('commands'));
      await session.reference.delete();
    }
  }

  static Future<void> _deleteCoverFiles(String uid) async {
    try {
      final folder = FirebaseStorage.instance.ref('playlistCovers/$uid');
      final listing = await folder.listAll();
      for (final file in listing.items) {
        await file.delete();
      }
    } catch (error) {
      Log.w('account', 'deleting playlist cover files failed', error);
    }
  }

  static Future<void> _clearLocalHistory() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().toList()) {
      if (key.startsWith('phamijam.play_history.')) {
        await prefs.remove(key);
      }
    }
  }
}
