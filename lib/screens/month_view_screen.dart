import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../db/app_database.dart';
import '../models/day_record.dart';
import '../services/goal_store.dart';
import '../services/unit_settings.dart';
import '../theme/app_style.dart';
import '../utils/date_helpers.dart';
import '../utils/trend.dart';
import 'day_detail_screen.dart';

enum _TrendRange { week, month }

/// 月视图：日历网格 + 趋势颜色格子。点格子进当天详情。
class MonthViewScreen extends StatefulWidget {
  const MonthViewScreen({super.key});

  @override
  State<MonthViewScreen> createState() => _MonthViewScreenState();
}

class _MonthViewScreenState extends State<MonthViewScreen> {
  static const _defaultHeaderTitle = '每天都瘦一点点';
  static const _headerTitlePrefsKey = 'home_header_title';

  late DateTime _month; // 当前显示的月份（day 固定为 1）
  Map<String, DayRecord> _records = {}; // date -> record
  Map<String, WeightTrend> _trends = {}; // date -> 趋势
  Map<String, int> _exerciseTotals = {}; // date -> 运动总分钟数
  Map<String, bool> _periodDays = {}; // date -> 按最近手动开关延续后的经期状态
  List<DayRecord> _weightRecords = []; // 所有有体重的记录，按日期升序
  double? _currentWeight; // 最近一次记录的体重(kg)
  String? _currentWeightDate; // 最近一次体重记录日期
  int? _currentWeightUpdatedAtMs; // 最近一次体重添加/修改时间
  double? _previousWeight; // 最近一次体重之前的上一条体重(kg)
  double? _startWeight; // 最早一次记录的体重(kg)，算累计变化
  String? _startWeightDate; // 最早一次体重记录日期
  double? _targetKg; // 目标体重(kg)
  bool _todayMorningWeightMissing = true; // 今天是否还没填早上体重
  String _headerTitle = _defaultHeaderTitle;
  bool _loading = true;
  int? _selectedTrendIndex;
  _TrendRange _trendRange = _TrendRange.month;

  // 周一开头的中文星期表头
  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month, 1);
    _loadHeaderTitle();
    _load();
  }

  Future<void> _loadHeaderTitle() async {
    final prefs = await SharedPreferences.getInstance();
    final title = prefs.getString(_headerTitlePrefsKey);
    if (!mounted || title == null || title.trim().isEmpty) return;
    setState(() => _headerTitle = title.trim());
  }

  Future<void> _load() async {
    setState(() => _loading = true);

    final db = AppDatabase.instance;
    final firstDay = DateHelpers.firstDayOfMonth(_month);
    final daysInMonth = DateHelpers.daysInMonth(_month);
    final lastDay = DateTime(_month.year, _month.month, daysInMonth);

    final records = await db.getRange(
      DateHelpers.key(firstDay),
      DateHelpers.key(lastDay),
    );

    // 经期状态会从最近一次手动开关开始向后延续，直到某天被手动关闭。
    final periodDays = <String, bool>{};
    final periodSeed = await db.getLatestRecordBefore(
      DateHelpers.key(firstDay),
    );
    var isPeriod = periodSeed?.isPeriod ?? false;
    for (int day = 1; day <= daysInMonth; day++) {
      final date = DateHelpers.key(DateTime(_month.year, _month.month, day));
      final rec = records[date];
      if (rec != null) {
        isPeriod = rec.isPeriod;
      }
      periodDays[date] = isPeriod;
    }

    // 取月初之前最近一条有体重的记录，作为本月第一条记录的对比基准（跨月连续）。
    final seed = await db.getLatestWithWeightBefore(DateHelpers.key(firstDay));

    // 按时间顺序遍历，维护「上一条体重」算趋势。
    final trends = <String, WeightTrend>{};
    double? lastWeight = seed?.representativeWeight;
    for (int day = 1; day <= daysInMonth; day++) {
      final date = DateHelpers.key(DateTime(_month.year, _month.month, day));
      final rec = records[date];
      final curr = rec?.representativeWeight;
      if (curr != null) {
        trends[date] = TrendColors.compare(curr, lastWeight);
        lastWeight = curr;
      } else {
        trends[date] = WeightTrend.none;
      }
    }

    // 每天的运动总时长。
    final exerciseTotals = await db.getExerciseTotals(
      DateHelpers.key(firstDay),
      DateHelpers.key(lastDay),
    );

    // 最早/最近体重 + 趋势 + 目标，用于顶部卡片。all 已按日期升序。
    final all = await db.getAll();
    final todayKey = DateHelpers.key(DateTime.now());
    final todayRecord = await db.getByDate(todayKey);
    double? current, previous, start;
    String? currentDate;
    String? startDate;
    int? currentUpdatedAtMs;
    final weightRecords = <DayRecord>[];
    for (final r in all) {
      final w = r.representativeWeight;
      if (w != null) {
        weightRecords.add(r);
        if (start == null) {
          start = w;
          startDate = r.date;
        }
        previous = current;
        current = w;
        currentDate = r.date;
        currentUpdatedAtMs = r.weightUpdatedAtMs;
      }
    }
    final target = await GoalStore.getTargetKg();

    if (!mounted) return;
    setState(() {
      _records = records;
      _trends = trends;
      _exerciseTotals = exerciseTotals;
      _periodDays = periodDays;
      _weightRecords = weightRecords;
      _currentWeight = current;
      _currentWeightDate = currentDate;
      _currentWeightUpdatedAtMs = currentUpdatedAtMs;
      _previousWeight = previous;
      _startWeight = start;
      _startWeightDate = startDate;
      _targetKg = target;
      _todayMorningWeightMissing = todayRecord?.morningWeight == null;
      _loading = false;
    });
  }

  void _changeMonth(int delta) {
    setState(() {
      _month = DateHelpers.addMonths(_month, delta);
      _selectedTrendIndex = null;
    });
    _load();
  }

  int _nearestTrendIndex(Offset position, Size size, int count) {
    final chartRect = _WeightTrendPainter.chartRectFor(size);
    final clampedX = position.dx.clamp(chartRect.left, chartRect.right);
    if (count <= 1 || chartRect.width <= 0) return 0;
    final ratio = (clampedX - chartRect.left) / chartRect.width;
    return (ratio * (count - 1)).round().clamp(0, count - 1);
  }

  bool _isFuture(DateTime date) =>
      DateHelpers.dateOnly(date).isAfter(DateHelpers.dateOnly(DateTime.now()));

  Future<void> _openDay(DateTime date) async {
    // 未来日期不允许记录。
    if (_isFuture(date)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('未来日期还不能记录哦'),
          duration: Duration(seconds: 1),
        ),
      );
      return;
    }
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => DayDetailScreen(date: date)),
    );
    if (changed == true) _load(); // 详情页保存/删除后刷新
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<WeightUnit>(
      valueListenable: UnitSettings.unit,
      builder: (context, _, _) {
        return Scaffold(
          extendBodyBehindAppBar: true,
          backgroundColor: Colors.white,
          appBar: AppBar(
            title: _headerTitleWidget(),
            centerTitle: false,
            titleSpacing: 16,
            backgroundColor: Colors.transparent,
            elevation: 0,
            foregroundColor: const Color(0xFF3A4A6B),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Center(child: _unitToggle()),
              ),
            ],
          ),
          body: Container(
            color: Colors.white,
            child: SafeArea(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : SingleChildScrollView(
                      child: Column(
                        children: [
                          _statsCard(),
                          _weightTrendCard(),
                          _monthHeader(),
                          _weekdayHeader(),
                          const SizedBox(height: 4),
                          _calendarGrid(),
                          const SizedBox(height: 12),
                        ],
                      ),
                    ),
            ),
          ),
        );
      },
    );
  }

  Widget _headerTitleWidget() {
    const color = AppStyle.primaryDeep;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            _headerTitle,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.normal,
              color: color,
            ),
          ),
        ),
        const SizedBox(width: 5),
        Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _editHeaderTitle,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(Icons.edit, size: 11, color: color),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _editHeaderTitle() async {
    final ctrl = TextEditingController(text: _headerTitle);
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
        return SafeArea(
          top: false,
          child: AnimatedPadding(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            padding: EdgeInsets.only(bottom: bottomInset),
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '编辑标题',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF3A4A6B),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: ctrl,
                    autofocus: true,
                    maxLength: 18,
                    decoration: const InputDecoration(
                      hintText: _defaultHeaderTitle,
                    ),
                    onSubmitted: (value) => Navigator.pop(ctx, value),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(ctx, ctrl.text),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF56B9C8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                      child: const Text('确定'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (result == null) return;

    final title = result.trim().isEmpty ? _defaultHeaderTitle : result.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_headerTitlePrefsKey, title);
    if (!mounted) return;
    setState(() => _headerTitle = title);
  }

  /// 页面右上角的 kg / 斤 切换（分段胶囊）。
  Widget _unitToggle() {
    Widget seg(String label, WeightUnit u, WeightUnit current) {
      final selected = current == u;
      return Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => UnitSettings.setUnit(u),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: selected
                  ? AppStyle.primary.withValues(alpha: 0.14)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.normal,
                color: selected
                    ? AppStyle.primaryDeep
                    : const Color(0xFF3A4A6B).withValues(alpha: 0.62),
              ),
            ),
          ),
        ),
      );
    }

    return ValueListenableBuilder<WeightUnit>(
      valueListenable: UnitSettings.unit,
      builder: (context, current, _) {
        return Material(
          color: Colors.white.withValues(alpha: 0.66),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: AppStyle.primary.withValues(alpha: 0.16),
                width: 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                seg('公斤', WeightUnit.kg, current),
                seg('斤', WeightUnit.jin, current),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _monthHeader() {
    Widget navButton(IconData icon, VoidCallback onTap) => Material(
      color: Colors.white.withValues(alpha: 0.6),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(icon, color: AppStyle.primaryDeep),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          navButton(Icons.chevron_left, () => _changeMonth(-1)),
          Text(
            DateHelpers.monthTitle(_month),
            style: const TextStyle(
              fontFamily: AppStyle.numberFont,
              fontSize: 19,
              fontWeight: FontWeight.w300,
              color: Color(0xFF3A4A6B),
            ),
          ),
          navButton(Icons.chevron_right, () => _changeMonth(1)),
        ],
      ),
    );
  }

  Widget _weekdayHeader() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: _weekdays
            .map(
              (d) => Expanded(
                child: Center(
                  child: Text(
                    d,
                    style: TextStyle(
                      color: const Color(0xFF3A4A6B).withValues(alpha: 0.55),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            )
            .toList(),
      ),
    );
  }

  Widget _calendarGrid() {
    final firstDay = DateHelpers.firstDayOfMonth(_month);
    final daysInMonth = DateHelpers.daysInMonth(_month);
    // DateTime.weekday: 周一=1 ... 周日=7。周一开头时前导空格 = weekday-1。
    final leadingBlanks = firstDay.weekday - 1;
    final totalCells = leadingBlanks + daysInMonth;
    final rows = (totalCells / 7).ceil();
    final cellCount = rows * 7;

    return Padding(
      padding: const EdgeInsets.all(10),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 7,
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          childAspectRatio: 0.72,
        ),
        itemCount: cellCount,
        itemBuilder: (context, index) {
          final dayNum = index - leadingBlanks + 1;
          if (dayNum < 1 || dayNum > daysInMonth) {
            return const SizedBox.shrink(); // 空白格
          }
          final date = DateTime(_month.year, _month.month, dayNum);
          return _dayCell(date);
        },
      ),
    );
  }

  Widget _dayCell(DateTime date) {
    final key = DateHelpers.key(date);
    final rec = _records[key];
    final trend = _trends[key] ?? WeightTrend.none;
    final isToday = DateHelpers.isSameDay(date, DateTime.now());
    final weight = rec?.representativeWeight;
    final exerciseMin = _exerciseTotals[key] ?? 0;
    final isPeriod = _periodDays[key] ?? false;
    final isFuture = _isFuture(date);
    final isRedCard = trend == WeightTrend.up;
    final isGreenCard = !isRedCard && (isPeriod || trend == WeightTrend.down);
    final greenForeground = AppStyle.primaryDeep;
    const redForeground = Color(0xFFE15370);

    // 趋势/经期背景；日期卡片使用纯色底。
    final Color cellColor = switch (trend) {
      WeightTrend.up => redForeground.withValues(alpha: 0.14),
      WeightTrend.down => AppStyle.primary.withValues(alpha: 0.14),
      _ when isPeriod => AppStyle.primary.withValues(alpha: 0.14),
      _ => const Color(0xFFF7F7F7),
    };
    final foregroundColor = isGreenCard
        ? greenForeground
        : isRedCard
        ? redForeground
        : const Color(0xFF44506B);
    final secondaryForegroundColor = isGreenCard
        ? greenForeground.withValues(alpha: 0.86)
        : isRedCard
        ? redForeground.withValues(alpha: 0.86)
        : AppStyle.primaryDeep.withValues(alpha: 0.7);
    const metricIconSize = 10.0;
    const metricTextStyle = TextStyle(
      fontFamily: AppStyle.numberFont,
      fontSize: 11,
      fontWeight: FontWeight.w300,
      height: 1.1,
    );

    final cell = Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: () => _openDay(date),
            child: Container(
              decoration: BoxDecoration(
                color: cellColor,
                borderRadius: BorderRadius.circular(AppStyle.radiusSm),
                border: Border.all(
                  color: isToday
                      ? AppStyle.primary
                      : isGreenCard
                      ? AppStyle.primary.withValues(alpha: 0.2)
                      : isRedCard
                      ? redForeground.withValues(alpha: 0.2)
                      : Colors.white.withValues(alpha: 0.7),
                  width: isToday ? 2 : 1,
                ),
              ),
              padding: const EdgeInsets.all(5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '${date.day}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: isToday
                              ? FontWeight.bold
                              : FontWeight.w500,
                          color: isGreenCard
                              ? greenForeground
                              : isRedCard
                              ? redForeground
                              : isToday
                              ? AppStyle.primaryDeep
                              : const Color(0xFF44506B),
                        ),
                      ),
                      if (isPeriod)
                        Padding(
                          padding: const EdgeInsets.only(left: 3),
                          child: Icon(
                            Icons.favorite,
                            size: metricIconSize,
                            color: isGreenCard
                                ? greenForeground
                                : isRedCard
                                ? redForeground
                                : AppStyle.periodColor,
                          ),
                        ),
                    ],
                  ),
                  const Spacer(),
                  if (exerciseMin > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          children: [
                            Icon(
                              Icons.directions_run,
                              size: metricIconSize,
                              color: secondaryForegroundColor,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              '$exerciseMin',
                              style: metricTextStyle.copyWith(
                                color: secondaryForegroundColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (weight != null)
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        UnitSettings.fmt(weight),
                        style: TextStyle(
                          fontFamily: AppStyle.numberFont,
                          fontSize: 16,
                          fontWeight: FontWeight.w300,
                          height: 1,
                          color: foregroundColor,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (exerciseMin > 60)
          Positioned(top: -5, right: -5, child: const _ThumbsUpBadge()),
      ],
    );

    // 未来日期：淡化显示，点击会提示不可记录。
    return isFuture ? Opacity(opacity: 0.4, child: cell) : cell;
  }

  /// 顶部卡片：当前体重 + 初始/目标/累计减重。
  Widget _statsCard() {
    final unit = UnitSettings.label;
    final hasData = _currentWeight != null;
    final lostKg = (_currentWeight != null && _startWeight != null)
        ? _startWeight! - _currentWeight!
        : (hasData ? 0.0 : null);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Stack(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 18),
            decoration: BoxDecoration(
              gradient: AppStyle.weightCardGradient,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.28),
                width: 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppStyle.primaryDeep.withValues(alpha: 0.2),
                  blurRadius: 24,
                  offset: const Offset(0, 12),
                ),
                BoxShadow(
                  color: Colors.white.withValues(alpha: 0.18),
                  blurRadius: 10,
                  offset: const Offset(-4, -4),
                ),
              ],
            ),
            child: Column(
              children: [
                _currentWeightHero(
                  unit,
                  _currentWeightDate,
                  _currentWeightUpdatedAtMs,
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Colors.white.withValues(alpha: 0.28),
                        Colors.white.withValues(alpha: 0.16),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.22),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      _statCol(
                        label: '初始体重',
                        kg: _startWeight,
                        unit: unit,
                        editable: true,
                        onTap: _editStartWeight,
                      ),
                      _statDivider(),
                      _statCol(
                        label: '目标体重',
                        kg: _targetKg,
                        unit: unit,
                        editable: true,
                        onTap: _editTargetWeight,
                      ),
                      _statDivider(),
                      _statCol(label: '累计减重', kg: lostKg, unit: unit),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_todayMorningWeightMissing)
            const Positioned(top: 0, right: 0, child: _MorningWeightReminder()),
          Positioned(top: 42, right: 22, child: _quickAddButton()),
        ],
      ),
    );
  }

  Widget _quickAddButton() {
    return Material(
      color: Colors.white.withValues(alpha: 0.18),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _showManualWeightSheet,
        child: const SizedBox(
          width: 32,
          height: 32,
          child: Icon(Icons.add, color: Colors.white, size: 22),
        ),
      ),
    );
  }

  Widget _weightTrendCard() {
    final chartRecords = _trendRecords();
    final values = chartRecords.map((r) => r.representativeWeight!).toList();
    final dates = chartRecords.map((r) => r.date).toList();
    final selectedIndex =
        _selectedTrendIndex != null && _selectedTrendIndex! < values.length
        ? _selectedTrendIndex
        : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Container(
        height: 118,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        decoration: AppStyle.glass(radius: AppStyle.radiusSm, opacity: 0.72),
        child: Column(
          children: [
            Row(
              children: [
                const Icon(
                  Icons.show_chart,
                  size: 18,
                  color: AppStyle.primaryDeep,
                ),
                const SizedBox(width: 6),
                const Text(
                  '体重曲线',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF3A4A6B),
                  ),
                ),
                const SizedBox(width: 10),
                const Spacer(),
                _trendRangeToggle(),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: values.length < 2
                  ? Center(
                      child: Text(
                        '记录两次体重后显示趋势',
                        style: TextStyle(
                          fontSize: 12,
                          color: const Color(
                            0xFF3A4A6B,
                          ).withValues(alpha: 0.52),
                        ),
                      ),
                    )
                  : CustomPaint(
                      painter: _WeightTrendPainter(
                        values: values,
                        dates: dates,
                        selectedIndex: selectedIndex,
                        unit: UnitSettings.unit.value,
                      ),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          return GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapDown: (details) {
                              final size = Size(
                                constraints.maxWidth,
                                constraints.maxHeight,
                              );
                              setState(() {
                                _selectedTrendIndex = _nearestTrendIndex(
                                  details.localPosition,
                                  size,
                                  values.length,
                                );
                              });
                            },
                            child: const SizedBox.expand(),
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  List<DayRecord> _trendRecords() {
    bool dateInRange(DayRecord record) {
      final parsed = DateTime.tryParse(record.date);
      if (parsed == null) return false;
      final date = DateHelpers.dateOnly(parsed);
      final today = DateHelpers.dateOnly(DateTime.now());
      // 周：最近 7 天；月：最近 31 天
      final spanDays = _trendRange == _TrendRange.week ? 6 : 30;
      final rangeStart = today.subtract(Duration(days: spanDays));
      return !date.isBefore(rangeStart) && !date.isAfter(today);
    }

    return _weightRecords.where(dateInRange).toList();
  }

  Widget _trendRangeToggle() {
    Widget seg(String label, _TrendRange range) {
      final selected = _trendRange == range;
      return Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            setState(() {
              _trendRange = range;
              _selectedTrendIndex = null;
            });
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: selected
                  ? AppStyle.primary.withValues(alpha: 0.14)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.normal,
                color: selected
                    ? AppStyle.primaryDeep
                    : const Color(0xFF3A4A6B).withValues(alpha: 0.62),
              ),
            ),
          ),
        ),
      );
    }

    return Material(
      color: Colors.white.withValues(alpha: 0.66),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: AppStyle.primary.withValues(alpha: 0.16),
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [seg('周', _TrendRange.week), seg('月', _TrendRange.month)],
        ),
      ),
    );
  }

  Widget _currentWeightHero(String unit, String? dateKey, int? updatedAtMs) {
    final numText = _currentWeight == null
        ? '--'
        : UnitSettings.fmt(_currentWeight!);
    final dateText = _formatCardDateTime(dateKey, updatedAtMs);
    final diff = _currentWeight != null && _previousWeight != null
        ? _currentWeight! - _previousWeight!
        : null;
    final diffAbsText = diff == null
        ? UnitSettings.fmtDisplay(0)
        : UnitSettings.fmtDisplay(UnitSettings.toDisplay(diff.abs()));
    final diffIcon = diff != null && diff > 0
        ? Icons.arrow_upward
        : Icons.arrow_downward;
    final diffLabel = diff == null
        ? '无对比数据'
        : diff > 0
        ? '较上次上升'
        : diff < 0
        ? '较上次下降'
        : '与上次持平';

    return GestureDetector(
      onTap: _editCurrentWeight,
      behavior: HitTestBehavior.opaque,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Transform.scale(
                      scaleX: 0.84,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        numText,
                        style: const TextStyle(
                          fontFamily: AppStyle.numberFont,
                          fontSize: 64,
                          fontWeight: FontWeight.w400,
                          height: 0.9,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  dateText,
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.white.withValues(alpha: 0.6),
                    fontWeight: FontWeight.normal,
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Icon(diffIcon, size: 24, color: Colors.white),
                      const SizedBox(width: 4),
                      Transform.scale(
                        scaleX: 0.84,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          diffAbsText,
                          style: const TextStyle(
                            fontFamily: AppStyle.numberFont,
                            fontSize: 38,
                            fontWeight: FontWeight.w400,
                            height: 0.95,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Text(
                    diffLabel,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.6),
                      fontWeight: FontWeight.normal,
                      height: 1.1,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatCardDateTime(String? dateKey, int? updatedAtMs) {
    if (dateKey == null) return '--';
    final date = DateTime.tryParse(dateKey);
    if (date == null) return dateKey;
    if (updatedAtMs == null) return '${date.month}月${date.day}日';
    final updatedAt = DateTime.fromMillisecondsSinceEpoch(updatedAtMs);
    final hour = updatedAt.hour.toString().padLeft(2, '0');
    final minute = updatedAt.minute.toString().padLeft(2, '0');
    return '${date.month}月${date.day}日 $hour:$minute';
  }

  Widget _statDivider() {
    return Container(
      width: 1,
      height: 34,
      color: Colors.white.withValues(alpha: 0.16),
    );
  }

  Widget _statCol({
    required String label,
    required double? kg,
    required String unit,
    bool editable = false,
    VoidCallback? onTap,
  }) {
    String numText;
    if (kg == null) {
      numText = '--';
    } else {
      numText = UnitSettings.fmt(kg);
    }

    return Expanded(
      child: GestureDetector(
        onTap: editable ? onTap : null,
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Transform.scale(
                      scaleX: 0.84,
                      child: Text(
                        numText,
                        style: TextStyle(
                          fontFamily: AppStyle.numberFont,
                          fontSize: 27,
                          fontWeight: FontWeight.w400,
                          color: Colors.white,
                          height: 1,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.6),
                      fontWeight: FontWeight.normal,
                      height: 1.1,
                    ),
                  ),
                ),
                if (editable)
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Icon(
                      Icons.edit,
                      size: 12,
                      color: Colors.white.withValues(alpha: 0.6),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editCurrentWeight() async {
    final kg = await _promptWeight('当前体重', _currentWeight);
    if (kg == null) return;
    await _saveWeightForDate(DateTime.now(), kg, morning: true);
  }

  Future<void> _saveWeightForDate(
    DateTime date,
    double kg, {
    required bool morning,
  }) async {
    final db = AppDatabase.instance;
    final dateKey = DateHelpers.key(date);
    final existing = await db.getByDate(dateKey);
    final defaultPeriod = existing != null
        ? existing.isPeriod
        : (await db.getLatestRecordBefore(dateKey))?.isPeriod ?? false;
    final base = existing ?? DayRecord(date: dateKey);
    final rec = DayRecord(
      date: base.date,
      morningWeight: morning ? kg : base.morningWeight,
      eveningWeight: morning ? base.eveningWeight : kg,
      isPeriod: defaultPeriod,
      breakfastPhoto: base.breakfastPhoto,
      lunchPhoto: base.lunchPhoto,
      dinnerPhoto: base.dinnerPhoto,
      weightUpdatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    await db.upsertDay(rec);
    _load();
  }

  Future<void> _editStartWeight() async {
    final kg = await _promptWeight('初始体重', _startWeight);
    if (kg == null) return;
    final db = AppDatabase.instance;
    final startKey = _startWeightDate ?? DateHelpers.key(DateTime.now());
    final existing = await db.getByDate(startKey);
    final defaultPeriod = existing != null
        ? existing.isPeriod
        : (await db.getLatestRecordBefore(startKey))?.isPeriod ?? false;
    final rec = (existing ?? DayRecord(date: startKey)).copyWith(
      morningWeight: kg,
      isPeriod: defaultPeriod,
      weightUpdatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    await db.upsertDay(rec);
    _load();
  }

  Future<void> _editTargetWeight() async {
    final kg = await _promptWeight('目标体重', _targetKg);
    if (kg == null) return;
    await GoalStore.setTargetKg(kg);
    _load();
  }

  Future<void> _showManualWeightSheet() async {
    final unit = UnitSettings.label;
    var valueText = _currentWeight == null
        ? ''
        : UnitSettings.fmt(_currentWeight!);
    var selectedDate = DateHelpers.dateOnly(DateTime.now());
    var period = '早上';
    var choosingTime = false;

    final result =
        await showModalBottomSheet<({DateTime date, double kg, String period})>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (ctx) {
            return StatefulBuilder(
              builder: (ctx, setSheet) {
                final availableHeight = MediaQuery.sizeOf(ctx).height * 0.82;
                final sheetHeight = availableHeight.clamp(560.0, 638.0);
                void append(String text) {
                  setSheet(() {
                    if (text == '.' && valueText.contains('.')) return;
                    if (valueText == '0' && text != '.') {
                      valueText = text;
                    } else {
                      valueText += text;
                    }
                  });
                }

                void delete() {
                  if (valueText.isEmpty) return;
                  setSheet(
                    () => valueText = valueText.substring(
                      0,
                      valueText.length - 1,
                    ),
                  );
                }

                Widget key(String text, {VoidCallback? onTap}) {
                  return Expanded(
                    child: InkWell(
                      onTap: onTap ?? () => append(text),
                      borderRadius: BorderRadius.circular(18),
                      child: SizedBox(
                        height: 72,
                        child: Center(
                          child: Text(
                            text,
                            style: const TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w400,
                              color: Color(0xFF30343B),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }

                return SafeArea(
                  top: false,
                  child: Container(
                    height: sheetHeight,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(14),
                      ),
                    ),
                    child: choosingTime
                        ? _manualTimePage(
                            selected: period,
                            date: selectedDate,
                            onSelect: (value) => setSheet(() => period = value),
                            onPickDate: () async {
                              final picked = await _showManualDateSheet(
                                ctx,
                                selectedDate,
                              );
                              if (picked != null) {
                                setSheet(() {
                                  selectedDate = DateHelpers.dateOnly(picked);
                                });
                              }
                            },
                            onBack: () => setSheet(() => choosingTime = false),
                            onConfirm: () =>
                                setSheet(() => choosingTime = false),
                            height: sheetHeight,
                          )
                        : Column(
                            children: [
                              SizedBox(
                                width: double.infinity,
                                height: 80,
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    const Text(
                                      '手动记录',
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w500,
                                        color: Color(0xFF20242A),
                                      ),
                                    ),
                                    Positioned(
                                      right: 14,
                                      child: IconButton(
                                        onPressed: () => Navigator.pop(ctx),
                                        icon: const Icon(Icons.close, size: 28),
                                        color: const Color(0xFF70757C),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Divider(
                                height: 1,
                                color: Color(0xFFF0F0F0),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 26,
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      valueText.isEmpty ? '--' : valueText,
                                      style: const TextStyle(
                                        fontFamily: AppStyle.numberFont,
                                        fontSize: 48,
                                        fontWeight: FontWeight.w400,
                                        color: Color(0xFF30343B),
                                        height: 1,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 7),
                                      child: Text(
                                        unit,
                                        style: const TextStyle(
                                          fontSize: 16,
                                          color: Color(0xFF70757C),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              InkWell(
                                onTap: () =>
                                    setSheet(() => choosingTime = true),
                                child: Container(
                                  height: 72,
                                  color: const Color(0xFFF7F8FA),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        '${_manualDateLabel(selectedDate)}，$period',
                                        style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w500,
                                          color: Color(0xFF30343B),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      const Icon(
                                        Icons.chevron_right,
                                        color: Color(0xFFB0B3B8),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    28,
                                    10,
                                    28,
                                    4,
                                  ),
                                  child: Column(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceEvenly,
                                    children: [
                                      for (final row in [
                                        ['7', '8', '9'],
                                        ['4', '5', '6'],
                                        ['1', '2', '3'],
                                      ])
                                        Row(children: row.map(key).toList()),
                                      Row(
                                        children: [
                                          key('.'),
                                          key('0'),
                                          Expanded(
                                            child: InkWell(
                                              onTap: delete,
                                              borderRadius:
                                                  BorderRadius.circular(18),
                                              child: const SizedBox(
                                                height: 58,
                                                child: Center(
                                                  child: Icon(
                                                    Icons.backspace,
                                                    size: 30,
                                                    color: Color(0xFF30343B),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  28,
                                  0,
                                  28,
                                  20,
                                ),
                                child: SizedBox(
                                  width: double.infinity,
                                  height: 58,
                                  child: FilledButton(
                                    onPressed: () {
                                      final v = double.tryParse(valueText);
                                      if (v == null || v <= 0) return;
                                      Navigator.pop(ctx, (
                                        date: selectedDate,
                                        kg: UnitSettings.toKg(v),
                                        period: period,
                                      ));
                                    },
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFF56B9C8),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(29),
                                      ),
                                    ),
                                    child: const Text(
                                      '确定',
                                      style: TextStyle(
                                        fontSize: 18,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                  ),
                );
              },
            );
          },
        );

    if (result == null) return;
    await _saveWeightForDate(
      result.date,
      result.kg,
      morning: result.period == '早上',
    );
  }

  Widget _manualTimePage({
    required String selected,
    required DateTime date,
    required ValueChanged<String> onSelect,
    required VoidCallback onPickDate,
    required VoidCallback onBack,
    required VoidCallback onConfirm,
    required double height,
  }) {
    final periods = ['早上', '晚上'];
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 0, 28, 24),
        child: Column(
          children: [
            SizedBox(
              width: double.infinity,
              height: 82,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  const Text(
                    '选择补记时间',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF20242A),
                    ),
                  ),
                  Positioned(
                    left: -12,
                    child: IconButton(
                      onPressed: onBack,
                      icon: const Icon(Icons.chevron_left, size: 30),
                      color: const Color(0xFF30343B),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFF0F0F0)),
            const SizedBox(height: 28),
            _manualDateRow(date, onPickDate),
            const SizedBox(height: 36),
            Row(
              children: periods.map((p) {
                final active = p == selected;
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: InkWell(
                      onTap: () => onSelect(p),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: active
                              ? const Color(0xFFEAFBFF)
                              : const Color(0xFFF8F8F9),
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: Text(
                          p,
                          style: TextStyle(
                            fontSize: 16,
                            color: active
                                ? AppStyle.primaryDeep
                                : const Color(0xFFC0C3C8),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              height: 58,
              child: FilledButton(
                onPressed: onConfirm,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF56B9C8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(29),
                  ),
                ),
                child: const Text(
                  '确定',
                  style: TextStyle(fontSize: 18, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<DateTime?> _showManualDateSheet(
    BuildContext context,
    DateTime initialDate,
  ) {
    var selected = initialDate;
    final today = DateHelpers.dateOnly(DateTime.now());
    final firstDate = DateTime(2000);
    return showModalBottomSheet<DateTime>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          return SafeArea(
            top: false,
            child: Container(
              height: 430,
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 22),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
              ),
              child: Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    height: 72,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        const Text(
                          '选择补记日期',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF20242A),
                          ),
                        ),
                        Positioned(
                          right: -8,
                          child: IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(Icons.close, size: 28),
                            color: const Color(0xFF70757C),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: Color(0xFFF0F0F0)),
                  Expanded(
                    child: CalendarDatePicker(
                      initialDate: selected,
                      firstDate: firstDate,
                      lastDate: today,
                      currentDate: today,
                      onDateChanged: (value) {
                        setSheet(() => selected = DateHelpers.dateOnly(value));
                      },
                    ),
                  ),
                  SizedBox(
                    width: double.infinity,
                    height: 58,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(ctx, selected),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF56B9C8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(29),
                        ),
                      ),
                      child: const Text(
                        '确定',
                        style: TextStyle(fontSize: 18, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  String _manualDateLabel(DateTime date) {
    final today = DateHelpers.dateOnly(DateTime.now());
    if (DateHelpers.isSameDay(date, today)) return '今天';
    return '${date.month}月${date.day}日';
  }

  Widget _manualDateRow(DateTime date, VoidCallback onPickDate) {
    return Row(
      children: [
        const SizedBox(
          width: 110,
          child: Text(
            '补记日期',
            style: TextStyle(fontSize: 18, color: Color(0xFF30343B)),
          ),
        ),
        Expanded(
          child: InkWell(
            onTap: onPickDate,
            child: Container(
              height: 44,
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Color(0xFFEDEEEF))),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _manualDateLabel(date),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF30343B),
                      ),
                    ),
                  ),
                  const Icon(Icons.edit, color: Color(0xFF56B9C8), size: 20),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// 输入体重的底部弹窗，返回 kg（取消返回 null）。
  Future<double?> _promptWeight(String title, double? initialKg) async {
    final unit = UnitSettings.label;
    final ctrl = TextEditingController(
      text: initialKg == null ? '' : UnitSettings.fmt(initialKg),
    );
    final result = await showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
        return SafeArea(
          top: false,
          child: AnimatedPadding(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            padding: EdgeInsets.only(bottom: bottomInset),
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              decoration: const BoxDecoration(
                color: Color(0xFFF7F5FF),
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '设置$title',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF3A4A6B),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: ctrl,
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(suffixText: unit),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('取消'),
                      ),
                      TextButton(
                        onPressed: () {
                          final v = double.tryParse(ctrl.text.trim());
                          if (v == null || v <= 0) {
                            Navigator.pop(ctx);
                          } else {
                            Navigator.pop(ctx, UnitSettings.toKg(v));
                          }
                        },
                        child: const Text('确定'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    return result;
  }
}

class _ThumbsUpBadge extends StatefulWidget {
  const _ThumbsUpBadge();

  @override
  State<_ThumbsUpBadge> createState() => _ThumbsUpBadgeState();
}

class _ThumbsUpBadgeState extends State<_ThumbsUpBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;
  late final Animation<double> _turn;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    )..repeat(reverse: true);
    _scale = Tween<double>(
      begin: 0.92,
      end: 1.08,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
    _turn = Tween<double>(
      begin: -0.035,
      end: 0.035,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const color = Color(0xFFFFC947);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Transform.rotate(
          angle: _turn.value,
          child: Transform.scale(scale: _scale.value, child: child),
        );
      },
      child: Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.9),
          shape: BoxShape.circle,
          border: Border.all(color: color.withValues(alpha: 0.34)),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.22),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: const Icon(Icons.thumb_up, size: 13, color: color),
      ),
    );
  }
}

class _WeightTrendPainter extends CustomPainter {
  const _WeightTrendPainter({
    required this.values,
    required this.dates,
    required this.unit,
    this.selectedIndex,
  });

  final List<double> values;
  final List<String> dates;
  final WeightUnit unit;
  final int? selectedIndex;

  static Rect chartRectFor(Size size) {
    return Rect.fromLTWH(2, 20, size.width - 4, size.height - 36);
  }

  static String _dateLabel(String dateKey) {
    final date = DateTime.tryParse(dateKey);
    return date == null ? dateKey : '${date.month}/${date.day}';
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;

    var minValue = values.first;
    var maxValue = values.first;
    for (final value in values) {
      if (value < minValue) minValue = value;
      if (value > maxValue) maxValue = value;
    }
    final range = (maxValue - minValue).abs() < 0.01
        ? 1.0
        : maxValue - minValue;
    final chartRect = chartRectFor(size);

    final gridPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = AppStyle.primary.withValues(alpha: 0.12);
    for (var i = 0; i < 3; i++) {
      final y = chartRect.top + chartRect.height * i / 2;
      canvas.drawLine(
        Offset(chartRect.left, y),
        Offset(chartRect.right, y),
        gridPaint,
      );
    }

    Offset pointAt(int index) {
      final x =
          chartRect.left +
          (values.length == 1
              ? chartRect.width / 2
              : chartRect.width * index / (values.length - 1));
      final normalized = (values[index] - minValue) / range;
      final y = chartRect.bottom - normalized * chartRect.height;
      return Offset(x, y);
    }

    final path = Path()..moveTo(pointAt(0).dx, pointAt(0).dy);
    for (var i = 1; i < values.length; i++) {
      final previous = pointAt(i - 1);
      final current = pointAt(i);
      final controlX = (previous.dx + current.dx) / 2;
      path.cubicTo(
        controlX,
        previous.dy,
        controlX,
        current.dy,
        current.dx,
        current.dy,
      );
    }

    final fillPath = Path.from(path)
      ..lineTo(chartRect.right, chartRect.bottom)
      ..lineTo(chartRect.left, chartRect.bottom)
      ..close();
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          AppStyle.primary.withValues(alpha: 0.18),
          AppStyle.primary.withValues(alpha: 0.02),
        ],
      ).createShader(chartRect);
    canvas.drawPath(fillPath, fillPaint);

    final linePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = AppStyle.primaryDeep;
    canvas.drawPath(path, linePaint);

    final dotPaint = Paint()..color = Colors.white;
    final dotBorderPaint = Paint()..color = AppStyle.primaryDeep;
    for (var i = 0; i < values.length; i++) {
      final point = pointAt(i);
      canvas.drawCircle(
        point,
        i == values.length - 1 ? 3.4 : 2.4,
        dotBorderPaint,
      );
      canvas.drawCircle(point, i == values.length - 1 ? 2.0 : 1.3, dotPaint);
    }

    final dateStyle = TextStyle(
      fontFamily: AppStyle.numberFont,
      fontSize: 10,
      fontWeight: FontWeight.w300,
      color: const Color(0xFF3A4A6B).withValues(alpha: 0.46),
      height: 1,
    );
    final startDatePainter = TextPainter(
      text: TextSpan(text: _dateLabel(dates.first), style: dateStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    final endDatePainter = TextPainter(
      text: TextSpan(text: _dateLabel(dates.last), style: dateStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    final dateY = size.height - endDatePainter.height;
    startDatePainter.paint(canvas, Offset(chartRect.left, dateY));
    endDatePainter.paint(
      canvas,
      Offset(chartRect.right - endDatePainter.width, dateY),
    );

    final selected = selectedIndex;
    if (selected == null || selected < 0 || selected >= values.length) return;

    final selectedPoint = pointAt(selected);
    final guidePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = AppStyle.primaryDeep.withValues(alpha: 0.28);
    canvas.drawLine(
      Offset(selectedPoint.dx, chartRect.top),
      Offset(selectedPoint.dx, chartRect.bottom),
      guidePaint,
    );

    final activePaint = Paint()..color = AppStyle.primaryDeep;
    canvas.drawCircle(selectedPoint, 4.2, activePaint);
    canvas.drawCircle(selectedPoint, 2.2, Paint()..color = Colors.white);

    final label =
        '${_dateLabel(dates[selected])}  ${UnitSettings.fmt(values[selected])} ${UnitSettings.label}';
    final textPainter = TextPainter(
      text: TextSpan(
        text: label,
        style: const TextStyle(
          fontFamily: AppStyle.numberFont,
          fontSize: 12,
          fontWeight: FontWeight.w400,
          color: AppStyle.primaryDeep,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    const labelPadding = EdgeInsets.symmetric(horizontal: 7, vertical: 4);
    final labelWidth = textPainter.width + labelPadding.horizontal;
    final labelHeight = textPainter.height + labelPadding.vertical;
    var labelLeft = selectedPoint.dx - labelWidth / 2;
    labelLeft = labelLeft.clamp(0.0, size.width - labelWidth);
    final labelRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(labelLeft, 0, labelWidth, labelHeight),
      const Radius.circular(9),
    );
    canvas.drawRRect(
      labelRect,
      Paint()..color = AppStyle.primary.withValues(alpha: 0.14),
    );
    canvas.drawRRect(
      labelRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = AppStyle.primary.withValues(alpha: 0.22),
    );
    textPainter.paint(
      canvas,
      Offset(
        labelRect.left + labelPadding.left,
        labelRect.top + labelPadding.top,
      ),
    );
  }

  @override
  bool shouldRepaint(covariant _WeightTrendPainter oldDelegate) {
    if (oldDelegate.selectedIndex != selectedIndex) return true;
    if (oldDelegate.unit != unit) return true;
    if (oldDelegate.values.length != values.length) return true;
    if (oldDelegate.dates.length != dates.length) return true;
    for (var i = 0; i < values.length; i++) {
      if (oldDelegate.values[i] != values[i]) return true;
      if (oldDelegate.dates[i] != dates[i]) return true;
    }
    return false;
  }
}

class _MorningWeightReminder extends StatefulWidget {
  const _MorningWeightReminder();

  @override
  State<_MorningWeightReminder> createState() => _MorningWeightReminderState();
}

class _MorningWeightReminderState extends State<_MorningWeightReminder>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _angle;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 760),
    )..repeat(reverse: true);
    _angle = Tween<double>(begin: -0.055, end: 0.055).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOutSine),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _angle,
      builder: (context, child) {
        return Transform.rotate(angle: _angle.value, child: child);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFFEAFBFF).withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: Colors.white.withValues(alpha: 0.68)),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF3A4A6B).withValues(alpha: 0.12),
              blurRadius: 8,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: const Text(
          '今日还未称重',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: Color(0xFF5D6B75),
            height: 1,
          ),
        ),
      ),
    );
  }
}
