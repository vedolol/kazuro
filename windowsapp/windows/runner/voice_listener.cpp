#include "voice_listener.h"

// clang-format off
#include <initguid.h>
#include <mmdeviceapi.h>
#include <functiondiscoverykeys_devpkey.h>
#include <dmo.h>
#include <mfidl.h>
#include <wmcodecdsp.h>
#include <sapi.h>
#include <sperror.h>
#include <uuids.h>
#include <wrl/client.h>
// clang-format on

#include <algorithm>
#include <cmath>
#include <condition_variable>
#include <deque>
#include <memory>

using Microsoft::WRL::ComPtr;

namespace {

constexpr int kSampleRate = 16000;
constexpr size_t kMaxBuffered = kSampleRate * 2 * 5;  // 5 s of 16-bit audio
constexpr DWORD kRetryMs = 3000;

// MicrophoneReader::status() values of our own, next to the system's errors
constexpr HRESULT kNoMicrophone = MAKE_HRESULT(1, FACILITY_ITF, 0x301);
constexpr HRESULT kDevicesChanged = MAKE_HRESULT(1, FACILITY_ITF, 0x302);

using VoiceCallback = std::function<void(const VoiceEvent&)>;

WAVEFORMATEX SpeechFormat() {
  WAVEFORMATEX format = {};
  format.wFormatTag = WAVE_FORMAT_PCM;
  format.nChannels = 1;
  format.nSamplesPerSec = kSampleRate;
  format.wBitsPerSample = 16;
  format.nBlockAlign = 2;
  format.nAvgBytesPerSec = kSampleRate * 2;
  return format;
}

// The audio the recognizer reads: filled by the microphone thread, read by
// SAPI's own thread. Read() waits for sound until the stream is closed.
class SpeechStream : public ISpStreamFormat {
 public:
  void Push(const BYTE* data, size_t size, bool keep_all = false) {
    {
      std::lock_guard<std::mutex> lock(mutex_);
      if (closed_) return;
      buffer_.insert(buffer_.end(), data, data + size);
      // The recognizer fell behind: drop the oldest sound, so a command is
      // never acted on many seconds late
      if (buffer_.size() > kMaxBuffered && !keep_all) {
        buffer_.erase(buffer_.begin(),
                      buffer_.begin() + (buffer_.size() - kMaxBuffered));
      }
    }
    ready_.notify_all();
  }

  void Close() {
    {
      std::lock_guard<std::mutex> lock(mutex_);
      closed_ = true;
    }
    ready_.notify_all();
  }

  IFACEMETHODIMP QueryInterface(REFIID iid, void** out) override {
    if (!out) return E_POINTER;
    if (iid == __uuidof(IUnknown) || iid == __uuidof(ISequentialStream) ||
        iid == __uuidof(IStream) || iid == __uuidof(ISpStreamFormat)) {
      *out = static_cast<ISpStreamFormat*>(this);
      AddRef();
      return S_OK;
    }
    *out = nullptr;
    return E_NOINTERFACE;
  }
  IFACEMETHODIMP_(ULONG) AddRef() override { return ++references_; }
  IFACEMETHODIMP_(ULONG) Release() override {
    const ULONG left = --references_;
    if (left == 0) delete this;
    return left;
  }

  IFACEMETHODIMP Read(void* out, ULONG size, ULONG* read) override {
    std::unique_lock<std::mutex> lock(mutex_);
    ready_.wait(lock, [&] { return closed_ || buffer_.size() >= size; });
    const size_t count = std::min<size_t>(size, buffer_.size());
    std::copy_n(buffer_.begin(), count, static_cast<BYTE*>(out));
    buffer_.erase(buffer_.begin(), buffer_.begin() + count);
    position_ += count;
    if (read) *read = static_cast<ULONG>(count);
    return count == size ? S_OK : S_FALSE;
  }
  IFACEMETHODIMP Seek(LARGE_INTEGER, DWORD, ULARGE_INTEGER* at) override {
    // SAPI only asks where it is; live sound can't be rewound
    std::lock_guard<std::mutex> lock(mutex_);
    if (at) at->QuadPart = position_;
    return S_OK;
  }
  IFACEMETHODIMP GetFormat(GUID* id, WAVEFORMATEX** format) override {
    if (!id || !format) return E_POINTER;
    auto* copy =
        static_cast<WAVEFORMATEX*>(CoTaskMemAlloc(sizeof(WAVEFORMATEX)));
    if (!copy) return E_OUTOFMEMORY;
    *copy = SpeechFormat();
    *id = SPDFID_WaveFormatEx;
    *format = copy;
    return S_OK;
  }
  IFACEMETHODIMP Write(const void*, ULONG, ULONG*) override {
    return E_NOTIMPL;
  }
  IFACEMETHODIMP SetSize(ULARGE_INTEGER) override { return E_NOTIMPL; }
  IFACEMETHODIMP CopyTo(IStream*, ULARGE_INTEGER, ULARGE_INTEGER*,
                        ULARGE_INTEGER*) override {
    return E_NOTIMPL;
  }
  IFACEMETHODIMP Commit(DWORD) override { return E_NOTIMPL; }
  IFACEMETHODIMP Revert() override { return E_NOTIMPL; }
  IFACEMETHODIMP LockRegion(ULARGE_INTEGER, ULARGE_INTEGER, DWORD) override {
    return E_NOTIMPL;
  }
  IFACEMETHODIMP UnlockRegion(ULARGE_INTEGER, ULARGE_INTEGER,
                              DWORD) override {
    return E_NOTIMPL;
  }
  IFACEMETHODIMP Stat(STATSTG*, DWORD) override { return E_NOTIMPL; }
  IFACEMETHODIMP Clone(IStream**) override { return E_NOTIMPL; }

 private:
  virtual ~SpeechStream() = default;

  std::atomic<ULONG> references_{1};
  std::mutex mutex_;
  std::condition_variable ready_;
  std::deque<BYTE> buffer_;
  ULONGLONG position_ = 0;
  bool closed_ = false;
};

// Receives sound from the capture DSP. Owned by the capture code, so the
// reference counts don't matter.
class DspBuffer : public IMediaBuffer {
 public:
  IFACEMETHODIMP QueryInterface(REFIID iid, void** out) override {
    if (!out) return E_POINTER;
    if (iid == __uuidof(IUnknown) || iid == __uuidof(IMediaBuffer)) {
      *out = static_cast<IMediaBuffer*>(this);
      return S_OK;
    }
    *out = nullptr;
    return E_NOINTERFACE;
  }
  IFACEMETHODIMP_(ULONG) AddRef() override { return 2; }
  IFACEMETHODIMP_(ULONG) Release() override { return 1; }
  IFACEMETHODIMP SetLength(DWORD length) override {
    length_ = length;
    return S_OK;
  }
  IFACEMETHODIMP GetMaxLength(DWORD* length) override {
    if (!length) return E_POINTER;
    *length = static_cast<DWORD>(data_.size());
    return S_OK;
  }
  IFACEMETHODIMP GetBufferAndLength(BYTE** data, DWORD* length) override {
    if (data) *data = data_.data();
    if (length) *length = length_;
    return S_OK;
  }
  const BYTE* data() const { return data_.data(); }
  DWORD length() const { return length_; }

 private:
  std::vector<BYTE> data_ = std::vector<BYTE>(kSampleRate * 2);
  DWORD length_ = 0;
};

ComPtr<IMMDeviceEnumerator> DeviceEnumerator() {
  ComPtr<IMMDeviceEnumerator> devices;
  CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                   IID_PPV_ARGS(&devices));
  return devices;
}

std::wstring DeviceId(IMMDevice* device) {
  LPWSTR id = nullptr;
  if (!device || FAILED(device->GetId(&id))) return L"";
  std::wstring result = id;
  CoTaskMemFree(id);
  return result;
}

std::wstring DefaultDevice(IMMDeviceEnumerator* devices, EDataFlow flow) {
  ComPtr<IMMDevice> device;
  if (FAILED(devices->GetDefaultAudioEndpoint(flow, eConsole, &device))) {
    return L"";
  }
  return DeviceId(device.Get());
}

// The capture DSP names devices by their place in this list.
int DeviceIndex(IMMDeviceEnumerator* devices, EDataFlow flow,
                const std::wstring& id) {
  ComPtr<IMMDeviceCollection> list;
  UINT count = 0;
  if (id.empty() ||
      FAILED(devices->EnumAudioEndpoints(flow, DEVICE_STATE_ACTIVE, &list)) ||
      FAILED(list->GetCount(&count))) {
    return -1;
  }
  for (UINT i = 0; i < count; i++) {
    ComPtr<IMMDevice> device;
    if (SUCCEEDED(list->Item(i, &device)) && DeviceId(device.Get()) == id) {
      return static_cast<int>(i);
    }
  }
  return -1;
}

void SetNumber(IPropertyStore* store, const PROPERTYKEY& key, LONG value) {
  PROPVARIANT variant;
  PropVariantInit(&variant);
  variant.vt = VT_I4;
  variant.lVal = value;
  store->SetValue(key, variant);
}

void SetFlag(IPropertyStore* store, const PROPERTYKEY& key, bool value) {
  PROPVARIANT variant;
  PropVariantInit(&variant);
  variant.vt = VT_BOOL;
  variant.boolVal = value ? VARIANT_TRUE : VARIANT_FALSE;
  store->SetValue(key, variant);
}

// Reads the microphone on its own thread and feeds a SpeechStream.
class MicrophoneReader {
 public:
  MicrophoneReader(std::wstring wanted, ComPtr<SpeechStream> stream,
             std::function<void(double)> on_level)
      : wanted_(std::move(wanted)),
        stream_(std::move(stream)),
        on_level_(std::move(on_level)),
        thread_([this] { Run(); }) {}

  ~MicrophoneReader() {
    stop_ = true;
    thread_.join();
  }

  // S_FALSE until the first sound arrives, then S_OK, or why it failed.
  HRESULT status() const { return status_; }
  bool echo_cancelled() const { return echo_cancelled_; }

 private:
  void Run() {
    const HRESULT com = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    HRESULT result = Capture(true);
    // Without speakers there's nothing to cancel, and that mode won't start
    if (!stop_ && status_ == S_FALSE && result != kNoMicrophone &&
        result != kDevicesChanged && result != E_ACCESSDENIED) {
      result = Capture(false);
    }
    status_ = FAILED(result) ? result : E_FAIL;
    if (SUCCEEDED(com)) CoUninitialize();
  }

  HRESULT Capture(bool cancel_echo) {
    auto devices = DeviceEnumerator();
    if (!devices) return E_FAIL;
    const auto default_microphone = DefaultDevice(devices.Get(), eCapture);
    const auto speakers = DefaultDevice(devices.Get(), eRender);
    const int speakers_index = DeviceIndex(devices.Get(), eRender, speakers);
    if (cancel_echo && speakers_index < 0) return E_FAIL;
    int microphone = DeviceIndex(devices.Get(), eCapture, wanted_);
    // None chosen, or it's unplugged: use the default (until it's back)
    const bool use_default = microphone < 0;
    if (use_default) {
      microphone = DeviceIndex(devices.Get(), eCapture, default_microphone);
    }
    if (microphone < 0) return kNoMicrophone;

    ComPtr<IMediaObject> dsp;
    ComPtr<IPropertyStore> settings;
    HRESULT result = CoCreateInstance(__uuidof(CWMAudioAEC), nullptr,
                                      CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dsp));
    if (SUCCEEDED(result)) result = dsp.As(&settings);
    if (FAILED(result)) return result;
    SetNumber(settings.Get(), MFPKEY_WMAAECMA_SYSTEM_MODE,
              cancel_echo ? SINGLE_CHANNEL_AEC : SINGLE_CHANNEL_NSAGC);
    SetFlag(settings.Get(), MFPKEY_WMAAECMA_DMO_SOURCE_MODE, true);
    SetNumber(settings.Get(), MFPKEY_WMAAECMA_DEVICE_INDEXES,
              static_cast<LONG>((static_cast<ULONG>(speakers_index) << 16) |
                                (static_cast<ULONG>(microphone) & 0xFFFF)));

    WAVEFORMATEX format = SpeechFormat();
    DMO_MEDIA_TYPE type = {};
    type.majortype = MEDIATYPE_Audio;
    type.subtype = MEDIASUBTYPE_PCM;
    type.bFixedSizeSamples = TRUE;
    type.lSampleSize = format.nBlockAlign;
    type.formattype = FORMAT_WaveFormatEx;
    type.cbFormat = sizeof(format);
    type.pbFormat = reinterpret_cast<BYTE*>(&format);
    result = dsp->SetOutputType(0, &type, 0);
    if (SUCCEEDED(result)) result = dsp->AllocateStreamingResources();
    if (FAILED(result)) return result;

    DspBuffer buffer;
    ULONGLONG checked_at = GetTickCount64();
    while (!stop_) {
      DMO_OUTPUT_DATA_BUFFER output = {};
      do {
        buffer.SetLength(0);
        output.pBuffer = &buffer;
        output.dwStatus = 0;
        DWORD status = 0;
        result = dsp->ProcessOutput(0, 1, &output, &status);
        if (result == S_OK && buffer.length() > 0) {
          echo_cancelled_ = cancel_echo;
          status_ = S_OK;
          stream_->Push(buffer.data(), buffer.length());
          Measure(buffer.data(), buffer.length());
        }
      } while (!stop_ && SUCCEEDED(result) &&
               (output.dwStatus & DMO_OUTPUT_DATA_BUFFERF_INCOMPLETE));
      if (FAILED(result)) break;

      // Follow the user when they plug in a headset or switch speakers
      if (GetTickCount64() - checked_at > 2000) {
        checked_at = GetTickCount64();
        const bool chosen_is_here =
            DeviceIndex(devices.Get(), eCapture, wanted_) >= 0;
        if (chosen_is_here == use_default ||
            (use_default && DefaultDevice(devices.Get(), eCapture) !=
                                default_microphone) ||
            DefaultDevice(devices.Get(), eRender) != speakers) {
          result = kDevicesChanged;
          break;
        }
      }
      Sleep(15);
    }
    dsp->FreeStreamingResources();
    return result;
  }

  void Measure(const BYTE* data, DWORD size) {
    const auto* samples = reinterpret_cast<const int16_t*>(data);
    for (DWORD i = 0; i < size / 2; i++) {
      peak_ = std::max(peak_, std::abs(samples[i] / 32768.0));
    }
    const ULONGLONG now = GetTickCount64();
    if (now - level_at_ < 100) return;
    level_at_ = now;
    on_level_(std::min(1.0, peak_));
    peak_ = 0;
  }

  std::wstring wanted_;
  ComPtr<SpeechStream> stream_;
  std::function<void(double)> on_level_;
  std::atomic<bool> stop_{false};
  std::atomic<HRESULT> status_{S_FALSE};
  std::atomic<bool> echo_cancelled_{false};
  double peak_ = 0;
  ULONGLONG level_at_ = 0;
  std::thread thread_;  // last: it uses everything above
};

ComPtr<IEnumSpObjectTokens> RecognizerTokens(const wchar_t* filter) {
  ComPtr<ISpObjectTokenCategory> category;
  ComPtr<IEnumSpObjectTokens> tokens;
  if (FAILED(CoCreateInstance(CLSID_SpObjectTokenCategory, nullptr, CLSCTX_ALL,
                              IID_PPV_ARGS(&category))) ||
      FAILED(category->SetId(SPCAT_RECOGNIZERS, FALSE)) ||
      FAILED(category->EnumTokens(filter, nullptr, &tokens))) {
    return nullptr;
  }
  return tokens;
}

std::wstring TokenId(ISpObjectToken* token) {
  LPWSTR id = nullptr;
  if (FAILED(token->GetId(&id))) return L"";
  std::wstring result = id;
  CoTaskMemFree(id);
  return result;
}

// The chosen recognizer, or the one for the Windows language, or English, or
// whatever is installed.
ComPtr<ISpObjectToken> FindRecognizer(const std::wstring& wanted) {
  ComPtr<ISpObjectToken> token;
  if (!wanted.empty()) {
    auto tokens = RecognizerTokens(nullptr);
    while (tokens &&
           tokens->Next(1, token.ReleaseAndGetAddressOf(), nullptr) == S_OK) {
      if (TokenId(token.Get()) == wanted) return token;
    }
  }
  wchar_t language[32];
  swprintf_s(language, L"Language=%x", GetUserDefaultUILanguage());
  const wchar_t* filters[] = {language, L"Language=409", L"Language=809",
                              nullptr};
  for (const wchar_t* filter : filters) {
    auto tokens = RecognizerTokens(filter);
    if (tokens &&
        tokens->Next(1, token.ReleaseAndGetAddressOf(), nullptr) == S_OK) {
      return token;
    }
  }
  return nullptr;
}

// One running recognizer with its phrases.
class Recognition {
 public:
  ~Recognition() {
    // End SAPI's reading first, or it would wait for sound forever
    if (stream_) stream_->Close();
    if (recognizer_) recognizer_->SetRecoState(SPRST_INACTIVE);
  }

  HRESULT Start(const VoiceConfig& config, ComPtr<SpeechStream> stream,
                const VoiceCallback& callback) {
    auto token = FindRecognizer(config.recognizer);
    if (!token) return SPERR_NOT_FOUND;
    stream_ = stream;
    HRESULT hr = CoCreateInstance(CLSID_SpInprocRecognizer, nullptr,
                                  CLSCTX_ALL, IID_PPV_ARGS(&recognizer_));
    if (SUCCEEDED(hr)) hr = recognizer_->SetRecognizer(token.Get());
    if (SUCCEEDED(hr)) {
      hr = recognizer_->SetInput(static_cast<ISpStreamFormat*>(stream.Get()),
                                 FALSE);
    }
    // Recognizers start out active and would already wait for sound, which
    // blocks adding the phrases
    if (SUCCEEDED(hr)) hr = recognizer_->SetRecoState(SPRST_INACTIVE);
    if (SUCCEEDED(hr)) hr = recognizer_->CreateRecoContext(&context_);
    if (SUCCEEDED(hr)) hr = context_->SetNotifyWin32Event();
    if (SUCCEEDED(hr)) {
      const ULONGLONG events = SPFEI(SPEI_RECOGNITION) |
                               SPFEI(SPEI_FALSE_RECOGNITION) |
                               SPFEI(SPEI_END_SR_STREAM);
      hr = context_->SetInterest(events, events);
    }
    if (SUCCEEDED(hr)) hr = context_->CreateGrammar(1, &grammar_);
    if (FAILED(hr)) return hr;

    const auto refuse = [&](size_t index) {
      VoiceEvent event;
      event.type = VoiceEvent::Type::kBadPhrase;
      event.text = config.phrases[index].id;
      callback(event);
    };
    std::vector<size_t> added;
    for (size_t i = 0; i < config.phrases.size(); i++) {
      SPSTATEHANDLE state = nullptr;
      hr = grammar_->GetRule(nullptr, static_cast<DWORD>(i + 1),
                             SPRAF_TopLevel | SPRAF_Dynamic, TRUE, &state);
      if (SUCCEEDED(hr)) {
        hr = grammar_->AddWordTransition(state, nullptr,
                                         config.phrases[i].text.c_str(), L" ",
                                         SPWT_LEXICAL, 1.0f, nullptr);
      }
      if (SUCCEEDED(hr)) {
        added.push_back(i);
      } else {
        if (state) grammar_->ClearRule(state);
        refuse(i);
      }
    }
    if (added.empty()) return E_INVALIDARG;
    hr = grammar_->Commit(0);
    if (FAILED(hr)) return hr;
    for (size_t i : added) {
      // Words this recognizer can't pronounce (another alphabet, say) are
      // only refused here
      if (FAILED(grammar_->SetRuleIdState(static_cast<DWORD>(i + 1),
                                          SPRS_ACTIVE))) {
        refuse(i);
      }
    }
    return recognizer_->SetRecoState(SPRST_ACTIVE);
  }

  HANDLE event() const { return context_->GetNotifyEventHandle(); }

  // Reports what was recognized. False once the audio stream has ended.
  bool Drain(const VoiceConfig& config, const VoiceCallback& callback) {
    bool running = true;
    SPEVENT event = {};
    ULONG fetched = 0;
    while (context_->GetEvents(1, &event, &fetched) == S_OK && fetched) {
      if (event.eEventId == SPEI_END_SR_STREAM) running = false;
      if (event.elParamType == SPET_LPARAM_IS_OBJECT ||
          event.elParamType == SPET_LPARAM_IS_TOKEN) {
        ComPtr<IUnknown> object;
        object.Attach(reinterpret_cast<IUnknown*>(event.lParam));
        ComPtr<ISpRecoResult> result;
        if ((event.eEventId == SPEI_RECOGNITION ||
             event.eEventId == SPEI_FALSE_RECOGNITION) &&
            object && SUCCEEDED(object.As(&result))) {
          Report(result.Get(), config, callback);
        }
      } else if (event.elParamType == SPET_LPARAM_IS_POINTER ||
                 event.elParamType == SPET_LPARAM_IS_STRING) {
        CoTaskMemFree(reinterpret_cast<void*>(event.lParam));
      }
      event = {};
      fetched = 0;
    }
    return running;
  }

 private:
  static void Report(ISpRecoResult* result, const VoiceConfig& config,
                     const VoiceCallback& callback) {
    SPPHRASE* phrase = nullptr;
    if (FAILED(result->GetPhrase(&phrase)) || !phrase) return;
    const ULONG rule = phrase->Rule.ulId;
    const double confidence = phrase->Rule.SREngineConfidence;
    CoTaskMemFree(phrase);
    if (rule < 1 || rule > config.phrases.size()) return;
    VoiceEvent event;
    event.type = VoiceEvent::Type::kHeard;
    event.text = config.phrases[rule - 1].id;
    event.value = std::clamp(confidence, 0.0, 1.0);
    callback(event);
  }

  ComPtr<SpeechStream> stream_;
  // Released bottom up: grammar, context, recognizer
  ComPtr<ISpRecognizer> recognizer_;
  ComPtr<ISpRecoContext> context_;
  ComPtr<ISpRecoGrammar> grammar_;
};

// Tests only: plays a 16 kHz mono wav file to the recognizer.
void PushWav(const std::wstring& path, SpeechStream* stream) {
  HANDLE file = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ,
                            nullptr, OPEN_EXISTING, 0, nullptr);
  if (file != INVALID_HANDLE_VALUE) {
    std::vector<BYTE> data(GetFileSize(file, nullptr));
    DWORD read = 0;
    if (ReadFile(file, data.data(), static_cast<DWORD>(data.size()), &read,
                 nullptr) &&
        read > 44) {
      stream->Push(data.data() + 44, read - 44, true);
    }
    CloseHandle(file);
  }
  stream->Close();
}

}  // namespace

VoiceListener::VoiceListener(VoiceCallback callback)
    : callback_(std::move(callback)),
      wake_(CreateEventW(nullptr, FALSE, FALSE, nullptr)) {
  thread_ = std::thread([this] { Run(); });
}

VoiceListener::~VoiceListener() {
  {
    std::lock_guard<std::mutex> lock(mutex_);
    quit_ = true;
  }
  SetEvent(wake_);
  thread_.join();
  CloseHandle(wake_);
}

void VoiceListener::Start(VoiceConfig config) {
  {
    std::lock_guard<std::mutex> lock(mutex_);
    config_ = std::move(config);
    wanted_ = true;
    changed_ = true;
  }
  SetEvent(wake_);
}

void VoiceListener::Stop() {
  {
    std::lock_guard<std::mutex> lock(mutex_);
    wanted_ = false;
    changed_ = true;
  }
  SetEvent(wake_);
}

void VoiceListener::Run() {
  const HRESULT com = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  {
    VoiceConfig config;
    bool wanted = false;
    ULONGLONG start_at = 0;  // when to start (over); 0: not planned
    std::unique_ptr<Recognition> recognition;
    std::unique_ptr<MicrophoneReader> microphone;

    const auto report = [this](const char* status, bool echo = false) {
      VoiceEvent event;
      event.text = status;
      event.echo_cancelled = echo;
      callback_(event);
    };
    const auto close = [&] {
      microphone.reset();
      recognition.reset();
    };
    const auto start = [&] {
      ComPtr<SpeechStream> stream;
      stream.Attach(new SpeechStream());
      recognition = std::make_unique<Recognition>();
      const HRESULT result = recognition->Start(config, stream, callback_);
      if (FAILED(result)) {
        // Won't fix itself, so wait for new settings
        recognition.reset();
        report(result == SPERR_NOT_FOUND ? "noRecognizer" : "error");
      } else if (!config.test_wav.empty()) {
        PushWav(config.test_wav, stream.Get());
      } else {
        microphone = std::make_unique<MicrophoneReader>(
            config.microphone, stream, [this](double level) {
              if (!level_events_) return;
              VoiceEvent event;
              event.type = VoiceEvent::Type::kLevel;
              event.value = level;
              callback_(event);
            });
      }
    };

    bool listening = false;
    while (true) {
      bool changed = false;
      {
        std::lock_guard<std::mutex> lock(mutex_);
        if (quit_) break;
        if (changed_) {
          changed_ = false;
          changed = true;
          config = config_;
          wanted = wanted_;
        }
      }
      if (changed) {
        listening = false;
        start_at = 0;
        close();
        report(wanted ? "starting" : "off");
        if (wanted) start();
      } else if (start_at && GetTickCount64() >= start_at) {
        start_at = 0;
        start();
      }

      if (recognition) {
        const bool running = recognition->Drain(config, callback_);
        const HRESULT status = microphone ? microphone->status() : S_FALSE;
        if (!running || FAILED(status)) {
          const bool test = !microphone;
          close();
          listening = false;
          if (test) {
            report("off");
          } else if (status == kDevicesChanged) {
            start_at = GetTickCount64() + 300;
          } else {
            report(status == kNoMicrophone    ? "noMicrophone"
                   : status == E_ACCESSDENIED ? "blocked"
                                              : "error");
            start_at = GetTickCount64() + kRetryMs;
          }
        } else if (status == S_OK && !listening) {
          listening = true;
          report("listening", microphone->echo_cancelled());
        }
      }

      HANDLE handles[2] = {wake_, nullptr};
      DWORD count = 1;
      if (recognition) handles[count++] = recognition->event();
      WaitForMultipleObjects(count, handles, FALSE,
                             recognition || start_at ? 200 : INFINITE);
    }
    close();
  }
  if (SUCCEEDED(com)) CoUninitialize();
}

std::vector<VoiceOption> VoiceListener::Microphones() {
  std::vector<VoiceOption> result;
  auto devices = DeviceEnumerator();
  ComPtr<IMMDeviceCollection> list;
  UINT count = 0;
  if (!devices ||
      FAILED(devices->EnumAudioEndpoints(eCapture, DEVICE_STATE_ACTIVE,
                                         &list)) ||
      FAILED(list->GetCount(&count))) {
    return result;
  }
  for (UINT i = 0; i < count; i++) {
    ComPtr<IMMDevice> device;
    ComPtr<IPropertyStore> properties;
    if (FAILED(list->Item(i, &device)) ||
        FAILED(device->OpenPropertyStore(STGM_READ, &properties))) {
      continue;
    }
    PROPVARIANT name;
    PropVariantInit(&name);
    properties->GetValue(PKEY_Device_FriendlyName, &name);
    result.push_back({DeviceId(device.Get()),
                      name.vt == VT_LPWSTR ? name.pwszVal : L"Microphone"});
    PropVariantClear(&name);
  }
  return result;
}

std::vector<VoiceOption> VoiceListener::Recognizers() {
  std::vector<VoiceOption> result;
  auto tokens = RecognizerTokens(nullptr);
  ComPtr<ISpObjectToken> token;
  while (tokens &&
         tokens->Next(1, token.ReleaseAndGetAddressOf(), nullptr) == S_OK) {
    std::wstring name = L"Speech recognizer";
    ComPtr<ISpDataKey> attributes;
    LPWSTR language = nullptr;
    if (SUCCEEDED(token->OpenKey(L"Attributes", &attributes)) &&
        SUCCEEDED(attributes->GetStringValue(L"Language", &language))) {
      wchar_t locale[LOCALE_NAME_MAX_LENGTH];
      wchar_t display[128];
      const LCID lcid = wcstoul(language, nullptr, 16);  // "409;9"
      if (LCIDToLocaleName(lcid, locale, LOCALE_NAME_MAX_LENGTH, 0) &&
          GetLocaleInfoEx(locale, LOCALE_SLOCALIZEDDISPLAYNAME, display,
                          128)) {
        name = display;
      }
      CoTaskMemFree(language);
    }
    result.push_back({TokenId(token.Get()), name});
  }
  return result;
}
