/// 搜索页：哔哩轻小说在线搜索（榜单聚合 + 书号直达）
/// wenku8 tab 已移除（站点永久关闭）
library;

import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../api/linovelib_api.dart';
import '../models/models.dart';
import '../src/archive_theme.dart';
import 'book_detail_page.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _controller = TextEditingController();
  final _lino = LinovelibApi();
  List<Book> _results = [];
  bool _searched = false;
  bool _searching = false;
  String? _onlineError;

  Future<void> _doSearch(String kw) async {
    if (kw.trim().isEmpty) return;
    setState(() { _searching = true; _searched = true; _onlineError = null; });

    final kwTrim = kw.trim();
    final nid = int.tryParse(kwTrim);
    try {
      if (nid != null) {
        final book = await _lino.bookInfo(kwTrim);
        if (!mounted) return;
        setState(() { _results = [book]; _searching = false; });
        return;
      }
      // 关键词：聚合多榜单 × 前2页建索引，按标题匹配
      // （站点 /s/ 搜索有验证码防护，无法直搜）
      final all = <Book>[];
      final periods = ['monthvisit', 'weekvisit', 'allvisit',
                       'monthvote', 'weekvote', 'lastupdate'];
      for (final p in periods) {
        try {
          all.addAll(await _lino.rankingPage(period: p, page: 1));
        } catch (_) {
          continue; // 该榜单不可用，换下一榜单
        }
        if (all.length >= 60) break; // 前2个榜单就够60+本，节省请求
      }
      if (!mounted) return;
      // 按 aid 去重 + 标题/作者匹配
      final byId = <String, Book>{};
      for (final b in all) { byId[b.aid] = b; }
      final filtered = byId.values
          .where((b) => b.title.contains(kwTrim) || kwTrim.contains(b.title) ||
                        (b.author?.contains(kwTrim) ?? false))
          .toList();
      // 不到结果时再补抓更多榜单页
      if (filtered.isEmpty) {
        for (final p in periods) {
          try { all.addAll(await _lino.rankingPage(period: p, page: 2)); } catch (_) {}
          if (!mounted) return;
          final byId2 = <String, Book>{};
          for (final b in all) { byId2[b.aid] = b; }
          final f2 = byId2.values
              .where((b) => b.title.contains(kwTrim) || kwTrim.contains(b.title) ||
                            (b.author?.contains(kwTrim) ?? false))
              .toList();
          if (f2.isNotEmpty) {
            setState(() { _results = f2; _searching = false; _onlineError = null; });
            return;
          }
          if (all.length >= 240) break;
        }
      }
      setState(() {
        _results = filtered;
        _searching = false;
        _onlineError = filtered.isEmpty
            ? '未在哔哩热门榜中找到「$kwTrim」。\n建议：\n1. 输入书号(NID)直达，如 2725\n2. 浏览「发现 → 哔哩·月榜」\n3. 换个关键词（书名常见叫法）'
            : null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _results = []; _searching = false; _onlineError = '哔哩轻小说连接失败：$e'; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _controller,
          decoration: InputDecoration(
            hintText: '哔哩书名搜索 / 书号直达...',
            border: InputBorder.none,
            suffixIcon: _controller.text.isNotEmpty
                ? IconButton(icon: const Icon(Icons.clear), onPressed: () { _controller.clear(); setState(() { _results = []; _searched = false; }); })
                : null,
          ),
          onChanged: (v) => setState(() {}),
          onSubmitted: _doSearch,
          autofocus: true,
        ),
        actions: [
          IconButton(icon: const Icon(Icons.search), onPressed: () => _doSearch(_controller.text)),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: !_searched
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('W8',
                            style: TextStyle(fontSize: 36, fontWeight: FontWeight.w900,
                                letterSpacing: 4, color: ArchiveTheme.text(context))),
                        const SizedBox(height: 10),
                        Text('哔哩轻小说 · 档案检索',
                            style: TextStyle(fontSize: 13, letterSpacing: 4,
                                color: ArchiveTheme.textSoft(context))),
                        const SizedBox(height: 6),
                        Text('书名/作者搜索（热门榜聚合） · 输入书号(NID)直达',
                            style: TextStyle(fontSize: 11, color: ArchiveTheme.textFaint(context))),
                      ],
                    ),
                  )
                : _searching
                    ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const SizedBox(width: 22, height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2, color: ArchiveTheme.ink)),
                        const SizedBox(height: 12),
                        Text('正在翻阅热门档案...', style: TextStyle(color: ArchiveTheme.textFaint(context), fontSize: 12, letterSpacing: 2)),
                      ]))
                    : _onlineError != null
                        ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_onlineError!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.orange))))
                        : _results.isEmpty
                            ? const Center(child: Text('未找到相关书籍', style: TextStyle(color: Colors.grey)))
                            : ListView.builder(
                                itemCount: _results.length,
                                itemBuilder: (ctx, i) => _BookTile(_results[i]),
                              ),
          ),
        ],
      ),
    );
  }
}

class _BookTile extends StatelessWidget {
  final Book book;
  const _BookTile(this.book);

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: CachedNetworkImage(
          imageUrl: book.coverUrl ?? '',
          width: 44, height: 60, fit: BoxFit.cover,
          errorWidget: (_, __, ___) => Container(width: 44, height: 60, color: Colors.grey.shade300),
        ),
      ),
      title: Text(book.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15)),
      subtitle: book.author != null && book.author!.isNotEmpty ? Text(book.author!, maxLines: 1, overflow: TextOverflow.ellipsis) : null,
      onTap: () => Navigator.push(context,
          MaterialPageRoute(builder: (_) => BookDetailPage(aid: book.aid, book: book))),
    );
  }
}
