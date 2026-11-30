/// 本地书籍导入：TXT（结构解析）、EPUB（解析目录/章节/封面）、ZIP 打包
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../src/gbk.dart' show decodeGbk;
import '../models/models.dart';

/// 本地导入结果
class LocalBook {
  final String id;
  final String title;
  final String author;
  final String format; // txt / epub / zip
  final List<Volume> volumes;
  final String? coverPath;
  final int totalChars;

  const LocalBook({
    required this.id,
    required this.title,
    required this.author,
    required this.format,
    required this.volumes,
    this.coverPath,
    required this.totalChars,
  });

  Map<String, dynamic> toJson() => {
        'id': id, 'title': title, 'author': author, 'format': format,
        'coverPath': coverPath, 'totalChars': totalChars,
        'volumes': volumes.map((v) => v.toJson()).toList(),
      };

  factory LocalBook.fromJson(Map<String, dynamic> j) => LocalBook(
        id: j['id']?.toString() ?? '',
        title: j['title']?.toString() ?? '未命名',
        author: j['author']?.toString() ?? '',
        format: j['format']?.toString() ?? 'txt',
        coverPath: j['coverPath']?.toString(),
        totalChars: (j['totalChars'] as num?)?.toInt() ?? 0,
        volumes: (j['volumes'] as List<dynamic>? ?? [])
            .map((v) => Volume.fromJson(v as Map<String, dynamic>)).toList(),
      );

  Book toBook() => Book(
        aid: id,
        title: title,
        author: author,
        intro: '本地导入 ($format · ${totalChars ~/ 1000}千字)',
      );
}

/// 本地书库服务
class LocalLibraryService {
  /// 生成不冲突的本地书 id（时间戳 + 自增序号防同毫秒碰撞）
  String _nextId() {
    var n = 0;
    String id;
    do {
      id = 'local_${DateTime.now().millisecondsSinceEpoch}_${n++}';
    } while (_books.any((b) => b.id == id));
    return id;
  }


  static final LocalLibraryService instance = LocalLibraryService._();
  LocalLibraryService._();

  final List<LocalBook> _books = [];
  List<LocalBook> get books => List.unmodifiable(_books);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final json = prefs.getString('local_books');
    if (json != null) {
      final List<dynamic> raw = jsonDecode(json);
      _books..clear()..addAll(raw.map((e) => LocalBook.fromJson(e as Map<String, dynamic>)));
    }
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('local_books', jsonEncode(_books.map((b) => b.toJson()).toList()));
  }

  LocalBook? byId(String id) {
    final idx = _books.indexWhere((b) => b.id == id);
    return idx >= 0 ? _books[idx] : null;
  }

  Future<void> remove(String id) async {
    final b = byId(id);
    if (b != null) {
      if (b.coverPath != null) {
        final cf = File(b.coverPath!);
        if (await cf.exists()) await cf.delete();
      }
      _books.removeWhere((x) => x.id == id);
      await _save();
    }
  }

  static Directory get _workDir {
    final d = Directory('${Directory.systemTemp.path}/wenku8_local');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  // ============ 文件选择 ============
  Future<List<PlatformFile>?> pickFiles() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['txt', 'epub', 'zip'],
      allowMultiple: true,
    );
    return result?.files;
  }

  /// 分发导入
  Future<List<LocalBook>> importAll(List<PlatformFile> files) async {
    final results = <LocalBook>[];
    for (final f in files) {
      final path = f.path;
      if (path == null) continue;
      final ext = path.toLowerCase().split('.').last;
      try {
        if (ext == 'txt') results.add(await importTxt(path, fallbackName: f.name));
        else if (ext == 'epub') results.add(await importEpub(path));
        else if (ext == 'zip') results.addAll(await importZip(path));
      } catch (_) {}
    }
    return results;
  }

  // ============ TXT 导入 ============
  Future<LocalBook> importTxt(String path, {String? fallbackName}) async {
    final bytes = await File(path).readAsBytes();
    final text = _decodeAuto(bytes);
    final name = (fallbackName ?? path.split(Platform.pathSeparator).last)
        .replaceAll(RegExp(r'\.txt$', caseSensitive: false), '');
    final volumes = _parseTxtStructure(text);
    final book = LocalBook(
      id: _nextId(),
      title: name,
      author: '',
      format: 'txt',
      volumes: volumes,
      totalChars: text.length,
    );
    _books.add(book);
    await _save();
    return book;
  }

  /// 自动编码检测：BOM（UTF-8/UTF-16/UTF-32）→ 字节级 UTF-8 → GBK
  String _decodeAuto(List<int> bytes) {
    // UTF-8 BOM
    if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
      return utf8.decode(bytes.sublist(3), allowMalformed: true);
    }
    // UTF-32 BOM（先查，避免与 UTF-16 混淆）
    if (bytes.length >= 4 && ((bytes[0] == 0x00 && bytes[1] == 0x00 && bytes[2] == 0xFE && bytes[3] == 0xFF) ||
        (bytes[0] == 0xFF && bytes[1] == 0xFE && bytes[2] == 0x00 && bytes[3] == 0x00))) {
      return _decodeUtf32(bytes);
    }
    // UTF-16 BOM（跳过 BOM 本身，避免 U+FEFF 残留正文）
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return _decodeUtf16(bytes.sublist(2), littleEndian: true);
    }
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return _decodeUtf16(bytes.sublist(2), littleEndian: false);
    }
    // 无 BOM 的 UTF-16：中文文本特征是大量 0x00 字节（每两个字节一个高位的 0x00）
    if (bytes.length > 100) {
      int zeros = 0;
      for (var i = 0; i < 200 && i < bytes.length; i++) {
        if (bytes[i] == 0x00) zeros++;
      }
      if (zeros > 60) {
        // 高位字节 0x00 占多数 → UTF-16LE（Windows 记事本"Unicode"）
        return _decodeUtf16(bytes, littleEndian: true);
      }
    }
    // 无 BOM：字节级 UTF-8 序列检测（可靠区分 GBK/UTF-8，不受个别坏字节影响）。
    if (_isUtf8Bytes(bytes)) {
      return utf8.decode(bytes, allowMalformed: true);
    }
    return decodeGbk(bytes);
  }

  String _decodeUtf16(List<int> b, {required bool littleEndian}) {
    final sb = StringBuffer();
    for (var i = 0; i + 1 < b.length; i += 2) {
      final lo = littleEndian ? b[i] : b[i + 1];
      final hi = littleEndian ? b[i + 1] : b[i];
      final unit = (hi << 8) | lo;
      if (unit >= 0xD800 && unit <= 0xDBFF && i + 3 < b.length) {
        // 代理对
        final loLo = littleEndian ? b[i + 2] : b[i + 3];
        final loHi = littleEndian ? b[i + 3] : b[i + 2];
        final u2 = (loHi << 8) | loLo;
        if (u2 >= 0xDC00 && u2 <= 0xDFFF) {
          sb.writeCharCode(0x10000 + ((unit - 0xD800) << 10) + (u2 - 0xDC00));
          i += 2;
          continue;
        }
      }
      if (unit != 0) sb.writeCharCode(unit);
    }
    return sb.toString();
  }

  String _decodeUtf32(List<int> b) {
    final sb = StringBuffer();
    final le = b[0] == 0xFF;
    // b 已含 BOM（_decodeAuto 未跳过 4 字节 BOM），从第 4/0 字节对齐处理
    final start = (b[0] == 0x00 || b[0] == 0xFF) ? 4 : 0;
    for (var i = start; i + 3 < b.length; i += 4) {
      final v = le
          ? (b[i] | (b[i + 1] << 8) | (b[i + 2] << 16) | (b[i + 3] << 24))
          : ((b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3]);
      if (v > 0 && v <= 0x10FFFF) sb.writeCharCode(v);
    }
    return sb.toString();
  }

  /// 字节级 UTF-8 检测：统计合法多字节序列 vs 孤立续字节。
  /// GBK 文件的高字节后极少跟 [80-BF] 续字节，UTF-8 文件则大量出现合法序列。
  bool _isUtf8Bytes(List<int> b) {
    int multi = 0, valid = 0, stray = 0;
    for (var i = 0; i < b.length; i++) {
      final c = b[i];
      if (c >= 0xE0 && c <= 0xEF && i + 2 < b.length &&
          b[i + 1] >= 0x80 && b[i + 1] <= 0xBF && b[i + 2] >= 0x80 && b[i + 2] <= 0xBF) {
        multi++; valid++; i += 2;
      } else if (c >= 0xC2 && c <= 0xDF && i + 1 < b.length &&
          b[i + 1] >= 0x80 && b[i + 1] <= 0xBF) {
        multi++; valid++; i++;
      } else if (c >= 0x80 && c <= 0xBF) {
        stray++; multi++; // 孤立续字节 = 非法 UTF-8
      } else if (c >= 0xF0) {
        multi++; stray++; // 4字节序列按可疑处理（中文文本罕见）
      }
    }
    // 多字节样本足够多且 90%+ 合法 → UTF-8
    return multi > 20 && valid * 10 > multi * 9;
  }

  // ============ TXT 卷/章结构解析 ============
  List<Volume> _parseTxtStructure(String text) {
    final lines = text.split('\n');
    final volumes = <Volume>[];
    var currentVol = Volume(vid: 'v0', title: '正文', chapters: []);
    // 先建"前言"章，首个标题行前的内容不丢失
    Chapter currentCh = Chapter(aid: '', cid: 'c_pre', title: '前言');
    var chStart = 0;
    final volRe = RegExp(r'^\s*第[一二三四五六七八九十百千零0-9]+[卷部辑]\s*');
    final chRe = RegExp(r'^\s*第[一二三四五六七八九十百千零0-9]+[章章节节回话][节]?\s*');

    void flushChapter(int endLine) {
      final content = lines.sublist(chStart, endLine).join('\n').trim();
      if (content.isNotEmpty) {
        currentVol.chapters.add(Chapter(aid: '', cid: currentCh.cid, title: currentCh.title, localContent: content));
      }
    }

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;
      if (volRe.hasMatch(line)) {
        flushChapter(i);
        if (currentVol.chapters.isNotEmpty) volumes.add(currentVol);
        currentVol = Volume(vid: 'v${volumes.length}', title: line, chapters: []);
        currentCh = Chapter(aid: '', cid: 'c0', title: line);
        chStart = i + 1;
      } else if (chRe.hasMatch(line)) {
        flushChapter(i);
        currentCh = Chapter(aid: '', cid: 'c${currentVol.chapters.length}', title: line);
        chStart = i + 1;
      }
    }
    flushChapter(lines.length);
    if (currentVol.chapters.isNotEmpty) volumes.add(currentVol);

    if (volumes.isEmpty || volumes.every((v) => v.chapters.isEmpty)) {
      // 无章节结构：整本切分为 5000 字一块的"章"
      final chunks = <Chapter>[];
      var pos = 0, idx = 0;
      while (pos < text.length) {
        final end = (pos + 5000).clamp(0, text.length);
        chunks.add(Chapter(aid: '', cid: 'c$idx', title: '第${idx + 1}部分', localContent: text.substring(pos, end)));
        pos = end;
        idx++;
      }
      if (chunks.isEmpty) {
        throw Exception('文件内容为空或无法解析出正文');
      }
      return [Volume(vid: 'v0', title: '全文', chapters: chunks)];
    }
    return volumes;
  }

  // ============ EPUB 导入 ============
  Future<LocalBook> importEpub(String path) async {
    final bytes = await File(path).readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);
    String name = path.split(Platform.pathSeparator).last.replaceAll(RegExp(r'\.epub$', caseSensitive: false), '');
    String author = '';
    String? coverPath;
    final chapters = <Chapter>[];

    // container.xml → OPF 路径
    String opfPath = 'content.opf';
    for (final f in archive.files) {
      if (f.name == 'META-INF/container.xml' || f.name.endsWith('/container.xml')) {
        final s = utf8.decode(f.content as Uint8List, allowMalformed: true);
        final m = RegExp(r'full-path="([^"]+)"').firstMatch(s);
        if (m != null) opfPath = m.group(1)!;
        break;
      }
    }
    ArchiveFile? opfFile;
    for (final f in archive.files) {
      if (f.name == opfPath || f.name.endsWith('/$opfPath')) { opfFile = f; break; }
    }
    if (opfFile == null) throw Exception('EPUB 解析失败');
    final opf = utf8.decode(opfFile.content as Uint8List, allowMalformed: true);

    // 元数据
    final titleM = RegExp(r'<dc:title[^>]*>([^<]+)</dc:title>').firstMatch(opf);
    if (titleM != null) name = titleM.group(1)!.trim();
    final authorM = RegExp(r'<dc:creator[^>]*>([^<]+)</dc:creator>').firstMatch(opf);
    if (authorM != null) author = authorM.group(1)!.trim();

    // manifest
    final manifest = <String, String>{};
    for (final m in RegExp(r'<item\s[^>]*id="([^"]+)"[^>]*href="([^"]+)"[^>]*>', multiLine: true).allMatches(opf)) {
      manifest[m.group(1)!] = m.group(2)!;
    }
    // 也要匹配 href 在 id 前面的情况
    for (final m in RegExp(r'<item\s[^>]*href="([^"]+)"[^>]*id="([^"]+)"[^>]*>', multiLine: true).allMatches(opf)) {
      manifest.putIfAbsent(m.group(2)!, () => m.group(1)!);
    }

    final spineIds = RegExp(r'<itemref[^>]*idref="([^"]+)"').allMatches(opf).map((m) => m.group(1)!).toList();

    // 逐章读取
    var chIdx = 0;
    for (final id in spineIds) {
      final href = manifest[id];
      if (href == null) continue;
      final cleanHref = href.startsWith('/') ? href.substring(1) : href;
      // 相对 opf 目录解析
      final opfDir = opfPath.contains('/') ? opfPath.substring(0, opfPath.lastIndexOf('/') + 1) : '';
      final fullPath = cleanHref.contains('/') ? cleanHref : '$opfDir$cleanHref';
      ArchiveFile? htmlFile;
      for (final f in archive.files) {
        if (f.name == fullPath || f.name.endsWith('/$fullPath') || f.name == cleanHref) { htmlFile = f; break; }
      }
      if (htmlFile == null) continue;
      final html = _decodeAuto(htmlFile.content as Uint8List);
      if (html.trim().isEmpty) continue;

      final titleM = RegExp(r'<h[1-6][^>]*>([^<]+)</h[1-6]>').firstMatch(html);
      var body = RegExp(r'<body[^>]*>([\s\S]*?)</body>').firstMatch(html)?.group(1) ?? html;
      body = body.replaceAll(RegExp(r'<(script|style)[^>]*>[\s\S]*?</\1>', caseSensitive: false), '');
      // 先把块级标签边界与 <br> 转为换行，再整体剥标签（兼容嵌套 div 与 <br> 分行）
      body = body
          .replaceAll(RegExp(r'</(p|div|h[1-6]|li)>', caseSensitive: false), '\n')
          .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
      final paras = _stripTags(body)
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .join('\n');
      if (paras.isEmpty) continue;
      chapters.add(Chapter(
        aid: '',
        cid: 'e$chIdx',
        title: titleM?.group(1)?.trim() ?? '第${chIdx + 1}节',
        localContent: paras,
      ));
      chIdx++;
    }

    // 封面
    for (final f in archive.files) {
      final ln = f.name.toLowerCase();
      if (ln.contains('cover') && (ln.endsWith('.jpg') || ln.endsWith('.png') || ln.endsWith('.jpeg'))) {
        final ext = ln.substring(ln.lastIndexOf('.'));
        final coverFile = File('${_workDir.path}/cover_${DateTime.now().millisecondsSinceEpoch}$ext');
        await coverFile.writeAsBytes(f.content as Uint8List);
        coverPath = coverFile.path;
        break;
      }
    }

    if (chapters.isEmpty) throw Exception('EPUB 无有效章节');
    final book = LocalBook(
      id: _nextId(),
      title: name, author: author, format: 'epub',
      volumes: [Volume(vid: 'v0', title: name, chapters: chapters)],
      coverPath: coverPath,
      totalChars: chapters.fold(0, (s, c) => s + (c.localContent?.length ?? 0)),
    );
    _books.add(book);
    await _save();
    return book;
  }

  static String _stripTags(String s) => s
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .trim();

  // ============ ZIP 导入（多个 TXT） ============
  Future<List<LocalBook>> importZip(String path) async {
    final bytes = await File(path).readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);
    final results = <LocalBook>[];
    for (final f in archive.files) {
      if (f.isFile && f.name.toLowerCase().endsWith('.txt')) {
        final tmp = File('${_workDir.path}/tmp_${DateTime.now().millisecondsSinceEpoch}_${f.name.split('/').last}');
        await tmp.writeAsBytes(f.content as Uint8List);
        try {
          results.add(await importTxt(tmp.path, fallbackName: f.name.split('/').last));
        } catch (_) {}
        if (await tmp.exists()) await tmp.delete();
      }
    }
    return results;
  }
}
