import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

abstract interface class GameStore {
  Future<Map<String, dynamic>?> read();
  Future<void> write(Map<String, dynamic> snapshot);
}

class LocalGameStore implements GameStore {
  static const key = 'chess-coach.v1';

  @override
  Future<Map<String, dynamic>?> read() async {
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(key);
    if (raw == null) return null;
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  @override
  Future<void> write(Map<String, dynamic> snapshot) async {
    final preferences = await SharedPreferences.getInstance();
    if (!await preferences.setString(key, jsonEncode(snapshot))) {
      throw StateError('Could not save your latest game on this device');
    }
  }
}
