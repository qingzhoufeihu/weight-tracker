import '../models/day_record.dart';

/// 预测结果。
class Prediction {
  final double currentWeight; // 最近一次代表体重
  final double predictedWeight; // 预测 N 天后的体重
  final double slopePerDay; // 每天变化(kg)，负数=在变轻
  final int daysAhead; // 预测多少天后
  final int sampleCount; // 用了多少个数据点

  const Prediction({
    required this.currentWeight,
    required this.predictedWeight,
    required this.slopePerDay,
    required this.daysAhead,
    required this.sampleCount,
  });

  double get totalChange => predictedWeight - currentWeight;
  double get changePerWeek => slopePerDay * 7;
}

/// 体重预测器：对历史「代表体重」做最小二乘线性回归，外推 N 天。
///
/// 思路：把每条记录的日期换算成「距第一条记录的天数」x，体重为 y，
/// 拟合 y = a*x + b，再用最近日期 + daysAhead 代入预测。
class WeightPredictor {
  /// records: 任意顺序的记录列表（通常是全部历史）。
  /// 至少需要 2 个有体重的数据点才能预测，否则返回 null。
  static Prediction? predict(
    List<DayRecord> records, {
    int daysAhead = 30,
  }) {
    // 取有代表体重的点，转成 (天数, 体重)
    final points = <({int x, double y})>[];
    DateTime? base;

    final sorted = [...records]..sort((a, b) => a.date.compareTo(b.date));
    for (final r in sorted) {
      final w = r.representativeWeight;
      if (w == null) continue;
      final d = DateTime.parse(r.date);
      base ??= d;
      final x = d.difference(base).inDays;
      points.add((x: x, y: w));
    }

    if (points.length < 2) return null;

    // 最小二乘法
    final n = points.length;
    double sumX = 0, sumY = 0, sumXY = 0, sumXX = 0;
    for (final p in points) {
      sumX += p.x;
      sumY += p.y;
      sumXY += p.x * p.y;
      sumXX += p.x * p.x;
    }
    final denom = (n * sumXX) - (sumX * sumX);
    if (denom == 0) return null; // 所有点同一天，无法回归

    final slope = ((n * sumXY) - (sumX * sumY)) / denom;
    final intercept = (sumY - slope * sumX) / n;

    final lastX = points.last.x;
    final currentWeight = points.last.y;
    final futureX = lastX + daysAhead;
    final predicted = slope * futureX + intercept;

    return Prediction(
      currentWeight: currentWeight,
      predictedWeight: predicted,
      slopePerDay: slope,
      daysAhead: daysAhead,
      sampleCount: n,
    );
  }

  /// 取得用于预测显示的目标日期文本，如 “6月28日”。
  static String targetDateLabel(int daysAhead) {
    final target = DateTime.now().add(Duration(days: daysAhead));
    return '${target.month}月${target.day}日';
  }

  /// 按当前趋势(slopePerDay, kg/天)估算从 currentKg 到 targetKg 需要多少天。
  /// 趋势方向与目标相反（达不到）或斜率为 0 时返回 null。
  static int? daysToTarget({
    required double currentKg,
    required double targetKg,
    required double slopePerDay,
  }) {
    final delta = targetKg - currentKg;
    if (slopePerDay == 0) return null;
    final days = delta / slopePerDay;
    if (days <= 0) return null; // 趋势方向相反，按当前趋势达不到
    return days.ceil();
  }
}
