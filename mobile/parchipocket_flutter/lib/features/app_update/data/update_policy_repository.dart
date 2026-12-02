import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/update_release.dart';

abstract interface class UpdatePolicySource {
  Future<Map<String, Object?>?> fetchPolicyMap();
}

class FirestoreUpdatePolicySource implements UpdatePolicySource {
  FirestoreUpdatePolicySource([this._firestore]);

  final FirebaseFirestore? _firestore;

  @override
  Future<Map<String, Object?>?> fetchPolicyMap() async {
    final firestore =
        _firestore ??
        (Firebase.apps.isNotEmpty ? FirebaseFirestore.instance : null);
    if (firestore == null) return null;
    final doc = await firestore
        .collection('app_config')
        .doc('android_update')
        .get()
        .timeout(const Duration(seconds: 10));
    final data = doc.data();
    if (!doc.exists || data == null) return null;
    return Map<String, Object?>.from(data);
  }
}

class UpdatePolicyRepository {
  UpdatePolicyRepository({
    required UpdatePolicySource source,
    Future<SharedPreferences?> Function()? preferencesProvider,
  }) : _source = source,
       _preferencesProvider = preferencesProvider;

  static const String cacheKey = 'app_update.policy.cache_json';

  final UpdatePolicySource _source;
  final Future<SharedPreferences?> Function()? _preferencesProvider;

  Future<UpdatePolicy?> fetchPolicy() async {
    try {
      final map = await _source.fetchPolicyMap();
      if (map == null) {
        await _clearCachedPolicy();
        return null;
      }
      final policy = UpdatePolicy.fromMap(map);
      await _writeCachedPolicy(policy);
      return policy;
    } on Exception {
      // Fall back to cached policy when offline or remote config is invalid.
    }

    return _readCachedPolicy();
  }

  Future<void> _writeCachedPolicy(UpdatePolicy policy) async {
    try {
      final prefs = await _preferencesProvider?.call();
      await prefs?.setString(cacheKey, jsonEncode(policy.toMap()));
    } on Exception {
      // Cache write failure must not discard a valid remote policy.
    }
  }

  Future<void> _clearCachedPolicy() async {
    try {
      final prefs = await _preferencesProvider?.call();
      await prefs?.remove(cacheKey);
    } on Exception {
      // Ignore cache clear failures.
    }
  }

  Future<UpdatePolicy?> _readCachedPolicy() async {
    try {
      final prefs = await _preferencesProvider?.call();
      final raw = prefs?.getString(cacheKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return UpdatePolicy.fromMap(Map<String, Object?>.from(decoded));
    } on Exception {
      return null;
    }
  }
}
