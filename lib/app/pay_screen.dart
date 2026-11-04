import 'package:flutter/material.dart';

import '../theme/ranga_theme.dart';

/// Says plainly that Ranga can't send money yet.
class PayScreen extends StatelessWidget {
  const PayScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Pay',
          style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(RangaSpacing.screen),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.send_outlined,
                  size: 48,
                  color: RangaColors.primary,
                ),
                const SizedBox(height: RangaSpacing.screen),
                Text(
                  'Ranga can\'t send money yet',
                  style: text.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: RangaSpacing.base),
                const Text(
                  'To keep track of a payment you\'ve already made, open an '
                  'account and add a transaction.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
