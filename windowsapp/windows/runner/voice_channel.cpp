#include "voice_channel.h"

#include <flutter/standard_method_codec.h>

#include <string>
#include <utility>

#include "utils.h"

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

namespace {

std::string Text(const EncodableMap& map, const char* key) {
  const auto found = map.find(EncodableValue(key));
  if (found == map.end()) return "";
  const auto* text = std::get_if<std::string>(&found->second);
  return text ? *text : "";
}

std::wstring Wide(const std::string& utf8) {
  if (utf8.empty()) return L"";
  const int size = static_cast<int>(utf8.size());
  std::wstring wide(
      ::MultiByteToWideChar(CP_UTF8, 0, utf8.data(), size, nullptr, 0), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, utf8.data(), size, wide.data(),
                        static_cast<int>(wide.size()));
  return wide;
}

EncodableValue Options(const std::vector<VoiceOption>& options) {
  EncodableList list;
  for (const auto& option : options) {
    list.push_back(EncodableValue(EncodableMap{
        {EncodableValue("id"), EncodableValue(Utf8FromUtf16(option.id.c_str()))},
        {EncodableValue("name"),
         EncodableValue(Utf8FromUtf16(option.name.c_str()))},
    }));
  }
  return EncodableValue(list);
}

}  // namespace

VoiceChannel::VoiceChannel(flutter::BinaryMessenger* messenger, HWND window)
    : channel_(std::make_unique<flutter::MethodChannel<EncodableValue>>(
          messenger, "ascent/voice",
          &flutter::StandardMethodCodec::GetInstance())),
      window_(window) {
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    HandleCall(call, std::move(result));
  });
}

void VoiceChannel::HandleCall(
    const flutter::MethodCall<EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
  const auto& method = call.method_name();
  const auto* arguments = std::get_if<EncodableMap>(call.arguments());

  if (method == "options") {
    result->Success(EncodableValue(EncodableMap{
        {EncodableValue("microphones"), Options(VoiceListener::Microphones())},
        {EncodableValue("recognizers"), Options(VoiceListener::Recognizers())},
    }));
    return;
  }
  if (method == "stop") {
    if (listener_) listener_->Stop();
    result->Success();
    return;
  }
  if (method != "start" && method != "levels") {
    result->NotImplemented();
    return;
  }

  if (!listener_) {
    listener_ = std::make_unique<VoiceListener>([this](const VoiceEvent& e) {
      {
        std::lock_guard<std::mutex> lock(mutex_);
        events_.push_back(e);
      }
      ::PostMessage(window_, kMessage, 0, 0);
    });
  }
  if (method == "levels") {
    const auto* on = std::get_if<bool>(call.arguments());
    listener_->SetLevelEvents(on && *on);
    result->Success();
    return;
  }
  if (!arguments) {
    result->Error("bad_arguments");
    return;
  }
  VoiceConfig config;
  config.microphone = Wide(Text(*arguments, "microphone"));
  config.recognizer = Wide(Text(*arguments, "recognizer"));
  const auto phrases = arguments->find(EncodableValue("phrases"));
  if (phrases != arguments->end()) {
    if (const auto* list = std::get_if<EncodableList>(&phrases->second)) {
      for (const auto& item : *list) {
        if (const auto* phrase = std::get_if<EncodableMap>(&item)) {
          config.phrases.push_back(
              {Text(*phrase, "id"), Wide(Text(*phrase, "text"))});
        }
      }
    }
  }
  listener_->Start(std::move(config));
  result->Success();
}

void VoiceChannel::DeliverEvents() {
  std::vector<VoiceEvent> events;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    events.swap(events_);
  }
  for (const auto& event : events) {
    const char* method = "status";
    switch (event.type) {
      case VoiceEvent::Type::kStatus:
        break;
      case VoiceEvent::Type::kHeard:
        method = "heard";
        break;
      case VoiceEvent::Type::kLevel:
        method = "level";
        break;
      case VoiceEvent::Type::kBadPhrase:
        method = "badPhrase";
        break;
    }
    channel_->InvokeMethod(
        method,
        std::make_unique<EncodableValue>(EncodableMap{
            {EncodableValue("text"), EncodableValue(event.text)},
            {EncodableValue("value"), EncodableValue(event.value)},
            {EncodableValue("echoCancelled"),
             EncodableValue(event.echo_cancelled)},
        }));
  }
}
