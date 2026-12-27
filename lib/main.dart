// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'data/sada_local_store.dart';
import 'data/sada_repository.dart';
import 'domain/post.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SadaApp());
}

class SadaApp extends StatelessWidget {
  const SadaApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'صدى',
    debugShowCheckedModeBanner: false,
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
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      final store = await SadaLocalStore.open();
      final repository = SadaRepository(store);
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
    final text = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('منشور جديد'),
        content: TextField(controller: controller, autofocus: true, maxLength: 2000, maxLines: 5, decoration: const InputDecoration(hintText: 'وش ودك تقول للناس القريبين منك؟', border: OutlineInputBorder())),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text), child: const Text('نشر')),
        ],
      ),
    );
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
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('صدى'),
        centerTitle: true,
        actions: [IconButton(tooltip: 'تحديث', onPressed: _refresh, icon: const Icon(Icons.refresh))],
      ),
      floatingActionButton: FloatingActionButton.extended(onPressed: _compose, icon: const Icon(Icons.edit), label: const Text('اكتب منشوراً')),
      body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
          : _posts.isEmpty
            ? const _EmptyFeed()
            : RefreshIndicator(
                onRefresh: _refresh,
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
                  itemCount: _posts.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, index) => _PostCard(post: _posts[index]),
                ),
              ),
    ),
  );
}

class _PostCard extends StatelessWidget {
  const _PostCard({required this.post});
  final SadaPost post;
  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const CircleAvatar(radius: 16, child: Icon(Icons.person_outline, size: 19)),
          const SizedBox(width: 8),
          const Text('OP', style: TextStyle(fontWeight: FontWeight.bold)),
          const Spacer(),
          Text(_relativeTime(post.createdAt), style: Theme.of(context).textTheme.bodySmall),
        ]),
        const SizedBox(height: 12),
        Text(post.text, style: Theme.of(context).textTheme.bodyLarge),
        const SizedBox(height: 10),
        const Row(children: [Icon(Icons.wifi_off, size: 15), SizedBox(width: 5), Text('محفوظ على هذا الجهاز فقط', style: TextStyle(fontSize: 12))]),
      ]),
    ),
  );
}

class _EmptyFeed extends StatelessWidget {
  const _EmptyFeed();
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.forum_outlined, size: 54),
        const SizedBox(height: 14),
        Text('ما فيه منشورات حتى الآن', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        const Text('ابدأ بكتابة أول منشور. سيُحفظ محلياً على جهازك في هذه المرحلة.', textAlign: TextAlign.center),
      ]),
    ),
  );
}

String _relativeTime(DateTime value) {
  final difference = DateTime.now().toUtc().difference(value.toUtc());
  if (difference.inMinutes < 1) return 'الآن';
  if (difference.inHours < 1) return 'قبل ${difference.inMinutes} د';
  if (difference.inDays < 1) return 'قبل ${difference.inHours} س';
  return 'قبل ${difference.inDays} يوم';
}
