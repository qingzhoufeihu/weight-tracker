import 'package:shared_preferences/shared_preferences.dart';

/// 目标体重存储（始终存 kg）。
class GoalStore {
  static const _key = 'target_kg';

  static Future<double?> getTargetKg() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble(_key);
  }

  static Future<void> setTargetKg(double? kg) async {
    final prefs = await SharedPreferences.getInstance();
    if (kg == null) {
      await prefs.remove(_key);
    } else {
      await prefs.setDouble(_key, kg);
    }
  }
}
