import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/sync_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';

import '../shell_state.dart';

/// Link this phone with the PC app (or another device) and see sync status.
class SyncPage extends ConsumerStatefulWidget {
  const SyncPage({super.key});

  @override
  ConsumerState<SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends ConsumerState<SyncPage> {
  final _codeCtrl = TextEditingController();
  ({String code, DateTime expiresAt})? _code;
  Timer? _ticker;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _ticker?.cancel();
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    final code = _codeCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (code.length != 6) {
      setState(() => _error = 'The code has 6 digits.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await ref
        .read(syncControllerProvider.notifier)
        .joinWithCode(code);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
    if (error == null) {
      _codeCtrl.clear();
      FocusScope.of(context).unfocus();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Linked. Your library is syncing.')),
      );
    }
  }

  Future<void> _showCode() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final code = await ref
          .read(syncControllerProvider.notifier)
          .createPairingCode();
      _ticker?.cancel();
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {
          if (_code != null && DateTime.now().isAfter(_code!.expiresAt))
            _code = null;
        });
      });
      setState(() => _code = code);
    } catch (_) {
      setState(
        () => _error =
            "Couldn't reach the sync service. Check your internet connection.",
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(syncControllerProvider);
    const muted = TextStyle(
      fontSize: AppFont.body,
      height: 1.45,
      color: AppConstants.textSecondary,
    );
    final (statusLabel, statusColor) = switch (sync.status) {
      SyncStatus.notLinked => ('Not linked', AppConstants.textTertiary),
      SyncStatus.connecting => ('Connecting…', AppConstants.textSecondary),
      SyncStatus.connected => ('Synced', AppConstants.success),
      SyncStatus.offline => ('Offline, retrying', AppConstants.warning),
    };

    return Scaffold(
      appBar: AppBar(
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Sync',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(20, 8, 20, bottomInset(context)),
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: statusColor,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                statusLabel,
                style: TextStyle(
                  fontSize: AppFont.body,
                  fontWeight: FontWeight.w600,
                  color: statusColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            sync.isLinked
                ? 'Liked songs, playlists and hidden songs stay the same on this phone and your linked devices. '
                      'If your PC is on, it also shows what you play here on your Discord.'
                : 'Link with Kazuro on your PC to keep liked songs, playlists and hidden songs the same on both.',
            style: muted,
          ),
          const SizedBox(height: 28),
          const Text(
            'Enter a code',
            style: TextStyle(
              fontSize: AppFont.title,
              fontWeight: FontWeight.w700,
              color: AppConstants.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'On your PC: Settings → Sync with your phone → Show code for my phone.',
            style: muted,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _codeCtrl,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            style: const TextStyle(
              fontSize: AppFont.display,
              letterSpacing: 10,
              fontWeight: FontWeight.w700,
              color: AppConstants.textPrimary,
            ),
            decoration: InputDecoration(
              hintText: '000000',
              hintStyle: TextStyle(
                color: Colors.white.withOpacity(0.15),
                letterSpacing: 10,
              ),
              filled: true,
              fillColor: Colors.white.withOpacity(0.06),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
            onSubmitted: (_) => _join(),
          ),
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppConstants.textPrimary,
              foregroundColor: AppConstants.background,
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: _busy ? null : _join,
            child: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text(
                    'Link',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: const TextStyle(
                fontSize: AppFont.body,
                color: AppConstants.liked,
              ),
            ),
          ],
          const SizedBox(height: 32),
          const Divider(color: AppConstants.border),
          const SizedBox(height: 12),
          if (_code != null) ...[
            Center(
              child: SelectableText(
                '${_code!.code.substring(0, 3)} ${_code!.code.substring(3)}',
                style: const TextStyle(
                  fontSize: AppFont.hero,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 4,
                  color: AppConstants.textPrimary,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Center(
              child: Text(
                'Enter this on your other device. Valid for ${_code!.expiresAt.difference(DateTime.now()).inMinutes + 1} min.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: AppFont.caption,
                  color: AppConstants.textTertiary,
                ),
              ),
            ),
          ] else
            TextButton.icon(
              icon: const Icon(LucideIcons.qrCode, size: 18),
              label: Text(
                sync.isLinked
                    ? 'Show a code to link another device'
                    : 'Show a code instead',
              ),
              onPressed: _busy ? null : _showCode,
            ),
          if (sync.isLinked)
            TextButton.icon(
              icon: const Icon(LucideIcons.unlink, size: 18),
              label: const Text('Unlink this phone'),
              onPressed: () async {
                await ref.read(syncControllerProvider.notifier).unlink();
                if (mounted) setState(() => _code = null);
              },
            ),
        ],
      ),
    );
  }
}
