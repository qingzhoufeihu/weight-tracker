import 'package:flutter/material.dart';

/// 全局视觉风格：渐变、圆角、半透明玻璃卡片。
class AppStyle {
  // ---- 字体 ----
  // 中文用苹方（iOS 原生；安卓无则回退系统字体）。
  static const String cjkFont = 'PingFang SC';
  // 数字用 Android 原生窄细体；在小米等安卓机上更瘦长。
  static const String numberFont = 'sans-serif-condensed-light';

  // ---- 主色 ----
  static const Color primary = Color(0xFF10BACA);
  static const Color primaryDeep = Color(0xFF0899A8);

  // ---- 页面背景渐变（淡蓝 -> 淡青绿，清爽） ----
  static const LinearGradient pageGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFEAFBFF), Color(0xFFE9FFF9), Color(0xFFF3FFFB)],
    stops: [0.0, 0.55, 1.0],
  );

  // ---- 主按钮 / 强调渐变 ----
  static const LinearGradient accentGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [primary, primaryDeep],
  );

  // ---- 顶部体重卡片渐变 ----
  static const LinearGradient weightCardGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF16C7D6), Color(0xFF10BACA), Color(0xFF0899A8)],
    stops: [0.0, 0.58, 1.0],
  );

  // ---- 趋势格子渐变（半透明） ----
  static const LinearGradient downGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0x4D66D19E), Color(0x2642C58A)], // 半透明绿
  );
  static const LinearGradient upGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0x4DFF8A9B), Color(0x26F4607A)], // 半透明红
  );

  static const Color downAccent = Color(0xFF1E9E6A);
  static const Color upAccent = Color(0xFFE15370);

  // ---- 经期标记色（柔和玫红） ----
  static const Color periodColor = Color(0xFFE0598B);

  // ---- 圆角 ----
  static const double radius = 18;
  static const double radiusSm = 14;

  // ---- 玻璃卡片装饰（半透明白 + 细边 + 柔和阴影） ----
  static BoxDecoration glass({
    double radius = AppStyle.radius,
    Color? tint,
    double opacity = 0.55,
  }) {
    return BoxDecoration(
      color: (tint ?? Colors.white).withValues(alpha: opacity),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: Colors.white.withValues(alpha: 0.6), width: 1),
      boxShadow: [
        BoxShadow(
          color: primary.withValues(alpha: 0.12),
          blurRadius: 16,
          offset: const Offset(0, 6),
        ),
      ],
    );
  }
}
