import 'package:intl/intl.dart';

/// 日期相关的小工具，统一用 'yyyy-MM-dd' 字符串做存储 key。
class DateHelpers {
  static final DateFormat _keyFormat = DateFormat('yyyy-MM-dd');

  /// DateTime -> 'yyyy-MM-dd'
  static String key(DateTime d) => _keyFormat.format(d);

  /// 去掉时分秒，只留日期。
  static DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  static bool isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// 某月第一天。
  static DateTime firstDayOfMonth(DateTime month) =>
      DateTime(month.year, month.month, 1);

  /// 某月天数。
  static int daysInMonth(DateTime month) =>
      DateTime(month.year, month.month + 1, 0).day;

  /// 上/下个月（day 固定为 1，避免 31 号溢出）。
  static DateTime addMonths(DateTime month, int delta) =>
      DateTime(month.year, month.month + delta, 1);

  /// 中文月份标题，如 “2026年5月”。
  static String monthTitle(DateTime month) => '${month.year}年${month.month}月';
}
