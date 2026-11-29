/// 书籍详情页：封面/简介/目录树 + 加入书架
library;

import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../api/linovelib_api.dart';
import '../api/novel_catalog.dart';
import '../api/web_scraper.dart';
import '../api/wenku8_api.dart';
import '../models/models.dart';
import '../services/services.dart';
import 'browse_page.dart';
import 'reader_page.dart';

class BookDetailPage extends StatefulWidget {
  final String aid;
  final Book? book;

  const BookDetailPage({super.key, required this.aid, this.book});

  @override
  State<BookDetailPage> createState() => _BookDetailPageState();
}

class _BookDetailPageState extends State<BookDetailPage> {
  final _scraper = WebScraper();
  final _api = Wenku8Api();
  final _lino = LinovelibApi();
  Book? _book;
  List<Volume>? _volumes;
  bool _loading = true;
  String? _error;
  final _expanded = <String>{};

  @override
  void initState() {
    super.initState();
    _book = widget.book;
    _loadData();
  }

  bool get _isLino => (_book ?? widget.book)?.source == BookSource.linovelib;

  Future<void> _loadData() async {
    setState(() { _loading = true; _error = null; });
    // catalog 快照元数据兜底（网络失败时至少显示书名/简介）
    final catalogMeta = _catalogBook(widget.aid);
    if (_book == null && catalogMeta != null) _book = catalogMeta;
    try {
      if (_isLino) {
        // 哔哩轻小说源
        final nid = widget.aid.startsWith('lino_') ? widget.aid.substring(5) : widget.aid;
        final book = await _lino.bookInfo(nid);
        if (!mounted) return;
        final vols = await _lino.toc(nid);
        if (!mounted) return;
        _book = book;
        _volumes = vols;
        if (vols.isNotEmpty) _expanded.add(vols.first.vid);
        setState(() { _loading = false; });
        return;
      }
      // wenku8 源：站点已永久关闭，不再请求在线——直接用本地目录快照
      final catBook = _catalogBook(widget.aid);
      if (!mounted) return;
      if (catBook == null) {
        setState(() { _loading = false; _error = '本地目录快照中未找到该书（aid: ${widget.aid}）'; });
        return;
      }
      _book = catBook;
      _volumes = null; // 无在线目录
      setState(() { _loading = false; });
    } catch (e) {
      if (!mounted) return;
      if (_isLino) {
        setState(() { _loading = false; _error = '$e'; });
        return;
      }
      setState(() { _loading = false; _error = '$e'; });
    }
  }

  /// 从本地目录快照读取书籍元数据
  Book? _catalogBook(String aid) {
    final n = int.tryParse(aid);
    if (n == null) return null;
    try {
      final entry = NovelCatalog.instance.search(aid, limit: 1).firstOrNull;
      return entry?.toBook();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final book = _book ?? widget.book ?? Book(aid: widget.aid, title: '加载中...');
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 280,
            pinned: true,
            flexibleSpace: FlexibleSpaceBar(
              title: Text(book.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              background: _buildHeader(book),
            ),
          ),
          if (_loading)
            const SliverFillRemaining(child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            SliverFillRemaining(child: Center(child: Padding(padding: EdgeInsets.all(24), child: Text('加载失败: $_error\n\n轻小说文库（wenku8）全站已于近期正式关闭（公告：本站正式关闭），\n网页阅读与全本 TXT 下载均已不可用。\n本地导入的书籍不受影响；目录快照中的书目仍可浏览。\n推荐改用哔哩轻小说（发现页）在线阅读。', style: TextStyle(color: Colors.grey), textAlign: TextAlign.center))))
          else ...[
            if (!_isLino)
              SliverToBoxAdapter(child: Container(
                color: Colors.orange.shade50,
                padding: const EdgeInsets.all(10),
                child: const Text('⚠ 轻小说文库（wenku8）已永久关闭，在线阅读/下载不可用。本地导入功能不受影响。',
                  style: TextStyle(fontSize: 12, color: Colors.orange)),
              )),
            SliverToBoxAdapter(child: _buildActions(book)),
            SliverToBoxAdapter(child: _buildIntro(book)),
            _buildTocList(),
          ],
        ],
      ),
    );
  }

  Widget _buildHeader(Book book) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // 模糊封面背景
        if (book.coverUrl != null)
          CachedNetworkImage(imageUrl: book.coverUrl!, fit: BoxFit.cover,
            errorWidget: (_, __, ___) => Container(color: const Color(0xFF6750A4)))
        else
          Container(color: const Color(0xFF6750A4)),
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Colors.black.withOpacity(0.7)],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 60, 16, 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: CachedNetworkImage(
                  imageUrl: book.coverUrl ?? '',
                  width: 100, height: 140, fit: BoxFit.cover,
                  errorWidget: (_, __, ___) => Container(width: 100, height: 140, color: Colors.grey),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(book.title, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold), maxLines: 2, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 4),
                    // 作者可点击 → 同作者书单
                    GestureDetector(
                      onTap: () => Navigator.push(context, MaterialPageRoute(
                        builder: (_) => BrowsePage(mode: 'author', author: book.author),
                      )),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(book.author, style: const TextStyle(color: Colors.white70, fontSize: 14)),
                          if (book.author.isNotEmpty) ...[
                            const SizedBox(width: 4),
                            const Icon(Icons.chevron_right, size: 14, color: Colors.white54),
                          ],
                        ],
                      ),
                    ),
                    // 标签可点击 → 同分类书单
                    if (book.category != null && book.category!.isNotEmpty)
                      GestureDetector(
                        onTap: () => Navigator.push(context, MaterialPageRoute(
                          builder: (_) => BrowsePage(mode: 'tag', initialTag: book.category),
                        )),
                        child: Container(
                          margin: const EdgeInsets.only(top: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(book.category!, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                        ),
                      ),
                    if (book.status != null)
                      Text(book.status!, style: const TextStyle(color: Colors.white60, fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildActions(Book book) {
    final inShelf = ShelfService.instance.contains(book.aid);
    final shelfEntry = ShelfService.instance.get(book.aid);
    final isWenku8 = !_isLino;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: isWenku8
                  ? null // wenku8 已关站，禁用阅读按钮
                  : () {
                      if (_volumes == null) return;
                      final flatChapters = _volumes!.expand((v) => v.chapters).toList();
                      if (flatChapters.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('目录为空，无法阅读')));
                        return;
                      }
                      int startIdx = shelfEntry?.lastChapterIdx ?? 0;
                      if (startIdx >= flatChapters.length) startIdx = 0;
                      final ch = flatChapters[startIdx];
                      Navigator.push(context, MaterialPageRoute(
                        builder: (_) => ReaderPage(
                          aid: book.aid,
                          book: book,
                          volumes: _volumes!,
                          initialChapterIdx: startIdx,
                        ),
                      ));
                    },
              icon: const Icon(Icons.menu_book),
              label: Text(isWenku8
                  ? '站点已关闭，无法在线阅读'
                  : (shelfEntry?.lastChapterTitle != null ? '继续阅读' : '开始阅读')),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filledTonal(
            onPressed: () async {
              if (inShelf) {
                await ShelfService.instance.remove(book.aid);
              } else {
                await ShelfService.instance.add(book);
              }
              setState(() {});
            },
            icon: Icon(inShelf ? Icons.bookmark_remove : Icons.bookmark_add),
          ),
        ],
      ),
    );
  }

  Widget _buildIntro(Book book) {
    if (book.intro == null || book.intro!.isEmpty) return const SizedBox.shrink();
    return ExpansionTile(
      title: const Text('简介'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Text(book.intro!, style: const TextStyle(fontSize: 14, height: 1.6)),
        ),
      ],
    );
  }

  Widget _buildTocList() {
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (ctx, idx) {
          final vol = _volumes![idx];
          final isExpanded = _expanded.contains(vol.vid);
          return ExpansionTile(
            title: Text(vol.title),
            initiallyExpanded: isExpanded,
            onExpansionChanged: (v) => setState(() {
              if (v) _expanded.add(vol.vid); else _expanded.remove(vol.vid);
            }),
            children: vol.chapters.asMap().entries.map((e) {
              final globalIdx = _globalChapterIndex(vol.vid, e.key);
              return ListTile(
                dense: true,
                title: Text(e.value.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () => Navigator.push(context, MaterialPageRoute(
                  builder: (_) => ReaderPage(
                    aid: widget.aid,
                    book: _book ?? widget.book!,
                    volumes: _volumes!,
                    initialChapterIdx: globalIdx,
                  ),
                )),
              );
            }).toList(),
          );
        },
        childCount: _volumes?.length ?? 0,
      ),
    );
  }

  int _globalChapterIndex(String vid, int localIdx) {
    int count = 0;
    for (final v in _volumes!) {
      if (v.vid == vid) return count + localIdx;
      count += v.chapters.length;
    }
    return 0;
  }
}
