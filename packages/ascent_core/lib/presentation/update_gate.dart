import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/update_controller.dart';
import '../core/constants/app_constants.dart';

/// Covers the whole app with the update screen while a newer version is
/// out: updating isn't optional. Wrap the app with it (MaterialApp.builder)
/// so it sits above every page, sheet and dialog. [topInset] leaves room
/// for a window title bar, so the window can still be moved and closed.
class UpdateGate extends ConsumerWidget {
  final Widget child;
  final double topInset;

  const UpdateGate({super.key, required this.child, this.topInset = 0});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = ref.watch(
      updateControllerProvider.select((u) => u.available != null),
    );
    return Stack(
      children: [
        // Keys can't reach the app underneath either
        ExcludeFocus(excluding: shown, child: child),
        if (shown) Positioned.fill(top: topInset, child: const _UpdateScreen()),
      ],
    );
  }
}

class _UpdateScreen extends ConsumerWidget {
  const _UpdateScreen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final update = ref.watch(updateControllerProvider);
    final available = update.available!;
    final controller = ref.read(updateControllerProvider.notifier);

    final String? status;
    if (update.progress != null) {
      status = 'Downloading… ${(update.progress! * 100).round()}%';
    } else if (update.installing) {
      status = 'Installing…';
    } else {
      status = update.error;
    }
    final button = FilledButton(
      onPressed: update.busy ? null : controller.install,
      style: FilledButton.styleFrom(
        backgroundColor: AppConstants.textPrimary,
        foregroundColor: AppConstants.background,
        disabledBackgroundColor: AppConstants.textPrimary.withOpacity(0.25),
        disabledForegroundColor: AppConstants.background,
        minimumSize: const Size.fromHeight(46),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: Text(
        update.downloaded ? 'Install' : 'Update now',
        style: const TextStyle(
          fontSize: AppFont.bodyLarge,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    final progress = update.busy
        ? ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: update.progress,
              minHeight: 4,
              color: AppConstants.textPrimary,
              backgroundColor: AppConstants.border,
            ),
          )
        : null;

    return Material(
      // Takes every tap, so nothing underneath can be used
      color: Colors.black.withOpacity(0.78),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            // The PC's mini player window is small: just the essentials
            final compact = box.maxHeight < 380 || box.maxWidth < 300;
            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Container(
                    padding: EdgeInsets.all(compact ? 16 : 24),
                    decoration: BoxDecoration(
                      color: AppConstants.surfaceRaised,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppConstants.border),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!compact) ...[
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: AppConstants.hover,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: AppConstants.border),
                              ),
                              child: const Icon(
                                Icons.system_update_alt_rounded,
                                size: 22,
                                color: AppConstants.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        Text(
                          'Update required',
                          style: TextStyle(
                            fontSize: compact ? AppFont.title : AppFont.heading,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                            color: AppConstants.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          compact
                              ? 'Version ${available.version} is out.'
                              : 'Version ${available.version} is out. '
                                    'Update to keep using ${AppConstants.appName}.',
                          style: const TextStyle(
                            fontSize: AppFont.body,
                            height: 1.4,
                            color: AppConstants.textSecondary,
                          ),
                        ),
                        if (!compact && available.notes.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          _ReleaseNotes(available.notes),
                        ],
                        SizedBox(height: compact ? 14 : 20),
                        if (status != null) ...[
                          Text(
                            status,
                            style: TextStyle(
                              fontSize: AppFont.caption,
                              color: update.error != null && !update.busy
                                  ? AppConstants.warning
                                  : AppConstants.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        if (progress != null) ...[
                          progress,
                          const SizedBox(height: 14),
                        ],
                        button,
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// The release notes (written in Markdown) as plain headings and bullets.
class _ReleaseNotes extends StatelessWidget {
  final String notes;

  const _ReleaseNotes(this.notes);

  @override
  Widget build(BuildContext context) {
    final lines = [
      for (final raw in notes.split('\n'))
        if (raw.trim().isNotEmpty) raw.trim(),
    ];
    return Container(
      constraints: const BoxConstraints(maxHeight: 220),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppConstants.background.withOpacity(0.5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppConstants.border),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final line in lines)
              if (line.startsWith('**') && line.endsWith('**'))
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 4),
                  child: Text(
                    line.replaceAll('**', ''),
                    style: const TextStyle(
                      fontSize: AppFont.caption,
                      fontWeight: FontWeight.w600,
                      color: AppConstants.textPrimary,
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    line.startsWith('- ')
                        ? '•  ${line.substring(2).replaceAll('**', '')}'
                        : line.replaceAll('**', ''),
                    style: const TextStyle(
                      fontSize: AppFont.caption,
                      height: 1.35,
                      color: AppConstants.textSecondary,
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
