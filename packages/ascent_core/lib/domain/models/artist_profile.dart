import 'package:flutter/foundation.dart';

import 'music_track.dart';

/// An artist in a list (search, "Fans also like").
@immutable
class ArtistSummary {
  final int deezerId;
  final String name;
  final String? pictureUrl;
  final int? fans;

  const ArtistSummary({
    required this.deezerId,
    required this.name,
    this.pictureUrl,
    this.fans,
  });

  factory ArtistSummary.fromDeezer(Map<String, dynamic> json) {
    return ArtistSummary(
      deezerId: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name'] as String? ?? '',
      pictureUrl:
          json['picture_big'] as String? ?? json['picture_medium'] as String?,
      fans: (json['nb_fan'] as num?)?.toInt(),
    );
  }
}

@immutable
class ArtistAlbum {
  final int deezerId;
  final String title;
  final String? coverUrl;

  /// "album", "single", "ep" or "compile".
  final String type;
  final String? releaseDate;

  const ArtistAlbum({
    required this.deezerId,
    required this.title,
    required this.type,
    this.coverUrl,
    this.releaseDate,
  });

  int? get year => releaseDate == null || releaseDate!.length < 4
      ? null
      : int.tryParse(releaseDate!.substring(0, 4));

  factory ArtistAlbum.fromDeezer(Map<String, dynamic> json) {
    return ArtistAlbum(
      deezerId: (json['id'] as num?)?.toInt() ?? 0,
      title: json['title'] as String? ?? '',
      coverUrl: json['cover_big'] as String? ?? json['cover_medium'] as String?,
      type: json['record_type'] as String? ?? 'album',
      releaseDate: json['release_date'] as String?,
    );
  }
}

/// What Deezer knows about an artist (loads quickly).
@immutable
class ArtistProfile {
  final int deezerId;
  final String name;
  final String? pictureUrl;
  final int? deezerFans;
  final int? albumCount;
  final List<MusicTrack> topTracks;
  final List<ArtistAlbum> albums;
  final List<ArtistSummary> related;

  const ArtistProfile({
    required this.deezerId,
    required this.name,
    this.pictureUrl,
    this.deezerFans,
    this.albumCount,
    this.topTracks = const [],
    this.albums = const [],
    this.related = const [],
  });
}

/// Stats and background from other sources; every field may be missing.
@immutable
class ArtistDetails {
  /// As Spotify shows it, e.g. "5.1M".
  final String? monthlyListeners;
  final String? spotifyUrl;

  /// "Person", "Group", ...
  final String? type;
  final String? area;
  final int? beginYear;
  final int? endYear;
  final List<String> genres;
  final String? bio;
  final String? wikipediaUrl;
  final String? website;
  final String? instagram;

  const ArtistDetails({
    this.monthlyListeners,
    this.spotifyUrl,
    this.type,
    this.area,
    this.beginYear,
    this.endYear,
    this.genres = const [],
    this.bio,
    this.wikipediaUrl,
    this.website,
    this.instagram,
  });

  bool get isEmpty =>
      monthlyListeners == null &&
      area == null &&
      beginYear == null &&
      genres.isEmpty &&
      bio == null;
}

/// Which artist page to show: a Deezer id when known, else just a name.
typedef ArtistRef = ({int? deezerId, String name});

extension ArtistSummaryJson on ArtistSummary {
  Map<String, Object?> toJson() => {
    'deezerId': deezerId,
    'name': name,
    'pictureUrl': pictureUrl,
    'fans': fans,
  };
}

ArtistSummary artistSummaryFromJson(Map<String, dynamic> json) => ArtistSummary(
  deezerId: (json['deezerId'] as num?)?.toInt() ?? 0,
  name: json['name'] as String? ?? '',
  pictureUrl: json['pictureUrl'] as String?,
  fans: (json['fans'] as num?)?.toInt(),
);

/// An album's page.
@immutable
class AlbumDetails {
  final int deezerId;
  final String title;
  final String? coverUrl;
  final String artistName;
  final int? artistId;
  final String? releaseDate;
  final String? label;

  /// "album", "single", "ep" or "compile".
  final String type;
  final List<String> genres;
  final int? fans;
  final List<MusicTrack> tracks;

  const AlbumDetails({
    required this.deezerId,
    required this.title,
    required this.artistName,
    required this.type,
    required this.tracks,
    this.coverUrl,
    this.artistId,
    this.releaseDate,
    this.label,
    this.genres = const [],
    this.fans,
  });

  int? get year => releaseDate == null || releaseDate!.length < 4
      ? null
      : int.tryParse(releaseDate!.substring(0, 4));

  Duration get totalDuration =>
      tracks.fold(Duration.zero, (sum, t) => sum + t.duration);
}

/// A new album or single from an artist the user follows or plays a lot.
@immutable
class NewRelease {
  final ArtistAlbum album;
  final String artistName;

  const NewRelease({required this.album, required this.artistName});
}

/// Who made a song.
@immutable
class SongCredits {
  /// Role ("Written by", "Produced by", ...) -> people, in display order.
  final Map<String, List<String>> roles;
  final String? label;
  final String? releaseDate;
  final double? bpm;
  final String? isrc;

  const SongCredits({
    this.roles = const {},
    this.label,
    this.releaseDate,
    this.bpm,
    this.isrc,
  });

  bool get isEmpty =>
      roles.isEmpty && label == null && releaseDate == null && bpm == null;
}
