import 'package:flutter/material.dart';

import 'services/unit_settings.dart';
import 'theme/app_style.dart';
import 'screens/month_view_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await UnitSettings.load(); // 读取单位偏好
  runApp(const WeightTrackerApp());
}

class WeightTrackerApp extends StatelessWidget {
  const WeightTrackerApp({super.key});

  @override
  Widget build(BuildContext context) {
    final base = ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: AppStyle.primary),
      useMaterial3: true,
      scaffoldBackgroundColor: Colors.transparent,
    );
    // 监听单位变化，切换 kg/斤 时整个界面重建。
    return ValueListenableBuilder(
      valueListenable: UnitSettings.unit,
      builder: (context, unit, child) {
        return MaterialApp(
          title: '好瘦',
          debugShowCheckedModeBanner: false,
          theme: base.copyWith(
            // 中文苹方（iOS 原生，安卓回退系统字体）
            textTheme: base.textTheme.apply(fontFamily: AppStyle.cjkFont),
          ),
          home: const MonthViewScreen(),
        );
      },
    );
  }
}
