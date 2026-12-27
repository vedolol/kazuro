#ifndef RUNNER_MEDIA_SESSION_H_
#define RUNNER_MEDIA_SESSION_H_

#include <flutter/binary_messenger.h>
#include <windows.h>

#include <memory>

// Mirrors playback into the Windows System Media Transport Controls (SMTC):
// the media flyout, lock screen, hardware media keys, and third-party apps
// reading GlobalSystemMediaTransportControlsSessionManager.
class MediaSession {
 public:
  // SMTC callbacks can run on any thread, while Flutter channels must only be
  // used on the platform thread; callbacks post these messages to the window.
  static constexpr UINT kButtonMessage = WM_APP + 0x352;
  static constexpr UINT kSeekMessage = WM_APP + 0x353;

  MediaSession(HWND window, flutter::BinaryMessenger* messenger);
  ~MediaSession();

  MediaSession(const MediaSession&) = delete;
  MediaSession& operator=(const MediaSession&) = delete;

  // Handles kButtonMessage and kSeekMessage; returns true if handled.
  bool HandleWindowMessage(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  struct Impl;
  std::unique_ptr<Impl> impl_;
};

#endif  // RUNNER_MEDIA_SESSION_H_
