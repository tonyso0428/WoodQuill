import 'package:flutter/material.dart';

enum PaperSkin {
  cream,
  apricot,
  night,
}

enum EditorFontFamily {
  sans('sans', '现代黑体', null, '微软雅黑'),
  serif('serif', '温润宋体', 'NotoSerifSC', '宋体'),
  kai('kai', '清秀楷体', 'LXGWWenKai', '楷体');

  const EditorFontFamily(
    this.key,
    this.label,
    this.flutterFamily,
    this.docxEastAsiaFont,
  );

  final String key;
  final String label;
  final String? flutterFamily;
  final String docxEastAsiaFont;

  static EditorFontFamily fromKey(String? key) {
    return EditorFontFamily.values.firstWhere(
      (e) => e.key == key,
      orElse: () => EditorFontFamily.sans,
    );
  }
}

class WoodTokens {
  // Light — Modern Cozy Birch & Oat Cream Palette
  static const Color paperCream = Color(0xFFFAF6F0);
  static const Color paperApricot = Color(0xFFF5ECDF);
  static const Color paperLatte = Color(0xFFEFE6D8);
  static const Color paperCard = Color(0xFFFFFCF7);

  static const Color woodBirchLight = Color(0xFFD8BE9E);
  static const Color woodBirch = woodBirchLight;
  static const Color woodBirchEdge = Color(0xFFC5A680);
  static const Color woodOakWarm = Color(0xFF9C7A5B);
  static const Color woodDivider = Color(0xFFE5D8C6);

  static Color fromHex(String hex, {Color fallback = woodOakWarm}) {
    final cleaned = hex.replaceAll('#', '').trim();
    if (cleaned.length == 6) {
      final parsed = int.tryParse('FF$cleaned', radix: 16);
      if (parsed != null) return Color(parsed);
    } else if (cleaned.length == 8) {
      final parsed = int.tryParse(cleaned, radix: 16);
      if (parsed != null) return Color(parsed);
    }
    return fallback;
  }

  static const Color inkEspresso = Color(0xFF2F2A26);
  static const Color inkWarmGray = Color(0xFF7A6F66);
  static const Color inkMuted = Color(0xFFA6998E);

  static const Color accentTerracotta = Color(0xFFC96F53);
  static const Color accentTerracottaSoft = Color(0xFFF4DFD6);
  static const Color statusMatcha = Color(0xFF7D9B78);
  static const Color statusMistBlue = Color(0xFF839AB0);

  // Dark — Warm Lamp Charcoal Wood Palette
  static const Color cozyNightBg = Color(0xFF221F1D);
  static const Color cozyNightSurface = Color(0xFF2C2724);
  static const Color cozyNightCard = Color(0xFF332D29);
  static const Color cozyNightShelf = Color(0xFF5A483A);
  static const Color cozyNightShelfEdge = Color(0xFF45362B);
  static const Color cozyNightDivider = Color(0xFF3F3732);
  static const Color cozyNightInk = Color(0xFFE5DDD3);
  static const Color cozyNightSubtle = Color(0xFFA89C90);

  // Curated Morandi Solid Cover Swatches (initial minimalist solid covers)
  static const List<Color> coverSwatches = [
    Color(0xFF94A8BA), // 海岸雾蓝
    Color(0xFFDFD3C3), // 燕麦拿铁
    Color(0xFFA5B8A0), // 抹茶鼠尾草
    Color(0xFFDA8E75), // 橘子汽水
    Color(0xFFE8D29D), // 黄油奶酪
    Color(0xFF7E6659), // 热可可棕
    Color(0xFFC4A7B3), // 干枯玫瑰
    Color(0xFF6B7B8C), // 暮色蓝灰
    Color(0xFFB5A38C), // 亚麻浅卡其
    Color(0xFF4F5D55), // 森林松烟
  ];

  // Curated Literary Ink Colors for Rich Text Editor
  static const List<({String name, String? hex, Color swatch})> editorInkColors = [
    (name: '默认墨色', hex: null, swatch: inkEspresso),
    (name: '暖陶红', hex: '#C96F53', swatch: Color(0xFFC96F53)),
    (name: '抹茶绿', hex: '#5F825A', swatch: Color(0xFF5F825A)),
    (name: '海岸蓝', hex: '#4F708C', swatch: Color(0xFF4F708C)),
    (name: '暖可可', hex: '#8A6752', swatch: Color(0xFF8A6752)),
    (name: '暮色紫', hex: '#7D6085', swatch: Color(0xFF7D6085)),
  ];

  static const List<({String name, String? hex, Color swatch})> editorHighlightColors = [
    (name: '无高亮', hex: null, swatch: Colors.transparent),
    (name: '奶油黄', hex: '#F6E7B4', swatch: Color(0xFFF6E7B4)),
    (name: '蜜桃粉', hex: '#F5D5CA', swatch: Color(0xFFF5D5CA)),
    (name: '薄荷青', hex: '#D8E8D4', swatch: Color(0xFFD8E8D4)),
    (name: '晴空蓝', hex: '#D6E4F0', swatch: Color(0xFFD6E4F0)),
  ];

  static Color backgroundFor(PaperSkin skin) {
    switch (skin) {
      case PaperSkin.cream:
        return paperCream;
      case PaperSkin.apricot:
        return paperApricot;
      case PaperSkin.night:
        return cozyNightBg;
    }
  }

  static Color surfaceFor(PaperSkin skin) {
    return skin == PaperSkin.night ? cozyNightSurface : paperLatte;
  }

  static Color cardFor(PaperSkin skin) {
    return skin == PaperSkin.night ? cozyNightCard : paperCard;
  }

  static Color inkFor(PaperSkin skin) {
    return skin == PaperSkin.night ? cozyNightInk : inkEspresso;
  }

  static Color subtleInkFor(PaperSkin skin) {
    return skin == PaperSkin.night ? cozyNightSubtle : inkWarmGray;
  }

  static Color dividerFor(PaperSkin skin) {
    return skin == PaperSkin.night ? cozyNightDivider : woodDivider;
  }

  static ThemeData buildTheme(PaperSkin skin) {
    final isDark = skin == PaperSkin.night;
    final bg = backgroundFor(skin);
    final surface = surfaceFor(skin);
    final card = cardFor(skin);
    final ink = inkFor(skin);
    final subtle = subtleInkFor(skin);
    final divider = dividerFor(skin);

    final colorScheme = ColorScheme(
      brightness: isDark ? Brightness.dark : Brightness.light,
      primary: accentTerracotta,
      onPrimary: Colors.white,
      secondary: woodOakWarm,
      onSecondary: Colors.white,
      error: const Color(0xFFB84A39),
      onError: Colors.white,
      surface: bg,
      onSurface: ink,
      surfaceContainerHighest: surface,
      outline: divider,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      cardColor: card,
      dividerColor: divider,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: ink,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.3,
        ),
      ),
      textTheme: TextTheme(
        headlineMedium: TextStyle(
          color: ink,
          fontSize: 22,
          fontWeight: FontWeight.w700,
          height: 1.35,
        ),
        titleLarge: TextStyle(
          color: ink,
          fontSize: 18,
          fontWeight: FontWeight.w600,
          height: 1.35,
        ),
        titleMedium: TextStyle(
          color: ink,
          fontSize: 16,
          fontWeight: FontWeight.w600,
          height: 1.4,
        ),
        bodyLarge: TextStyle(
          color: ink,
          fontSize: 15,
          height: 1.6,
        ),
        bodyMedium: TextStyle(
          color: ink,
          fontSize: 14,
          height: 1.5,
        ),
        bodySmall: TextStyle(
          color: subtle,
          fontSize: 12,
          height: 1.4,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: accentTerracotta,
        foregroundColor: Colors.white,
        elevation: 3,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: card,
        hintStyle: TextStyle(color: subtle.withValues(alpha: 0.7)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: divider),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: divider),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: accentTerracotta, width: 1.5),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: card,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: isDark ? cozyNightCard : inkEspresso,
        contentTextStyle: const TextStyle(color: Color(0xFFFAF6F0), fontSize: 13),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
