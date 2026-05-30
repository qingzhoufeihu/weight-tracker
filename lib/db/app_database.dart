import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/day_record.dart';
import '../models/exercise_entry.dart';

/// sqflite 数据库封装。单例，整个 app 共用一个连接。
///
/// 表结构：
/// - day_records: 每天的体重 / 经期 / 备注
/// - exercises:   每天的运动（一天可多条）
/// - exercise_types: 用户自定义的运动类型（内置类型写在代码里）
class AppDatabase {
  AppDatabase._(); // 私有构造，外部不能 new
  static final AppDatabase instance = AppDatabase._();

  static const _dbName = 'weight_tracker.db';
  static const _records = 'day_records';
  static const _exercises = 'exercises';
  static const _exerciseTypes = 'exercise_types';

  /// 内置运动类型（精简）。自定义类型排在这些之前。
  static const builtinExerciseTypes = ['跑步', '走路', '骑行', '健身', '游泳'];

  Database? _db;

  Future<Database> get database async {
    _db ??= await _open();
    return _db!;
  }

  Future<Database> _open() async {
    final dir = await getDatabasesPath();
    final path = p.join(dir, _dbName);
    return openDatabase(
      path,
      version: 4,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE $_records (
        date TEXT PRIMARY KEY,
        morningWeight REAL,
        eveningWeight REAL,
        isPeriod INTEGER NOT NULL DEFAULT 0,
        breakfastPhoto TEXT,
        lunchPhoto TEXT,
        dinnerPhoto TEXT,
        weightUpdatedAtMs INTEGER
      )
    ''');
    await _createExerciseTables(db);
  }

  Future<void> _createExerciseTables(Database db) async {
    await db.execute('''
      CREATE TABLE $_exercises (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date TEXT NOT NULL,
        name TEXT NOT NULL,
        minutes INTEGER NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_exercises_date ON $_exercises(date)');
    await db.execute('''
      CREATE TABLE $_exerciseTypes (
        name TEXT PRIMARY KEY,
        createdAt INTEGER NOT NULL
      )
    ''');
  }

  /// v1 -> v2：加经期字段、运动相关表，并把旧的单条 exerciseMinutes 迁移过来。
  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute(
        'ALTER TABLE $_records ADD COLUMN isPeriod INTEGER NOT NULL DEFAULT 0',
      );
      await _createExerciseTables(db);

      // 旧数据：exerciseMinutes > 0 的，转成一条名为「运动」的记录。
      final old = await db.query(
        _records,
        columns: ['date', 'exerciseMinutes'],
        where: 'exerciseMinutes IS NOT NULL AND exerciseMinutes > 0',
      );
      for (final row in old) {
        await db.insert(_exercises, {
          'date': row['date'],
          'name': '运动',
          'minutes': row['exerciseMinutes'],
        });
      }
    }
    if (oldVersion < 3) {
      // 三餐照片列。原 note 列保留不再使用。
      await db.execute('ALTER TABLE $_records ADD COLUMN breakfastPhoto TEXT');
      await db.execute('ALTER TABLE $_records ADD COLUMN lunchPhoto TEXT');
      await db.execute('ALTER TABLE $_records ADD COLUMN dinnerPhoto TEXT');
    }
    if (oldVersion < 4) {
      await db.execute(
        'ALTER TABLE $_records ADD COLUMN weightUpdatedAtMs INTEGER',
      );
    }
  }

  // ---------------- day_records ----------------

  Future<void> upsertDay(DayRecord record) async {
    final db = await database;
    await _ensureRecordColumns(db);
    await db.insert(
      _records,
      record.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> _ensureRecordColumns(Database db) async {
    final columns = await db.rawQuery('PRAGMA table_info($_records)');
    final names = columns.map((row) => row['name'] as String).toSet();
    if (!names.contains('weightUpdatedAtMs')) {
      await db.execute(
        'ALTER TABLE $_records ADD COLUMN weightUpdatedAtMs INTEGER',
      );
    }
  }

  Future<void> deleteDay(String date) async {
    final db = await database;
    await db.delete(_records, where: 'date = ?', whereArgs: [date]);
    await db.delete(_exercises, where: 'date = ?', whereArgs: [date]);
  }

  Future<DayRecord?> getByDate(String date) async {
    final db = await database;
    final rows = await db.query(
      _records,
      where: 'date = ?',
      whereArgs: [date],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return DayRecord.fromMap(rows.first);
  }

  Future<Map<String, DayRecord>> getRange(
    String startDate,
    String endDate,
  ) async {
    final db = await database;
    final rows = await db.query(
      _records,
      where: 'date >= ? AND date <= ?',
      whereArgs: [startDate, endDate],
      orderBy: 'date ASC',
    );
    return {
      for (final row in rows) (row['date'] as String): DayRecord.fromMap(row),
    };
  }

  Future<List<DayRecord>> getAll() async {
    final db = await database;
    final rows = await db.query(_records, orderBy: 'date ASC');
    return rows.map(DayRecord.fromMap).toList();
  }

  /// 取「该日期之前」最近一条记录（不限内容），用于延续经期等状态。
  Future<DayRecord?> getLatestRecordBefore(String date) async {
    final db = await database;
    final rows = await db.query(
      _records,
      where: 'date < ?',
      whereArgs: [date],
      orderBy: 'date DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return DayRecord.fromMap(rows.first);
  }

  Future<DayRecord?> getLatestWithWeightBefore(String date) async {
    final db = await database;
    final rows = await db.query(
      _records,
      where:
          'date < ? AND (morningWeight IS NOT NULL OR eveningWeight IS NOT NULL)',
      whereArgs: [date],
      orderBy: 'date DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return DayRecord.fromMap(rows.first);
  }

  // ---------------- exercises ----------------

  /// 取某天的所有运动记录。
  Future<List<ExerciseEntry>> getExercises(String date) async {
    final db = await database;
    final rows = await db.query(
      _exercises,
      where: 'date = ?',
      whereArgs: [date],
      orderBy: 'id ASC',
    );
    return rows.map(ExerciseEntry.fromMap).toList();
  }

  /// 用整组运动替换某天的运动（先删后插），保存详情页时调用。
  Future<void> replaceExercises(String date, List<ExerciseEntry> items) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(_exercises, where: 'date = ?', whereArgs: [date]);
      for (final e in items) {
        await txn.insert(_exercises, {
          'date': date,
          'name': e.name,
          'minutes': e.minutes,
        });
      }
    });
  }

  /// 取「该日期之前」最近一个有运动记录的日子的运动列表（用于「沿用上次」）。
  /// 返回的条目 id 为 null、date 已改成传入的 date，可直接作为新一天的运动。
  Future<List<ExerciseEntry>> getLatestExercisesBefore(String date) async {
    final db = await database;
    final latest = await db.rawQuery(
      'SELECT date FROM $_exercises WHERE date < ? ORDER BY date DESC LIMIT 1',
      [date],
    );
    if (latest.isEmpty) return [];
    final prevDate = latest.first['date'] as String;
    final prev = await getExercises(prevDate);
    return [
      for (final e in prev)
        ExerciseEntry(date: date, name: e.name, minutes: e.minutes),
    ];
  }

  /// 取日期区间内每天的运动总分钟数，date -> totalMinutes。
  Future<Map<String, int>> getExerciseTotals(
    String startDate,
    String endDate,
  ) async {
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT date, SUM(minutes) AS total FROM $_exercises '
      'WHERE date >= ? AND date <= ? GROUP BY date',
      [startDate, endDate],
    );
    return {
      for (final row in rows)
        (row['date'] as String): (row['total'] as num).toInt(),
    };
  }

  // ---------------- exercise_types ----------------

  /// 返回下拉用的运动类型列表：自定义的（按最近添加）排在前，内置的在后。
  Future<List<String>> getExerciseTypes() async {
    final db = await database;
    final rows = await db.query(_exerciseTypes, orderBy: 'createdAt DESC');
    final custom = rows.map((r) => r['name'] as String).toList();
    // 内置里若与自定义重名则去掉，避免重复。
    final builtins = builtinExerciseTypes
        .where((b) => !custom.contains(b))
        .toList();
    return [...custom, ...builtins];
  }

  /// 记住一个自定义运动类型（已存在则忽略）。
  Future<void> addCustomExerciseType(String name, int createdAtMs) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || builtinExerciseTypes.contains(trimmed)) return;
    final db = await database;
    await db.insert(_exerciseTypes, {
      'name': trimmed,
      'createdAt': createdAtMs,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }
}
