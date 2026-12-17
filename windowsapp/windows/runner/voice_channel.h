#ifndef RUNNER_VOICE_CHANNEL_H_
#define RUNNER_VOICE_CHANNEL_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <mutex>
#include <vector>

#include "voice_listener.h"

// Connects VoiceListener to the app over the `ascent/voice` channel (see
// lib/core/platform/voice_recognizer.dart).
class VoiceChannel {
 public:
  // Sent to the window when the listener's thread has events to deliver;
  // channels may only be used on the window's thread.
  static constexpr UINT kMessage = WM_APP + 0x351;

  VoiceChannel(flutter::BinaryMessenger* messenger, HWND window);

  // Call when the window receives kMessage.
  void DeliverEvents();

 private:
  void HandleCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::mutex mutex_;
  std::vector<VoiceEvent> events_;
  // Created on first use, so nothing runs for people who don't use it. Last,
  // because its thread uses the members above.
  std::unique_ptr<VoiceListener> listener_;
  HWND window_;
};

#endif  // RUNNER_VOICE_CHANNEL_H_
