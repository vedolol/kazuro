import 'dart:io';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../domain/models/music_track.dart';

class LocalAudioService {
  static const supportedExtensions = {
    '.mp3',
    '.flac',
    '.wav',
    '.m4a',
    '.ogg',
    '.aac',
  };

  static const _writableExtensions = {'.mp3', '.flac', '.wav', '.m4a', '.mp4'};

  Future<List<MusicTrack>> pickAudioFiles() async {
    try {
      final files = await FilePicker.pickFiles(
        // Android's picker filters by type, not by file extension
        type: Platform.isAndroid ? FileType.audio : FileType.custom,
        allowedExtensions: Platform.isAndroid
            ? null
            : ['mp3', 'flac', 'wav', 'm4a', 'ogg', 'aac'],
      );

      if (files.isEmpty) {
        return [];
      }

      final tracks = <MusicTrack>[];
      for (final f in files) {
        if (f.path != null) {
          final file = File(f.path!);
          if (file.existsSync()) {
            tracks.add(await _trackFromFile(file));
          }
        }
      }
      return tracks;
    } catch (e) {
      debugPrint('[LocalAudioService] Error picking files: $e');
      return [];
    }
  }

  Future<List<MusicTrack>> pickDirectoryAndScan() async {
    try {
      final dirPath = await FilePicker.getDirectoryPath(
        dialogTitle: 'Select Music Folder to Scan',
      );

      if (dirPath == null) return [];
      return await scanDirectory(dirPath);
    } catch (e) {
      debugPrint('[LocalAudioService] Error picking directory: $e');
      return [];
    }
  }

  Future<List<MusicTrack>> scanDirectory(String dirPath) async {
    final dir = Directory(dirPath);
    if (!dir.existsSync()) return [];

    final tracks = <MusicTrack>[];
    try {
      final entities = dir.listSync(recursive: true, followLinks: false);
      for (final entity in entities) {
        if (entity is File) {
          final ext = p.extension(entity.path).toLowerCase();
          if (supportedExtensions.contains(ext)) {
            tracks.add(await _trackFromFile(entity));
          }
        }
      }
    } catch (e) {
      debugPrint('[LocalAudioService] Scan directory error: $e');
    }
    return tracks;
  }

  Future<MusicTrack> _trackFromFile(File file) async {
    final basenameWithoutExt = p.basenameWithoutExtension(file.path);
    final ext = p.extension(file.path).toUpperCase().replaceAll('.', '');

    AudioMetadata? metadata;
    try {
      metadata = readMetadata(file, getImage: true);
    } catch (error) {
      debugPrint('[LocalAudioService] Could not read tags: $error');
    }

    // Check for companion LRC
    final companionLrc = File(p.setExtension(file.path, '.lrc'));
    final hasLrc = companionLrc.existsSync();

    // Parse "Artist - Title" convention as a fallback
    String title = basenameWithoutExt;
    String artist = 'Local Artist';
    if (basenameWithoutExt.contains(' - ')) {
      final parts = basenameWithoutExt.split(' - ');
      artist = parts[0].trim();
      title = parts.sublist(1).join(' - ').trim();
    }

    final tagTitle = metadata?.title?.trim();
    final tagArtist = metadata?.artist?.trim();
    final tagAlbum = metadata?.album?.trim();
    final year = metadata?.year?.year;
    if (tagTitle != null && tagTitle.isNotEmpty) title = tagTitle;
    if (tagArtist != null && tagArtist.isNotEmpty) artist = tagArtist;

    List<Picture> pictures = const [];
    List<String> genres = const [];
    try {
      pictures = metadata?.pictures ?? const [];
      genres = metadata?.genres ?? const [];
    } catch (_) {}

    final coverPath = await _saveCover(
      file,
      pictures.isNotEmpty ? pictures.first : null,
    );

    return MusicTrack(
      id: 'local_${file.path.hashCode}',
      title: title,
      artist: artist,
      album: tagAlbum != null && tagAlbum.isNotEmpty
          ? tagAlbum
          : 'Local Hi-Res ($ext)',
      artUrl: coverPath,
      localFilePath: file.path,
      streamUrl: file.uri.toString(),
      companionLrcPath: hasLrc ? companionLrc.path : null,
      duration: metadata?.duration ?? const Duration(minutes: 3, seconds: 30),
      source: TrackSource.localFile,
      year: year,
      extraMetadata: {
        'format': ext,
        'fileSize': file.lengthSync(),
        'hasLrc': hasLrc,
        if (genres.isNotEmpty) 'genres': genres,
      },
    );
  }

  Future<String?> _saveCover(File audio, Picture? picture) async {
    if (picture == null || picture.bytes.isEmpty) return null;
    try {
      final dir = Directory(
        p.join((await getApplicationSupportDirectory()).path, 'local_covers'),
      );
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final ext = picture.mimetype.contains('png') ? 'png' : 'jpg';
      final cover = File(p.join(dir.path, '${audio.path.hashCode}.$ext'));
      if (!cover.existsSync() || cover.lengthSync() != picture.bytes.length) {
        await cover.writeAsBytes(picture.bytes, flush: true);
      }
      return cover.path;
    } catch (error) {
      debugPrint('[LocalAudioService] Could not cache cover: $error');
      return null;
    }
  }

  bool canWriteMetadata(MusicTrack track) {
    final path = track.localFilePath;
    if (path == null) return false;
    return _writableExtensions.contains(p.extension(path).toLowerCase());
  }

  /// Writes the edited tags (and optional cover) into the audio file and
  /// returns an updated track. The cover is also cached as a sidecar image so
  /// the app can show it without decoding the audio file again.
  Future<MusicTrack> saveMetadata(
    MusicTrack track, {
    required String title,
    required String artist,
    required String album,
    int? year,
    String? coverPath,
  }) async {
    final path = track.localFilePath;
    if (path == null) throw StateError('This song is not a local file');
    final file = File(path);
    if (!file.existsSync()) throw StateError('The file no longer exists');
    if (!canWriteMetadata(track)) {
      throw UnsupportedError(
        'Tag writing is not supported for ${p.extension(path)} files',
      );
    }

    Uint8List? coverBytes;
    String? coverMimeType;
    if (coverPath != null && coverPath.isNotEmpty) {
      final coverFile = File(coverPath);
      if (coverFile.existsSync()) {
        coverBytes = await coverFile.readAsBytes();
        coverMimeType = p.extension(coverPath).toLowerCase() == '.png'
            ? 'image/png'
            : 'image/jpeg';
      }
    }

    updateMetadata(file, (metadata) {
      metadata.setTitle(title.trim().isEmpty ? null : title.trim());
      metadata.setArtist(artist.trim().isEmpty ? null : artist.trim());
      metadata.setAlbum(album.trim().isEmpty ? null : album.trim());
      metadata.setYear(year == null ? null : DateTime(year));
      if (coverBytes != null && coverBytes.isNotEmpty) {
        metadata.setPictures([
          Picture(
            coverBytes,
            (coverMimeType == null || coverMimeType.isEmpty)
                ? 'image/jpeg'
                : coverMimeType,
            PictureType.coverFront,
          ),
        ]);
      }
    });

    String? savedCoverPath = track.artUrl;
    if (coverBytes != null && coverBytes.isNotEmpty) {
      try {
        final dir = Directory(
          p.join((await getApplicationSupportDirectory()).path, 'local_covers'),
        );
        if (!dir.existsSync()) dir.createSync(recursive: true);
        final ext = (coverMimeType ?? '').contains('png') ? 'png' : 'jpg';
        final cover = File(p.join(dir.path, '${file.path.hashCode}.$ext'));
        await cover.writeAsBytes(coverBytes, flush: true);
        savedCoverPath = cover.path;
      } catch (error) {
        debugPrint('[LocalAudioService] Could not save cover: $error');
      }
    }

    return track.copyWith(
      title: title.trim().isEmpty ? track.title : title.trim(),
      artist: artist.trim().isEmpty ? track.artist : artist.trim(),
      album: album.trim().isEmpty ? track.album : album.trim(),
      year: year,
      clearYear: year == null,
      artUrl: savedCoverPath,
      extraMetadata: {...?track.extraMetadata, if (year != null) 'year': year},
    );
  }
}
