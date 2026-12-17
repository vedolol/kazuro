import 'dart:ffi';

import 'package:ffi/ffi.dart';

final class _AccentPolicy extends Struct {
  @Int32()
  external int state;

  @Int32()
  external int flags;

  @Int32()
  external int color;

  @Int32()
  external int animationId;
}

final class _CompositionAttributeData extends Struct {
  @Int32()
  external int attribute;

  external Pointer<Void> data;

  @Uint32()
  external int size;
}

final class _Margins extends Struct {
  @Int32()
  external int left;

  @Int32()
  external int right;

  @Int32()
  external int top;

  @Int32()
  external int bottom;
}

final class _OsVersionInfo extends Struct {
  @Uint32()
  external int size;

  @Uint32()
  external int major;

  @Uint32()
  external int minor;

  @Uint32()
  external int build;

  @Uint32()
  external int platform;

  @Array(128)
  external Array<Uint16> servicePack;
}

typedef _NativeSetWindowCompositionAttribute = Int32 Function(
  IntPtr window,
  Pointer<_CompositionAttributeData> data,
);
typedef _SetWindowCompositionAttribute = int Function(
  int window,
  Pointer<_CompositionAttributeData> data,
);

typedef _NativeDwmExtendFrameIntoClientArea = Int32 Function(
  IntPtr window,
  Pointer<_Margins> margins,
);
typedef _DwmExtendFrameIntoClientArea = int Function(
  int window,
  Pointer<_Margins> margins,
);

typedef _NativeDwmSetWindowAttribute = Int32 Function(
  IntPtr window,
  Uint32 attribute,
  Pointer<Void> value,
  Uint32 size,
);
typedef _DwmSetWindowAttribute = int Function(
  int window,
  int attribute,
  Pointer<Void> value,
  int size,
);

typedef _NativeRtlGetVersion = Int32 Function(Pointer<_OsVersionInfo> info);
typedef _RtlGetVersion = int Function(Pointer<_OsVersionInfo> info);

// Win32 constants.
const _wcaAccentPolicy = 19;
const _accentDisabled = 0;
const _accentEnableAcrylicBlurBehind = 4;
const _dwmwaUseImmersiveDarkMode = 20;
const _dwmwaCaptionColor = 35;
const _dwmwaSystemBackdropType = 38;
const _dwmwaColorNone = 0xFFFFFFFE;
const _dwmsbtNone = 1;
const _dwmsbtTransientWindow = 3;

int? _windowsBuild;

/// Windows 11 22H2 and later replaced the old acrylic compositor attribute
/// with a DWM system backdrop. Below that build the attribute is still the
/// way to get acrylic.
int? _buildNumber() {
  if (_windowsBuild != null) return _windowsBuild;
  try {
    final function = DynamicLibrary.open('ntdll.dll')
        .lookupFunction<_NativeRtlGetVersion, _RtlGetVersion>('RtlGetVersion');
    final info = calloc<_OsVersionInfo>();
    try {
      info.ref.size = sizeOf<_OsVersionInfo>();
      if (function(info) == 0) _windowsBuild = info.ref.build;
    } finally {
      calloc.free(info);
    }
  } catch (_) {}
  return _windowsBuild;
}

/// Encodes the near-black acrylic tint in the ABGR format expected by Win32.
int acrylicTint(double opacity) {
  final alpha = (opacity.clamp(0.35, 1) * 160).round();
  return (alpha << 24) | (10 << 16) | (8 << 8) | 8;
}

bool _setAccent(int window, int state, int color) {
  try {
    final function = DynamicLibrary.open('user32.dll')
        .lookupFunction<
          _NativeSetWindowCompositionAttribute,
          _SetWindowCompositionAttribute
        >('SetWindowCompositionAttribute');
    final policy = calloc<_AccentPolicy>();
    final data = calloc<_CompositionAttributeData>();
    try {
      policy.ref
        ..state = state
        ..flags = 2
        ..color = color.toSigned(32)
        ..animationId = 0;
      data.ref
        ..attribute = _wcaAccentPolicy
        ..data = policy.cast<Void>()
        ..size = sizeOf<_AccentPolicy>();
      return function(window, data) != 0;
    } finally {
      calloc.free(data);
      calloc.free(policy);
    }
  } catch (_) {
    return false;
  }
}

/// The modern Windows 11 acrylic backdrop: extend the DWM frame into the
/// whole client area, then let DWM paint the transient (acrylic) material.
bool _enableDwmAcrylic(int window) {
  try {
    final dwmapi = DynamicLibrary.open('dwmapi.dll');
    final extendFrame = dwmapi
        .lookupFunction<
          _NativeDwmExtendFrameIntoClientArea,
          _DwmExtendFrameIntoClientArea
        >('DwmExtendFrameIntoClientArea');
    final setAttribute = dwmapi
        .lookupFunction<_NativeDwmSetWindowAttribute, _DwmSetWindowAttribute>(
          'DwmSetWindowAttribute',
        );

    // Remove the old accent policy first; it otherwise hides the backdrop.
    _setAccent(window, _accentDisabled, 0);

    final margins = calloc<_Margins>();
    try {
      margins.ref
        ..left = -1
        ..right = -1
        ..top = -1
        ..bottom = -1;
      if (extendFrame(window, margins) != 0) return false;
    } finally {
      calloc.free(margins);
    }

    final value = calloc<Uint32>();
    try {
      value.value = 1;
      setAttribute(
        window,
        _dwmwaUseImmersiveDarkMode,
        value.cast<Void>(),
        sizeOf<Uint32>(),
      );
      // No solid title-bar color: the whole window is the glass surface.
      value.value = _dwmwaColorNone;
      setAttribute(
        window,
        _dwmwaCaptionColor,
        value.cast<Void>(),
        sizeOf<Uint32>(),
      );
      value.value = _dwmsbtTransientWindow;
      return setAttribute(
            window,
            _dwmwaSystemBackdropType,
            value.cast<Void>(),
            sizeOf<Uint32>(),
          ) ==
          0;
    } finally {
      calloc.free(value);
    }
  } catch (_) {
    return false;
  }
}

/// Takes the DWM glass away again, restoring the normal frame margins.
void _resetDwmBackdrop(int window) {
  try {
    final dwmapi = DynamicLibrary.open('dwmapi.dll');
    final extendFrame = dwmapi
        .lookupFunction<
          _NativeDwmExtendFrameIntoClientArea,
          _DwmExtendFrameIntoClientArea
        >('DwmExtendFrameIntoClientArea');
    final setAttribute = dwmapi
        .lookupFunction<_NativeDwmSetWindowAttribute, _DwmSetWindowAttribute>(
          'DwmSetWindowAttribute',
        );

    final value = calloc<Uint32>();
    try {
      value.value = _dwmsbtNone;
      setAttribute(
        window,
        _dwmwaSystemBackdropType,
        value.cast<Void>(),
        sizeOf<Uint32>(),
      );
    } finally {
      calloc.free(value);
    }

    final margins = calloc<_Margins>();
    try {
      // Keep one pixel extended so DWM still draws the window shadow.
      margins.ref
        ..left = 0
        ..right = 0
        ..top = 1
        ..bottom = 0;
      extendFrame(window, margins);
    } finally {
      calloc.free(margins);
    }
  } catch (_) {}
}

/// Applies the frosted-glass backdrop behind the entire Flutter view.
/// Returns false when the system does not offer a blur, so the caller can
/// fall back to an opaque window background.
bool enableWindowsFrostedGlass(int window, double opacity) {
  final build = _buildNumber();
  if (build != null && build >= 22523 && _enableDwmAcrylic(window)) {
    return true;
  }
  // Windows 10 / early Windows 11: the undocumented acrylic attribute.
  _resetDwmBackdrop(window);
  return _setAccent(
    window,
    _accentEnableAcrylicBlurBehind,
    acrylicTint(opacity),
  );
}

/// Returns the window to an opaque background (used by the solid theme).
void disableWindowsFrostedGlass(int window) {
  _resetDwmBackdrop(window);
  _setAccent(window, _accentDisabled, 0);
}
