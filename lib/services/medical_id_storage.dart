import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/medical_id.dart';

/// Stockage local (sur le téléphone) de la carte médicale.
class MedicalIdStorage {
  static const _key = 'medical_id_v1';

  static Future<MedicalId?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return null;
    try {
      final json = jsonDecode(raw);
      if (json is Map<String, dynamic>) return MedicalId.fromJson(json);
    } catch (_) {
      // Données corrompues : on repart d'un formulaire vierge.
    }
    return null;
  }

  static Future<void> save(MedicalId medicalId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(medicalId.toJson()));
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
