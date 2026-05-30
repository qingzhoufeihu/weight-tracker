/// 一条运动记录：某天做了什么运动、多少分钟。
class ExerciseEntry {
  final int? id; // 数据库自增主键，新建时为 null
  final String date; // 'yyyy-MM-dd'
  final String name; // 运动名称（内置或自定义）
  final int minutes; // 时长(分钟)

  const ExerciseEntry({
    this.id,
    required this.date,
    required this.name,
    required this.minutes,
  });

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'date': date,
        'name': name,
        'minutes': minutes,
      };

  factory ExerciseEntry.fromMap(Map<String, Object?> map) => ExerciseEntry(
        id: (map['id'] as num?)?.toInt(),
        date: map['date'] as String,
        name: map['name'] as String,
        minutes: (map['minutes'] as num).toInt(),
      );

  ExerciseEntry copyWith({String? name, int? minutes}) => ExerciseEntry(
        id: id,
        date: date,
        name: name ?? this.name,
        minutes: minutes ?? this.minutes,
      );
}
