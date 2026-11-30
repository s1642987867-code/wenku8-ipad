/// 哔哩轻小说 (linovelib.com) 网页爬虫 —— 第二数据源
///
/// 实测可用接口（2026-11，全部匿名无需登录，UTF-8 编码）：
/// - 排行榜：`/top/monthvisit.html`、`/top/weekvisit.html`、`/top/allvisit.html`
/// - 书页：`/novel/{nid}.html` → 标题/作者/封面/简介
/// - 目录：`/novel/{nid}/catalog` → 卷 + 章节链接 `/novel/{nid}/{cid}.html`
/// - 正文：`/novel/{nid}/{cid}.html` → id="TextContent" 内 `<p>` 段落
/// - 搜索：`/s/{关键词}.html`（部分地区网络可能受限，失败时回退本地 wenku8 目录）
///
/// nid: linovelib 小说 ID；cid: 章节 ID（如 128988）
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/models.dart';
import 'wenku8_api.dart' show RateGate;

class LinovelibApi {
  static const base = 'https://www.linovelib.com';
  static const ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36';

  final http.Client _client;
  final RateGate _gate = RateGate(interval: const Duration(milliseconds: 2200)); // 防429
  final Map<String, (Book, List<Volume>)> _tocCache = {};

  LinovelibApi({http.Client? client}) : _client = client ?? http.Client();

  Future<String> _get(String path, {int retries = 2}) async {
    await _gate.wait();
    Object? lastErr;
    for (var i = 0; i <= retries; i++) {
      try {
        final resp = await _client
            .get(
              Uri.parse('$base$path'),
              headers: {
                'User-Agent': ua,
                'Referer': '$base/',
                'Accept': 'text/html,application/xhtml+xml',
                'Accept-Language': 'zh-CN,zh;q=0.9',
              },
            )
            .timeout(const Duration(seconds: 20));
        if (resp.statusCode == 200) return utf8.decode(resp.bodyBytes);
        lastErr = Wenku8Exception('HTTP ${resp.statusCode}: $path');
        if (resp.statusCode == 429) {
          // 被限流：等待较长时间再重试（Retry-After 头优先）
          final ra = int.tryParse(resp.headers['retry-after'] ?? '') ?? 3;
          await Future.delayed(Duration(seconds: ra + 1));
          continue;
        }
      } catch (e) {
        lastErr = e;
      }
      if (i < retries) await Future.delayed(Duration(milliseconds: 800 * (i + 1)));
    }
    throw Wenku8Exception('linovelib 请求失败: $lastErr');
  }

  // ============ 排行榜 ============

  /// 排行榜书籍列表（第1页）。period: weekvisit/monthvisit/allvisit/...
  Future<List<Book>> ranking({String period = 'monthvisit'}) async {
    return rankingPage(period: period, page: 1);
  }

  /// 排行榜书籍列表（指定页）。URL 形如 /top/{period}.html 或 /top/{period}/{page}.html
  Future<List<Book>> rankingPage({String period = 'monthvisit', int page = 1}) async {
    final path = page <= 1 ? '/top/$period.html' : '/top/$period/$page.html';
    final html = await _get(path);
    final books = <Book>[];
    final seen = <String>{};
    for (final m in _rankLink.allMatches(html)) {
      final nid = m.group(1)!;
      final title = m.group(2)!.trim();
      if (seen.contains(nid) || title.isEmpty || title.length < 2) continue;
      seen.add(nid);
      books.add(Book(
        aid: 'lino_$nid',
        title: title,
        coverUrl: coverUrl(nid),
        source: BookSource.linovelib,
      ));
      if (books.length >= 30) break;
    }
    return books;
  }

  static final RegExp _rankLink =
      RegExp(r'<a[^>]*href="/novel/(\d+)\.html"[^>]*title="([^"]{2,60})"');

  // ============ 书页 ============

  Future<Book> bookInfo(String nid) async {
    final html = await _get('/novel/$nid.html');
    final title = RegExp(r'<h1[^>]*>([^<]+)</h1>').firstMatch(html)?.group(1)?.trim();
    final author = RegExp(r'author[^>]*>\s*<a[^>]*>([^<]+)</a>', caseSensitive: false)
            .firstMatch(html)
            ?.group(1)
            ?.trim() ??
        RegExp(r'<meta name="author" content="([^"]+)"').firstMatch(html)?.group(1);
    final intro = RegExp(r'<meta name="description" content="([^"]+)"')
        .firstMatch(html)
        ?.group(1)
        ?.trim();
    // 真实封面：/files/article/image/{n}/{nid}/{nid}s.jpg
    final n = int.tryParse(nid) ?? 0;
    final cover =
        RegExp(r'(https?:\/\/www\.linovelib\.com)?\/files\/article\/image\/\d+\/\d+\/\d+s\.jpg')
                .firstMatch(html)
                ?.group(0) ??
            '/files/article/image/${n ~/ 1000}/$nid/${nid}s.jpg';

    return Book(
      aid: 'lino_$nid',
      title: title ?? 'linovelib #$nid',
      author: author ?? '',
      intro: _cleanIntro(intro),
      coverUrl: cover.startsWith('http') ? cover : '$base$cover',
      source: BookSource.linovelib,
    );
  }

  // ============ 目录 ============

  Future<List<Volume>> toc(String nid) async {
    final cached = _tocCache[nid];
    if (cached != null) return cached.$2;

    final html = await _get('/novel/$nid/catalog');
    final volumes = <Volume>[];

    // 卷：`<div class="volume clearfix">` 内 `<h2 class="v-line">卷名</h2>` + 后续章节列表
    // （2026-11 实测：卷标题是 h2.v-line，不是 h3）
    final volTitleRe = RegExp(r'<h[23][^>]*>([^<]{2,80})</h[23]>');
    final chRe = RegExp(r'<a[^>]*href="/novel/\d+/(\d+)\.html"[^>]*>\s*([^<]+?)\s*</a>');
    // 卷标题链接含 vol_ 前缀；章节是纯数字。用它区分
    final volLinkRe = RegExp(r'<h[23][^>]*>\s*<a[^>]*href="/novel/\d+/vol_\d+\.html"[^>]*>([^<]+)</a>');

    // 匹配卷标题（h2/h3 包含 vol_ 链接的；或纯 h2/h3 文本兜底）
    final h3s = volLinkRe.allMatches(html).toList();
    if (h3s.isEmpty) {
      // 兜底：h2/h3 且不是书名（书名在 <h1>）
      for (final m in volTitleRe.allMatches(html)) {
        final t = m.group(1)!.trim();
        // 排除含章节链接的（章节标题也在a里但href是数字.html）
        if (RegExp(r'vol_\d+|插图|人物简介').hasMatch(t)) continue;
        // 只取后随 chapter-list 的
        final after = html.substring(m.end, (m.end + 3000).clamp(0, html.length));
        if (after.contains('chapter-list') || after.contains('/novel/')) {
          h3s.add(m);
        }
      }
    }

    if (h3s.length >= 2) {
      // 每个 h3（卷标题）作为分界：收集它之后到下一个 h3 之间的章节
      for (var vi = 0; vi < h3s.length; vi++) {
        final volTitle = h3s[vi].group(1)!.trim();
        final start = h3s[vi].end;
        final end = vi + 1 < h3s.length ? h3s[vi + 1].start : html.length;
        final seg = html.substring(start, end);
        final chs = chRe
            .allMatches(seg)
            .map((m) => Chapter(
                  aid: nid,
                  cid: m.group(1)!,
                  title: m.group(2)!.trim(),
                  volumeTitle: volTitle,
                ))
            .toList();
        if (chs.isNotEmpty) {
          volumes.add(Volume(vid: 'lv$vi', title: volTitle, chapters: chs));
        }
      }
    } else {
      // 无卷结构：全部放一个卷
      final chs = chRe
          .allMatches(html)
          .map((m) => Chapter(
                aid: nid,
                cid: m.group(1)!,
                title: m.group(2)!.trim(),
                volumeTitle: '正文',
              ))
          .toList();
      if (chs.isNotEmpty) {
        volumes.add(Volume(vid: 'lv0', title: '正文', chapters: chs));
      }
    }

    if (volumes.isEmpty) throw Wenku8Exception('linovelib 目录解析失败: $nid');
    final result = (await bookInfo(nid), volumes);
    _tocCache[nid] = result;
    if (_tocCache.length > 20) _tocCache.remove(_tocCache.keys.first);
    return volumes;
  }

  // ============ 章节正文 ============

  /// 抓取章节正文。linovelib 长章节会分页（下一页），自动聚合。
  Future<String> chapter(String nid, String cid) async {
    final buf = StringBuffer();
    var path = '/novel/$nid/$cid.html';
    var visited = 0;

    while (path != null && visited < 30) {
      final html = await _get(path);
      buf.write(_extractContent(html));
      if (buf.isNotEmpty) buf.write('\n');

      // 分页：找 "下一页"（而非 "下一章"）链接
      final next = RegExp(
              r'<a[^>]*href="(/novel/\d+/\d+[_\d]*\.html)"[^>]*>\s*下一页\s*</a>')
          .firstMatch(html)
          ?.group(1);
      // 下一页 URL 带 _2/_3 后缀；若与当前相同则停止
      final cur = path.split('/').last;
      if (next == null || next.split('/').last == cur) break;
      path = next;
      visited++;
    }

    final text = buf.toString().trim();
    if (text.isEmpty) throw Wenku8Exception('linovelib 章节内容为空: $nid/$cid');
    return text;
  }

  /// 提取 id="TextContent" 内的段落文本；插图行输出 "IMG::url" 标记
  String _extractContent(String html) {
    final start = html.indexOf('id="TextContent"');
    if (start < 0) return '';
    // 取到正文容器结束（粗略：取接下来的 60KB）
    final seg = html.substring(start, start + 60000 < html.length ? start + 60000 : html.length);
    // 先把插图占位替换为标记（imagecontent lazyload 的 data-src 是真实URL）
    final body = seg.replaceAllMapped(
        RegExp(r'<img[^>]*class="[^"]*imagecontent[^"]*"[^>]*data-src="([^"]+)"[^>]*>'),
        (m) => '\nIMG::${m.group(1)}\n');
    final paras = <String>[];
    // 段落与IMG标记按出现顺序提取
    for (final m in RegExp(r'<p>([\s\S]*?)</p>|(IMG::[^\s"<>]+)').allMatches(body)) {
      final img = m.group(2);
      if (img != null) {
        paras.add(img);
        continue;
      }
      var t = m.group(1)!
          .replaceAll(RegExp(r'<img[^>]*class="[^"]*imagecontent[^"]*"[^>]*data-src="([^"]+)"[^>]*>'), 'IMG::\$1')
          .replaceAll(RegExp(r'<[^>]+>'), '')
          .replaceAll('&nbsp;', ' ')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&amp;', '&')
          .replaceAll(RegExp(r'&#\d+;'), '')
          .trim();
      if (t.isEmpty) continue;
      // 过滤广告/推广行（仅匹配明确的推广文案，避免误杀正文）
      if (t.contains('哔哩轻小说') && t.length < 30) continue;
      if (t.contains('linovelib.com') && t.length < 40) continue;
      if (RegExp(r'^(www\.|https?://)\S+$').hasMatch(t)) continue; // 纯 URL 行
      paras.add(t);
    }
    return paras.join('\n');
  }

  String? _cleanIntro(String? s) {
    if (s == null) return null;
    return s
        .replaceAll(RegExp(r'内容简介[：:]?'), '')
        .trim();
  }

  /// 封面 URL（固定模式：/files/article/image/{n}/{nid}/{nid}s.jpg）
  static String coverUrl(String nid) {
    final n = int.tryParse(nid) ?? 0;
    return '$base/files/article/image/${n ~/ 1000}/$nid/${nid}s.jpg';
  }

  // ============ 搜索 ============

  /// 在线搜索：先试 /s/{kw}.html，被拒则回退 /S6/?searchkey= 表单端点
  Future<List<Book>> search(String keyword, {int limit = 20}) async {
    final books = <Book>[];
    final seen = <String>{};
    void collect(String html) {
      for (final m in RegExp(
              r'<a[^>]*href="/novel/(\d+)\.html"[^>]*title="([^"]{2,60})"')
          .allMatches(html)) {
        final nid = m.group(1)!;
        if (seen.contains(nid)) continue;
        seen.add(nid);
        books.add(Book(
          aid: 'lino_$nid',
          title: m.group(2)!.trim(),
          coverUrl: coverUrl(nid),
          source: BookSource.linovelib,
        ));
        if (books.length >= limit) return;
      }
    }

    final kw = Uri.encodeComponent(keyword);
    // 端点1：/s/{kw}.html
    try {
      final html = await _get('/s/$kw.html');
      collect(html);
      if (books.isNotEmpty) return books;
    } catch (_) {}
    // 端点2：/S6/?searchkey=（站内搜索表单 action）
    try {
      final html2 = await _get('/S6/?searchkey=$kw');
      collect(html2);
    } catch (_) {}
    if (books.isEmpty) {
      throw Wenku8Exception('哔哩轻小说搜索失败（可能需要验证码），请稍后重试或从「发现 → 哔哩·月榜」筛选');
    }
    return books;
  }

  void dispose() => _client.close();
}
