#ifndef RUNNER_VOICE_LISTENER_H_
#define RUNNER_VOICE_LISTENER_H_

#include <windows.h>

#include <atomic>
#include <functional>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

struct VoicePhrase {
  std::string id;
  std::wstring text;
};

struct VoiceConfig {
  std::vector<VoicePhrase> phrases;
  std::wstring microphone;  // endpoint id, empty for the Windows default
  std::wstring recognizer;  // token id, empty to match the Windows language
  std::wstring test_wav;    // tests only: read this file, not the microphone
};

struct VoiceEvent {
  enum class Type { kStatus, kHeard, kLevel, kBadPhrase };
  Type type = Type::kStatus;
  // kStatus: "off", "starting", "listening", "noMicrophone", "noRecognizer",
  // "blocked" or "error". kHeard and kBadPhrase: the phrase's id.
  std::string text;
  // kHeard: confidence, kLevel: loudness. Both 0..1.
  double value = 0;
  // kStatus "listening": whether the PC's own sound is being removed.
  bool echo_cancelled = false;
};

struct VoiceOption {
  std::wstring id;
  std::wstring name;
};

// Listens to the microphone for a fixed set of phrases, using the offline
// speech recognizer that ships with Windows (SAPI). Audio never leaves the PC
// and is never stored.
//
// The microphone goes through Windows' voice capture DSP first. It subtracts
// what the PC is playing, so the app's own music doesn't drown out the voice.
class VoiceListener {
 public:
  // [callback] runs on background threads.
  explicit VoiceListener(std::function<void(const VoiceEvent&)> callback);
  ~VoiceListener();

  // Both return at once; the work happens on the listener's own thread.
  void Start(VoiceConfig config);
  void Stop();

  // Sends kLevel events while on.
  void SetLevelEvents(bool on) { level_events_ = on; }

  static std::vector<VoiceOption> Microphones();
  static std::vector<VoiceOption> Recognizers();

 private:
  void Run();

  std::function<void(const VoiceEvent&)> callback_;
  std::atomic<bool> level_events_{false};
  std::mutex mutex_;
  VoiceConfig config_;
  bool wanted_ = false;
  bool changed_ = false;
  bool quit_ = false;
  HANDLE wake_ = nullptr;
  std::thread thread_;
};

#endif  // RUNNER_VOICE_LISTENER_H_
