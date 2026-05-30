import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 体重单位。数据库里始终存 kg，仅显示/输入时换算。
enum WeightUnit { kg, jin }

/// 全局单位设置。用 ValueNotifier 让界面在切换时自动重建。
class UnitSettings {
  static const _key = 'weight_unit';

  /// 当前单位，全 app 监听它。
  static final ValueNotifier<WeightUnit> unit = ValueNotifier<WeightUnit>(
    WeightUnit.kg,
  );

  /// 启动时读取已保存的偏好。
  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    unit.value = prefs.getString(_key) == 'jin'
        ? WeightUnit.jin
        : WeightUnit.kg;
  }

  /// 切换并持久化。
  static Future<void> setUnit(WeightUnit u) async {
    unit.value = u;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, u == WeightUnit.jin ? 'jin' : 'kg');
  }

  static bool get isJin => unit.value == WeightUnit.jin;

  /// 单位文字。
  static String get label => isJin ? '斤' : '公斤';

  /// kg（标准存储值）-> 当前单位的数值。差值也适用（线性、无偏移）。
  static double toDisplay(double kg) => isJin ? kg * 2 : kg;

  /// 当前单位的数值 -> kg（用于存库）。
  static double toKg(double display) => isJin ? display / 2 : display;

  /// 当前单位的体重显示小数位。
  static int get decimals => isJin ? 1 : 2;

  /// 格式化当前单位数值（不带单位）。
  static String fmtDisplay(double display) => display.toStringAsFixed(decimals);

  /// 格式化 kg 存储值为当前单位（不带单位）。
  static String fmt(double kg) => fmtDisplay(toDisplay(kg));
}
