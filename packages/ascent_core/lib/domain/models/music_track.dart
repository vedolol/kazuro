import 'package:flutter/foundation.dart';

enum TrackSource {
  streamFull,
  audiusFull,
  deezerPreview,
  itunesPreview,
  localFile,
}

@immutable
class MusicTrack {
  final String id;
  final String title;
  final String artist;
  final String album;
  final String? artUrl;
  final String streamUrl;
  final Duration duration;
  final TrackSource source;
  final String? localFilePath;
  final String? companionLrcPath;
  final Map<String, dynamic>? extraMetadata;
  final int? year;

  const MusicTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    this.artUrl,
    required this.streamUrl,
    required this.duration,
    required this.source,
    this.localFilePath,
    this.companionLrcPath,
    this.extraMetadata,
    this.year,
  });

  MusicTrack copyWith({
    String? id,
    String? title,
    String? artist,
    String? album,
    String? artUrl,
    String? streamUrl,
    Duration? duration,
    TrackSource? source,
    String? localFilePath,
    String? companionLrcPath,
    Map<String, dynamic>? extraMetadata,
    int? year,
    bool clearYear = false,
  }) {
    return MusicTrack(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      artUrl: artUrl ?? this.artUrl,
      streamUrl: streamUrl ?? this.streamUrl,
      duration: duration ?? this.duration,
      source: source ?? this.source,
      localFilePath: localFilePath ?? this.localFilePath,
      companionLrcPath: companionLrcPath ?? this.companionLrcPath,
      extraMetadata: extraMetadata ?? this.extraMetadata,
      year: clearYear ? null : (year ?? this.year),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'artist': artist,
      'album': album,
      'artUrl': artUrl,
      'streamUrl': streamUrl,
      'durationMs': duration.inMilliseconds,
      'source': source.name,
      'localFilePath': localFilePath,
      'companionLrcPath': companionLrcPath,
      'extraMetadata': extraMetadata,
      'year': year,
    };
  }

  factory MusicTrack.fromJson(Map<String, dynamic> json) {
    TrackSource parseSource(String? raw) {
      switch (raw) {
        case 'streamFull':
          return TrackSource.streamFull;
        case 'audiusFull':
          return TrackSource.audiusFull;
        case 'deezerPreview':
          return TrackSource.deezerPreview;
        case 'itunesPreview':
          return TrackSource.itunesPreview;
        case 'localFile':
          return TrackSource.localFile;
        default:
          return TrackSource.audiusFull;
      }
    }

    return MusicTrack(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? 'Unknown Title',
      artist: json['artist'] as String? ?? 'Unknown Artist',
      album: json['album'] as String? ?? 'Single',
      artUrl: json['artUrl'] as String?,
      streamUrl: json['streamUrl'] as String? ?? '',
      duration: Duration(milliseconds: json['durationMs'] as int? ?? 0),
      source: parseSource(json['source'] as String?),
      localFilePath: json['localFilePath'] as String?,
      companionLrcPath: json['companionLrcPath'] as String?,
      extraMetadata: json['extraMetadata'] as Map<String, dynamic>?,
      year: (json['year'] as num?)?.toInt(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MusicTrack && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;
}
