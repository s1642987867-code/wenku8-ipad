/// 主入口
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:typed_data';

import 'api/novel_catalog.dart';
import 'src/gbk.dart';
import 'src/archive_theme.dart';
import 'pages/main_page.dart';
import 'services/local_import.dart';
import 'services/services.dart';
import 'services/webdav_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Wenku8App());
}

class Wenku8App extends StatefulWidget {
  const Wenku8App({super.key});
  @override
  State<Wenku8App> createState() => _Wenku8AppState();
}

class _Wenku8AppState extends State<Wenku8App> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      // 加载 GBK 映射表
      final gbkBytes = await rootBundle.load('assets/gbk_map.bin');
      initGbkMap(gbkBytes.buffer.asUint8List());

      // 加载本地目录
      await NovelCatalog.instance.load();

      // 加载服务（单个失败不阻塞其它）
      await Future.wait([
        ShelfService.instance.load().catchError((_) {}),
        BookmarkService.instance.load().catchError((_) {}),
        SettingsService.instance.load().catchError((_) {}),
        AuthService.instance.load().catchError((_) {}),
        LocalLibraryService.instance.load().catchError((_) {}),
        WebDavService.instance.load().catchError((_) {}),
      ]);
    } catch (_) {
      // 启动降级：任何初始化失败都不阻塞进入 App
    }
    if (!mounted) return;
    setState(() => _ready = true);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '轻小说文库',
      debugShowCheckedModeBanner: false,
      theme: ArchiveTheme.theme(),
      darkTheme: ArchiveTheme.darkTheme(),
      home: _ready ? const MainPage() : const _SplashScreen(),
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();
  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('W8',
                style: TextStyle(fontSize: 40, fontWeight: FontWeight.w900,
                    letterSpacing: 4, color: ArchiveTheme.ink)),
            SizedBox(height: 20),
            Text('轻小说文库', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600,
                letterSpacing: 6, color: ArchiveTheme.inkSoft)),
            SizedBox(height: 4),
            Text('WENKU8 / READING ARCHIVE',
                style: TextStyle(fontSize: 10, letterSpacing: 3, color: ArchiveTheme.inkFaint)),
            SizedBox(height: 28),
            SizedBox(width: 22, height: 22,
                child: CircularProgressIndicator(strokeWidth: 2, color: ArchiveTheme.ink)),
          ],
        ),
      ),
    );
  }
}
