/// 奶白玻璃材质 + 档案式排版主题
///
/// 视觉语言（参考 W8 档案馆风格）：
/// - 奶白纸感底色 (#F7F4EE)，卡片玻璃微透 (#FFFFFF 70% + 模糊)
/// - 墨黑主色 (#1A1814)，暖灰辅文 (#8A8578)
/// - 等宽数字编号（01 / CATALOG 式档案检索排版）
/// - 细分隔线 + 小型大写字母间距标题
library;

import 'dart:ui';
import 'package:flutter/material.dart';

class ArchiveTheme {
  // ===== 色板 =====
  static const bg = Color(0xFFF7F4EE);        // 奶白纸底
  static const bgDeep = Color(0xFFEFEAE0);    // 深一档底
  static const ink = Color(0xFF1A1814);       // 墨黑
  static const inkSoft = Color(0xFF5C564A);   // 软墨
  static const inkFaint = Color(0xFF8A8578);  // 暖灰辅文
  static const line = Color(0xFFD8D2C4);      // 分隔线
  static const glass = Color(0xBFFFFFFF);     // 玻璃白（75%不透明）
  static const accent = Color(0xFF1A1814);    // 强调=墨黑
  static const darkBg = Color(0xFF161412);    // 夜间底
  static const darkCard = Color(0xFF221F1B);  // 夜间卡片
  static const darkInk = Color(0xFFD9D2C4);   // 夜间文字

  /// 是否夜间
  static bool of(BuildContext c) => Theme.of(c).brightness == Brightness.dark;
  static Color pageBg(BuildContext c) => of(c) ? darkBg : bg;
  static Color text(BuildContext c) => of(c) ? darkInk : ink;
  static Color textSoft(BuildContext c) => of(c) ? darkInk.withOpacity(0.65) : inkSoft;
  static Color textFaint(BuildContext c) => of(c) ? darkInk.withOpacity(0.4) : inkFaint;
  static Color divider(BuildContext c) => of(c) ? darkInk.withOpacity(0.12) : line;
  static Color cardColor(BuildContext c) => of(c) ? darkCard : Colors.white;

  // ===== 档案式排版组件 =====

  /// 档案编号标题行：`01 / CATALOG ─────── ·`
  static Widget sectionHeader(BuildContext c, String index, String title,
      {Widget? trailing}) {
    final t = text(c);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
      child: Row(
        children: [
          Text('$index',
              style: TextStyle(
                  fontSize: 11,
                  letterSpacing: 2,
                  color: textFaint(c),
                  fontFeatures: const [FontFeature.tabularFigures()])),
          const SizedBox(width: 8),
          Text('/ ${title.toUpperCase()}',
              style: TextStyle(
                  fontSize: 11,
                  letterSpacing: 2.5,
                  fontWeight: FontWeight.w600,
                  color: t)),
          const SizedBox(width: 12),
          Expanded(
            child: Container(height: 1, color: divider(c)),
          ),
          Container(
            width: 5, height: 5,
            margin: const EdgeInsets.only(left: 8),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: of(c) ? darkInk : ink,
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }

  /// 大标题（衬线感，粗）
  static Widget pageTitle(BuildContext c, String text_,
      {double size = 26}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
      child: Text(text_,
          style: TextStyle(
              fontSize: size,
              fontWeight: FontWeight.w800,
              height: 1.3,
              letterSpacing: 0.5,
              color: text(c))),
    );
  }

  /// 玻璃卡片：白底微透 + 细边 + 柔影
  static Widget glassCard(BuildContext c, {required Widget child,
      EdgeInsets pad = const EdgeInsets.all(16), double radius = 14}) {
    return Container(
      decoration: BoxDecoration(
        color: cardColor(c).withOpacity(of(c) ? 1 : 0.78),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: divider(c), width: 1),
        boxShadow: of(c)
            ? null
            : [
                BoxShadow(
                    color: Colors.black.withOpacity(0.05),
                    blurRadius: 14,
                    offset: const Offset(0, 4)),
              ],
      ),
      padding: pad,
      child: child,
    );
  }

  /// App 主题
  static ThemeData theme() => ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: bg,
        colorScheme: ColorScheme.fromSeed(
          seedColor: ink,
          brightness: Brightness.light,
          primary: ink,
          secondary: inkSoft,
          surface: bg,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: bg,
          foregroundColor: ink,
          elevation: 0,
          centerTitle: false,
          titleTextStyle: TextStyle(
              fontSize: 17, fontWeight: FontWeight.w700, color: ink,
              letterSpacing: 1),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: glass,
          indicatorColor: ink.withOpacity(0.08),
          iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
              color: s.contains(WidgetState.selected) ? ink : inkFaint)),
          labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
              fontSize: 11,
              fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w400,
              letterSpacing: 2,
              color: s.contains(WidgetState.selected) ? ink : inkFaint)),
        ),
        dividerTheme: const DividerThemeData(color: line, thickness: 1, space: 1),
        textTheme: const TextTheme(
          bodyLarge: TextStyle(color: ink),
          bodyMedium: TextStyle(color: inkSoft),
        ),
        inputDecorationTheme: InputDecorationTheme(
          fillColor: Colors.white.withOpacity(0.6),
          filled: true,
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none),
        ),
        snackBarTheme: const SnackBarThemeData(
            backgroundColor: ink,
            contentTextStyle: TextStyle(color: Color(0xFFF7F4EE))),
      );

  static ThemeData darkTheme() => ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: darkBg,
        colorScheme: ColorScheme.fromSeed(
          seedColor: darkInk,
          brightness: Brightness.dark,
          primary: darkInk,
          surface: darkBg,
        ),
        appBarTheme: AppBarTheme(
          backgroundColor: darkBg,
          foregroundColor: darkInk,
          elevation: 0,
          titleTextStyle: TextStyle(
              fontSize: 17, fontWeight: FontWeight.w700, color: darkInk,
              letterSpacing: 1),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: darkCard,
          indicatorColor: darkInk.withOpacity(0.1),
        ),
        dividerTheme: DividerThemeData(color: darkInk.withOpacity(0.12)),
      );
}

/// 3D 立体书架行（模拟纸书立在书架上的透视效果）
class BookshelfRow extends StatelessWidget {
  final List<Widget> bookSpines; // 每本书的书脊 widget
  final double spineWidth;
  const BookshelfRow({super.key, required this.bookSpines, this.spineWidth = 34});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 200,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          // 书脊排（窄屏自动横向滚动，防止溢出）
          Positioned.fill(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < bookSpines.length; i++) ...[
                    Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, 0.002)
                        ..rotateY(i.isEven ? -0.12 : 0.12)
                        ..translate(0.0, i.isEven ? -2.0 : 2.0),
                      child: bookSpines[i],
                    ),
                    const SizedBox(width: 2),
                  ],
                ],
              ),
            ),
          ),
          // 书架隔板阴影
          Positioned(
            bottom: 0,
            left: 0, right: 0,
            child: Column(
              children: [
                Container(height: 3, color: ArchiveTheme.divider(context)),
                Container(height: 10, decoration: BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                    colors: [Colors.black.withOpacity(0.08), Colors.transparent]),
                )),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 立体书脊（缩略封面 → 书本侧视效果）
class BookSpine extends StatelessWidget {
  final String? coverUrl;
  final String title;
  final VoidCallback? onTap;
  final int index;
  final bool selected;
  const BookSpine({super.key, required this.title, this.coverUrl,
      this.onTap, this.index = 0, this.selected = false});

  @override
  Widget build(BuildContext context) {
    final dark = ArchiveTheme.of(context);
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 34, height: 190,
        child: Column(
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: dark ? ArchiveTheme.darkCard : const Color(0xFFFDFBF6),
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(3),
                    topRight: Radius.circular(3),
                  ),
                  border: Border.all(
                      color: selected
                          ? ArchiveTheme.ink
                          : (dark
                              ? ArchiveTheme.darkInk.withOpacity(0.15)
                              : const Color(0xFFE2DCCF)),
                      width: selected ? 1.5 : 1),
                  boxShadow: [
                    BoxShadow(
                        color: Colors.black.withOpacity(selected ? 0.18 : 0.10),
                        blurRadius: selected ? 10 : 6,
                        offset: const Offset(3, 0)),
                  ],
                ),
                child: Column(
                  children: [
                    // 顶部编号条
                    Container(
                      height: 18,
                      alignment: Alignment.center,
                      child: Text('${(index + 1).toString().padLeft(2, '0')}',
                          style: TextStyle(
                              fontSize: 8,
                              letterSpacing: 1,
                              color: ArchiveTheme.textFaint(context),
                              fontFeatures: const [FontFeature.tabularFigures()])),
                    ),
                    // 书名竖排
                    Expanded(
                      child: RotatedBox(
                        quarterTurns: 1,
                        child: Center(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 2,
                              color: dark ? ArchiveTheme.darkInk : ArchiveTheme.ink,
                            ),
                          ),
                        ),
                      ),
                    ),
                    // 底部小圆点（藏书孔）
                    Container(
                      height: 14,
                      alignment: Alignment.center,
                      child: Container(
                        width: 4, height: 4,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                              color: ArchiveTheme.textFaint(context), width: 1),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
