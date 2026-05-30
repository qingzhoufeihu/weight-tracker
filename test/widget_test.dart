import 'package:flutter_test/flutter_test.dart';

import 'package:weight_tracker/utils/predictor.dart';
import 'package:weight_tracker/models/day_record.dart';

void main() {
  test('体重持续下降时，预测一个月后更轻', () {
    // 构造 10 天、每天 -0.1kg 的记录
    final records = <DayRecord>[];
    for (int i = 0; i < 10; i++) {
      final date = DateTime(2026, 5, 1 + i);
      final dateKey =
          '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
      records.add(DayRecord(date: dateKey, morningWeight: 70.0 - i * 0.1));
    }

    final p = WeightPredictor.predict(records, daysAhead: 30);
    expect(p, isNotNull);
    expect(p!.slopePerDay, lessThan(0)); // 在变轻
    expect(p.predictedWeight, lessThan(p.currentWeight));
  });

  test('数据不足时返回 null', () {
    final p = WeightPredictor.predict(
      [const DayRecord(date: '2026-05-01', morningWeight: 70)],
    );
    expect(p, isNull);
  });
}
