/// 一天的记录。date 用 'yyyy-MM-dd' 字符串作为唯一主键。
///
/// 运动单独存 exercises 表（一天可多条）；这里存体重、是否经期、三餐照片路径。
class DayRecord {
  final String date; // 'yyyy-MM-dd'，主键
  final double? morningWeight; // 早上体重(kg)，可空
  final double? eveningWeight; // 晚上体重(kg)，可空
  final bool isPeriod; // 是否经期
  final String? breakfastPhoto; // 早餐照片本地路径，可空
  final String? lunchPhoto; // 午餐照片
  final String? dinnerPhoto; // 晚餐照片
  final int? weightUpdatedAtMs; // 最近一次添加/修改体重的时间戳

  const DayRecord({
    required this.date,
    this.morningWeight,
    this.eveningWeight,
    this.isPeriod = false,
    this.breakfastPhoto,
    this.lunchPhoto,
    this.dinnerPhoto,
    this.weightUpdatedAtMs,
  });

  /// 用作颜色对比的「代表体重」：优先早上，其次晚上。
  double? get representativeWeight => morningWeight ?? eveningWeight;

  /// 写入数据库时转成 Map。
  Map<String, Object?> toMap() => {
    'date': date,
    'morningWeight': morningWeight,
    'eveningWeight': eveningWeight,
    'isPeriod': isPeriod ? 1 : 0,
    'breakfastPhoto': breakfastPhoto,
    'lunchPhoto': lunchPhoto,
    'dinnerPhoto': dinnerPhoto,
    'weightUpdatedAtMs': weightUpdatedAtMs,
  };

  /// 从数据库 Map 构造。
  factory DayRecord.fromMap(Map<String, Object?> map) => DayRecord(
    date: map['date'] as String,
    morningWeight: (map['morningWeight'] as num?)?.toDouble(),
    eveningWeight: (map['eveningWeight'] as num?)?.toDouble(),
    isPeriod: ((map['isPeriod'] as num?)?.toInt() ?? 0) == 1,
    breakfastPhoto: map['breakfastPhoto'] as String?,
    lunchPhoto: map['lunchPhoto'] as String?,
    dinnerPhoto: map['dinnerPhoto'] as String?,
    weightUpdatedAtMs: (map['weightUpdatedAtMs'] as num?)?.toInt(),
  );

  DayRecord copyWith({
    String? date,
    double? morningWeight,
    double? eveningWeight,
    bool? isPeriod,
    String? breakfastPhoto,
    String? lunchPhoto,
    String? dinnerPhoto,
    int? weightUpdatedAtMs,
  }) => DayRecord(
    date: date ?? this.date,
    morningWeight: morningWeight ?? this.morningWeight,
    eveningWeight: eveningWeight ?? this.eveningWeight,
    isPeriod: isPeriod ?? this.isPeriod,
    breakfastPhoto: breakfastPhoto ?? this.breakfastPhoto,
    lunchPhoto: lunchPhoto ?? this.lunchPhoto,
    dinnerPhoto: dinnerPhoto ?? this.dinnerPhoto,
    weightUpdatedAtMs: weightUpdatedAtMs ?? this.weightUpdatedAtMs,
  );
}
