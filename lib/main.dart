// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

void main() {
  runApp(const SadaApp());
}

class SadaApp extends StatelessWidget {
  const SadaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'صدى',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF236B58),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
        fontFamily: 'Arial',
      ),
      home: const SadaHomePage(),
    );
  }
}

class SadaHomePage extends StatelessWidget {
  const SadaHomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('صدى'),
          centerTitle: true,
          actions: [
            IconButton(
              tooltip: 'حول صدى',
              onPressed: () => showAboutDialog(
                context: context,
                applicationName: 'صدى',
                applicationVersion: '0.1.0',
                children: const [
                  Text('شبكة اجتماعية محلية مجهولة الهوية، تعمل دون إنترنت.'),
                ],
              ),
              icon: const Icon(Icons.info_outline),
            ),
          ],
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.wifi_off_rounded, size: 52),
                SizedBox(height: 16),
                Text(
                  'أهلاً بك في صدى',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                SizedBox(height: 8),
                Text(
                  'يجري تجهيز الشبكة المحلية. ستظهر المنشورات القريبة هنا بعد تنفيذ الاتصال بين الأجهزة.',
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 16),
                Chip(
                  avatar: Icon(Icons.construction, size: 18),
                  label: Text('نسخة تأسيسية — الاتصال غير مفعّل بعد'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
