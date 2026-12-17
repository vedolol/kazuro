import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/lyrics_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/translation_language_dialog.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/domain/models/lyric_models.dart';
import 'package:ascent_core/application/artist_credits.dart';

import 'discovery_widgets.dart';

/// Gaps at least this long between lines get an animated "• • •" interlude.
const _interludeThreshold = Duration(seconds: 4);

/// How far past the player's last position update the lyrics keep moving.
const _maxExtrapolation = Duration(milliseconds: 1500);

/// How long one line takes to glide into place, and the extra delay per line
/// below the focused one (which gives the scroll its gentle wave).
const _scrollDuration = Duration(milliseconds: 760);
const _staggerPerLine = Duration(milliseconds: 26);
const _maxStagger = Duration(milliseconds: 180);

/// Smooth ease-out with no overshoot, so lines settle without bouncing.
const _scrollCurve = Cubic(0.22, 1.0, 0.36, 1.0);

const _shareChannel = MethodChannel('ascent/share');

/// Synced lyrics with word-by-word fill, a staggered spring scroll and depth
/// (blur/fade) for lines away from the current one.
class WordSyncedLyricWidget extends ConsumerStatefulWidget {
  final bool isFullscreenMode;
  final double fontSize;

  const WordSyncedLyricWidget({
    super.key,
    this.isFullscreenMode = false,
    this.fontSize = 20.0,
  });

  @override
  ConsumerState<WordSyncedLyricWidget> createState() =>
      _WordSyncedLyricWidgetState();
}

class _WordSyncedLyricWidgetState extends ConsumerState<WordSyncedLyricWidget>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;

  /// Playback position, interpolated between the player's updates.
  final ValueNotifier<Duration> _position = ValueNotifier(Duration.zero);
  Duration _basePosition = Duration.zero;
  DateTime _lastSyncTime = DateTime.now();
  DateTime _lastTickAt = DateTime.now();

  /// Notifies every frame while lines are moving.
  final _Frame _frame = _Frame();

  // Layout of the lines, measured after each build.
  final GlobalKey _columnKey = GlobalKey();
  List<GlobalKey> _lineKeys = [];
  List<double> _lineTops = [];
  double _viewportHeight = 0;

  // Scroll animation: every line moves from its own start offset to the
  // shared target, each with its own delay.
  double _target = 0;
  List<double> _from = [];
  DateTime _animStart = DateTime.fromMillisecondsSinceEpoch(0);
  int _animFocus = 0;
  bool _hasPlaced = false;

  // Mouse-wheel scrolling, which pauses following for a few seconds.
  double _userOffset = 0;
  DateTime _userScrolledAt = DateTime.fromMillisecondsSinceEpoch(0);

  // Derived from the position; changes trigger a rebuild.
  int _current = -1;
  int _focus = 0;
  ({Duration start, Duration end})? _gap;
  LyricsDocument? _doc;

  @override
  void initState() {
    super.initState();
    // Start from where the song already is (e.g. opening full screen mid-song)
    final player = ref.read(audioPlayerProvider);
    _basePosition = player.position;
    _position.value = player.position;
    _ticker = createTicker(_onTick)..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _position.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _onTick(Duration _) {
    if (!mounted) return;
    final player = ref.read(audioPlayerProvider);
    final now = DateTime.now();
    final tick = now.difference(_lastTickAt);
    _lastTickAt = now;
    // Extrapolate between the player's position updates (which can be far
    // apart for audio), but only a short way past the last one, so lyrics
    // freeze rather than run ahead when audio stalls. This deliberately
    // ignores the buffering flag: the player can leave it on while audio
    // plays, which made words jump instead of sweeping.
    if (player.isPlaying && player.position > Duration.zero) {
      var elapsed = now.difference(_lastSyncTime);
      if (elapsed > _maxExtrapolation) elapsed = _maxExtrapolation;
      final target = _basePosition + elapsed * player.speed;
      final difference = target - _position.value;
      if (difference.abs() > const Duration(milliseconds: 900)) {
        _position.value = target;
      } else if (difference > Duration.zero) {
        final limit = _tickLimit(tick, player.speed);
        _position.value =
            _position.value + (difference < limit ? difference : limit);
      } else if (-difference > const Duration(milliseconds: 400)) {
        _position.value = target;
      }
    }
    _updateDerived();

    // Ease back to the current line a few seconds after manual scrolling
    if (_userOffset != 0 &&
        now.difference(_userScrolledAt) > const Duration(seconds: 3)) {
      _retarget(_target, keepUserOffset: false);
    }
    if (_isAnimating(now)) _frame.tick();
  }

  Duration _tickLimit(Duration tick, double speed) {
    final natural = tick * speed;
    final extra = (natural.inMilliseconds * 0.5 + 8).clamp(8, 24).toInt();
    return natural + Duration(milliseconds: extra);
  }

  bool _isAnimating(DateTime now) =>
      now.difference(_animStart) < _scrollDuration + _maxStagger;

  /// Recomputes the current line / interlude; rebuilds only when they change.
  void _updateDerived() {
    final doc = _doc;
    if (doc == null || doc.lines.isEmpty || !doc.isSynced) return;
    final lines = doc.lines;
    final pos = _position.value;

    var lo = 0, hi = lines.length - 1, current = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (lines[mid].startTime <= pos) {
        current = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }

    ({Duration start, Duration end})? gap;
    if (current < 0 && lines.first.startTime >= _interludeThreshold) {
      gap = (start: Duration.zero, end: lines.first.startTime);
    } else if (current >= 0 && current + 1 < lines.length) {
      final sungUntil = _sungUntil(lines[current], lines[current + 1]);
      if (lines[current + 1].startTime - sungUntil >= _interludeThreshold &&
          pos >= sungUntil) {
        gap = (start: sungUntil, end: lines[current + 1].startTime);
      }
    }
    final focus = gap != null ? current + 1 : math.max(current, 0);

    if (current != _current || focus != _focus || gap != _gap) {
      setState(() {
        _current = current;
        _focus = focus;
        _gap = gap;
      });
    }
  }

  Duration _sungUntil(LyricLine line, LyricLine? next) {
    if (line.words.isNotEmpty) return line.words.last.endTime;
    if (line.endTime > line.startTime) return line.endTime;
    return next?.startTime ?? line.startTime + const Duration(seconds: 5);
  }

  /// Offset of line [i] at [now] (excluding manual scroll).
  double _offsetOf(int i, DateTime now) {
    if (i >= _from.length) return _target;
    final delay = _delayOf(i);
    final t =
        ((now.difference(_animStart) - delay).inMicroseconds /
                _scrollDuration.inMicroseconds)
            .clamp(0.0, 1.0);
    return _from[i] + (_target - _from[i]) * _scrollCurve.transform(t);
  }

  Duration _delayOf(int i) {
    final below = i - _animFocus + 1;
    if (below <= 0) return Duration.zero;
    final d = _staggerPerLine * below;
    return d > _maxStagger ? _maxStagger : d;
  }

  /// Starts every line moving from where it is now to [target].
  /// [layoutShift] is how far each line just moved in layout (e.g. the
  /// interlude dots appeared above it); it is subtracted so no line jumps.
  void _retarget(
    double target, {
    bool keepUserOffset = true,
    bool jump = false,
    List<double>? layoutShift,
  }) {
    final now = DateTime.now();
    final userOffset = keepUserOffset ? 0.0 : _userOffset;
    _from = [
      for (var i = 0; i < _lineKeys.length; i++)
        jump
            ? target
            : _offsetOf(i, now) +
                  userOffset -
                  (layoutShift != null && i < layoutShift.length
                      ? layoutShift[i]
                      : 0),
    ];
    if (!keepUserOffset) _userOffset = 0;
    _target = target;
    _animFocus = _focus;
    _animStart = jump ? DateTime.fromMillisecondsSinceEpoch(0) : now;
    _frame.tick();
  }

  /// Measures line positions after layout and moves the focus line into place.
  void _afterLayout() {
    if (!mounted) return;
    final column = _columnKey.currentContext?.findRenderObject() as RenderBox?;
    if (column == null || !column.hasSize) return;
    // Sum heights rather than reading positions, which include the
    // in-flight translations
    final tops = <double>[];
    var y = 0.0;
    for (final key in _lineKeys) {
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return;
      tops.add(y);
      y += box.size.height;
    }
    final oldTops = _lineTops;
    _lineTops = tops;
    if (tops.isEmpty) return;

    List<double>? layoutShift;
    if (oldTops.length == tops.length) {
      final shift = [
        for (var i = 0; i < tops.length; i++) tops[i] - oldTops[i],
      ];
      if (shift.any((d) => d.abs() > 0.01)) layoutShift = shift;
    }

    final anchor = _viewportHeight * (widget.isFullscreenMode ? 0.4 : 0.3);
    final target = anchor - tops[_focus.clamp(0, tops.length - 1)];
    if (!_hasPlaced) {
      _hasPlaced = true;
      _retarget(target, jump: true);
    } else if ((target - _target).abs() > 0.5 || layoutShift != null) {
      // A seek far away jumps; normal progression glides
      final far = (_focus - _animFocus).abs() > 3;
      _retarget(
        target,
        jump: far && _userOffset == 0,
        layoutShift: layoutShift,
      );
    }
  }

  void _onWheel(PointerSignalEvent event) {
    if (event is PointerScrollEvent) _scrollBy(-event.scrollDelta.dy);
  }

  /// Manual scrolling (finger drag or mouse wheel); following the song
  /// resumes a few seconds after it stops.
  void _scrollBy(double dy) {
    if (_lineTops.isEmpty) return;
    final maxUp = _target + _lineTops.last;
    setState(() {
      _userOffset = (_userOffset + dy).clamp(
        -maxUp,
        _viewportHeight * 0.5 - _target,
      );
      _userScrolledAt = DateTime.now();
    });
    _frame.tick();
  }

  @override
  Widget build(BuildContext context) {
    final lyrics = ref.watch(lyricsControllerProvider);
    final hasTrack = ref.watch(audioPlayerProvider.select((p) => p.hasTrack));

    ref.listen<AudioPlayerState>(audioPlayerProvider, (previous, next) {
      if (previous?.position == next.position &&
          previous?.isPlaying == next.isPlaying &&
          previous?.isBuffering == next.isBuffering) {
        return;
      }
      _basePosition = next.position;
      _lastSyncTime = DateTime.now();
      final jumped =
          (next.position - _position.value).inMilliseconds.abs() > 1500;
      if (!next.isPlaying || jumped) _position.value = next.position;
      if (jumped) {
        _userOffset = 0;
        _userScrolledAt = DateTime.fromMillisecondsSinceEpoch(0);
      }
    });

    if (!identical(lyrics.document, _doc)) {
      _doc = lyrics.document;
      _lineKeys = List.generate(
        lyrics.document.lines.length,
        (_) => GlobalKey(),
      );
      _from = [];
      _hasPlaced = false;
      _userOffset = 0;
      _current = -1;
      _focus = 0;
      _gap = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _updateDerived());
    }

    Widget content;
    if (lyrics.isLoading) {
      content = SkeletonLines(
        count: 6,
        lineHeight: widget.fontSize * 0.7,
        spacing: widget.fontSize * 0.9,
        padding: const EdgeInsets.fromLTRB(24, 32, 24, 0),
      );
    } else if (lyrics.isInstrumental) {
      content = const EmptyState(
        icon: LucideIcons.music,
        title: 'Instrumental',
      );
    } else if (!lyrics.hasLyrics) {
      content = EmptyState(
        icon: LucideIcons.micOff,
        title: hasTrack ? 'No lyrics for this song' : 'Lyrics will show here',
        message: hasTrack ? null : 'Play a song to see its lyrics.',
      );
    } else {
      final doc = lyrics.document;
      final hPad = widget.isFullscreenMode ? 8.0 : 20.0;
      if (!doc.isSynced) {
        content = _UnsyncedLyrics(
          lines: doc.lines,
          translations: lyrics.translations,
          showTranslation: lyrics.showTranslation,
          fontSize: widget.fontSize,
          hPad: hPad,
        );
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) => _afterLayout());
        content = LayoutBuilder(
          builder: (context, constraints) {
            _viewportHeight = constraints.maxHeight;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragUpdate: (d) => _scrollBy(d.delta.dy),
              child: Listener(
                onPointerSignal: _onWheel,
                child: _EdgeFade(
                  child: ClipRect(
                    child: Stack(
                      children: [
                        Positioned(
                          top: 0,
                          left: hPad,
                          right: hPad,
                          child: Column(
                            key: _columnKey,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var i = 0; i < doc.lines.length; i++)
                                AnimatedBuilder(
                                  key: _lineKeys[i],
                                  animation: _frame,
                                  builder: (context, child) {
                                    // Whole device pixels, so text doesn't shimmer as it moves
                                    final dpr = MediaQuery.devicePixelRatioOf(
                                      context,
                                    );
                                    final y =
                                        ((_offsetOf(i, DateTime.now()) +
                                                    _userOffset) *
                                                dpr)
                                            .roundToDouble() /
                                        dpr;
                                    return Transform.translate(
                                      offset: Offset(0, y),
                                      child: child,
                                    );
                                  },
                                  child: _buildLine(doc, i, lyrics),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      }
    }

    if (!lyrics.hasLyrics) return content;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _LyricsToolbar(lyrics: lyrics),
        Expanded(child: content),
      ],
    );
  }

  Widget _buildLine(LyricsDocument doc, int i, LyricsState lyrics) {
    final line = doc.lines[i];
    final gap = _gap;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (gap != null && i == _focus)
          ValueListenableBuilder<Duration>(
            valueListenable: _position,
            builder: (_, pos, _) => _InterludeDots(
              progress:
                  ((pos - gap.start).inMilliseconds /
                          (gap.end - gap.start).inMilliseconds)
                      .clamp(0.0, 1.0),
              time: pos,
              size: widget.fontSize * 0.4,
            ),
          ),
        _LyricLineView(
          line: line,
          position: _position,
          isActive: gap == null && i == _current,
          isPast: i < _focus,
          distance: (i - _focus).abs(),
          fontSize: widget.fontSize,
          maxBlur: widget.isFullscreenMode ? 4.0 : 1.6,
          translation: lyrics.showTranslation ? lyrics.translations[i] : null,
          onTap: () {
            _userOffset = 0;
            _userScrolledAt = DateTime.fromMillisecondsSinceEpoch(0);
            ref.read(audioPlayerProvider.notifier).seek(line.startTime);
          },
        ),
      ],
    );
  }
}

class _LyricsToolbar extends ConsumerWidget {
  final LyricsState lyrics;

  const _LyricsToolbar({required this.lyrics});

  void _shareCurrentLine(BuildContext context, WidgetRef ref) {
    final player = ref.read(audioPlayerProvider);
    final track = player.currentTrack;
    final index = lyrics.getActiveLineIndex(player.position);
    if (track == null || index < 0 || index >= lyrics.document.lines.length) {
      return;
    }
    final line = lyrics.document.lines[index].rawText.trim();
    if (line.isEmpty) return;
    final translation = lyrics.showTranslation
        ? lyrics.translations[index]
        : null;
    final artists = artistNamesOf(track, ref.read(artistCreditsProvider));
    final text = [
      '"$line"',
      if (translation != null && translation.trim().isNotEmpty) translation,
      '— $artists · ${track.title}',
      'Kazuro',
    ].join('\n');
    _shareChannel.invokeMethod('text', {
      'text': text,
      'subject': '${track.title} · $artists',
    }).ignore();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 8, 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (lyrics.isTranslating)
            const Padding(
              padding: EdgeInsets.all(10),
              child: SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppConstants.textSecondary,
                ),
              ),
            )
          else
            IconButton(
              tooltip: lyrics.showTranslation
                  ? 'Translation · ${lyricTranslationLanguages[lyrics.translationLanguage] ?? lyrics.translationLanguage}'
                  : 'Translate lyrics',
              icon: Icon(
                LucideIcons.languages,
                size: 19,
                color: lyrics.showTranslation
                    ? AppConstants.textPrimary
                    : AppConstants.textTertiary,
              ),
              onPressed: () async {
                final value = await TranslationLanguageDialog.show(
                  context,
                  selected: lyrics.translationLanguage,
                  showTranslation: lyrics.showTranslation,
                );
                if (!context.mounted || value == null) return;
                final controller = ref.read(lyricsControllerProvider.notifier);
                if (value == '__off__') {
                  await controller.setShowTranslation(false);
                } else {
                  await controller.setTranslationLanguage(value);
                  await controller.setShowTranslation(true);
                }
              },
            ),
          IconButton(
            icon: const Icon(
              LucideIcons.share2,
              size: 18,
              color: AppConstants.textTertiary,
            ),
            tooltip: 'Share current lyric',
            onPressed: () => _shareCurrentLine(context, ref),
          ),
        ],
      ),
    );
  }
}

class _Frame extends ChangeNotifier {
  void tick() => notifyListeners();
}

class _LyricLineView extends StatefulWidget {
  final LyricLine line;
  final ValueNotifier<Duration> position;
  final bool isActive;
  final bool isPast;
  final int distance;
  final double fontSize;
  final double maxBlur;
  final String? translation;
  final VoidCallback onTap;

  const _LyricLineView({
    required this.line,
    required this.position,
    required this.isActive,
    required this.isPast,
    required this.distance,
    required this.fontSize,
    required this.maxBlur,
    required this.translation,
    required this.onTap,
  });

  @override
  State<_LyricLineView> createState() => _LyricLineViewState();
}

class _LyricLineViewState extends State<_LyricLineView> {
  bool _hovered = false;

  Future<void> _showActions() async {
    final text = widget.line.rawText.trim();
    if (text.isEmpty) return;
    HapticFeedback.selectionClick();
    final track = ProviderScope.containerOf(context)
        .read(audioPlayerProvider)
        .currentTrack;
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(LucideIcons.image),
              title: const Text('Share as image'),
              onTap: () {
                Navigator.of(sheet).pop();
                if (track != null) showLyricShare(context, track, text);
              },
            ),
            ListTile(
              leading: const Icon(LucideIcons.copy),
              title: const Text('Copy line'),
              onTap: () {
                Clipboard.setData(ClipboardData(text: text));
                Navigator.of(sheet).pop();
              },
            ),
          ],
        ),
      ),
    );
  }

  TextStyle get _style => TextStyle(
    fontSize: widget.fontSize,
    fontWeight: FontWeight.w800,
    height: 1.28,
    letterSpacing: -0.5,
    color: Colors.white,
  );

  @override
  Widget build(BuildContext context) {
    final focused = widget.isActive || _hovered;
    final opacity = focused
        ? 1.0
        : math.max(0.18, 0.46 - (widget.distance - 1) * 0.07);
    final blur = focused
        ? 0.0
        : math.min(widget.distance * widget.maxBlur / 4, widget.maxBlur);

    final Widget content;
    if (widget.isActive && widget.line.words.isNotEmpty) {
      content = ValueListenableBuilder<Duration>(
        valueListenable: widget.position,
        builder: (_, pos, _) =>
            _ActiveWords(line: widget.line, position: pos, style: _style),
      );
    } else if (widget.line.words.isNotEmpty) {
      // Same word-by-word layout as the active line, so nothing reflows
      content = Wrap(
        spacing: widget.fontSize * 0.26,
        children: [
          for (final w in widget.line.words)
            Text(
              w.text,
              style: _style.copyWith(
                color: Colors.white.withOpacity(widget.isPast ? 0.7 : 0.55),
              ),
            ),
        ],
      );
    } else {
      content = AnimatedDefaultTextStyle(
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        style: _style.copyWith(
          color: widget.isActive
              ? AppConstants.textPrimary
              : Colors.white.withOpacity(widget.isPast ? 0.7 : 0.55),
          shadows: widget.isActive
              ? [
                  Shadow(
                    color: Colors.white.withOpacity(0.35),
                    blurRadius: widget.fontSize * 0.6,
                  ),
                ]
              : const [],
        ),
        child: Text(widget.line.rawText),
      );
    }

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        content,
        if (widget.translation != null &&
            widget.translation!.trim().isNotEmpty) ...[
          SizedBox(height: widget.fontSize * 0.18),
          Text(
            widget.translation!,
            style: TextStyle(
              fontSize: widget.fontSize * 0.62,
              height: 1.35,
              fontWeight: FontWeight.w500,
              color: AppConstants.textSecondary,
            ),
          ),
        ],
      ],
    );

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        onLongPress: _showActions,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          margin: EdgeInsets.symmetric(vertical: widget.fontSize * 0.22),
          padding: EdgeInsets.symmetric(
            horizontal: 12,
            vertical: widget.fontSize * 0.3,
          ),
          decoration: BoxDecoration(
            color: _hovered && !widget.isActive
                ? Colors.white.withOpacity(0.06)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: blur),
            duration: const Duration(milliseconds: 500),
            curve: Curves.easeOutCubic,
            builder: (context, sigma, child) => sigma < 0.15
                ? child!
                : ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                    child: child,
                  ),
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 500),
              curve: Curves.easeOutCubic,
              opacity: opacity,
              child: AnimatedScale(
                duration: const Duration(milliseconds: 600),
                curve: Curves.easeOutCubic,
                scale: widget.isActive ? 1.0 : 0.95,
                alignment: Alignment.centerLeft,
                child: RepaintBoundary(child: body),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The line being sung: words fill with a soft-edged sweep, lift and glow
/// as they are sung; long held words animate letter by letter.
class _ActiveWords extends StatelessWidget {
  final LyricLine line;
  final Duration position;
  final TextStyle style;

  const _ActiveWords({
    required this.line,
    required this.position,
    required this.style,
  });

  @override
  Widget build(BuildContext context) {
    final fontSize = style.fontSize!;
    return Wrap(
      spacing: fontSize * 0.26,
      children: [
        for (var i = 0; i < line.words.length; i++)
          _SmoothWord(
            key: ValueKey(i),
            word: line.words[i],
            position: position,
            style: style,
          ),
      ],
    );
  }
}

/// One word with its highlight eased instead of snapping when the lyrics
/// clock jumps (position updates, seeks, or late line changes).
class _SmoothWord extends StatelessWidget {
  final LyricWord word;
  final Duration position;
  final TextStyle style;

  const _SmoothWord({
    super.key,
    required this.word,
    required this.position,
    required this.style,
  });

  static const _dimAlpha = 0.34;
  static const _smoothDuration = Duration(milliseconds: 80);

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: word.getProgress(position)),
      duration: _smoothDuration,
      curve: Curves.linear,
      builder: (context, p, _) => _painted(p),
    );
  }

  Widget _painted(double p) {
    final fontSize = style.fontSize!;
    final lift = -fontSize * 0.075 * Curves.easeOutCubic.transform(p);
    final held =
        word.duration >= const Duration(milliseconds: 1000) &&
        word.text.length <= 12;

    if (held && p > 0 && p < 1) {
      return Transform.translate(
        offset: Offset(0, lift),
        child: _heldWord(p, fontSize),
      );
    }

    // Glow peaks mid-word and fades as the word completes
    final glow = math.sin(math.pi * p).clamp(0.0, 1.0);
    final shadows = glow > 0.02
        ? [
            Shadow(
              color: Colors.white.withOpacity(0.5 * glow),
              blurRadius: fontSize * 0.5,
            ),
          ]
        : const <Shadow>[];

    final Widget painted;
    if (p >= 1.0) {
      painted = Text(
        word.text,
        style: style.copyWith(color: AppConstants.textPrimary),
      );
    } else if (p <= 0.0) {
      painted = Text(
        word.text,
        style: style.copyWith(color: Colors.white.withOpacity(_dimAlpha)),
      );
    } else {
      const feather = 0.22;
      painted = ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (bounds) => LinearGradient(
          stops: [(p - feather).clamp(0.0, 1.0), (p + feather).clamp(0.0, 1.0)],
          colors: [
            AppConstants.textPrimary,
            Colors.white.withOpacity(_dimAlpha),
          ],
        ).createShader(bounds),
        child: Text(word.text, style: style.copyWith(shadows: shadows)),
      );
    }
    return Transform.translate(offset: Offset(0, lift), child: painted);
  }

  /// Letters light up in turn, each swelling and glowing as it is reached.
  /// An invisible copy of the word sets the size, so the line never reflows.
  Widget _heldWord(double p, double fontSize) {
    final letters = word.text.characters.toList();
    final animated = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var j = 0; j < letters.length; j++)
          Builder(
            builder: (_) {
              final lp = (p * letters.length - j).clamp(0.0, 1.0);
              final pulse = math.sin(math.pi * lp);
              return Transform.translate(
                offset: Offset(0, -fontSize * 0.06 * pulse),
                child: Transform.scale(
                  scale: 1 + 0.1 * pulse,
                  alignment: Alignment.bottomCenter,
                  child: Text(
                    letters[j],
                    style: style.copyWith(
                      color: Color.lerp(
                        Colors.white.withOpacity(_dimAlpha),
                        AppConstants.textPrimary,
                        lp,
                      ),
                      shadows: [
                        Shadow(
                          color: Colors.white.withOpacity(0.65 * pulse),
                          blurRadius: fontSize * 0.55,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Text(word.text, style: style.copyWith(color: Colors.transparent)),
        Positioned(left: 0, bottom: 0, child: animated),
      ],
    );
  }
}

/// Three dots that breathe and fill in sequence over an instrumental gap.
class _InterludeDots extends StatelessWidget {
  final double progress;
  final Duration time;
  final double size;

  const _InterludeDots({
    required this.progress,
    required this.time,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    final breathe =
        1 + 0.12 * math.sin(time.inMilliseconds / 1000 * math.pi * 1.6);
    // Shrink away just before the next line starts
    final exit = Curves.easeIn.transform(
      ((progress - 0.92) / 0.08).clamp(0.0, 1.0),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(16, size * 1.2, 0, size * 1.6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Transform.scale(
          scale: breathe * (1 - exit),
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 3; i++)
                Container(
                  width: size,
                  height: size,
                  margin: EdgeInsets.only(right: size * 0.75),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withOpacity(
                      0.22 + 0.78 * ((progress * 3) - i).clamp(0.0, 1.0),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UnsyncedLyrics extends StatelessWidget {
  final List<LyricLine> lines;
  final Map<int, String> translations;
  final bool showTranslation;
  final double fontSize;
  final double hPad;

  const _UnsyncedLyrics({
    required this.lines,
    required this.translations,
    required this.showTranslation,
    required this.fontSize,
    required this.hPad,
  });

  @override
  Widget build(BuildContext context) {
    return _EdgeFade(
      child: ListView(
        padding: EdgeInsets.fromLTRB(hPad + 12, 28, hPad, 48),
        children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 18),
            child: Text(
              "These lyrics aren't time-synced",
              style: TextStyle(
                fontSize: AppFont.small,
                color: AppConstants.textTertiary,
              ),
            ),
          ),
          for (var i = 0; i < lines.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    lines[i].rawText,
                    style: TextStyle(
                      fontSize: fontSize * 0.8,
                      fontWeight: FontWeight.w700,
                      height: 1.35,
                      color: Colors.white.withOpacity(0.78),
                    ),
                  ),
                  if (showTranslation &&
                      (translations[i] ?? '').trim().isNotEmpty)
                    Text(
                      translations[i]!,
                      style: TextStyle(
                        fontSize: fontSize * 0.55,
                        height: 1.35,
                        color: AppConstants.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Fades content out at the top and bottom edges.
class _EdgeFade extends StatelessWidget {
  final Widget child;

  const _EdgeFade({required this.child});

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0.0, 0.1, 0.85, 1.0],
        colors: [
          Colors.transparent,
          Colors.black,
          Colors.black,
          Colors.transparent,
        ],
      ).createShader(bounds),
      child: child,
    );
  }
}
