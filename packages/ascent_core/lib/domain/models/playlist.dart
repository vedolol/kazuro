import 'package:flutter/foundation.dart';

import 'music_track.dart';

@immutable
class Playlist {
  final String id;
  final String name;
  final String description;
  final List<MusicTrack> tracks;
  final DateTime createdAt;
  final String? customCoverUrl;
  final bool pinned;

  const Playlist({
    required this.id,
    required this.name,
    this.description = '',
    this.tracks = const [],
    required this.createdAt,
    this.customCoverUrl,
    this.pinned = false,
  });

  Playlist copyWith({
    String? id,
    String? name,
    String? description,
    List<MusicTrack>? tracks,
    DateTime? createdAt,
    String? customCoverUrl,
    bool clearCustomCover = false,
    bool? pinned,
  }) {
    return Playlist(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      tracks: tracks ?? this.tracks,
      createdAt: createdAt ?? this.createdAt,
      customCoverUrl: clearCustomCover
          ? null
          : (customCoverUrl ?? this.customCoverUrl),
      pinned: pinned ?? this.pinned,
    );
  }

  String? get displayCoverUrl {
    if (customCoverUrl != null && customCoverUrl!.isNotEmpty) {
      return customCoverUrl;
    }
    for (final track in tracks) {
      if (track.artUrl != null && track.artUrl!.isNotEmpty) {
        return track.artUrl;
      }
    }
    return null;
  }

  Duration get totalDuration {
    var totalMs = 0;
    for (final t in tracks) {
      totalMs += t.duration.inMilliseconds;
    }
    return Duration(milliseconds: totalMs);
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'tracks': tracks.map((t) => t.toJson()).toList(),
      'createdAt': createdAt.toIso8601String(),
      'customCoverUrl': customCoverUrl,
      'pinned': pinned,
    };
  }

  factory Playlist.fromJson(Map<String, dynamic> json) {
    return Playlist(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Untitled Playlist',
      description: json['description'] as String? ?? '',
      tracks:
          (json['tracks'] as List<dynamic>?)
              ?.map((item) => MusicTrack.fromJson(item as Map<String, dynamic>))
              .toList() ??
          [],
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'] as String) ?? DateTime.now()
          : DateTime.now(),
      customCoverUrl: json['customCoverUrl'] as String?,
      pinned: json['pinned'] == true,
    );
  }
}
