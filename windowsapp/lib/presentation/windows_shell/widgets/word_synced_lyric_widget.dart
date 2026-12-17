import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/appearance_controller.dart';
import 'package:ascent_core/application/lyrics_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/theme/dynamic_theme_provider.dart';
import 'package:ascent_core/presentation/translation_language_dialog.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/domain/models/lyric_models.dart';
import 'package:ascent_core/application/artist_credits.dart';

import 'lyric_share_dialog.dart';
import 'lyrics_clock.dart';
import 'track_context_menu.dart';

/// Gaps at least this long between lines get an animated "• • •" interlude.
const _interludeThreshold = Duration(seconds: 4);

/// How long one line takes to glide into place, and the extra delay per line
/// below the focused one (which gives the scroll its gentle wave).
const _scrollDuration = Duration(milliseconds: 760);
const _staggerPerLine = Duration(milliseconds: 26);
const _maxStagger = Duration(milliseconds: 180);

/// Smooth ease-out with no overshoot, so lines settle without bouncing.
const _scrollCurve = Cubic(0.22, 1.0, 0.36, 1.0);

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
  final LyricsClock _clock = LyricsClock();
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
    _clock.reset(player.position, DateTime.now(), playing: player.isPlaying);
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
    var frame = now.difference(_lastTickAt);
    _lastTickAt = now;
    // After the ticker was stopped, don't count the idle time as one frame
    if (frame > const Duration(milliseconds: 100)) {
      frame = const Duration(milliseconds: 100);
    }
    // The clock runs smoothly between the player's position reports and
    // steers gently toward them (see LyricsClock). This deliberately ignores
    // the buffering flag: the player can leave it on while audio plays.
    if (player.position > Duration.zero || _clock.value > Duration.zero) {
      _position.value = _clock.tick(now, frame, speed: player.speed);
    }
    _updateDerived();

    // Ease back to the current line a few seconds after manual scrolling
    if (_userOffset != 0 &&
        now.difference(_userScrolledAt) > const Duration(seconds: 3)) {
      _retarget(_target, keepUserOffset: false);
    }
    if (_isAnimating(now)) _frame.tick();

    // Nothing moving: stop asking for frames. A running ticker redraws the
    // window every refresh (144 times a second) even when paused, and that
    // nonstop light GPU load is what set off AMD driver timeouts.
    final live = player.isPlaying;
    if (!live && !_isAnimating(now) && _userOffset == 0) _ticker.stop();
  }

  /// Restarts frame updates after something changed.
  void _wake() {
    if (!_ticker.isActive) _ticker.start();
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
    _wake();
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
      _retarget(target, layoutShift: layoutShift);
    }
  }

  void _onWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || _lineTops.isEmpty) return;
    final maxUp = _target + _lineTops.last;
    setState(() {
      _userOffset = (_userOffset - event.scrollDelta.dy).clamp(
        -maxUp,
        _viewportHeight * 0.5 - _target,
      );
      _userScrolledAt = DateTime.now();
    });
    _frame.tick();
    _wake();
  }

  @override
  Widget build(BuildContext context) {
    final lyrics = ref.watch(lyricsControllerProvider);
    final hasTrack = ref.watch(audioPlayerProvider.select((p) => p.hasTrack));
    final accent = ref.watch(dynamicThemeProvider.select((t) => t.accentColor));
    final reduceMotion = ref.watch(
      appearanceSettingsProvider.select((s) => s.reduceMotion),
    );

    ref.listen<AudioPlayerState>(audioPlayerProvider, (previous, next) {
      if (previous?.position == next.position &&
          previous?.isPlaying == next.isPlaying &&
          previous?.isBuffering == next.isBuffering) {
        return;
      }
      final jumped =
          (next.position - _clock.value).inMilliseconds.abs() > 1500;
      _clock.report(next.position, DateTime.now(), playing: next.isPlaying);
      _position.value = _clock.value;
      _wake();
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
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _updateDerived();
      });
      _wake();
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
            return Listener(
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
                                child: _buildLine(
                                  doc,
                                  i,
                                  lyrics,
                                  accent,
                                  reduceMotion,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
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

  Widget _buildLine(
    LyricsDocument doc,
    int i,
    LyricsState lyrics,
    Color accent,
    bool reduceMotion,
  ) {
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
          accent: accent,
          reduceMotion: reduceMotion,
          // No blur on Windows: blurring many moving lines every frame is the
          // heaviest GPU work in the app and hung AMD drivers. Lines still
          // fade and shrink with distance.
          maxBlur: 0,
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

  void _copyCurrentLine(BuildContext context, WidgetRef ref) {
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
    final text = [
      '"$line"',
      if (translation != null && translation.trim().isNotEmpty) translation,
      '— ${artistNamesOf(track, ref.read(artistCreditsProvider))} · ${track.title}',
      'Kazuro',
    ].join('\n');
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Lyric copied'),
          duration: Duration(seconds: 2),
        ),
      );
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
                size: 17,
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
              LucideIcons.copy,
              size: 16,
              color: AppConstants.textTertiary,
            ),
            tooltip: 'Copy current lyric',
            onPressed: () => _copyCurrentLine(context, ref),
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
  final Color accent;
  final bool reduceMotion;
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
    required this.accent,
    required this.reduceMotion,
    required this.maxBlur,
    required this.translation,
    required this.onTap,
  });

  @override
  State<_LyricLineView> createState() => _LyricLineViewState();
}

class _LyricLineViewState extends State<_LyricLineView> {
  bool _hovered = false;

  /// The blur wrapper is added and removed as a line gains or loses focus.
  /// This key moves the body along instead of rebuilding it, which restarted
  /// its animations and made the current line flash.
  final GlobalKey _bodyKey = GlobalKey();

  Future<void> _showMenu(Offset at) async {
    final text = widget.line.rawText.trim();
    if (text.isEmpty) return;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, at.dy),
      items: const [
        PopupMenuItem(
          value: 'image',
          height: 36,
          child: Text('Share as image…'),
        ),
        PopupMenuItem(value: 'copy', height: 36, child: Text('Copy line')),
      ],
    );
    if (!mounted || choice == null) return;
    final track = ProviderScope.containerOf(context)
        .read(audioPlayerProvider)
        .currentTrack;
    if (choice == 'copy') {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) showToast(context, 'Line copied');
    } else if (track != null) {
      await LyricShareDialog.show(context, track, text);
    }
  }

  static const _upcomingAlpha = 0.55;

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
      // Unsung words start at the brightness they had before the line
      // became current and dim to the karaoke base over the focus fade.
      content = TweenAnimationBuilder<double>(
        tween: Tween(begin: _upcomingAlpha, end: _SmoothWord.baseDimAlpha),
        duration: widget.reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 500),
        curve: Curves.easeOutCubic,
        builder: (_, dim, _) => ValueListenableBuilder<Duration>(
          valueListenable: widget.position,
          builder: (_, pos, _) => _ActiveWords(
            line: widget.line,
            position: pos,
            dimAlpha: dim,
            style: _style,
            accent: widget.accent,
            reduceMotion: widget.reduceMotion,
          ),
        ),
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
                color: Colors.white.withOpacity(
                  widget.isPast ? 0.7 : _upcomingAlpha,
                ),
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
        onSecondaryTapUp: (d) => _showMenu(d.globalPosition),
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
                child: RepaintBoundary(key: _bodyKey, child: body),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The line being sung: every word keeps a stable dim base while an
/// album-tinted fill and soft light edge travel across it.
class _ActiveWords extends StatelessWidget {
  final LyricLine line;
  final Duration position;
  final double dimAlpha;
  final TextStyle style;
  final Color accent;
  final bool reduceMotion;

  const _ActiveWords({
    required this.line,
    required this.position,
    required this.dimAlpha,
    required this.style,
    required this.accent,
    required this.reduceMotion,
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
            progress: line.words[i].getProgress(position),
            dimAlpha: dimAlpha,
            style: style,
            accent: accent,
            reduceMotion: reduceMotion,
          ),
      ],
    );
  }
}

/// One word with its karaoke fill at [progress] (0..1). The lyrics clock is
/// already smooth, so this paints it directly: an extra easing step here
/// lagged behind the song and restarted from empty whenever it was rebuilt.
class _SmoothWord extends StatelessWidget {
  final LyricWord word;
  final double progress;
  final double dimAlpha;
  final TextStyle style;
  final Color accent;
  final bool reduceMotion;

  const _SmoothWord({
    super.key,
    required this.word,
    required this.progress,
    required this.dimAlpha,
    required this.style,
    required this.accent,
    required this.reduceMotion,
  });

  /// Brightness of words not yet sung on the current line.
  static const baseDimAlpha = 0.34;

  @override
  Widget build(BuildContext context) => _painted(progress);

  Widget _painted(double p) {
    final fontSize = style.fontSize!;
    final pulse = math.sin(math.pi * p);
    final lift = reduceMotion ? 0.0 : -fontSize * 0.12 * pulse;
    final drift = reduceMotion
        ? 0.0
        : fontSize * 0.018 * math.sin(math.pi * 2 * p);

    // No blurred glow or offscreen masks here: this repaints every frame,
    // and that per-frame GPU work is what hung AMD drivers.
    final Widget painted;
    if (p >= 1.0) {
      painted = Text(word.text, style: style.copyWith(color: accent));
    } else if (p <= 0.0) {
      painted = Text(
        word.text,
        style: style.copyWith(color: Colors.white.withOpacity(dimAlpha)),
      );
    } else {
      final lightEnvelope = Curves.easeInOutCubic.transform(
        math.min(p / 0.18, (1 - p) / 0.22).clamp(0.0, 1.0).toDouble(),
      );
      // Keep the dim word painted underneath while revealing the bright copy.
      // Unlike a per-frame foreground shader, this cannot briefly drop the
      // whole word on the Windows compositor.
      painted = Stack(
        children: [
          Text(
            word.text,
            style: style.copyWith(color: Colors.white.withOpacity(dimAlpha)),
          ),
          ClipRect(
            child: Align(
              alignment: Alignment.centerLeft,
              widthFactor: p,
              child: Text(word.text, style: style.copyWith(color: accent)),
            ),
          ),
          if (!reduceMotion)
            ClipRect(
              clipper: _WordLightClipper(
                progress: p,
                widthFraction: 0.28,
                maxWidth: 28,
                lagFraction: 0.035,
              ),
              child: Text(
                word.text,
                style: style.copyWith(
                  color: Color.lerp(
                    accent,
                    Colors.white,
                    0.3,
                  )!.withOpacity(0.36 * lightEnvelope),
                ),
              ),
            ),
          if (!reduceMotion)
            ClipRect(
              clipper: _WordLightClipper(
                progress: p,
                widthFraction: 0.1,
                maxWidth: 9,
              ),
              child: Text(
                word.text,
                style: style.copyWith(
                  color: Color.lerp(
                    accent,
                    Colors.white,
                    0.78,
                  )!.withOpacity(0.62 * lightEnvelope),
                ),
              ),
            ),
        ],
      );
    }
    return Transform.translate(offset: Offset(drift, lift), child: painted);
  }
}

/// One band in the layered light that rides the karaoke fill edge.
class _WordLightClipper extends CustomClipper<Rect> {
  final double progress;
  final double widthFraction;
  final double maxWidth;
  final double lagFraction;

  const _WordLightClipper({
    required this.progress,
    required this.widthFraction,
    required this.maxWidth,
    this.lagFraction = 0,
  });

  @override
  Rect getClip(Size size) {
    final end = math.max(0.0, size.width * (progress - lagFraction));
    final width = math.min(size.width * widthFraction, maxWidth);
    return Rect.fromLTRB(math.max(0, end - width), 0, end, size.height);
  }

  @override
  bool shouldReclip(_WordLightClipper oldClipper) =>
      oldClipper.progress != progress ||
      oldClipper.widthFraction != widthFraction ||
      oldClipper.maxWidth != maxWidth ||
      oldClipper.lagFraction != lagFraction;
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
