import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

// Win32 named-pipe access. dart:io can't open \\.\pipe\ paths, so this goes
// through kernel32 directly.
final _kernel32 = DynamicLibrary.open('kernel32.dll');

final _createFile = _kernel32
    .lookupFunction<
      IntPtr Function(
        Pointer<Utf16>,
        Uint32,
        Uint32,
        Pointer<Void>,
        Uint32,
        Uint32,
        IntPtr,
      ),
      int Function(Pointer<Utf16>, int, int, Pointer<Void>, int, int, int)
    >('CreateFileW');
final _writeFile = _kernel32
    .lookupFunction<
      Int32 Function(
        IntPtr,
        Pointer<Uint8>,
        Uint32,
        Pointer<Uint32>,
        Pointer<Void>,
      ),
      int Function(int, Pointer<Uint8>, int, Pointer<Uint32>, Pointer<Void>)
    >('WriteFile');
final _readFile = _kernel32
    .lookupFunction<
      Int32 Function(
        IntPtr,
        Pointer<Uint8>,
        Uint32,
        Pointer<Uint32>,
        Pointer<Void>,
      ),
      int Function(int, Pointer<Uint8>, int, Pointer<Uint32>, Pointer<Void>)
    >('ReadFile');
final _peekNamedPipe = _kernel32
    .lookupFunction<
      Int32 Function(
        IntPtr,
        Pointer<Void>,
        Uint32,
        Pointer<Uint32>,
        Pointer<Uint32>,
        Pointer<Uint32>,
      ),
      int Function(
        int,
        Pointer<Void>,
        int,
        Pointer<Uint32>,
        Pointer<Uint32>,
        Pointer<Uint32>,
      )
    >('PeekNamedPipe');
final _closeHandle = _kernel32
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');

const _genericRead = 0x80000000;
const _genericWrite = 0x40000000;
const _openExisting = 3;
const _invalidHandle = -1;

/// Discord's local Rich Presence connection (the `discord-ipc-N` pipe).
///
/// Frames are: opcode (int32 LE), length (int32 LE), JSON payload.
/// Opcodes: 0 handshake, 1 frame, 2 close.
class DiscordIpc {
  int _handle;

  /// Wraps an already open pipe handle. Handles are process-wide, so a
  /// connection opened in one isolate can be used from another.
  DiscordIpc([this._handle = _invalidHandle]);

  int get handle => _handle;

  bool get isOpen => _handle != _invalidHandle;

  /// Why the last [connect] failed, for showing in settings.
  String? lastError;

  /// The Discord account behind the connection (from the handshake): the
  /// unique username, and the display name people see.
  String? username;
  String? displayName;

  /// Which `discord-ipc-N` pipe this is connected to.
  int? pipe;

  /// Opens the pipe and does the handshake. Returns false if Discord isn't
  /// running or refuses the client ID.
  bool connect(String clientId, {int? onlyPipe}) {
    close();
    lastError = "Discord isn't running";
    for (
      var i = onlyPipe ?? 0;
      i < (onlyPipe == null ? 10 : onlyPipe + 1);
      i++
    ) {
      final path = '\\\\.\\pipe\\discord-ipc-$i'.toNativeUtf16();
      final handle = _createFile(
        path,
        _genericRead | _genericWrite,
        0,
        nullptr,
        _openExisting,
        0,
        0,
      );
      calloc.free(path);
      if (handle == _invalidHandle || handle == 0) continue;
      _handle = handle;
      if (!_write(0, {'v': 1, 'client_id': clientId})) {
        close();
        continue;
      }
      final reply = _readFrame(timeout: const Duration(seconds: 3));
      if (reply != null && reply.op == 1 && reply.payload['evt'] == 'READY') {
        final user = (reply.payload['data'] as Map?)?['user'] as Map?;
        username = user?['username'] as String?;
        displayName = (user?['global_name'] as String?) ?? username;
        pipe = i;
        lastError = null;
        return true;
      }
      lastError =
          (reply?.payload['message'] as String?) ?? "Discord didn't answer";
      close();
      return false;
    }
    return false;
  }

  /// Connects to every running Discord (people often run e.g. Discord and
  /// Discord Canary side by side, logged into different accounts), except
  /// the pipes in [skip].
  static List<({int pipe, int handle, String? username, String? displayName})>
  connectAll(String clientId, {Set<int> skip = const {}}) {
    final found =
        <({int pipe, int handle, String? username, String? displayName})>[];
    for (var i = 0; i < 10; i++) {
      if (skip.contains(i)) continue;
      final ipc = DiscordIpc();
      if (ipc.connect(clientId, onlyPipe: i)) {
        found.add((
          pipe: i,
          handle: ipc.handle,
          username: ipc.username,
          displayName: ipc.displayName,
        ));
      }
    }
    return found;
  }

  /// Sends a command and waits for Discord's answer to it. [broken] means
  /// the pipe is gone (Discord closed); [error] is Discord rejecting the
  /// command (e.g. a field it doesn't accept).
  ({bool broken, String? error}) send(Map<String, Object?> payload) {
    if (!isOpen || !_write(1, payload)) {
      close();
      return (broken: true, error: 'Lost the connection to Discord');
    }
    final nonce = payload['nonce'];
    final deadline = DateTime.now().add(const Duration(seconds: 3));
    while (DateTime.now().isBefore(deadline)) {
      final reply = _readFrame(timeout: deadline.difference(DateTime.now()));
      if (reply == null) break;
      if (reply.op == 2) {
        close();
        return (
          broken: true,
          error:
              (reply.payload['message'] as String?) ??
              'Discord closed the connection',
        );
      }
      // Skip unrelated events; stop at the answer to this command
      if (reply.payload['nonce'] != nonce) continue;
      if (reply.payload['evt'] == 'ERROR') {
        final data = reply.payload['data'];
        return (
          broken: false,
          error: data is Map
              ? '${data['message']}'
              : 'Discord rejected the update',
        );
      }
      return (broken: false, error: null);
    }
    return (broken: false, error: null);
  }

  void close() {
    if (_handle != _invalidHandle) _closeHandle(_handle);
    _handle = _invalidHandle;
  }

  bool _write(int op, Map<String, Object?> payload) {
    final body = utf8.encode(jsonEncode(payload));
    final frame = Uint8List(8 + body.length);
    ByteData.sublistView(frame)
      ..setInt32(0, op, Endian.little)
      ..setInt32(4, body.length, Endian.little);
    frame.setRange(8, frame.length, body);

    final buffer = calloc<Uint8>(frame.length);
    final written = calloc<Uint32>();
    try {
      buffer.asTypedList(frame.length).setAll(0, frame);
      return _writeFile(_handle, buffer, frame.length, written, nullptr) != 0 &&
          written.value == frame.length;
    } finally {
      calloc.free(buffer);
      calloc.free(written);
    }
  }

  int _available() {
    final available = calloc<Uint32>();
    try {
      return _peekNamedPipe(_handle, nullptr, 0, nullptr, available, nullptr) !=
              0
          ? available.value
          : -1;
    } finally {
      calloc.free(available);
    }
  }

  /// Reads one frame, waiting up to [timeout] for it to arrive (polling, so
  /// the UI thread never blocks on a silent pipe).
  ({int op, Map<String, dynamic> payload})? _readFrame({
    required Duration timeout,
  }) {
    final deadline = DateTime.now().add(timeout);
    while (_available() < 8) {
      if (_available() < 0 || DateTime.now().isAfter(deadline)) return null;
      sleep(const Duration(milliseconds: 10));
    }
    final header = _read(8);
    if (header == null) return null;
    final view = ByteData.sublistView(header);
    final op = view.getInt32(0, Endian.little);
    final length = view.getInt32(4, Endian.little);
    final body = _read(length);
    if (body == null) return null;
    try {
      return (
        op: op,
        payload: jsonDecode(utf8.decode(body)) as Map<String, dynamic>,
      );
    } catch (_) {
      return (op: op, payload: <String, dynamic>{});
    }
  }

  Uint8List? _read(int length) {
    if (length <= 0) return Uint8List(0);
    final buffer = calloc<Uint8>(length);
    final read = calloc<Uint32>();
    try {
      var total = 0;
      while (total < length) {
        if (_readFile(_handle, buffer + total, length - total, read, nullptr) ==
                0 ||
            read.value == 0)
          return null;
        total += read.value;
      }
      return Uint8List.fromList(buffer.asTypedList(length));
    } finally {
      calloc.free(buffer);
      calloc.free(read);
    }
  }
}
