import 'package:flutter/material.dart';

/// Phase 2 Android Mobile Shell Placeholder
/// The Clean Architecture (Domain models, Audio Engine controllers,
/// Dynamic Theme Engine, LRCLIB word-by-word parser, Repositories)
/// is 100% platform-independent and directly consumable here.
class MobileShellPlaceholder extends StatelessWidget {
  const MobileShellPlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Text(
          'Kazuro Mobile Shell (Phase 2)',
          style: TextStyle(color: Colors.white),
        ),
      ),
    );
  }
}
