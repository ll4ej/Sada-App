// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'data/sada_local_store.dart';
import 'data/sada_repository.dart';
import 'domain/comment.dart';
import 'domain/post.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SadaApp());
}

class SadaApp extends StatelessWidget {
  const SadaApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'صدى', debugShowCheckedModeBanner: false,
    theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF236B58)), useMaterial3: true, fontFamily: 'Arial'),
    home: const SadaHomePage(),
  );
}

class SadaHomePage extends StatefulWidget {
  const SadaHomePage({super.key});
  @override
  State<SadaHomePage> createState() => _SadaHomePageState();
}

class _SadaHomePageState extends State<SadaHomePage> {
  SadaRepository? _repository;
  List<SadaPost> _posts = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() { super.initState(); _initialize(); }

  Future<void> _initialize() async {
    try {
      final repository = SadaRepository(await SadaLocalStore.open());
      final posts = await repository.loadFeed();
      if (!mounted) return;
      setState(() { _repository = repository; _posts = posts; _loading = false; _error = null; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _loading = false; _error = 'تعذر فتح التخزين المحلي: $error'; });
    }
  }

  Future<void> _refresh() async {
    final repository = _repository;
    if (repository == null) return;
    final posts = await repository.loadFeed();
    if (mounted) setState(() => _posts = posts);
  }

  Future<void> _compose() async {
    final repository = _repository;
    if (repository == null) return;
    final controller = TextEditingController();
    final text = await showDialog<String>(context: context, builder: (dialogContext) => AlertDialog(
      title: const Text('منشور جديد'),
      content: TextField(controller: controller, autofocus: true, maxLength: 2000, maxLines: 5, decoration: const InputDecoration(hintText: 'وش ودك تقول للناس القريبين منك؟', border: OutlineInputBorder())),
      actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text), child: const Text('نشر'))],
    ));
    controller.dispose();
    if (text == null || text.trim().isEmpty) return;
    final post = await repository.createPost(text);
    if (!mounted) return;
    if (post == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لم نتمكن من حفظ المنشور')));
      return;
    }
    await _refresh();
  }

  @override
  Widget build(BuildContext context) => Directionality(textDirection: TextDirection.rtl, child: Scaffold(
    appBar: AppBar(title: const Text('صدى'), centerTitle: true, actions: [IconButton(tooltip: 'تحديث', onPressed: _refresh, icon: const Icon(Icons.refresh))]),
    floatingActionButton: FloatingActionButton.extended(onPressed: _compose, icon: const Icon(Icons.edit), label: const Text('اكتب منشوراً')),
    body: _loading ? const Center(child: CircularProgressIndicator())
      : _error != null ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
      : _posts.isEmpty ? const _EmptyFeed()
      : RefreshIndicator(onRefresh: _refresh, child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 100), itemCount: _posts.length,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (context, index) => _PostCard(post: _posts[index], onTap: () async {
            final repository = _repository;
            if (repository == null) return;
            await Navigator.push(context, MaterialPageRoute(builder: (_) => _ThreadPage(repository: repository, post: _posts[index])));
          }),
        )),
  ));
}

class _PostCard extends StatelessWidget {
  const _PostCard({required this.post, required this.onTap});
  final SadaPost post;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(margin: EdgeInsets.zero, child: InkWell(
    borderRadius: BorderRadius.circular(12), onTap: onTap,
    child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [const CircleAvatar(radius: 16, child: Icon(Icons.person_outline, size: 19)), const SizedBox(width: 8), const Text('OP', style: TextStyle(fontWeight: FontWeight.bold)), const Spacer(), Text(_relativeTime(post.createdAt), style: Theme.of(context).textTheme.bodySmall)]),
      const SizedBox(height: 12), Text(post.text, style: Theme.of(context).textTheme.bodyLarge),
      const SizedBox(height: 12), const Divider(height: 1),
      const Padding(padding: EdgeInsets.only(top: 10), child: Row(children: [Icon(Icons.chat_bubble_outline, size: 17), SizedBox(width: 7), Text('افتح النقاش'), Spacer(), Icon(Icons.chevron_left, size: 19)])),
      const SizedBox(height: 8), const Row(children: [Icon(Icons.wifi_off, size: 14), SizedBox(width: 5), Text('محفوظ على هذا الجهاز فقط', style: TextStyle(fontSize: 11))]),
    ])),
  ));
}

class _ThreadPage extends StatefulWidget {
  const _ThreadPage({required this.repository, required this.post});
  final SadaRepository repository;
  final SadaPost post;
  @override
  State<_ThreadPage> createState() => _ThreadPageState();
}

class _ThreadPageState extends State<_ThreadPage> {
  List<SadaComment> _comments = const [];
  bool _loading = true;
  bool _sending = false;
  final _controller = TextEditingController();

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { _controller.dispose(); super.dispose(); }

  Future<void> _load() async {
    final comments = await widget.repository.loadThread(widget.post.id);
    if (mounted) setState(() { _comments = comments; _loading = false; });
  }

  Future<void> _send() async {
    if (_sending || _controller.text.trim().isEmpty) return;
    setState(() => _sending = true);
    final comment = await widget.repository.createComment(postId: widget.post.id, text: _controller.text);
    if (!mounted) return;
    if (comment == null) {
      setState(() => _sending = false);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر حفظ التعليق')));
      return;
    }
    _controller.clear();
    await _load();
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('النقاش')),
    body: Column(children: [
      Expanded(child: _loading ? const Center(child: CircularProgressIndicator()) : ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [const CircleAvatar(radius: 15, child: Icon(Icons.person_outline, size: 18)), const SizedBox(width: 8), const Text('OP', style: TextStyle(fontWeight: FontWeight.bold)), const Spacer(), Text(_relativeTime(widget.post.createdAt), style: Theme.of(context).textTheme.bodySmall)]),
            const SizedBox(height: 12), Text(widget.post.text, style: Theme.of(context).textTheme.titleMedium),
          ]))),
          const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Text('التعليقات', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17))),
          if (_comments.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 24), child: Center(child: Text('كن أول من يشارك في النقاش'))),
          for (var i = 0; i < _comments.length; i++) _CommentTile(number: i + 1, comment: _comments[i]),
          const SizedBox(height: 12),
          const Center(child: Text('الأرقام خاصة بهذا المنشور وتتحدد حسب ترتيب التعليقات', style: TextStyle(fontSize: 11, color: Colors.grey))),
        ],
      )),
      SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 8), child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(child: TextField(controller: _controller, minLines: 1, maxLines: 4, maxLength: 1000, decoration: const InputDecoration(hintText: 'اكتب تعليقك...', border: OutlineInputBorder(), counterText: ''))),
        const SizedBox(width: 8),
        IconButton.filled(onPressed: _sending ? null : _send, icon: _sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send)),
      ]))),
    ]),
  );
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({required this.number, required this.comment});
  final int number;
  final SadaComment comment;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Card(color: Theme.of(context).colorScheme.surfaceContainerLow, child: Padding(padding: const EdgeInsets.all(13), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Row(children: [CircleAvatar(radius: 13, child: Text('$number', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold))), const SizedBox(width: 8), Text('$number', style: const TextStyle(fontWeight: FontWeight.bold)), const Spacer(), Text(_relativeTime(comment.createdAt), style: Theme.of(context).textTheme.bodySmall)]),
    const SizedBox(height: 9), Text(comment.text),
  ]))));
}

class _EmptyFeed extends StatelessWidget {
  const _EmptyFeed();
  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: [
    const Icon(Icons.forum_outlined, size: 54), const SizedBox(height: 14),
    Text('ما فيه منشورات حتى الآن', style: Theme.of(context).textTheme.titleLarge), const SizedBox(height: 8),
    const Text('ابدأ بكتابة أول منشور. سيُحفظ محلياً على جهازك في هذه المرحلة.', textAlign: TextAlign.center),
  ])));
}

String _relativeTime(DateTime value) {
  final difference = DateTime.now().toUtc().difference(value.toUtc());
  if (difference.inMinutes < 1) return 'الآن';
  if (difference.inHours < 1) return 'قبل ${difference.inMinutes} د';
  if (difference.inDays < 1) return 'قبل ${difference.inHours} س';
  return 'قبل ${difference.inDays} يوم';
}
