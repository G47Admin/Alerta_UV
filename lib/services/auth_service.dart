import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../firebase_options.dart';

enum UserRole { admin, simple }

class AppUserProfile {
  const AppUserProfile({
    required this.role,
    required this.ownerId,
    required this.data,
  });

  final UserRole role;
  final String ownerId;
  final Map<String, dynamic> data;
}

class CreatedUserPayload {
  const CreatedUserPayload({
    required this.uid,
    required this.email,
    required this.temporaryPassword,
  });

  final String uid;
  final String email;
  final String temporaryPassword;
}

class AuthService {
  AuthService._internal();

  static final AuthService instance = AuthService._internal();

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  Future<void> signInWithGoogle() async {
    if (kIsWeb) {
      await _auth.signInWithPopup(GoogleAuthProvider());
      return;
    }

    final GoogleSignInAccount? account = await GoogleSignIn().signIn();
    if (account == null) {
      throw StateError('Inicio cancelado por el usuario');
    }

    final GoogleSignInAuthentication auth = await account.authentication;
    final OAuthCredential credential = GoogleAuthProvider.credential(
      accessToken: auth.accessToken,
      idToken: auth.idToken,
    );
    await _auth.signInWithCredential(credential);
  }

  Future<void> signInWithEmail(String email, String password) async {
    final String normalizedEmail = email.trim().toLowerCase();
    if (!normalizedEmail.endsWith('@gmail.com')) {
      throw StateError('Solo se permiten cuentas Gmail.');
    }
    if (password.trim().isEmpty) {
      throw StateError('Ingresa la contraseña.');
    }
    await _auth.signInWithEmailAndPassword(
      email: normalizedEmail,
      password: password.trim(),
    );
  }

  Future<void> sendPasswordReset(String email) async {
    final String normalizedEmail = email.trim().toLowerCase();
    if (!normalizedEmail.endsWith('@gmail.com')) {
      throw StateError('Ingresa un correo Gmail válido.');
    }
    await _auth.sendPasswordResetEmail(email: normalizedEmail);
  }

  Future<void> signOut() async {
    if (!kIsWeb) {
      try {
        await GoogleSignIn().signOut();
      } catch (_) {}
    }
    await _auth.signOut();
  }

  Future<AppUserProfile> syncAndRecordLogin(User user) async {
    final DocumentReference<Map<String, dynamic>> ref = _db
        .collection('users')
        .doc(user.uid);
    final DocumentSnapshot<Map<String, dynamic>> snapshot = await ref.get();
    final Map<String, dynamic> currentData = snapshot.data() ?? {};

    String? roleName = currentData['role'] as String?;
    if (roleName == null) {
      final QuerySnapshot<Map<String, dynamic>> adminSnapshot = await _db
          .collection('users')
          .where('role', isEqualTo: UserRole.admin.name)
          .limit(1)
          .get();
      roleName = adminSnapshot.docs.isEmpty
          ? UserRole.admin.name
          : UserRole.simple.name;
    }
    final UserRole role = _roleFromString(roleName);

    final String ownerId =
        (currentData['ownerId'] as String?) ??
        (role == UserRole.admin
            ? user.uid
            : (currentData['createdBy'] as String?) ?? user.uid);

    final Map<String, dynamic> payload = {
      ...currentData,
      'email': user.email,
      'displayName':
          user.displayName ??
          currentData['displayName'] ??
          user.email ??
          'Sin nombre',
      'role': role.name,
      'ownerId': ownerId,
    };

    await ref.set({
      'email': user.email,
      'displayName': user.displayName ?? user.email ?? 'Sin nombre',
      'role': role.name,
      'ownerId': ownerId,
      'status': 'active',
      'lastLogin': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await _db.collection('eventos').add({
      'type': 'login',
      'userId': user.uid,
      'ownerId': ownerId,
      'timestamp': FieldValue.serverTimestamp(),
      'userEmail': user.email,
      'userName': user.displayName ?? user.email ?? 'Desconocido',
    });

    return AppUserProfile(role: role, ownerId: ownerId, data: payload);
  }

  Future<CreatedUserPayload> createSimpleUser({
    required String email,
    required String displayName,
  }) async {
    final User? admin = _auth.currentUser;
    if (admin == null) {
      throw StateError('Debes iniciar sesión como administrador.');
    }

    final String normalizedEmail = email.trim().toLowerCase();
    if (!normalizedEmail.endsWith('@gmail.com')) {
      throw StateError('Solo se aceptan cuentas Gmail.');
    }

    final FirebaseApp tempApp = await Firebase.initializeApp(
      name: 'user_creator_${DateTime.now().millisecondsSinceEpoch}',
      options: DefaultFirebaseOptions.currentPlatform,
    );

    try {
      final FirebaseAuth tempAuth = FirebaseAuth.instanceFor(app: tempApp);
      final String tempPassword = _generatePassword();
      final UserCredential credential = await tempAuth
          .createUserWithEmailAndPassword(
            email: normalizedEmail,
            password: tempPassword,
          );

      final String uid = credential.user!.uid;
      await _db.collection('users').doc(uid).set({
        'email': normalizedEmail,
        'displayName': displayName.trim().isEmpty
            ? normalizedEmail
            : displayName.trim(),
        'role': UserRole.simple.name,
        'createdBy': admin.uid,
        'ownerId': admin.uid,
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
        'lastLogin': null,
      });

      return CreatedUserPayload(
        uid: uid,
        email: normalizedEmail,
        temporaryPassword: tempPassword,
      );
    } finally {
      await tempApp.delete();
    }
  }

  UserRole _roleFromString(String? value) {
    if (value == UserRole.admin.name) {
      return UserRole.admin;
    }
    return UserRole.simple;
  }

  String _generatePassword({int length = 12}) {
    const String chars =
        'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789@#%+=';
    final Random random = Random.secure();
    return List<String>.generate(
      length,
      (_) => chars[random.nextInt(chars.length)],
    ).join();
  }
}
