import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class NotAdminException implements Exception {
  const NotAdminException(this.email);
  final String? email;

  @override
  String toString() => '${email ?? 'This account'} is not an admin.';
}

class AuthService {
  AuthService({FirebaseAuth? auth, FirebaseFirestore? db})
      : _auth = auth ?? FirebaseAuth.instance,
        _db = db ?? FirebaseFirestore.instance;

  final FirebaseAuth _auth;
  final FirebaseFirestore _db;

  Stream<User?> get userChanges => _auth.authStateChanges();
  User? get currentUser => _auth.currentUser;

  static bool isGoogleUser(User user) =>
      !user.isAnonymous && user.providerData.any((p) => p.providerId == 'google.com');

  DocumentReference<Map<String, dynamic>> _userDoc(String uid) =>
      _db.collection('users').doc(uid);

  /// The saved display name for an anonymous player, or null if not set yet.
  Stream<String?> nameOf(String uid) =>
      _userDoc(uid).snapshots().map((s) => s.data()?['name'] as String?);

  /// Signs in anonymously (if needed) and saves the player's name.
  Future<void> joinAsPlayer(String name) async {
    var user = _auth.currentUser;
    if (user == null || !user.isAnonymous) {
      user = (await _auth.signInAnonymously()).user!;
    }
    isLeaving = false;
    await _userDoc(user.uid).set({'name': name.trim()});
  }

  /// Google sign-in, then verifies the account is on the `admins` allowlist.
  /// Throws [NotAdminException] (and signs out) when it is not.
  ///
  /// Returns the uid of the anonymous player this browser was signed in as
  /// before, if any, so the caller can remove that player from the game.
  Future<String?> signInAsAdmin() async {
    final previous = _auth.currentUser;
    final previousPlayerUid = previous != null && previous.isAnonymous ? previous.uid : null;
    final cred = await _auth.signInWithPopup(GoogleAuthProvider());
    if (!await isAdmin(cred.user!)) {
      final email = cred.user?.email;
      await _auth.signOut();
      throw NotAdminException(email);
    }
    return previousPlayerUid;
  }

  Future<bool> isAdmin(User user) async {
    final email = user.email;
    if (!isGoogleUser(user) || email == null || !user.emailVerified) return false;
    try {
      final doc = await _db.collection('admins').doc(email).get();
      return doc.exists;
    } on FirebaseException {
      return false;
    }
  }

  Future<void> signOut() => _auth.signOut();

  /// True once this player chose to leave, so losing their name is not
  /// mistaken for being removed by the admin.
  bool isLeaving = false;

  /// Signs a player out for good: deletes their saved name and their
  /// anonymous account (which also signs them out).
  Future<void> leaveAsPlayer() async {
    final user = _auth.currentUser;
    if (user == null) return;
    if (!user.isAnonymous) return _auth.signOut();
    isLeaving = true;
    try {
      await _userDoc(user.uid).delete();
    } on FirebaseException {
      // Best effort: leaving must still sign the player out.
    }
    try {
      await user.delete();
    } on FirebaseAuthException {
      await _auth.signOut();
    }
  }
}
