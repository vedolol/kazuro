import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/artist_credits.dart';
import '../domain/models/music_track.dart';

/// All of a song's artists as one line ("A, B, C"), for list items and
/// other places that build without a `ref` of their own.
class ArtistsText extends ConsumerWidget {
  final MusicTrack track;
  final TextStyle? style;
  final TextAlign? textAlign;

  const ArtistsText(this.track, {super.key, this.style, this.textAlign});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Text(
    watchArtistNames(ref, track),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    textAlign: textAlign,
    style: style,
  );
}
