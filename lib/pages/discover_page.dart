/// 发现页：推荐 / 排行 / 分类（基于本地目录快照）
library;

import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../api/linovelib_api.dart';
import '../api/novel_catalog.dart';
import '../models/models.dart';
import '../src/archive_theme.dart';
import 'book_detail_page.dart';

class DiscoverPage extends StatefulWidget {
  const DiscoverPage({super.key});
  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: 0, // 头部已在页面内（W8 档案头），顶栏收起
          bottom: const TabBar(isScrollable: true, tabs: [
            Tab(text: '书架档案'),
            Tab(text: '排行'),
            Tab(text: '分类'),
            Tab(text: '哔哩·月榜'),
          ]),
        ),
        body: const TabBarView(children: [
          _RecommendTab(),
          _RankingTab(),
          _CategoryTab(),
          _LinovelibTab(),
        ]),
      ),
    );
  }
}

/// 哔哩轻小说排行榜 Tab（在线抓取 linovelib.com）
class _LinovelibTab extends StatefulWidget {
  const _LinovelibTab();
  @override
  State<_LinovelibTab> createState() => _LinovelibTabState();
}

class _LinovelibTabState extends State<_LinovelibTab> {
  final _lino = LinovelibApi();
  List<Book>? _books;
  String? _error;
  String _period = 'monthvisit';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _books = null; _error = null; });
    try {
      final books = await _lino.ranking(period: _period);
      if (!mounted) return;
      setState(() { _books = books; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = '哔哩轻小说排行加载失败：\n$e'; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              _chip('月榜', 'monthvisit'),
              _chip('周榜', 'weekvisit'),
              _chip('总榜', 'allvisit'),
            ],
          ),
        ),
        Expanded(
          child: _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.orange))))
              : _books == null
                  ? const Center(child: SizedBox(width: 22, height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2, color: ArchiveTheme.ink)))
                  : RefreshIndicator(
                      color: ArchiveTheme.ink,
                      onRefresh: _load,
                      child: ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        itemCount: _books!.length,
                        itemBuilder: (ctx, i) {
                          final b = _books![i];
                          final rank = i + 1;
                          return GestureDetector(
                            onTap: () => Navigator.push(context,
                                MaterialPageRoute(builder: (_) => BookDetailPage(aid: b.aid, book: b))),
                            child: Container(
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: ArchiveTheme.cardColor(context).withOpacity(ArchiveTheme.of(context) ? 1 : 0.78),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: ArchiveTheme.divider(context), width: 1),
                              ),
                              child: Row(
                                children: [
                                  // 档案排名号
                                  SizedBox(
                                    width: 34,
                                    child: Text(rank.toString().padLeft(2, '0'),
                                        style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: rank <= 3 ? FontWeight.w800 : FontWeight.w500,
                                            letterSpacing: 1,
                                            color: rank <= 3 ? ArchiveTheme.ink : ArchiveTheme.textFaint(context),
                                            fontFeatures: const [FontFeature.tabularFigures()])),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(b.title,
                                        maxLines: 1, overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600,
                                            color: ArchiveTheme.text(context))),
                                  ),
                                  Icon(Icons.north_east, size: 14, color: ArchiveTheme.textFaint(context)),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
        ),
      ],
    );
  }

  Widget _chip(String label, String period) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label, style: TextStyle(
            fontSize: 13,
            letterSpacing: 1,
            color: _period == period ? ArchiveTheme.bg : ArchiveTheme.textSoft(context))),
        selected: _period == period,
        selectedColor: ArchiveTheme.ink,
        showCheckmark: false,
        onSelected: (_) { setState(() => _period = period); _load(); },
      ),
    );
  }
}

/// 推荐 Tab：本地目录 + 按 aid 随机实时抓取在线书籍信息
class _RecommendTab extends StatefulWidget {
  const _RecommendTab();
  @override
  State<_RecommendTab> createState() => _RecommendTabState();
}

class _RecommendTabState extends State<_RecommendTab> {
  List<Book> _books = [];
  bool _loading = true;
  int _shelfPage = 0;       // 书架页码（每页 8 本）
  int _perPage = 8;
  bool _gridView = false;   // 书架视图 / 网格视图切换
  int _selectedIdx = 0;     // 书架内选中索引（档案卡联动）

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// wenku8 已关站：推荐改为本地目录快照随机精选（即时显示，无网络请求）
  Future<void> _load() async {
    setState(() { _loading = true; _shelfPage = 0; _selectedIdx = 0; });
    final all = NovelCatalog.instance.listPage(sort: 'hot', page: 1);
    final pool = [...all]..shuffle();
    final books = pool.take(48).map((e) => e.toBook()).toList();
    if (!mounted) return;
    setState(() { _books = books; _loading = false; });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(width: 22, height: 22,
              child: CircularProgressIndicator(strokeWidth: 2, color: ArchiveTheme.ink)),
        ],
      ));
    }
    final books = _books;
    final maxPage = (books.length / _perPage).ceil();
    final shelfBooks = books.skip(_shelfPage * _perPage).take(_perPage).toList();
    final selIdx = _selectedIdx.clamp(0, shelfBooks.isEmpty ? 0 : shelfBooks.length - 1);
    final featured = shelfBooks.isNotEmpty ? shelfBooks[selIdx] : null;

    return RefreshIndicator(
      color: ArchiveTheme.ink,
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          // ===== 档案式头部：W8 徽标 + 标题 =====
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Row(
              children: [
                // W8 方块徽标
                Container(
                  width: 52, height: 52,
                  decoration: BoxDecoration(
                    color: ArchiveTheme.ink,
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.15), blurRadius: 10, offset: const Offset(0, 3))],
                  ),
                  alignment: Alignment.center,
                  child: const Text('W8',
                      style: TextStyle(color: Color(0xFFF7F4EE),
                          fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 1)),
                ),
                const SizedBox(width: 14),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('轻小说文库',
                        style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800,
                            letterSpacing: 3, color: ArchiveTheme.text(context))),
                    Text('WENKU8 / READING ARCHIVE',
                        style: TextStyle(fontSize: 9, letterSpacing: 2.5,
                            color: ArchiveTheme.textFaint(context))),
                  ],
                ),
              ],
            ),
          ),
          // ===== 档案编号行 =====
          ArchiveTheme.sectionHeader(context, '01', 'Catalog'),
          // 标题行 + 视图切换
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 12, 0),
            child: Row(
              children: [
                Text('最近更新',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700,
                        color: ArchiveTheme.text(context))),
                const Spacer(),
                IconButton(
                  tooltip: _gridView ? '书架视图' : '网格视图',
                  icon: Icon(_gridView ? Icons.auto_stories_outlined : Icons.grid_view_outlined,
                      size: 20, color: ArchiveTheme.textSoft(context)),
                  onPressed: () => setState(() => _gridView = !_gridView),
                ),
              ],
            ),
          ),
          if (!_gridView) ...[
            // ===== 3D 立体书架 =====
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: BookshelfRow(
                bookSpines: [
                  for (var i = 0; i < shelfBooks.length; i++)
                    BookSpine(
                      index: i,
                      title: shelfBooks[i].title,
                      selected: i == selIdx,
                      onTap: () => setState(() => _selectedIdx = i),
                    ),
                ],
              ),
            ),
            // ===== 选中书籍档案卡 =====
            if (featured != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                child: ArchiveTheme.glassCard(context,
                  pad: const EdgeInsets.all(18),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(featured.title,
                                maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800,
                                    color: ArchiveTheme.text(context))),
                            const SizedBox(height: 6),
                            Text(
                              '${featured.author?.isNotEmpty == true ? '${featured.author} · ' : ''}目录快照',
                              style: TextStyle(fontSize: 13, color: ArchiveTheme.textSoft(context))),
                          ],
                        ),
                      ),
                      // 打开箭头（圆形描边按钮）
                      GestureDetector(
                        onTap: () => _open(featured),
                        child: Container(
                          width: 44, height: 44,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: ArchiveTheme.divider(context), width: 1.5),
                          ),
                          child: Icon(Icons.north_east, size: 18, color: ArchiveTheme.text(context)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            // ===== 页码导航 ‹ 01/06 › =====
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _pageArrow(Icons.chevron_left, _shelfPage > 0,
                      () => setState(() { _shelfPage--; _selectedIdx = 0; })),
                  const SizedBox(width: 14),
                  Text('${(_shelfPage + 1).toString().padLeft(2, '0')} / ${maxPage.toString().padLeft(2, '0')}',
                      style: TextStyle(fontSize: 13, letterSpacing: 3,
                          color: ArchiveTheme.textSoft(context),
                          fontFeatures: const [FontFeature.tabularFigures()])),
                  const SizedBox(width: 14),
                  _pageArrow(Icons.chevron_right, _shelfPage < maxPage - 1,
                      () => setState(() { _shelfPage++; _selectedIdx = 0; })),
                ],
              ),
            ),
          ] else
            // ===== 网格视图 =====
            Padding(
              padding: const EdgeInsets.all(12),
              child: _BookGrid(books, shrinkWrap: true),
            ),
          const SizedBox(height: 8),
          Center(
            child: Text('已经到底了',
                style: TextStyle(fontSize: 11, letterSpacing: 2,
                    color: ArchiveTheme.textFaint(context))),
          ),
        ],
      ),
    );
  }

  void _open(Book b) => Navigator.push(context,
      MaterialPageRoute(builder: (_) => BookDetailPage(aid: b.aid, book: b)));

  Widget _pageArrow(IconData icon, bool enabled, VoidCallback onTap) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Container(
        width: 36, height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
              color: enabled
                  ? ArchiveTheme.divider(context)
                  : ArchiveTheme.divider(context).withOpacity(0.4),
              width: 1.5),
        ),
        child: Icon(icon, size: 18,
            color: enabled
                ? ArchiveTheme.text(context)
                : ArchiveTheme.textFaint(context).withOpacity(0.5)),
      ),
    );
  }
}

class _RankingTab extends StatefulWidget {
  const _RankingTab();
  @override
  State<_RankingTab> createState() => _RankingTabState();
}

class _RankingTabState extends State<_RankingTab> {
  String _sort = 'hot';
  int _page = 1;
  bool _hasMore = true;
  final _scrollController = ScrollController();
  List<Book> _books = [];

  @override
  void initState() {
    super.initState();
    _books = NovelCatalog.instance.listPage(sort: _sort, page: 1).map((e) => e.toBook()).toList();
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (!_hasMore) return;
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200) {
      final next = NovelCatalog.instance.listPage(sort: _sort, page: _page + 1);
      if (next.isEmpty) {
        setState(() => _hasMore = false); // 数据取尽，停止递增
      } else {
        setState(() {
          _page++;
          _books.addAll(next.map((e) => e.toBook()));
        });
      }
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              _sortChip('热门', 'hot'),
              _sortChip('新作', 'new'),
              _sortChip('完结', 'completed'),
            ],
          ),
        ),
        Expanded(child: _BookGrid(_books, controller: _scrollController)),
      ],
    );
  }

  Widget _sortChip(String label, String sort) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: _sort == sort,
        onSelected: (_) => setState(() {
          _sort = sort; _page = 1; _hasMore = true;
          _books = NovelCatalog.instance.listPage(sort: sort, page: 1).map((e) => e.toBook()).toList();
        }),
      ),
    );
  }
}

class _CategoryTab extends StatefulWidget {
  const _CategoryTab();
  @override
  State<_CategoryTab> createState() => _CategoryTabState();
}

class _CategoryTabState extends State<_CategoryTab> {
  String? _selectedTag;
  int _page = 1;
  bool _hasMore = true;
  final _scrollController = ScrollController();
  List<Book> _books = [];

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(() {
      if (!_hasMore) return;
      if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200) {
        final next = NovelCatalog.instance.listPage(tag: _selectedTag, page: _page + 1);
        if (next.isEmpty) {
          setState(() => _hasMore = false);
        } else {
          setState(() {
            _page++;
            _books.addAll(next.map((e) => e.toBook()));
          });
        }
      }
    });
    _selectedTag = NovelCatalog.instance.tags.isNotEmpty ? NovelCatalog.instance.tags.first : null;
    if (_selectedTag != null) {
      _books = NovelCatalog.instance.listPage(tag: _selectedTag, page: 1).map((e) => e.toBook()).toList();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tags = NovelCatalog.instance.tags;
    return Row(
      children: [
        SizedBox(
          width: 160,
          child: ListView.builder(
            itemCount: tags.length,
            itemBuilder: (ctx, i) {
              final tag = tags[i];
              return ListTile(
                title: Text(tag),
                selected: tag == _selectedTag,
                onTap: () => setState(() {
                  _selectedTag = tag; _page = 1; _hasMore = true;
                  _books = NovelCatalog.instance.listPage(tag: tag, page: 1).map((e) => e.toBook()).toList();
                }),
              );
            },
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(child: _BookGrid(_books, controller: _scrollController)),
      ],
    );
  }
}

/// 书籍网格组件
class _BookGrid extends StatelessWidget {
  final List<Book> books;
  final ScrollController? controller;
  final bool shrinkWrap;
  const _BookGrid(this.books, {this.controller, this.shrinkWrap = false});

  @override
  Widget build(BuildContext context) {
    if (books.isEmpty) {
      return const Center(
        child: Text(
          '目录暂无数据\n试试「哔哩·月榜」在线书源',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey),
        ),
      );
    }
    return GridView.builder(
      controller: controller,
      shrinkWrap: shrinkWrap,
      physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 140,
        childAspectRatio: 0.65,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: books.length,
      itemBuilder: (ctx, i) => _BookCard(books[i]),
    );
  }
}

class _BookCard extends StatelessWidget {
  final Book book;
  const _BookCard(this.book);

  @override
  Widget build(BuildContext context) {
    final isLino = book.source == BookSource.linovelib;
    return GestureDetector(
      onTap: () => Navigator.push(context,
          MaterialPageRoute(builder: (_) => BookDetailPage(aid: book.aid, book: book))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: book.coverUrl != null
                        ? CachedNetworkImage(
                            imageUrl: book.coverUrl!,
                            fit: BoxFit.cover,
                            placeholder: (_, __) => const ColoredBox(
                                color: Color(0xFFE0E0E0),
                                child: Center(child: Icon(Icons.book, color: Colors.grey))),
                            errorWidget: (_, __, ___) => const ColoredBox(
                                color: Color(0xFFE0E0E0),
                                child: Center(child: Icon(Icons.book, color: Colors.grey))),
                          )
                        : const ColoredBox(
                            color: Color(0xFFE0E0E0),
                            child: Center(child: Icon(Icons.book, color: Colors.grey))),
                  ),
                ),
                // 来源角标（墨色描边档案标签）
                Positioned(
                  top: 4,
                  right: 4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.85),
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(color: ArchiveTheme.divider(context), width: 0.5),
                    ),
                    child: Text(
                      isLino ? '哔哩' : '文库',
                      style: TextStyle(fontSize: 9, letterSpacing: 1,
                          color: ArchiveTheme.text(context), fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            book.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }
}
