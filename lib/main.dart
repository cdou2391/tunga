import 'package:flutter/material.dart';

void main() {
  runApp(const RangaApp());
}

class RangaApp extends StatelessWidget {
  const RangaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ranga',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF006747)),
        scaffoldBackgroundColor: const Color(0xFFFAF8F3),
      ),
      home: const Scaffold(
        body: Center(
          child: Text(
            'Ranga',
            style: TextStyle(
              color: Color(0xFF073D2C),
              fontSize: 32,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}
