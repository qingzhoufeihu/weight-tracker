import 'package:flutter/material.dart';

/// 体重趋势：相对上一个有记录的日子。
enum WeightTrend { down, up, flat, none }

/// 趋势 -> 淡淡的半透明格子颜色。
/// 绿色=变轻(down)，红色=变重(up)，持平/无数据=透明。
class TrendColors {
  // opacity ~0.18，淡淡的半透明
  static const Color down = Color(0x2E4CAF50); // 半透明绿
  static const Color up = Color(0x2EF44336); // 半透明红
  static const Color flat = Color(0x14000000); // 极淡灰，表示有数据但持平

  static Color cellColor(WeightTrend trend) {
    switch (trend) {
      case WeightTrend.down:
        return down;
      case WeightTrend.up:
        return up;
      case WeightTrend.flat:
        return flat;
      case WeightTrend.none:
        return Colors.transparent;
    }
  }

  /// 比较「当天代表体重」和「上一天代表体重」得到趋势。
  static WeightTrend compare(double? current, double? previous) {
    if (current == null || previous == null) return WeightTrend.none;
    if (current < previous) return WeightTrend.down;
    if (current > previous) return WeightTrend.up;
    return WeightTrend.flat;
  }
}
