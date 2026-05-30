import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../db/app_database.dart';
import '../models/day_record.dart';
import '../models/exercise_entry.dart';
import '../services/photo_storage.dart';
import '../services/unit_settings.dart';
import '../theme/app_style.dart';
import '../utils/date_helpers.dart';

/// 当天详情 + 编辑页。
/// 返回时 pop(true) 表示数据有变化，让月视图刷新。
class DayDetailScreen extends StatefulWidget {
  final DateTime date;
  const DayDetailScreen({super.key, required this.date});

  @override
  State<DayDetailScreen> createState() => _DayDetailScreenState();
}

class _DayDetailScreenState extends State<DayDetailScreen> {
  static const TextStyle _sectionTitleStyle = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w600,
    color: Color(0xFF3A4A6B),
  );

  final _morningCtrl = TextEditingController();
  final _eveningCtrl = TextEditingController();

  bool _isPeriod = false; // 是否经期
  List<ExerciseEntry> _exercises = []; // 当天运动列表
  String? _breakfast; // 早餐照片路径
  String? _lunch; // 午餐照片路径
  String? _dinner; // 晚餐照片路径

  bool _loading = true;
  bool _dirty = false; // 是否发生过保存

  String get _dateKey => DateHelpers.key(widget.date);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _morningCtrl.dispose();
    _eveningCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final db = AppDatabase.instance;
    final rec = await db.getByDate(_dateKey);
    final exercises = await db.getExercises(_dateKey);

    // 还没记录过的日子：若最近一条记录处于经期中，则默认延续经期。
    bool defaultPeriod = false;
    if (rec == null) {
      final prev = await db.getLatestRecordBefore(_dateKey);
      defaultPeriod = prev?.isPeriod ?? false;
    }

    if (!mounted) return;
    setState(() {
      _morningCtrl.text = _kgToField(rec?.morningWeight);
      _eveningCtrl.text = _kgToField(rec?.eveningWeight);
      _isPeriod = rec?.isPeriod ?? defaultPeriod;
      _breakfast = rec?.breakfastPhoto;
      _lunch = rec?.lunchPhoto;
      _dinner = rec?.dinnerPhoto;
      _exercises = exercises;
      _loading = false;
    });
  }

  Future<void> _save() async {
    final morningWeight = _fieldToKg(_morningCtrl.text);
    final eveningWeight = _fieldToKg(_eveningCtrl.text);
    final record = DayRecord(
      date: _dateKey,
      morningWeight: morningWeight,
      eveningWeight: eveningWeight,
      isPeriod: _isPeriod,
      breakfastPhoto: _breakfast,
      lunchPhoto: _lunch,
      dinnerPhoto: _dinner,
      weightUpdatedAtMs: morningWeight != null || eveningWeight != null
          ? DateTime.now().millisecondsSinceEpoch
          : null,
    );
    final db = AppDatabase.instance;
    try {
      await db.upsertDay(record);
      await db.replaceExercises(_dateKey, _exercises);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('保存失败：$error'),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }
    _dirty = true;
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  double? _parseDouble(String s) {
    final t = s.trim();
    if (t.isEmpty) return null;
    return double.tryParse(t);
  }

  /// kg(存储) -> 输入框文字（当前单位，两位小数）。
  String _kgToField(double? kg) => kg == null ? '' : UnitSettings.fmt(kg);

  /// 输入框文字（当前单位）-> kg(存储)。
  double? _fieldToKg(String s) {
    final v = _parseDouble(s);
    return v == null ? null : UnitSettings.toKg(v);
  }

  // ---------------- 添加运动 ----------------

  Future<void> _showAddExercise() async {
    final types = await AppDatabase.instance.getExerciseTypes();
    if (!mounted) return;

    final minutesCtrl = TextEditingController();
    final customCtrl = TextEditingController();
    String? selected = types.isNotEmpty ? types.first : null;
    bool custom = false;

    final result = await showModalBottomSheet<ExerciseEntry>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheet) {
            // 键盘弹起时把内容顶上去
            final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
            return Container(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + bottomInset),
              decoration: const BoxDecoration(
                gradient: AppStyle.pageGradient,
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
                  const Text(
                    '添加运动',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF3A4A6B),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      // 自定义类型 + 内置类型；自定义已经排在 types 前面
                      ...types.map(
                        (t) => _typeChip(
                          label: t,
                          selected: !custom && selected == t,
                          onTap: () => setSheet(() {
                            custom = false;
                            selected = t;
                          }),
                        ),
                      ),
                      _typeChip(
                        label: '＋ 自定义',
                        selected: custom,
                        onTap: () => setSheet(() => custom = true),
                      ),
                    ],
                  ),
                  if (custom) ...[
                    const SizedBox(height: 12),
                    _sheetField(
                      child: TextField(
                        controller: customCtrl,
                        autofocus: true,
                        decoration: _inputDecoration(
                          label: '自定义运动名称',
                          icon: Icons.edit_outlined,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  _sheetField(
                    child: TextField(
                      controller: minutesCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: _inputDecoration(
                        label: '时长',
                        icon: Icons.timer_outlined,
                        suffix: '分钟',
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  GestureDetector(
                    onTap: () {
                      final name = (custom ? customCtrl.text : (selected ?? ''))
                          .trim();
                      final minutes = int.tryParse(minutesCtrl.text.trim());
                      if (name.isEmpty || minutes == null || minutes <= 0) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(
                            content: Text('请填写运动类型和有效时长'),
                            duration: Duration(seconds: 1),
                          ),
                        );
                        return;
                      }
                      Navigator.pop(
                        sheetCtx,
                        ExerciseEntry(
                          date: _dateKey,
                          name: name,
                          minutes: minutes,
                        ),
                      );
                    },
                    child: Container(
                      height: 50,
                      decoration: BoxDecoration(
                        gradient: AppStyle.accentGradient,
                        borderRadius: BorderRadius.circular(AppStyle.radius),
                      ),
                      child: const Center(
                        child: Text(
                          '添加',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (result == null) return;
    // 自定义类型记下来，下次排在前面
    if (!AppDatabase.builtinExerciseTypes.contains(result.name)) {
      await AppDatabase.instance.addCustomExerciseType(
        result.name,
        DateTime.now().millisecondsSinceEpoch,
      );
    }
    if (!mounted) return;
    setState(() => _exercises = [..._exercises, result]);
  }

  /// 沿用上一个有运动的日子的运动列表。
  Future<void> _reuseLastExercises() async {
    final last = await AppDatabase.instance.getLatestExercisesBefore(_dateKey);
    if (!mounted) return;
    if (last.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('还没有可沿用的运动'),
          duration: Duration(seconds: 1),
        ),
      );
      return;
    }
    setState(() => _exercises = last);
  }

  Widget _typeChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          gradient: selected ? AppStyle.accentGradient : null,
          color: selected ? null : Colors.white.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? Colors.transparent
                : Colors.white.withValues(alpha: 0.8),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : const Color(0xFF3A4A6B),
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
      ),
    );
  }

  Widget _sheetField({required Widget child}) => Container(
    decoration: AppStyle.glass(radius: AppStyle.radiusSm, opacity: 0.7),
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final weekdayNames = ['一', '二', '三', '四', '五', '六', '日'];
    final title =
        '${widget.date.month}月${widget.date.day}日 周${weekdayNames[widget.date.weekday - 1]}';

    return PopScope(
      // 返回时把 _dirty 带回去
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        Navigator.of(context).pop(_dirty);
      },
      child: Scaffold(
        extendBodyBehindAppBar: true,
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: Color(0xFF3A4A6B),
            ),
          ),
          backgroundColor: Colors.transparent,
          elevation: 0,
          foregroundColor: const Color(0xFF3A4A6B),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: TextButton(
                onPressed: _save,
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  backgroundColor: AppStyle.primaryDeep,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: const TextStyle(fontWeight: FontWeight.w700),
                ),
                child: const Text('保存'),
              ),
            ),
          ],
        ),
        body: Container(
          decoration: const BoxDecoration(gradient: AppStyle.pageGradient),
          child: SafeArea(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      _diffCard(),
                      _numberField(
                        controller: _morningCtrl,
                        label: '早上体重',
                        suffix: UnitSettings.label,
                        icon: Icons.wb_sunny,
                      ),
                      const SizedBox(height: 16),
                      _numberField(
                        controller: _eveningCtrl,
                        label: '晚上体重',
                        suffix: UnitSettings.label,
                        icon: Icons.nightlight,
                      ),
                      const SizedBox(height: 16),
                      _periodToggle(),
                      const SizedBox(height: 16),
                      _exerciseSection(),
                      const SizedBox(height: 16),
                      _mealSection(),
                      const SizedBox(height: 28),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  /// 经期开关。整行可点。
  Widget _periodToggle() {
    return GestureDetector(
      onTap: () => setState(() => _isPeriod = !_isPeriod),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: AppStyle.glass(radius: AppStyle.radiusSm, opacity: 0.55),
        child: Row(
          children: [
            const Icon(Icons.favorite, color: AppStyle.primaryDeep),
            const SizedBox(width: 12),
            const Expanded(child: Text('经期', style: _sectionTitleStyle)),
            _prettySwitch(_isPeriod, AppStyle.periodColor),
          ],
        ),
      ),
    );
  }

  /// 自绘的 iOS 风格滑动开关（纯展示，开关状态由外部控制）。
  Widget _prettySwitch(bool on, Color color) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeInOut,
      width: 52,
      height: 30,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        gradient: on
            ? LinearGradient(colors: [color, color.withValues(alpha: 0.75)])
            : null,
        color: on ? null : const Color(0xFF3A4A6B).withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(30),
      ),
      child: AnimatedAlign(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.2),
                blurRadius: 4,
                offset: const Offset(0, 1),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 运动区：标题 + 已添加的运动列表 + 添加按钮。
  Widget _exerciseSection() {
    final total = _exercises.fold<int>(0, (s, e) => s + e.minutes);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppStyle.glass(radius: AppStyle.radiusSm, opacity: 0.55),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.directions_run, color: AppStyle.primaryDeep),
              const SizedBox(width: 8),
              const Text('运动', style: _sectionTitleStyle),
              const Spacer(),
              if (total > 0)
                Text(
                  '共 $total 分钟',
                  style: TextStyle(
                    fontSize: 13,
                    color: const Color(0xFF3A4A6B).withValues(alpha: 0.6),
                  ),
                ),
            ],
          ),
          if (_exercises.isNotEmpty) const SizedBox(height: 10),
          ..._exercises.asMap().entries.map((entry) {
            final i = entry.key;
            final e = entry.value;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: AppStyle.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      e.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: AppStyle.primaryDeep,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '${e.minutes} 分钟',
                    style: const TextStyle(color: Color(0xFF3A4A6B)),
                  ),
                  const Spacer(),
                  GestureDetector(
                    onTap: () => setState(() => _exercises.removeAt(i)),
                    child: Icon(
                      Icons.close,
                      size: 18,
                      color: const Color(0xFF3A4A6B).withValues(alpha: 0.5),
                    ),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 6),
          // 空白天才显示「沿用上次」，避免误覆盖已填的运动。
          if (_exercises.isEmpty) ...[
            GestureDetector(
              onTap: _reuseLastExercises,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppStyle.primary.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.history,
                      size: 18,
                      color: AppStyle.primaryDeep.withValues(alpha: 0.8),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '沿用上次运动',
                      style: TextStyle(
                        color: AppStyle.primaryDeep.withValues(alpha: 0.8),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          GestureDetector(
            onTap: _showAddExercise,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                color: AppStyle.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppStyle.primary.withValues(alpha: 0.3),
                  width: 1.2,
                ),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add, size: 18, color: AppStyle.primaryDeep),
                  SizedBox(width: 4),
                  Text(
                    '添加运动',
                    style: TextStyle(
                      color: AppStyle.primaryDeep,
                      fontWeight: FontWeight.w600,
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

  // ---------------- 三餐照片 ----------------

  String? _mealPath(String meal) => switch (meal) {
    'breakfast' => _breakfast,
    'lunch' => _lunch,
    _ => _dinner,
  };

  void _setMeal(String meal, String? path) {
    switch (meal) {
      case 'breakfast':
        _breakfast = path;
      case 'lunch':
        _lunch = path;
      default:
        _dinner = path;
    }
  }

  Future<void> _pickMealPhoto(String meal) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        decoration: const BoxDecoration(
          gradient: AppStyle.pageGradient,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _sheetAction(
              '拍照',
              () => Navigator.pop(ctx, ImageSource.camera),
              icon: Icons.camera_alt_outlined,
            ),
            const SizedBox(height: 10),
            _sheetAction(
              '从相册选择',
              () => Navigator.pop(ctx, ImageSource.gallery),
              icon: Icons.photo_library_outlined,
            ),
          ],
        ),
      ),
    );
    if (source == null) return;

    final XFile? img = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (img == null) return;
    final saved = await PhotoStorage.saveMealPhoto(img.path, _dateKey, meal);
    final old = _mealPath(meal);
    if (old != null && old != saved) {
      await PhotoStorage.deleteIfExists(old);
    }
    if (!mounted) return;
    setState(() => _setMeal(meal, saved));
  }

  Future<void> _removeMeal(String meal) async {
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        decoration: const BoxDecoration(
          gradient: AppStyle.pageGradient,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              '删除这张照片？',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: Color(0xFF3A4A6B),
              ),
            ),
            const SizedBox(height: 14),
            _sheetAction('删除照片', () => Navigator.pop(ctx, true)),
            const SizedBox(height: 10),
            _sheetAction('取消', () => Navigator.pop(ctx, false)),
          ],
        ),
      ),
    );
    if (confirmed != true) return;

    await PhotoStorage.deleteIfExists(_mealPath(meal));
    if (!mounted) return;
    setState(() => _setMeal(meal, null));
  }

  Future<void> _showMealPhoto(String meal) async {
    final photos = [
      if (_breakfast != null) ('breakfast', _breakfast!),
      if (_lunch != null) ('lunch', _lunch!),
      if (_dinner != null) ('dinner', _dinner!),
    ];
    if (photos.isEmpty) return;

    final initialPage = photos.indexWhere((photo) => photo.$1 == meal);
    final controller = PageController(
      initialPage: initialPage < 0 ? 0 : initialPage,
    );

    await Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        pageBuilder: (context, animation, secondaryAnimation) {
          return FadeTransition(
            opacity: animation,
            child: Scaffold(
              backgroundColor: Colors.black.withValues(alpha: 0.92),
              body: SafeArea(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: PageView.builder(
                        controller: controller,
                        itemCount: photos.length,
                        itemBuilder: (context, index) {
                          final path = photos[index].$2;
                          return InteractiveViewer(
                            minScale: 0.8,
                            maxScale: 4,
                            child: Center(
                              child: Image.file(
                                File(path),
                                fit: BoxFit.contain,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    Positioned(
                      top: 12,
                      right: 12,
                      child: IconButton.filled(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.white.withValues(alpha: 0.16),
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _sheetAction(String label, VoidCallback onTap, {IconData? icon}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: AppStyle.glass(radius: AppStyle.radiusSm, opacity: 0.7),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, color: AppStyle.primaryDeep),
              const SizedBox(width: 8),
            ],
            Text(
              label,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Color(0xFF3A4A6B),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _mealSection() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppStyle.glass(radius: AppStyle.radiusSm, opacity: 0.55),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: const [
              Icon(Icons.restaurant, color: AppStyle.primaryDeep),
              SizedBox(width: 8),
              Text('三餐照片', style: _sectionTitleStyle),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _mealSlot('早餐', 'breakfast', _breakfast),
              const SizedBox(width: 10),
              _mealSlot('午餐', 'lunch', _lunch),
              const SizedBox(width: 10),
              _mealSlot('晚餐', 'dinner', _dinner),
            ],
          ),
        ],
      ),
    );
  }

  Widget _mealSlot(String label, String meal, String? path) {
    return Expanded(
      child: Column(
        children: [
          GestureDetector(
            onTap: () =>
                path == null ? _pickMealPhoto(meal) : _showMealPhoto(meal),
            child: AspectRatio(
              aspectRatio: 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: path == null
                    ? DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppStyle.primary.withValues(alpha: 0.08),
                          border: Border.all(
                            color: AppStyle.primary.withValues(alpha: 0.25),
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.add_a_photo_outlined,
                          color: AppStyle.primaryDeep.withValues(alpha: 0.7),
                        ),
                      )
                    : Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.file(File(path), fit: BoxFit.cover),
                          Positioned(
                            top: 4,
                            right: 4,
                            child: GestureDetector(
                              onTap: () => _removeMeal(meal),
                              child: Container(
                                padding: const EdgeInsets.all(2),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.45),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.close,
                                  size: 14,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: const TextStyle(fontSize: 13, color: Color(0xFF3A4A6B)),
          ),
        ],
      ),
    );
  }

  /// 早晚体重差展示卡片。
  Widget _diffCard() {
    final m = _parseDouble(_morningCtrl.text);
    final e = _parseDouble(_eveningCtrl.text);
    if (m == null || e == null) return const SizedBox.shrink();
    final diff = e - m;
    final sign = diff > 0 ? '+' : '';
    final accent = diff > 0 ? AppStyle.upAccent : AppStyle.downAccent;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: AppStyle.glass(tint: accent, opacity: 0.12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '早晚差  ',
            style: TextStyle(
              color: const Color(0xFF3A4A6B).withValues(alpha: 0.7),
            ),
          ),
          Text(
            '$sign${UnitSettings.fmtDisplay(diff)} ${UnitSettings.label}',
            style: TextStyle(
              fontFamily: AppStyle.numberFont,
              fontWeight: FontWeight.bold,
              fontSize: 18,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }

  /// 玻璃质感的容器包裹输入框。
  Widget _glassField({required Widget child}) {
    return Container(
      decoration: AppStyle.glass(radius: AppStyle.radiusSm, opacity: 0.55),
      child: child,
    );
  }

  InputDecoration _inputDecoration({
    required String label,
    required IconData icon,
    String? suffix,
    bool alignTop = false,
  }) {
    return InputDecoration(
      labelText: label,
      labelStyle: _sectionTitleStyle,
      floatingLabelStyle: _sectionTitleStyle,
      suffixText: suffix,
      alignLabelWithHint: alignTop,
      prefixIcon: Icon(icon, size: 24, color: AppStyle.primaryDeep),
      border: InputBorder.none,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
    );
  }

  Widget _numberField({
    required TextEditingController controller,
    required String label,
    required String suffix,
    required IconData icon,
    bool integer = false,
  }) {
    return _glassField(
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.numberWithOptions(
          decimal: !integer,
          signed: false,
        ),
        style: const TextStyle(
          fontFamily: AppStyle.numberFont,
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: Color(0xFF2C3654),
        ),
        inputFormatters: [
          integer
              ? FilteringTextInputFormatter.digitsOnly
              : FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
        ],
        onChanged: (_) => setState(() {}), // 实时刷新早晚差卡片
        decoration: _inputDecoration(label: label, icon: icon, suffix: suffix),
      ),
    );
  }
}
