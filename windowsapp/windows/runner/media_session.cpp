#include "media_session.h"

#include <flutter/encodable_value.h>
#include <flutter/method_call.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <roapi.h>
#include <shcore.h>
#include <shlwapi.h>
#include <systemmediatransportcontrolsinterop.h>
#include <windows.foundation.h>
#include <windows.media.h>
#include <windows.storage.streams.h>
#include <wrl.h>
#include <wrl/wrappers/corewrappers.h>

#include <algorithm>
#include <new>
#include <string>
#include <utility>
#include <variant>
#include <vector>

namespace {

using Microsoft::WRL::Callback;
using Microsoft::WRL::ComPtr;
using Microsoft::WRL::FtmBase;
using Microsoft::WRL::Implements;
using Microsoft::WRL::RuntimeClassFlags;
using Microsoft::WRL::Wrappers::HStringReference;

namespace Foundation = ABI::Windows::Foundation;
namespace Media = ABI::Windows::Media;
namespace Streams = ABI::Windows::Storage::Streams;

constexpr ULONGLONG kMaxLocalCoverBytes = 10 * 1024 * 1024;

std::wstring Utf8ToWide(const std::string& value) {
  if (value.empty()) {
    return std::wstring();
  }
  const int length = MultiByteToWideChar(
      CP_UTF8, 0, value.data(), static_cast<int>(value.size()), nullptr, 0);
  if (length <= 0) {
    return std::wstring();
  }
  std::wstring wide(static_cast<size_t>(length), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, value.data(),
                      static_cast<int>(value.size()), wide.data(), length);
  return wide;
}

LONGLONG MillisecondsToTicks(int64_t milliseconds) {
  return static_cast<LONGLONG>(milliseconds) * 10000;
}

int64_t TicksToMilliseconds(LONGLONG ticks) {
  return static_cast<int64_t>(ticks / 10000);
}

const flutter::EncodableValue* FindValue(const flutter::EncodableMap& args,
                                         const char* key) {
  const auto it = args.find(flutter::EncodableValue(std::string(key)));
  return it == args.end() ? nullptr : &it->second;
}

std::string StringValue(const flutter::EncodableMap& args, const char* key) {
  const flutter::EncodableValue* value = FindValue(args, key);
  if (value == nullptr) {
    return std::string();
  }
  const auto* text = std::get_if<std::string>(value);
  return text == nullptr ? std::string() : *text;
}

bool BoolValue(const flutter::EncodableMap& args, const char* key) {
  const flutter::EncodableValue* value = FindValue(args, key);
  if (value == nullptr) {
    return false;
  }
  const auto* flag = std::get_if<bool>(value);
  return flag != nullptr && *flag;
}

int64_t IntValue(const flutter::EncodableMap& args, const char* key) {
  const flutter::EncodableValue* value = FindValue(args, key);
  if (value == nullptr) {
    return 0;
  }
  if (const auto* number32 = std::get_if<int32_t>(value)) {
    return *number32;
  }
  if (const auto* number64 = std::get_if<int64_t>(value)) {
    return *number64;
  }
  return 0;
}

double DoubleValue(const flutter::EncodableMap& args, const char* key,
                   double fallback) {
  const flutter::EncodableValue* value = FindValue(args, key);
  if (value == nullptr) {
    return fallback;
  }
  if (const auto* number = std::get_if<double>(value)) {
    return *number;
  }
  if (const auto* number32 = std::get_if<int32_t>(value)) {
    return static_cast<double>(*number32);
  }
  if (const auto* number64 = std::get_if<int64_t>(value)) {
    return static_cast<double>(*number64);
  }
  return fallback;
}

ComPtr<Streams::IRandomAccessStreamReference> ThumbnailFromLocalFile(
    const std::string& path_utf8,
    Streams::IRandomAccessStreamReferenceStatics* statics) {
  const std::wstring path = Utf8ToWide(path_utf8);
  if (path.empty()) {
    return nullptr;
  }
  HANDLE file = CreateFileW(
      path.c_str(), GENERIC_READ,
      FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
      OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) {
    return nullptr;
  }

  LARGE_INTEGER size{};
  const bool size_ok = GetFileSizeEx(file, &size) && size.QuadPart > 0 &&
                       static_cast<ULONGLONG>(size.QuadPart) <=
                           kMaxLocalCoverBytes;
  if (!size_ok) {
    CloseHandle(file);
    return nullptr;
  }

  // Copy bytes into memory so the cover file is never kept open or locked.
  const DWORD expected = static_cast<DWORD>(size.QuadPart);
  std::vector<BYTE> bytes(expected);
  DWORD total_read = 0;
  while (total_read < expected) {
    DWORD chunk = 0;
    if (!ReadFile(file, bytes.data() + total_read, expected - total_read,
                  &chunk, nullptr) ||
        chunk == 0) {
      CloseHandle(file);
      return nullptr;
    }
    total_read += chunk;
  }
  CloseHandle(file);

  ComPtr<IStream> mem_stream;
  mem_stream.Attach(SHCreateMemStream(bytes.data(), expected));
  if (!mem_stream) {
    return nullptr;
  }
  ComPtr<Streams::IRandomAccessStream> random_access;
  if (FAILED(CreateRandomAccessStreamOverStream(
          mem_stream.Get(), BSOS_DEFAULT, IID_PPV_ARGS(&random_access)))) {
    return nullptr;
  }
  ComPtr<Streams::IRandomAccessStreamReference> thumbnail;
  if (FAILED(statics->CreateFromStream(random_access.Get(), &thumbnail))) {
    return nullptr;
  }
  return thumbnail;
}

ComPtr<Streams::IRandomAccessStreamReference> ThumbnailFromArt(
    const std::string& art) {
  if (art.empty()) {
    return nullptr;
  }
  ComPtr<Streams::IRandomAccessStreamReferenceStatics> statics;
  if (FAILED(RoGetActivationFactory(
          HStringReference(
              RuntimeClass_Windows_Storage_Streams_RandomAccessStreamReference)
              .Get(),
          IID_PPV_ARGS(&statics)))) {
    return nullptr;
  }

  if (art.rfind("https://", 0) == 0 || art.rfind("http://", 0) == 0) {
    ComPtr<Foundation::IUriRuntimeClassFactory> uri_factory;
    if (FAILED(RoGetActivationFactory(
            HStringReference(RuntimeClass_Windows_Foundation_Uri).Get(),
            IID_PPV_ARGS(&uri_factory)))) {
      return nullptr;
    }
    const std::wstring wide = Utf8ToWide(art);
    const HStringReference uri_ref(wide.c_str(),
                                   static_cast<UINT32>(wide.size()));
    ComPtr<Foundation::IUriRuntimeClass> uri;
    if (FAILED(uri_factory->CreateUri(uri_ref.Get(), &uri))) {
      return nullptr;
    }
    ComPtr<Streams::IRandomAccessStreamReference> thumbnail;
    if (FAILED(statics->CreateFromUri(uri.Get(), &thumbnail))) {
      return nullptr;
    }
    return thumbnail;
  }

  return ThumbnailFromLocalFile(art, statics.Get());
}

}  // namespace

struct MediaSession::Impl {
  Impl(HWND window, flutter::BinaryMessenger* messenger) : window_(window) {
    channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        messenger, "ascent.music/media_session",
        &flutter::StandardMethodCodec::GetInstance());
    channel_->SetMethodCallHandler(
        [this](const flutter::MethodCall<flutter::EncodableValue>& call,
               std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                   result) { HandleMethodCall(call, std::move(result)); });
    CreateControls();
  }

  ~Impl() {
    RemoveHandlers();
    Clear();
  }

  bool HandleWindowMessage(UINT message, WPARAM wparam, LPARAM lparam) {
    if (message == MediaSession::kButtonMessage) {
      PressButton(static_cast<int>(wparam));
      return true;
    }
    if (message == MediaSession::kSeekMessage) {
      std::unique_ptr<int64_t> position(reinterpret_cast<int64_t*>(lparam));
      if (position) {
        SeekTo(*position);
      }
      return true;
    }
    return false;
  }

 private:
  using ButtonHandler = Foundation::ITypedEventHandler<
      Media::SystemMediaTransportControls*,
      Media::SystemMediaTransportControlsButtonPressedEventArgs*>;
  using PositionHandler = Foundation::ITypedEventHandler<
      Media::SystemMediaTransportControls*,
      Media::PlaybackPositionChangeRequestedEventArgs*>;
  using AgileButtonHandler =
      Implements<RuntimeClassFlags<Microsoft::WRL::ClassicCom>, ButtonHandler,
                 FtmBase>;
  using AgilePositionHandler =
      Implements<RuntimeClassFlags<Microsoft::WRL::ClassicCom>, PositionHandler,
                 FtmBase>;

  void CreateControls() {
    ComPtr<ISystemMediaTransportControlsInterop> interop;
    if (FAILED(RoGetActivationFactory(
            HStringReference(
                RuntimeClass_Windows_Media_SystemMediaTransportControls)
                .Get(),
            IID_PPV_ARGS(&interop)))) {
      return;
    }
    if (FAILED(interop->GetForWindow(window_, IID_PPV_ARGS(&controls_)))) {
      return;
    }
    controls_.As(&controls2_);

    // Play/pause stay enabled for the whole session; next/previous follow the
    // queue. Stop, record, fast-forward, rewind and channels remain hidden.
    controls_->put_IsEnabled(FALSE);
    controls_->put_IsPlayEnabled(TRUE);
    controls_->put_IsPauseEnabled(TRUE);
    controls_->put_IsStopEnabled(FALSE);
    controls_->put_IsNextEnabled(FALSE);
    controls_->put_IsPreviousEnabled(FALSE);
    controls_->put_IsFastForwardEnabled(FALSE);
    controls_->put_IsRewindEnabled(FALSE);
    controls_->put_PlaybackStatus(Media::MediaPlaybackStatus_Closed);

    if (SUCCEEDED(controls_->get_DisplayUpdater(&updater_))) {
      updater_->put_Type(Media::MediaPlaybackType_Music);
      if (SUCCEEDED(updater_->get_MusicProperties(&music_))) {
        music_.As(&music2_);
      }
    }

    // Capture the HWND by value so callbacks never dereference `this` if a
    // threadpool notification races with teardown.
    const HWND window = window_;
    button_handler_ = Callback<AgileButtonHandler>(
        [window](Media::ISystemMediaTransportControls* /*sender*/,
                 Media::ISystemMediaTransportControlsButtonPressedEventArgs*
                     args) -> HRESULT {
          Media::SystemMediaTransportControlsButton button;
          if (args != nullptr && SUCCEEDED(args->get_Button(&button))) {
            PostMessageW(window, MediaSession::kButtonMessage,
                         static_cast<WPARAM>(button), 0);
          }
          return S_OK;
        });
    if (button_handler_ && controls_) {
      controls_->add_ButtonPressed(button_handler_.Get(), &button_token_);
    }

    position_handler_ = Callback<AgilePositionHandler>(
        [window](Media::ISystemMediaTransportControls* /*sender*/,
                 Media::IPlaybackPositionChangeRequestedEventArgs* args)
            -> HRESULT {
          Foundation::TimeSpan position{};
          if (args != nullptr &&
              SUCCEEDED(args->get_RequestedPlaybackPosition(&position))) {
            auto* target = new (std::nothrow)
                int64_t(TicksToMilliseconds(position.Duration));
            if (target != nullptr &&
                !PostMessageW(window, MediaSession::kSeekMessage, 0,
                              reinterpret_cast<LPARAM>(target))) {
              delete target;
            }
          }
          return S_OK;
        });
    if (position_handler_ && controls2_) {
      controls2_->add_PlaybackPositionChangeRequested(position_handler_.Get(),
                                                      &position_token_);
    }
  }

  void RemoveHandlers() {
    if (controls_ && button_token_.value != 0) {
      controls_->remove_ButtonPressed(button_token_);
      button_token_.value = 0;
    }
    if (controls2_ && position_token_.value != 0) {
      controls2_->remove_PlaybackPositionChangeRequested(position_token_);
      position_token_.value = 0;
    }
    button_handler_.Reset();
    position_handler_.Reset();
  }

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
    if (call.method_name() == "update") {
      const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
      if (args != nullptr) {
        Update(*args);
      }
      result->Success();
      return;
    }
    if (call.method_name() == "clear") {
      Clear();
      result->Success();
      return;
    }
    result->NotImplemented();
  }

  void Update(const flutter::EncodableMap& args) {
    if (!controls_) {
      return;
    }

    const std::string title = StringValue(args, "title");
    const std::string artist = StringValue(args, "artist");
    const std::string album = StringValue(args, "album");
    const std::string art = StringValue(args, "art");
    const int64_t duration_ms = IntValue(args, "duration");
    const int64_t position_ms = IntValue(args, "position");
    const bool playing = BoolValue(args, "playing");
    const bool can_next = BoolValue(args, "canNext");
    const bool can_previous = BoolValue(args, "canPrevious");
    const double speed = DoubleValue(args, "speed", 1.0);

    const bool art_changed = art != art_;
    const bool metadata_changed =
        title != title_ || artist != artist_ || album != album_ || art_changed;
    if (metadata_changed) {
      ApplyMetadata(title, artist, album, art_changed, art);
      title_ = title;
      artist_ = artist;
      album_ = album;
      art_ = art;
    }

    controls_->put_IsNextEnabled(can_next ? TRUE : FALSE);
    controls_->put_IsPreviousEnabled(can_previous ? TRUE : FALSE);
    controls_->put_PlaybackStatus(playing ? Media::MediaPlaybackStatus_Playing
                                          : Media::MediaPlaybackStatus_Paused);

    if (controls2_ != nullptr) {
      if (speed >= 0.1 && speed <= 8.0) {
        controls2_->put_PlaybackRate(speed);
      }
      if (duration_ms > 0) {
        UpdateTimeline(position_ms, duration_ms);
      }
    }

    controls_->put_IsEnabled(TRUE);
  }

  void ApplyMetadata(const std::string& title, const std::string& artist,
                     const std::string& album, bool update_artwork,
                     const std::string& art) {
    if (!updater_ || !music_) {
      return;
    }
    updater_->put_Type(Media::MediaPlaybackType_Music);

    const std::wstring title_wide = Utf8ToWide(title);
    const std::wstring artist_wide = Utf8ToWide(artist);
    const std::wstring album_wide = Utf8ToWide(album);
    const HStringReference title_ref(title_wide.c_str(),
                                     static_cast<UINT32>(title_wide.size()));
    const HStringReference artist_ref(artist_wide.c_str(),
                                      static_cast<UINT32>(artist_wide.size()));
    const HStringReference album_ref(album_wide.c_str(),
                                     static_cast<UINT32>(album_wide.size()));
    music_->put_Title(title_ref.Get());
    music_->put_Artist(artist_ref.Get());
    music_->put_AlbumArtist(artist_ref.Get());
    if (music2_ != nullptr) {
      music2_->put_AlbumTitle(album_ref.Get());
    }

    if (update_artwork) {
      ComPtr<Streams::IRandomAccessStreamReference> thumbnail =
          ThumbnailFromArt(art);
      updater_->put_Thumbnail(thumbnail.Get());
    }
    updater_->Update();
  }

  void UpdateTimeline(int64_t position_ms, int64_t duration_ms) {
    ComPtr<IInspectable> instance;
    if (FAILED(RoActivateInstance(
            HStringReference(
                RuntimeClass_Windows_Media_SystemMediaTransportControlsTimelineProperties)
                .Get(),
            &instance))) {
      return;
    }
    ComPtr<Media::ISystemMediaTransportControlsTimelineProperties> timeline;
    if (FAILED(instance.As(&timeline))) {
      return;
    }

    const int64_t clamped =
        std::clamp<int64_t>(position_ms, 0, duration_ms);
    const Foundation::TimeSpan start{0};
    const Foundation::TimeSpan end{MillisecondsToTicks(duration_ms)};
    const Foundation::TimeSpan position{MillisecondsToTicks(clamped)};
    timeline->put_StartTime(start);
    timeline->put_MinSeekTime(start);
    timeline->put_EndTime(end);
    timeline->put_MaxSeekTime(end);
    timeline->put_Position(position);
    controls2_->UpdateTimelineProperties(timeline.Get());
  }

  void Clear() {
    if (!controls_) {
      return;
    }
    if (updater_ != nullptr) {
      updater_->ClearAll();
    }
    controls_->put_PlaybackStatus(Media::MediaPlaybackStatus_Closed);
    controls_->put_IsEnabled(FALSE);
    controls_->put_IsNextEnabled(FALSE);
    controls_->put_IsPreviousEnabled(FALSE);
    title_.clear();
    artist_.clear();
    album_.clear();
    art_.clear();
  }

  void PressButton(int button) {
    switch (static_cast<Media::SystemMediaTransportControlsButton>(button)) {
      case Media::SystemMediaTransportControlsButton_Play:
        SendButton("play");
        break;
      case Media::SystemMediaTransportControlsButton_Pause:
        SendButton("pause");
        break;
      case Media::SystemMediaTransportControlsButton_Stop:
        SendButton("stop");
        break;
      case Media::SystemMediaTransportControlsButton_Next:
        SendButton("next");
        break;
      case Media::SystemMediaTransportControlsButton_Previous:
        SendButton("previous");
        break;
      case Media::SystemMediaTransportControlsButton_FastForward:
        SendButton("fastForward");
        break;
      case Media::SystemMediaTransportControlsButton_Rewind:
        SendButton("rewind");
        break;
      default:
        break;
    }
  }

  void SendButton(const char* button) {
    if (!channel_) {
      return;
    }
    channel_->InvokeMethod(
        "button",
        std::make_unique<flutter::EncodableValue>(std::string(button)));
  }

  void SeekTo(int64_t position_ms) {
    if (!channel_) {
      return;
    }
    channel_->InvokeMethod(
        "seek", std::make_unique<flutter::EncodableValue>(
                    static_cast<int64_t>(std::max<int64_t>(position_ms, 0))));
  }

  HWND window_ = nullptr;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  ComPtr<Media::ISystemMediaTransportControls> controls_;
  ComPtr<Media::ISystemMediaTransportControls2> controls2_;
  ComPtr<Media::ISystemMediaTransportControlsDisplayUpdater> updater_;
  ComPtr<Media::IMusicDisplayProperties> music_;
  ComPtr<Media::IMusicDisplayProperties2> music2_;
  ComPtr<ButtonHandler> button_handler_;
  ComPtr<PositionHandler> position_handler_;
  EventRegistrationToken button_token_{};
  EventRegistrationToken position_token_{};

  std::string title_;
  std::string artist_;
  std::string album_;
  std::string art_;
};

MediaSession::MediaSession(HWND window, flutter::BinaryMessenger* messenger)
    : impl_(std::make_unique<Impl>(window, messenger)) {}

MediaSession::~MediaSession() = default;

bool MediaSession::HandleWindowMessage(UINT message, WPARAM wparam,
                                       LPARAM lparam) {
  return impl_ && impl_->HandleWindowMessage(message, wparam, lparam);
}
