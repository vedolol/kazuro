import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/ui.dart';

class NewPlaylistDialog extends StatefulWidget {
  const NewPlaylistDialog({super.key});

  /// Asks for a name and creates the playlist.
  static Future<void> show(BuildContext context, WidgetRef ref) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const NewPlaylistDialog(),
    );
    if (name != null && name.trim().isNotEmpty) {
      ref.read(libraryControllerProvider.notifier).createPlaylist(name);
    }
  }

  @override
  State<NewPlaylistDialog> createState() => NewPlaylistDialogState();
}

class NewPlaylistDialogState extends State<NewPlaylistDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    void submit() => Navigator.of(context).pop(_ctrl.text);

    return AppearanceDialog(
      child: SizedBox(
        width: 360,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'New playlist',
                style: TextStyle(
                  fontSize: AppFont.title,
                  fontWeight: FontWeight.w600,
                  color: AppConstants.textPrimary,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _ctrl,
                autofocus: true,
                style: const TextStyle(
                  fontSize: AppFont.body,
                  color: AppConstants.textPrimary,
                ),
                decoration: InputDecoration(
                  hintText: 'Name',
                  hintStyle: const TextStyle(color: AppConstants.textTertiary),
                  isDense: true,
                  filled: true,
                  fillColor: Colors.white.withOpacity(0.06),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide.none,
                  ),
                ),
                onSubmitted: (_) => submit(),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  PillButton(
                    label: 'Cancel',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                  PillButton(label: 'Create', primary: true, onPressed: submit),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
