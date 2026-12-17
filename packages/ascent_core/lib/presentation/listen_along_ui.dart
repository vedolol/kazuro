import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../application/audio_player_controller.dart';
import '../application/listen_along_controller.dart';
import '../core/constants/app_constants.dart';
import '../core/utils/share_links.dart';
import 'ui.dart';

/// Opens the listen along sheet from anywhere in either app.
Future<void> showListenAlongSheet(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const ListenAlongDialog(),
  );
}

/// The little radio button in the player decks. A green dot means a room is
/// live; pressing it opens the sheet.
class ListenAlongButton extends ConsumerWidget {
  final double size;
  final String? tooltip;

  const ListenAlongButton({super.key, this.size = 17, this.tooltip});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listen = ref.watch(listenAlongProvider);
    final message =
        tooltip ??
        (listen.isActive
            ? 'Listen along · ${listen.codeLabel}'
            : 'Listen along with friends');
    return Stack(
      clipBehavior: Clip.none,
      children: [
        IconAction(
          icon: LucideIcons.radio,
          size: size,
          tooltip: message,
          active: listen.isActive,
          activeColor: AppConstants.success,
          onPressed: () => showListenAlongSheet(context),
        ),
        if (listen.isActive)
          Positioned(
            right: 5,
            top: 5,
            child: IgnorePointer(
              child: Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: listen.connected
                      ? AppConstants.success
                      : AppConstants.warning,
                  boxShadow: [
                    BoxShadow(
                      color:
                          (listen.connected
                                  ? AppConstants.success
                                  : AppConstants.warning)
                              .withOpacity(0.5),
                      blurRadius: 6,
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A slim status bar above the player: who everyone is listening with, how
/// the sync is doing, and a one-tap way back to live.
class ListenAlongBanner extends ConsumerWidget {
  const ListenAlongBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listen = ref.watch(listenAlongProvider);
    if (!listen.isActive) return const SizedBox.shrink();
    final controller = ref.read(listenAlongProvider.notifier);
    final live = listen.connected && !listen.hostAway;
    final color = !listen.connected
        ? AppConstants.warning
        : listen.hostAway
        ? AppConstants.warning
        : AppConstants.success;
    final status = _statusOf(listen);
    final showJump =
        listen.isGuest &&
        (listen.pausedLocally || listen.behindBy > const Duration(seconds: 1));

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
      child: Pressable(
        onPressed: () => showListenAlongSheet(context),
        radius: BorderRadius.circular(10),
        label: 'Listen along',
        builder: (context, hovered) => AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: Color.alphaBlend(
              color.withOpacity(hovered ? 0.16 : 0.10),
              AppConstants.surface,
            ),
            border: Border.all(color: color.withOpacity(0.22)),
          ),
          child: Row(
            children: [
              PlayingBars(
                playing: listen.connected && listen.hostPlaying,
                color: color,
                size: 14,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  listen.isHost
                      ? 'Listen along · ${listen.listenerCount} listening'
                      : 'Listening with ${listen.hostName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppFont.caption,
                    fontWeight: FontWeight.w600,
                    color: AppConstants.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                status,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppFont.small,
                  fontWeight: FontWeight.w500,
                  color: color,
                ),
              ),
              if (listen.isHost) ...[
                const SizedBox(width: 10),
                Text(
                  listen.codeLabel,
                  style: const TextStyle(
                    fontSize: AppFont.small,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.4,
                    color: AppConstants.textSecondary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
              if (showJump) ...[
                const SizedBox(width: 10),
                _SmallAction(
                  label: 'Jump to live',
                  icon: LucideIcons.play,
                  color: color,
                  onPressed: () => controller.jumpToLive(),
                ),
              ] else ...[
                const SizedBox(width: 4),
                Icon(
                  LucideIcons.chevronRight,
                  size: 15,
                  color: live ? AppConstants.textTertiary : color,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static String _statusOf(ListenState listen) {
    if (!listen.connected) return 'Reconnecting…';
    if (listen.hostAway) return 'Host is away';
    if (listen.isGuest) {
      if (listen.pausedLocally) return 'Paused by you';
      if (listen.hostBuffering) return 'Buffering';
      if (!listen.hostPlaying) return 'Host paused';
      if (listen.behindBy > const Duration(seconds: 1)) {
        return '${listen.behindBy.inSeconds}s behind';
      }
      return 'In sync';
    }
    return 'Live';
  }
}

class _SmallAction extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onPressed;

  const _SmallAction({
    required this.label,
    required this.icon,
    required this.color,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onPressed: onPressed,
      radius: BorderRadius.circular(999),
      label: label,
      builder: (context, hovered) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: color.withOpacity(hovered ? 0.22 : 0.14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: AppFont.micro,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Replaces the normal transport while following a host: no shuffle, skip or
/// repeat, because the host owns the queue. The guest can pause themselves
/// and jump back to live.
class ListenAlongTransport extends ConsumerWidget {
  final Color accent;
  final bool compact;

  const ListenAlongTransport({
    super.key,
    required this.accent,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listen = ref.watch(listenAlongProvider);
    final player = ref.watch(audioPlayerProvider);
    final controller = ref.read(audioPlayerProvider.notifier);
    final listenController = ref.read(listenAlongProvider.notifier);
    final showJump =
        listen.pausedLocally || listen.behindBy > const Duration(seconds: 1);
    final playSize = compact ? 36.0 : 56.0;

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: compact ? 560 : 760),
          child: SeekBar(
            position: player.position,
            duration: player.duration,
            buffered: player.buffered,
            color: accent,
            onSeek: (_) {},
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (!compact) ...[
              _LiveChip(listen: listen),
              const SizedBox(width: 16),
            ],
            PlayButton(
              isPlaying: player.isPlaying,
              isLoading: player.isBuffering,
              size: playSize,
              onPressed: controller.togglePlayPause,
            ),
            const SizedBox(width: 14),
            if (showJump)
              PillButton(
                label: 'Jump to live',
                icon: LucideIcons.play,
                primary: true,
                color: accent,
                onPressed: listenController.jumpToLive,
              )
            else ...[
              Text(
                compact ? listen.hostName : 'Listening with ${listen.hostName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compact ? AppFont.small : AppFont.caption,
                  color: AppConstants.textSecondary,
                ),
              ),
              if (compact) ...[
                const SizedBox(width: 8),
                _LiveChip(listen: listen, small: true),
              ],
            ],
          ],
        ),
      ],
    );
  }
}

class _LiveChip extends StatelessWidget {
  final ListenState listen;
  final bool small;

  const _LiveChip({required this.listen, this.small = false});

  @override
  Widget build(BuildContext context) {
    final color = listen.connected
        ? AppConstants.success
        : AppConstants.warning;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: small ? 6 : 9,
        vertical: small ? 2 : 4,
      ),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(shape: BoxShape.circle, color: color),
          ),
          const SizedBox(width: 5),
          Text(
            small
                ? (listen.connected ? 'LIVE' : '…')
                : (listen.connected ? 'LIVE' : 'CONNECTING'),
            style: TextStyle(
              fontSize: AppFont.micro,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.7,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class ListenAlongDialog extends ConsumerStatefulWidget {
  const ListenAlongDialog({super.key});

  @override
  ConsumerState<ListenAlongDialog> createState() => _ListenAlongDialogState();
}

class _ListenAlongDialogState extends ConsumerState<ListenAlongDialog> {
  final _code = TextEditingController();
  final _name = TextEditingController();
  bool _hosting = false;
  bool _joining = false;
  bool _copiedCode = false;
  bool _copiedLink = false;

  @override
  void initState() {
    super.initState();
    _name.text = ref.read(listenAlongProvider).username;
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _host() async {
    if (_hosting) return;
    setState(() => _hosting = true);
    await ref.read(listenAlongProvider.notifier).host(username: _name.text);
    if (mounted) setState(() => _hosting = false);
  }

  Future<void> _join() async {
    if (_joining) return;
    final code = _code.text.replaceAll(RegExp(r'\D'), '');
    setState(() => _joining = true);
    await ref
        .read(listenAlongProvider.notifier)
        .join(code, username: _name.text, quiet: true);
    if (mounted) setState(() => _joining = false);
  }

  Future<void> _copy(String value, {required bool code}) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    setState(() {
      if (code) {
        _copiedCode = true;
      } else {
        _copiedLink = true;
      }
    });
    Future<void>.delayed(const Duration(milliseconds: 1600), () {
      if (mounted) {
        setState(() {
          _copiedCode = false;
          _copiedLink = false;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String>(listenAlongProvider.select((s) => s.username), (
      previous,
      next,
    ) {
      if (next.isNotEmpty && _name.text.trim().isEmpty) _name.text = next;
    });
    final listen = ref.watch(listenAlongProvider);
    return AppearanceDialog(
      radiusScale: 1.4,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 620),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: listen.isHost
                ? _HostView(
                    key: const ValueKey('host'),
                    listen: listen,
                    copiedCode: _copiedCode,
                    copiedLink: _copiedLink,
                    onCopyCode: () => _copy(listen.code ?? '', code: true),
                    onCopyLink: () =>
                        _copy(listenLinkFor(listen.code ?? ''), code: false),
                  )
                : listen.isGuest
                ? _GuestView(key: const ValueKey('guest'), listen: listen)
                : _IdleView(
                    key: const ValueKey('idle'),
                    listen: listen,
                    hosting: _hosting,
                    joining: _joining,
                    nameController: _name,
                    codeController: _code,
                    onHost: _host,
                    onJoin: _join,
                  ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final String title;
  final String subtitle;

  const _Header({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    LucideIcons.radio,
                    size: 18,
                    color: AppConstants.success,
                  ),
                  SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppFont.title,
                        fontWeight: FontWeight.w700,
                        color: AppConstants.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 6),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: AppFont.caption,
                  height: 1.4,
                  color: AppConstants.textSecondary,
                ),
              ),
            ],
          ),
        ),
        IconAction(
          icon: LucideIcons.x,
          size: 17,
          tooltip: 'Close',
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ],
    );
  }
}

class _IdleView extends StatelessWidget {
  final ListenState listen;
  final bool hosting;
  final bool joining;
  final TextEditingController nameController;
  final TextEditingController codeController;
  final VoidCallback onHost;
  final VoidCallback onJoin;

  const _IdleView({
    super.key,
    required this.listen,
    required this.hosting,
    required this.joining,
    required this.nameController,
    required this.codeController,
    required this.onHost,
    required this.onJoin,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Header(
          title: 'Listen along',
          subtitle:
              'One queue, everyone in sync. Each person plays the music on '
              'their own device.',
        ),
        const SizedBox(height: 18),
        const Text(
          'YOUR NAME',
          style: TextStyle(
            fontSize: AppFont.micro,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.4,
            color: AppConstants.textTertiary,
          ),
        ),
        const SizedBox(height: 6),
        ListenAlongNameField(controller: nameController),
        const SizedBox(height: 14),
        _StartTile(busy: hosting, onPressed: onHost),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(child: Divider(color: AppConstants.border)),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                'or join with a code',
                style: TextStyle(
                  fontSize: AppFont.small,
                  color: AppConstants.textTertiary,
                ),
              ),
            ),
            Expanded(child: Divider(color: AppConstants.border)),
          ],
        ),
        const SizedBox(height: 16),
        ListenAlongCodeField(controller: codeController, onSubmitted: onJoin),
        const SizedBox(height: 10),
        PillButton(
          label: joining ? 'Joining…' : 'Join listen along',
          icon: LucideIcons.userPlus,
          onPressed: onJoin,
        ),
        if (listen.error != null) ...[
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                LucideIcons.circleAlert,
                size: 15,
                color: AppConstants.danger,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  listen.error!,
                  style: const TextStyle(
                    fontSize: AppFont.small,
                    color: AppConstants.danger,
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        const Text(
          'The host controls playback. You can pause on your own device, '
          'change the volume and read lyrics.',
          style: TextStyle(
            fontSize: AppFont.small,
            height: 1.45,
            color: AppConstants.textTertiary,
          ),
        ),
      ],
    );
  }
}

class _StartTile extends StatelessWidget {
  final bool busy;
  final VoidCallback onPressed;

  const _StartTile({required this.busy, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onPressed: busy ? null : onPressed,
      radius: BorderRadius.circular(14),
      label: 'Start a listen along',
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: LinearGradient(
            colors: [
              AppConstants.success.withOpacity(hovered ? 0.22 : 0.16),
              AppConstants.success.withOpacity(0.04),
            ],
          ),
          border: Border.all(
            color: AppConstants.success.withOpacity(hovered ? 0.45 : 0.28),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppConstants.success.withOpacity(0.16),
              ),
              child: busy
                  ? const Padding(
                      padding: EdgeInsets.all(11),
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppConstants.success,
                      ),
                    )
                  : const Icon(
                      LucideIcons.radio,
                      size: 20,
                      color: AppConstants.success,
                    ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Start a listen along',
                    style: TextStyle(
                      fontSize: AppFont.body,
                      fontWeight: FontWeight.w700,
                      color: AppConstants.textPrimary,
                    ),
                  ),
                  SizedBox(height: 3),
                  Text(
                    'Share a code; friends hear your queue live',
                    style: TextStyle(
                      fontSize: AppFont.small,
                      color: AppConstants.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              LucideIcons.chevronRight,
              size: 18,
              color: AppConstants.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

class ListenAlongNameField extends StatelessWidget {
  final TextEditingController controller;

  const ListenAlongNameField({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      maxLines: 1,
      textInputAction: TextInputAction.next,
      textCapitalization: TextCapitalization.words,
      inputFormatters: [
        FilteringTextInputFormatter.deny(RegExp(r'[\r\n]')),
        LengthLimitingTextInputFormatter(30),
      ],
      style: const TextStyle(
        fontSize: AppFont.body,
        fontWeight: FontWeight.w600,
        color: AppConstants.textPrimary,
      ),
      decoration: InputDecoration(
        hintText: 'How friends see you',
        hintStyle: const TextStyle(
          fontSize: AppFont.body,
          fontWeight: FontWeight.w400,
          color: AppConstants.textTertiary,
        ),
        prefixIcon: const Icon(
          LucideIcons.userRound,
          size: 17,
          color: AppConstants.textTertiary,
        ),
        filled: true,
        fillColor: Colors.white.withOpacity(0.06),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

class ListenAlongCodeField extends StatelessWidget {
  final TextEditingController controller;
  final VoidCallback onSubmitted;

  const ListenAlongCodeField({
    super.key,
    required this.controller,
    required this.onSubmitted,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      autofocus: false,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.go,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(6),
      ],
      onSubmitted: (_) => onSubmitted(),
      textAlign: TextAlign.center,
      style: const TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: 8,
        color: AppConstants.textPrimary,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
      decoration: InputDecoration(
        hintText: '123456',
        hintStyle: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w600,
          letterSpacing: 8,
          color: AppConstants.textTertiary.withOpacity(0.6),
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        filled: true,
        fillColor: Colors.white.withOpacity(0.06),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

class _HostView extends ConsumerWidget {
  final ListenState listen;
  final bool copiedCode;
  final bool copiedLink;
  final VoidCallback onCopyCode;
  final VoidCallback onCopyLink;

  const _HostView({
    super.key,
    required this.listen,
    required this.copiedCode,
    required this.copiedLink,
    required this.onCopyCode,
    required this.onCopyLink,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(listenAlongProvider.notifier);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Header(
          title: 'Listen along',
          subtitle: 'Anyone with the code can join. You control the music.',
        ),
        const SizedBox(height: 18),
        _StatusPill(listen: listen),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: Colors.white.withOpacity(0.05),
            border: Border.all(color: AppConstants.border),
          ),
          child: Column(
            children: [
              const Text(
                'ROOM CODE',
                style: TextStyle(
                  fontSize: AppFont.micro,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.6,
                  color: AppConstants.textTertiary,
                ),
              ),
              const SizedBox(height: 8),
              SelectableText(
                listen.codeLabel,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 38,
                  height: 1,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 8,
                  color: AppConstants.textPrimary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _CopyButton(
                    label: copiedCode ? 'Copied' : 'Copy code',
                    copied: copiedCode,
                    onPressed: onCopyCode,
                  ),
                  const SizedBox(width: 8),
                  _CopyButton(
                    label: copiedLink ? 'Copied link' : 'Copy link',
                    icon: LucideIcons.link,
                    copied: copiedLink,
                    onPressed: onCopyLink,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            const Text(
              'WHO IS HERE',
              style: TextStyle(
                fontSize: AppFont.micro,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.4,
                color: AppConstants.textTertiary,
              ),
            ),
            const Spacer(),
            Text(
              '${listen.listenerCount} listening',
              style: const TextStyle(
                fontSize: AppFont.small,
                color: AppConstants.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _YouRow(name: listen.hostName, platform: 'host'),
        for (final guest in listen.guests)
          _PersonRow(guest: guest, onKick: () => controller.kick(guest.id)),
        if (listen.guests.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text(
              'Waiting for friends to join…',
              style: TextStyle(
                fontSize: AppFont.small,
                color: AppConstants.textTertiary,
              ),
            ),
          ),
        const SizedBox(height: 22),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Your music keeps playing normally. Guests hear it a moment '
                'behind, never out of step.',
                style: TextStyle(
                  fontSize: AppFont.small,
                  height: 1.4,
                  color: AppConstants.textTertiary,
                ),
              ),
            ),
            const SizedBox(width: 12),
            _EndButton(onPressed: controller.endHosting),
          ],
        ),
      ],
    );
  }
}

class _GuestView extends ConsumerWidget {
  final ListenState listen;

  const _GuestView({super.key, required this.listen});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(listenAlongProvider.notifier);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Header(
          title: 'Listening with ${listen.hostName}',
          subtitle:
              'The host controls the queue. To listen to something else, '
              'leave the listen along.',
        ),
        const SizedBox(height: 18),
        _StatusPill(listen: listen),
        const SizedBox(height: 18),
        if (listen.pausedLocally ||
            listen.behindBy > const Duration(seconds: 1)) ...[
          PillButton(
            label: 'Jump to live',
            icon: LucideIcons.play,
            primary: true,
            color: AppConstants.success,
            onPressed: controller.jumpToLive,
          ),
          const SizedBox(height: 10),
        ],
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: Colors.white.withOpacity(0.04),
            border: Border.all(color: AppConstants.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Room ${listen.codeLabel}',
                style: const TextStyle(
                  fontSize: AppFont.small,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                  color: AppConstants.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              _YouRow(name: listen.hostName, platform: 'host'),
              for (final guest in listen.guests)
                _PersonRow(guest: guest, isYou: guest.id == listen.guestId),
              const SizedBox(height: 2),
              Text(
                '${listen.listenerCount} listening',
                style: const TextStyle(
                  fontSize: AppFont.small,
                  color: AppConstants.textTertiary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Volume, lyrics and liked songs stay yours. Playback changes '
                'come from the host.',
                style: TextStyle(
                  fontSize: AppFont.small,
                  height: 1.4,
                  color: AppConstants.textTertiary,
                ),
              ),
            ),
            const SizedBox(width: 12),
            _EndButton(
              label: 'Leave',
              icon: LucideIcons.logOut,
              onPressed: controller.leave,
            ),
          ],
        ),
      ],
    );
  }
}

class _StatusPill extends StatelessWidget {
  final ListenState listen;

  const _StatusPill({required this.listen});

  @override
  Widget build(BuildContext context) {
    final color = !listen.connected
        ? AppConstants.warning
        : listen.hostAway
        ? AppConstants.warning
        : AppConstants.success;
    final label = !listen.connected
        ? 'Reconnecting…'
        : listen.hostAway
        ? 'The host is away'
        : listen.isHost
        ? 'Live · ${listen.listenerCount} listening'
        : listen.pausedLocally
        ? 'Paused by you'
        : listen.hostBuffering
        ? 'The host is buffering'
        : listen.hostPlaying
        ? 'In sync'
        : 'The host paused';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        color: color.withOpacity(0.10),
        border: Border.all(color: color.withOpacity(0.22)),
      ),
      child: Row(
        children: [
          PlayingBars(
            playing: listen.connected && listen.hostPlaying,
            color: color,
            size: 13,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: AppFont.small,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
          if (listen.isHost)
            Text(
              listen.codeLabel,
              style: const TextStyle(
                fontSize: AppFont.small,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
                color: AppConstants.textSecondary,
              ),
            ),
        ],
      ),
    );
  }
}

class _YouRow extends StatelessWidget {
  final String name;
  final String platform;

  const _YouRow({required this.name, required this.platform});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppConstants.success.withOpacity(0.14),
            ),
            child: Icon(
              platform == 'host' ? LucideIcons.radio : LucideIcons.headphones,
              size: 14,
              color: AppConstants.success,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: AppFont.caption,
                fontWeight: FontWeight.w600,
                color: AppConstants.textPrimary,
              ),
            ),
          ),
          Text(
            platform == 'host' ? 'Host' : 'You',
            style: const TextStyle(
              fontSize: AppFont.micro,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: AppConstants.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

class _PersonRow extends StatelessWidget {
  final ListenGuest guest;
  final bool isYou;
  final VoidCallback? onKick;

  const _PersonRow({required this.guest, this.isYou = false, this.onKick});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withOpacity(0.07),
            ),
            child: Icon(
              guest.isPhone ? LucideIcons.smartphone : LucideIcons.monitor,
              size: 14,
              color: AppConstants.textSecondary,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              guest.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: AppFont.caption,
                color: AppConstants.textPrimary,
              ),
            ),
          ),
          if (isYou)
            const Text(
              'You',
              style: TextStyle(
                fontSize: AppFont.micro,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: AppConstants.textTertiary,
              ),
            ),
          if (onKick != null)
            IconAction(
              icon: LucideIcons.userMinus,
              size: 14,
              tooltip: 'Remove ${guest.name}',
              onPressed: onKick,
            ),
        ],
      ),
    );
  }
}

class _CopyButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool copied;
  final VoidCallback onPressed;

  const _CopyButton({
    required this.label,
    this.icon = LucideIcons.copy,
    required this.copied,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onPressed: onPressed,
      radius: BorderRadius.circular(999),
      label: label,
      builder: (context, hovered) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: Colors.white.withOpacity(hovered ? 0.12 : 0.07),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              copied ? LucideIcons.check : icon,
              size: 13,
              color: copied ? AppConstants.success : AppConstants.textPrimary,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: AppFont.small,
                fontWeight: FontWeight.w600,
                color: copied ? AppConstants.success : AppConstants.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EndButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  const _EndButton({
    this.label = 'End',
    this.icon = LucideIcons.logOut,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onPressed: onPressed,
      radius: BorderRadius.circular(999),
      label: label,
      builder: (context, hovered) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: AppConstants.danger.withOpacity(hovered ? 0.18 : 0.10),
          border: Border.all(color: AppConstants.danger.withOpacity(0.28)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: AppConstants.danger),
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(
                fontSize: AppFont.small,
                fontWeight: FontWeight.w700,
                color: AppConstants.danger,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
