import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../application/appearance_controller.dart';
import '../application/artist_controller.dart';
import '../core/constants/app_constants.dart';
import '../core/theme/dynamic_theme_provider.dart';
import '../domain/models/artist_profile.dart';
import 'ui.dart';

final _expandedMusicMapProvider = FutureProvider.autoDispose
    .family<List<_MapArtist>, ArtistProfile>((ref, profile) async {
      final direct = _directConnections(profile);
      final service = ref.read(artistProfileServiceProvider);
      final branches = await Future.wait([
        for (final artist in profile.related.take(5))
          service
              .loadRelatedArtists(artist.deezerId, limit: 8)
              .catchError((_) => const <ArtistSummary>[]),
      ]);
      final seen = {
        profile.name.toLowerCase(),
        for (final artist in direct) artist.name.toLowerCase(),
      };
      final discoveries = <_MapArtist>[];
      for (var branch = 0; branch < branches.length; branch++) {
        final via = profile.related[branch];
        for (final artist in branches[branch]) {
          if (!seen.add(artist.name.toLowerCase())) continue;
          discoveries.add(
            _MapArtist(
              deezerId: artist.deezerId,
              name: artist.name,
              pictureUrl: artist.pictureUrl,
              fans: artist.fans,
              kind: _ConnectionKind.discovery,
              via: via.name,
            ),
          );
          if (discoveries.length == 12) break;
        }
        if (discoveries.length == 12) break;
      }
      return [...direct, ...discoveries];
    });

/// An explorable constellation of an artist's closest musical connections.
class MusicMap extends ConsumerStatefulWidget {
  final ArtistProfile profile;
  final ValueChanged<ArtistRef> onArtistTap;
  final EdgeInsets margin;

  const MusicMap({
    super.key,
    required this.profile,
    required this.onArtistTap,
    this.margin = EdgeInsets.zero,
  });

  @override
  ConsumerState<MusicMap> createState() => _MusicMapState();
}

class _MusicMapState extends ConsumerState<MusicMap> {
  String? _selectedName;

  @override
  Widget build(BuildContext context) {
    final expanded = ref.watch(_expandedMusicMapProvider(widget.profile));
    final artists = expanded.valueOrNull ?? _directConnections(widget.profile);
    if (artists.isEmpty) return const SizedBox.shrink();
    final pictureColors = widget.profile.pictureUrl == null
        ? null
        : ref.watch(coverColorsProvider(widget.profile.pictureUrl!)).value;
    final accent =
        pictureColors?.accentColor ??
        ref.watch(dynamicThemeProvider.select((theme) => theme.accentColor)) ??
        AppConstants.defaultAccent;
    final reduceMotion = ref.watch(
      appearanceSettingsProvider.select((settings) => settings.reduceMotion),
    );

    return Padding(
      padding: widget.margin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Music map', style: AppText.sectionTitle),
                    SizedBox(height: 4),
                    Text(
                      'Select a connection to see why it belongs.',
                      style: AppText.meta,
                    ),
                  ],
                ),
              ),
              AnimatedSwitcher(
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                child: expanded.isLoading
                    ? const _MapStatus(key: ValueKey('loading'), loading: true)
                    : _MapStatus(
                        key: const ValueKey('ready'),
                        count: artists.length,
                      ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 760;
              final visible = _visibleConnections(artists, compact: !wide);
              final selected = visible.firstWhere(
                (artist) => artist.name == _selectedName,
                orElse: () => visible.first,
              );
              return AppearanceSurface(
                color: AppConstants.surface,
                border: Border.all(color: AppConstants.border),
                blurEnabled: false,
                child: wide
                    ? SizedBox(
                        height: 520,
                        child: Row(
                          children: [
                            Expanded(
                              child: _Constellation(
                                root: widget.profile,
                                artists: visible,
                                selected: selected,
                                accent: accent,
                                compact: false,
                                reduceMotion: reduceMotion,
                                onSelect: _select,
                              ),
                            ),
                            Container(width: 1, color: AppConstants.border),
                            SizedBox(
                              width: 286,
                              child: _ConnectionDetails(
                                root: widget.profile,
                                artist: selected,
                                accent: accent,
                                compact: false,
                                reduceMotion: reduceMotion,
                                onExplore: widget.onArtistTap,
                              ),
                            ),
                          ],
                        ),
                      )
                    : Column(
                        children: [
                          SizedBox(
                            height: 470,
                            child: _Constellation(
                              root: widget.profile,
                              artists: visible,
                              selected: selected,
                              accent: accent,
                              compact: true,
                              reduceMotion: reduceMotion,
                              onSelect: _select,
                            ),
                          ),
                          Container(height: 1, color: AppConstants.border),
                          _ConnectionDetails(
                            root: widget.profile,
                            artist: selected,
                            accent: accent,
                            compact: true,
                            reduceMotion: reduceMotion,
                            onExplore: widget.onArtistTap,
                          ),
                        ],
                      ),
              );
            },
          ),
        ],
      ),
    );
  }

  void _select(_MapArtist artist) {
    setState(() => _selectedName = artist.name);
  }
}

class _MapStatus extends StatelessWidget {
  final int? count;
  final bool loading;

  const _MapStatus({super.key, this.count, this.loading = false});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (loading)
          const SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(strokeWidth: 1.5),
          )
        else
          const Icon(
            LucideIcons.network,
            size: 14,
            color: AppConstants.textTertiary,
          ),
        const SizedBox(width: 6),
        Text(
          loading ? 'Finding more' : '$count connections',
          style: const TextStyle(
            fontSize: AppFont.small,
            color: AppConstants.textTertiary,
          ),
        ),
      ],
    );
  }
}

class _Constellation extends StatelessWidget {
  final ArtistProfile root;
  final List<_MapArtist> artists;
  final _MapArtist selected;
  final Color accent;
  final bool compact;
  final bool reduceMotion;
  final ValueChanged<_MapArtist> onSelect;

  const _Constellation({
    required this.root,
    required this.artists,
    required this.selected,
    required this.accent,
    required this.compact,
    required this.reduceMotion,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final center = Offset(size.width / 2, size.height / 2);
        final nodeWidth = compact ? 78.0 : 96.0;
        final nodeHeight = compact ? 90.0 : 98.0;
        final innerCount = math.min(compact ? 5 : 6, artists.length);
        final outerRadiusX = math.max(
          0.0,
          math.min(size.width * 0.43, (size.width - nodeWidth) / 2 - 6),
        );
        final points = <Offset>[
          ..._ring(
            center: center,
            count: innerCount,
            radiusX: compact ? size.width * 0.28 : size.width * 0.25,
            radiusY: compact ? 112 : 136,
            angleOffset: -math.pi / 2,
          ),
          ..._ring(
            center: center,
            count: artists.length - innerCount,
            radiusX: outerRadiusX,
            radiusY: compact ? 184 : 222,
            angleOffset: -math.pi / 2 + math.pi / 5,
          ),
        ];

        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    radius: 0.72,
                    colors: [accent.withOpacity(0.18), Colors.transparent],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: CustomPaint(
                painter: _ConnectionPainter(
                  center: center,
                  points: points,
                  artists: artists,
                  selected: selected,
                  accent: accent,
                ),
              ),
            ),
            for (var i = 0; i < artists.length; i++)
              Positioned(
                left: points[i].dx - nodeWidth / 2,
                top: points[i].dy - nodeHeight / 2,
                width: nodeWidth,
                height: nodeHeight,
                child: _ArtistNode(
                  artist: artists[i],
                  accent: accent,
                  selected: artists[i].name == selected.name,
                  compact: compact,
                  reduceMotion: reduceMotion,
                  onTap: () => onSelect(artists[i]),
                ),
              ),
            Positioned(
              left: center.dx - (compact ? 48 : 62),
              top: center.dy - (compact ? 56 : 68),
              width: compact ? 96 : 124,
              height: compact ? 112 : 136,
              child: _RootNode(profile: root, accent: accent, compact: compact),
            ),
          ],
        );
      },
    );
  }
}

List<Offset> _ring({
  required Offset center,
  required int count,
  required double radiusX,
  required double radiusY,
  required double angleOffset,
}) => [
  for (var i = 0; i < count; i++)
    Offset(
      center.dx + math.cos(angleOffset + math.pi * 2 * i / count) * radiusX,
      center.dy + math.sin(angleOffset + math.pi * 2 * i / count) * radiusY,
    ),
];

class _RootNode extends StatelessWidget {
  final ArtistProfile profile;
  final Color accent;
  final bool compact;

  const _RootNode({
    required this.profile,
    required this.accent,
    required this.compact,
  });

  @override
  Widget build(BuildContext context) {
    final imageSize = compact ? 76.0 : 98.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: accent.withOpacity(0.9), width: 2),
            boxShadow: [
              BoxShadow(
                color: accent.withOpacity(0.25),
                blurRadius: 28,
                offset: const Offset(0, 9),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: _ArtistImage(
              name: profile.name,
              url: profile.pictureUrl,
              size: imageSize,
            ),
          ),
        ),
        const SizedBox(height: 7),
        Text(
          profile.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: AppFont.body,
            fontWeight: FontWeight.w800,
            color: AppConstants.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _ArtistNode extends StatelessWidget {
  final _MapArtist artist;
  final Color accent;
  final bool selected;
  final bool compact;
  final bool reduceMotion;
  final VoidCallback onTap;

  const _ArtistNode({
    required this.artist,
    required this.accent,
    required this.selected,
    required this.compact,
    required this.reduceMotion,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return Pressable(
      label: 'Show connection to ${artist.name}',
      radius: BorderRadius.circular(12),
      onPressed: onTap,
      builder: (context, hovered) => AnimatedScale(
        scale: selected ? 1.1 : (hovered ? 1.05 : 1),
        duration: duration,
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: selected || hovered ? 1 : 0.78,
          duration: duration,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected
                        ? accent
                        : _kindColor(artist.kind).withOpacity(0.55),
                    width: selected ? 2 : 1,
                  ),
                  boxShadow: selected
                      ? [
                          BoxShadow(
                            color: accent.withOpacity(0.2),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ]
                      : null,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: _ArtistImage(
                    name: artist.name,
                    url: artist.pictureUrl,
                    size: compact ? 42 : 52,
                  ),
                ),
              ),
              const SizedBox(height: 5),
              Text(
                artist.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: AppFont.small,
                  fontWeight: FontWeight.w700,
                  color: AppConstants.textPrimary,
                ),
              ),
              Text(
                artist.shortLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppFont.micro,
                  fontWeight: FontWeight.w600,
                  color: _kindColor(artist.kind),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ConnectionDetails extends ConsumerWidget {
  final ArtistProfile root;
  final _MapArtist artist;
  final Color accent;
  final bool compact;
  final bool reduceMotion;
  final ValueChanged<ArtistRef> onExplore;

  const _ConnectionDetails({
    required this.root,
    required this.artist,
    required this.accent,
    required this.compact,
    required this.reduceMotion,
    required this.onExplore,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rootDetails = ref
        .watch(
          artistDetailsProvider((deezerId: root.deezerId, name: root.name)),
        )
        .valueOrNull;
    final artistDetails = artist.deezerId == null
        ? null
        : ref
              .watch(
                artistDetailsProvider((
                  deezerId: artist.deezerId!,
                  name: artist.name,
                )),
              )
              .valueOrNull;
    final sharedGenres = <String>[
      for (final genre in rootDetails?.genres ?? const <String>[])
        if ((artistDetails?.genres ?? const <String>[]).any(
          (other) => other.toLowerCase() == genre.toLowerCase(),
        ))
          genre,
    ];
    final facts = <String>[
      if (sharedGenres.isNotEmpty) 'Both: ${sharedGenres.take(2).join(' · ')}',
      if (rootDetails?.area != null && rootDetails!.area == artistDetails?.area)
        'Both from ${rootDetails.area}',
      if (artistDetails?.area != null &&
          rootDetails?.area != artistDetails!.area)
        artistDetails.area!,
      if (artist.fans != null && artist.fans! > 0)
        '${_compactNumber(artist.fans!)} fans',
    ];

    return AnimatedSize(
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      child: Padding(
        padding: EdgeInsets.all(compact ? 20 : 24),
        child: Column(
          mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _ArtistImage(
                  name: artist.name,
                  url: artist.pictureUrl,
                  size: compact ? 54 : 64,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        artist.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: AppFont.heading,
                          fontWeight: FontWeight.w800,
                          color: AppConstants.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        artist.longLabel,
                        style: TextStyle(
                          fontSize: AppFont.caption,
                          fontWeight: FontWeight.w700,
                          color: _kindColor(artist.kind),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text(artist.explanation(root.name), style: AppText.meta),
            if (facts.isNotEmpty) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [for (final fact in facts) _FactChip(fact)],
              ),
            ],
            if (!compact) const Spacer() else const SizedBox(height: 20),
            PillButton(
              label: 'Open artist',
              icon: LucideIcons.arrowRight,
              primary: true,
              color: accent,
              onPressed: () =>
                  onExplore((deezerId: artist.deezerId, name: artist.name)),
            ),
          ],
        ),
      ),
    );
  }
}

class _FactChip extends StatelessWidget {
  final String text;

  const _FactChip(this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.055),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: AppFont.small,
          color: AppConstants.textSecondary,
        ),
      ),
    );
  }
}

class _ArtistImage extends StatelessWidget {
  final String name;
  final String? url;
  final double size;

  const _ArtistImage({
    required this.name,
    required this.url,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    final fallback = ColoredBox(
      color: AppConstants.surfaceRaised,
      child: Center(
        child: Text(
          name.isEmpty ? '?' : name.characters.first.toUpperCase(),
          style: TextStyle(
            fontSize: size * 0.32,
            fontWeight: FontWeight.w800,
            color: AppConstants.textSecondary,
          ),
        ),
      ),
    );
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: url == null
            ? fallback
            : CachedNetworkImage(
                imageUrl: url!,
                fit: BoxFit.cover,
                errorWidget: (_, _, _) => fallback,
              ),
      ),
    );
  }
}

class _ConnectionPainter extends CustomPainter {
  final Offset center;
  final List<Offset> points;
  final List<_MapArtist> artists;
  final _MapArtist selected;
  final Color accent;

  const _ConnectionPainter({
    required this.center,
    required this.points,
    required this.artists,
    required this.selected,
    required this.accent,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final orbit = Paint()
      ..color = Colors.white.withOpacity(0.05)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawOval(
      Rect.fromCenter(
        center: center,
        width: size.width * 0.52,
        height: size.height * 0.54,
      ),
      orbit,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: center,
        width: size.width * 0.86,
        height: size.height * 0.86,
      ),
      orbit,
    );
    for (var i = 0; i < points.length; i++) {
      final isSelected = artists[i].name == selected.name;
      final line = Paint()
        ..color = isSelected
            ? accent.withOpacity(0.8)
            : _kindColor(artists[i].kind).withOpacity(0.2)
        ..strokeWidth = isSelected ? 2.2 : 1;
      canvas.drawLine(center, points[i], line);
      canvas.drawCircle(points[i], isSelected ? 3 : 2, line);
    }
  }

  @override
  bool shouldRepaint(_ConnectionPainter oldDelegate) =>
      oldDelegate.center != center ||
      oldDelegate.points != points ||
      oldDelegate.selected.name != selected.name ||
      oldDelegate.accent != accent;
}

enum _ConnectionKind { collaborator, similar, discovery }

class _MapArtist {
  final int? deezerId;
  final String name;
  final String? pictureUrl;
  final int? fans;
  final _ConnectionKind kind;
  final List<String> tracks;
  final String? via;

  const _MapArtist({
    required this.deezerId,
    required this.name,
    required this.pictureUrl,
    required this.kind,
    this.fans,
    this.tracks = const [],
    this.via,
  });

  String get shortLabel => switch (kind) {
    _ConnectionKind.collaborator => 'COLLAB',
    _ConnectionKind.similar => 'DIRECT',
    _ConnectionKind.discovery => '2ND RING',
  };

  String get longLabel => switch (kind) {
    _ConnectionKind.collaborator => 'Direct collaborator',
    _ConnectionKind.similar => 'Similar artist',
    _ConnectionKind.discovery => 'Second-ring discovery',
  };

  String explanation(String rootName) => switch (kind) {
    _ConnectionKind.collaborator =>
      tracks.length == 1
          ? 'Appears with $rootName on “${tracks.first}”.'
          : 'Appears with $rootName on ${tracks.length} top tracks, including “${tracks.first}”.',
    _ConnectionKind.similar =>
      'A direct catalog neighbor of $rootName, based on artist similarity.',
    _ConnectionKind.discovery =>
      'Connected through $via — one step beyond $rootName’s closest circle.',
  };
}

List<_MapArtist> _directConnections(ArtistProfile profile) {
  final collaborations = <String, List<String>>{};
  final displayNames = <String, String>{};
  for (final track in profile.topTracks) {
    final names = track.artist.split(
      RegExp(r',| feat\.? | ft\.? ', caseSensitive: false),
    );
    for (final raw in names.skip(1)) {
      final name = raw.trim();
      if (name.isEmpty) continue;
      final key = name.toLowerCase();
      displayNames[key] = name;
      (collaborations[key] ??= []).add(track.title);
    }
  }

  final result = <_MapArtist>[];
  final seen = <String>{profile.name.toLowerCase()};
  for (final artist in profile.related) {
    final key = artist.name.toLowerCase();
    if (!seen.add(key)) continue;
    final tracks = collaborations.remove(key) ?? const <String>[];
    result.add(
      _MapArtist(
        deezerId: artist.deezerId,
        name: artist.name,
        pictureUrl: artist.pictureUrl,
        fans: artist.fans,
        kind: tracks.isEmpty
            ? _ConnectionKind.similar
            : _ConnectionKind.collaborator,
        tracks: tracks,
      ),
    );
  }
  for (final entry in collaborations.entries) {
    if (!seen.add(entry.key)) continue;
    result.insert(
      0,
      _MapArtist(
        deezerId: null,
        name: displayNames[entry.key]!,
        pictureUrl: null,
        kind: _ConnectionKind.collaborator,
        tracks: entry.value,
      ),
    );
  }
  result.sort((a, b) => a.kind.index.compareTo(b.kind.index));
  return result;
}

List<_MapArtist> _visibleConnections(
  List<_MapArtist> artists, {
  required bool compact,
}) {
  final limit = compact ? 10 : 14;
  final discoveries = artists
      .where((artist) => artist.kind == _ConnectionKind.discovery)
      .toList();
  final direct = artists
      .where((artist) => artist.kind != _ConnectionKind.discovery)
      .toList();
  final directLimit = compact ? 6 : 9;
  final visible = <_MapArtist>[
    ...direct.take(directLimit),
    ...discoveries.take(limit - math.min(direct.length, directLimit)),
  ];
  if (visible.length < limit) {
    visible.addAll(direct.skip(directLimit).take(limit - visible.length));
  }
  return visible;
}

Color _kindColor(_ConnectionKind kind) => switch (kind) {
  _ConnectionKind.collaborator => AppConstants.info,
  _ConnectionKind.similar => AppConstants.textSecondary,
  _ConnectionKind.discovery => AppConstants.violet,
};

String _compactNumber(int value) {
  if (value >= 1000000) return '${(value / 1000000).toStringAsFixed(1)}M';
  if (value >= 1000) return '${(value / 1000).toStringAsFixed(1)}K';
  return '$value';
}
