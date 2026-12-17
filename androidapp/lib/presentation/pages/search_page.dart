import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/application/lyrics_search_controller.dart';
import 'package:ascent_core/application/song_link_handler.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/theme/dynamic_theme_provider.dart';
import 'package:ascent_core/presentation/kazuro_ui.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/core/utils/share_links.dart';
import 'package:ascent_core/domain/models/music_track.dart';

import '../widgets/track_tile.dart';
import 'artist_page.dart';
import '../shell_state.dart';
import 'taste_lab_page.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  late final TextEditingController _ctrl = TextEditingController(
    text: ref.read(libraryControllerProvider).searchQuery,
  );
  String? _lastLyricsQuery;
  List<MusicTrack> _libraryTracks = const [];

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    // A pasted song link plays the song instead of searching
    if (parseSongLink(value) != null || parsePlaylistLink(value) != null) {
      ref.read(songLinkHandlerProvider).open(value);
      _ctrl.clear();
      FocusScope.of(context).unfocus();
      return;
    }
    setState(() {});
    ref.read(libraryControllerProvider.notifier).performSearch(value);
  }

  List<MusicTrack> _libraryForLyrics(LibraryState library) {
    final unique = <String, MusicTrack>{};
    void add(Iterable<MusicTrack> tracks) {
      for (final track in tracks) {
        if (library.isTrackHidden(track)) continue;
        unique.putIfAbsent(track.id, () => track);
      }
    }

    add(library.likedTracks);
    for (final playlist in library.playlists) {
      add(playlist.tracks);
    }
    add(library.recentlyPlayed);
    add(library.localTracks);
    add(library.trendingAudius);
    add(library.deezerCharts);
    add(library.searchResults);
    return unique.values.toList();
  }

  void _searchLyrics(String query, List<MusicTrack> tracks) {
    _lastLyricsQuery = query;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(lyricsSearchProvider.notifier).search(query, library: tracks);
    });
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryControllerProvider);
    final lyricsMode = ref.watch(lyricsSearchModeProvider);
    final lyrics = ref.watch(lyricsSearchProvider);
    _libraryTracks = _libraryForLyrics(library);
    if (lyricsMode && _lastLyricsQuery != library.searchQuery) {
      _searchLyrics(library.searchQuery, _libraryTracks);
    }

    // Searches started elsewhere ("Go to artist") show up in the field
    ref.listen<String>(libraryControllerProvider.select((s) => s.searchQuery), (
      _,
      query,
    ) {
      if (query != _ctrl.text.trim()) setState(() => _ctrl.text = query);
    });

    final Widget body;
    if (lyricsMode) {
      body = _lyricsBody(library, lyrics);
    } else if (library.searchQuery.isEmpty) {
      body = _ExploreBody(
        onGenre: (name) {
          _ctrl.text = name;
          _onChanged(name);
        },
      );
    } else if (library.isLoadingSearch && library.searchResults.isEmpty) {
      body = const SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        child: SkeletonRows(count: 10, artSize: 50),
      );
    } else if (library.searchResults.isEmpty) {
      body = EmptyState(
        icon: LucideIcons.searchX,
        title: 'No results for "${library.searchQuery}"',
        message: 'Check the spelling or try different words.',
      );
    } else {
      body = AnimatedOpacity(
        opacity: library.isLoadingSearch ? 0.5 : 1,
        duration: const Duration(milliseconds: 150),
        child: ListView.builder(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.only(bottom: bottomInset(context)),
          itemCount: library.searchResults.length + 1,
          itemBuilder: (_, i) => i == 0
              ? ArtistSearchCard(query: library.searchQuery)
              : TrackTile(
                  track: library.searchResults[i - 1],
                  queue: library.searchResults,
                ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            MediaQuery.paddingOf(context).top + 12,
            20,
            14,
          ),
          child: const Text('Explore', style: AppText.pageTitle),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: TextField(
            controller: _ctrl,
            onChanged: _onChanged,
            textInputAction: TextInputAction.search,
            style: const TextStyle(
              fontSize: AppFont.title,
              color: AppConstants.textPrimary,
            ),
            decoration: InputDecoration(
              hintText: lyricsMode ? 'Type a lyric…' : 'Songs or artists',
              hintStyle: const TextStyle(color: AppConstants.textTertiary),
              prefixIcon: Icon(
                lyricsMode ? LucideIcons.textSearch : LucideIcons.search,
                size: 20,
                color: AppConstants.textTertiary,
              ),
              suffixIcon: _ctrl.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(
                        LucideIcons.x,
                        size: 18,
                        color: AppConstants.textTertiary,
                      ),
                      tooltip: 'Clear',
                      onPressed: () {
                        _ctrl.clear();
                        _onChanged('');
                      },
                    ),
              filled: true,
              fillColor: AppConstants.glass,
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide: const BorderSide(color: AppConstants.glassBorder),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide: const BorderSide(color: AppConstants.glassBorder),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide: const BorderSide(
                  color: AppConstants.glassHighlight,
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Row(
            children: [
              PillTabs<bool>(
                compact: true,
                tabs: const [
                  PillTab(false, 'Songs', icon: LucideIcons.music),
                  PillTab(true, 'Lyrics', icon: LucideIcons.quote),
                ],
                selected: lyricsMode,
                onSelect: (lyrics) {
                  ref.read(lyricsSearchModeProvider.notifier).state = lyrics;
                  if (lyrics) {
                    _searchLyrics(library.searchQuery, _libraryTracks);
                  }
                },
              ),
              const Spacer(),
              if (lyricsMode)
                Text(
                  lyrics.indexing
                      ? '${lyrics.indexed}/${lyrics.total}'
                      : lyrics.webSearching && lyrics.matches.isEmpty
                      ? 'searching…'
                      : (library.searchQuery.trim().isNotEmpty &&
                                lyrics.matches.isNotEmpty
                            ? '${lyrics.matches.length} matches${lyrics.webSearching ? ' · web…' : ''}'
                            : '${lyrics.indexed} songs'),
                  style: const TextStyle(
                    fontSize: AppFont.small,
                    color: AppConstants.textTertiary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ),
        if (lyricsMode && lyrics.indexing)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                minHeight: 3,
                color: ref.watch(
                  dynamicThemeProvider.select((t) => t.accentColor),
                ),
                backgroundColor: AppConstants.border,
                value: lyrics.total == 0
                    ? null
                    : (lyrics.indexed / lyrics.total).clamp(0.0, 1.0),
              ),
            ),
          ),
        Expanded(child: body),
      ],
    );
  }

  Widget _lyricsBody(LibraryState library, LyricsSearchState lyrics) {
    if (library.searchQuery.trim().isEmpty) {
      return const EmptyState(
        icon: LucideIcons.textSearch,
        title: 'Search by lyrics',
        message: 'Type a line you remember. Capitals, punctuation and apostrophes do not matter. Lyrics are learned in the background as soon as you open this tab.',
      );
    }
    if (library.searchQuery.trim().length < 3) {
      return const EmptyState(
        icon: LucideIcons.textSearch,
        title: 'Keep typing',
        message: 'Type at least 3 letters so the search can tell songs apart.',
      );
    }
    if (!lyrics.loaded) {
      return const Center(
        child: CircularProgressIndicator(color: AppConstants.textSecondary),
      );
    }
    if (lyrics.matches.isEmpty) {
      if (lyrics.webSearching) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppConstants.textSecondary,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Searching the web for “${library.searchQuery}”…',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: AppFont.caption,
                  color: AppConstants.textSecondary,
                ),
              ),
            ],
          ),
        );
      }
      if (lyrics.indexing) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppConstants.textSecondary,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Learning the lyrics of your library…\n'
                '${lyrics.indexed}/${lyrics.total} songs checked',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: AppFont.caption,
                  height: 1.5,
                  color: AppConstants.textSecondary,
                ),
              ),
            ],
          ),
        );
      }
      return EmptyState(
        icon: LucideIcons.searchX,
        title: 'No lyrics match "${library.searchQuery}"',
        message: 'Try fewer or different words.',
      );
    }

    final queue = [for (final match in lyrics.matches) match.track];
    return ListView.builder(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.only(bottom: bottomInset(context)),
      itemCount: lyrics.matches.length,
      itemBuilder: (context, index) {
        final match = lyrics.matches[index];
        return _LyricsMatchTile(
          match: match,
          onTap: () => ref
              .read(audioPlayerProvider.notifier)
              .playTrack(match.track, newQueue: queue),
        );
      },
    );
  }
}

class _LyricsMatchTile extends StatelessWidget {
  final LyricsMatch match;
  final VoidCallback onTap;

  const _LyricsMatchTile({required this.match, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final track = match.track;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Artwork(url: track.artUrl, size: 48, radius: 5),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppFont.bodyLarge,
                      fontWeight: FontWeight.w600,
                      color: AppConstants.textPrimary,
                    ),
                  ),
                  Text(
                    '${track.artist}${match.isWeb ? ' · web' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppFont.small,
                      color: AppConstants.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '“${match.line}”',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppFont.small,
                      fontStyle: FontStyle.italic,
                      color: AppConstants.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              LucideIcons.play,
              size: 18,
              color: AppConstants.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

/// The Explore tab before anything is typed: Taste Lab and moods & genres.
class _ExploreBody extends StatelessWidget {
  final ValueChanged<String> onGenre;

  const _ExploreBody({required this.onGenre});

  @override
  Widget build(BuildContext context) {
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(16, 6, 16, bottomInset(context)),
      children: [
        GestureDetector(
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const TasteLabPage())),
          child: Container(
            height: 112,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppConstants.radiusPanel),
              border: Border.all(color: AppConstants.glassBorder),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  AppConstants.accentNavy,
                  AppConstants.accentBlue,
                  AppConstants.accentSky,
                ],
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.14),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppConstants.glassHighlight),
                  ),
                  child: const Icon(
                    LucideIcons.flaskConical,
                    color: Colors.white,
                    size: 26,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Taste Lab',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.6,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Mixes built from what you play',
                        style: TextStyle(
                          fontSize: AppFont.caption,
                          color: Colors.white.withOpacity(0.8),
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  LucideIcons.arrowRight,
                  color: Colors.white,
                  size: 22,
                ),
              ],
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 26, 4, 12),
          child: Text('Moods & genres', style: AppText.sectionTitle),
        ),
        LayoutBuilder(
          builder: (context, box) {
            const gap = 10.0;
            final width = (box.maxWidth - gap) / 2;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final g in exploreGenres)
                  SizedBox(
                    width: width,
                    child: GenreTile(
                      genre: g,
                      height: 88,
                      onTap: () => onGenre(g.$1),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
