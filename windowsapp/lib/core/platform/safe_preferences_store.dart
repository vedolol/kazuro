import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

/// Crash-safe replacement for the Windows shared_preferences store.
///
/// The stock plugin rewrites `shared_preferences.json` in place on every
/// change, without flushing. When Windows goes down mid-write (a hard reset
/// after a GPU hang, a power cut) NTFS can keep the new file length but not
/// the data, leaving a file full of zero bytes. The plugin then fails to read
/// it, and liked songs, playlists, settings and the sync link all vanish.
///
/// This store keeps the same file (so existing data carries over) but writes
/// a flushed temp file and renames it into place, keeping the previous good
/// copy as `.bak`. On start it uses the first of main / temp / backup that
/// holds valid JSON, so a damaged file never wipes the library.
class SafePreferencesStore extends InMemorySharedPreferencesStore {
  SafePreferencesStore._(this._file, Map<String, Object> data)
    : super.withData(data);

  final File _file;
  File get _tmp => File('${_file.path}.tmp');
  File get _bak => File('${_file.path}.bak');

  Future<void>? _writing;
  bool _dirty = false;

  /// Replaces the plugin's store. Call before anything uses SharedPreferences.
  static Future<void> install() async {
    final dir = await getApplicationSupportDirectory();
    SharedPreferencesStorePlatform.instance = await open(
      File(p.join(dir.path, 'shared_preferences.json')),
    );
  }

  @visibleForTesting
  static Future<SafePreferencesStore> open(File file) async {
    final store = SafePreferencesStore._(file, const {});
    final data = await store._load();
    return SafePreferencesStore._(file, data);
  }

  Future<Map<String, Object>> _load() async {
    for (final candidate in [_file, _tmp, _bak]) {
      final data = await _tryRead(candidate);
      if (data == null) continue;
      if (candidate != _file) {
        debugPrint(
          '[Prefs] ${p.basename(_file.path)} was damaged, '
          'restored from ${p.basename(candidate.path)}',
        );
        await _setAside();
        // Put the good copy back as the main file right away.
        await _persist(data);
      }
      return data;
    }
    if (await _file.exists() && await _file.length() > 0) {
      debugPrint('[Prefs] No readable preferences found, starting empty');
      await _setAside();
    }
    return {};
  }

  /// Keeps the damaged file for inspection instead of overwriting it.
  Future<void> _setAside() async {
    try {
      if (await _file.exists() && await _tryRead(_file) == null) {
        await _file.copy('${_file.path}.damaged');
      }
    } catch (_) {}
  }

  static Future<Map<String, Object>?> _tryRead(File f) async {
    try {
      if (!await f.exists()) return null;
      final text = await f.readAsString();
      if (text.trim().isEmpty) return null;
      final data = jsonDecode(text);
      if (data is! Map) return null;
      return data.cast<String, Object>();
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, Object>> _snapshot() => getAllWithParameters(
    GetAllParameters(filter: PreferencesFilter(prefix: '')),
  );

  /// Writes temp (flushed to disk), moves the current file to `.bak`, then
  /// renames temp into place. At every moment at least one of the three
  /// files holds a complete copy.
  Future<void> _persist(Map<String, Object> data) async {
    await _file.parent.create(recursive: true);
    await _tmp.writeAsString(jsonEncode(data), flush: true);
    if (await _tryRead(_file) != null) {
      if (await _bak.exists()) await _bak.delete();
      await _file.rename(_bak.path);
    }
    await _tmp.rename(_file.path);
  }

  /// Saves the current data. Changes made while a write runs are coalesced
  /// into one follow-up write.
  Future<bool> _save() async {
    _dirty = true;
    while (_writing != null) {
      await _writing;
    }
    if (!_dirty) return true; // another call's finished write covered this
    _dirty = false;
    final done = Completer<void>();
    _writing = done.future;
    try {
      await _persist(await _snapshot());
      return true;
    } catch (e) {
      debugPrint('[Prefs] Could not save preferences: $e');
      return false;
    } finally {
      _writing = null;
      done.complete();
    }
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    await super.setValue(valueType, key, value);
    return _save();
  }

  @override
  Future<bool> remove(String key) async {
    await super.remove(key);
    return _save();
  }

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) async {
    await super.clearWithParameters(parameters);
    return _save();
  }

  /// Waits for pending writes (tests, shutdown).
  @visibleForTesting
  Future<void> flush() async {
    while (_writing != null) {
      await _writing;
    }
  }
}
