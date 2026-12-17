/// What the number of a [VoiceAction] means, its limits and quick picks.
enum VoiceUnit {
  seconds('seconds', 1, 600, [5, 10, 15, 30, 60]),
  percent('%', 1, 100, [5, 10, 20, 50]),
  minutes('minutes', 1, 240, [15, 30, 45, 60]);

  final String label;
  final int min;
  final int max;
  final List<int> presets;

  const VoiceUnit(this.label, this.min, this.max, this.presets);
}

/// Something a voice command does to the playing music. [phrase] is the
/// suggested wording, with # for the amount. Suggestions have at least two
/// words: single ones are easily misheard ("because" sounds like "pause").
enum VoiceAction {
  pause('Pause', 'Pause the music'),
  resume('Play', 'Resume the music'),
  next('Next song', 'Next song'),
  previous('Previous song', 'Previous song'),
  restart('Start the song over', 'Start over'),
  forward('Skip forward', 'Skip # seconds', VoiceUnit.seconds, 5),
  back('Go back', 'Go back # seconds', VoiceUnit.seconds, 5),
  volumeUp('Volume up', 'Volume up', VoiceUnit.percent, 10),
  volumeDown('Volume down', 'Volume down', VoiceUnit.percent, 10),
  volumeSet('Set the volume', 'Volume # percent', VoiceUnit.percent, 50),
  mute('Mute', 'Mute the sound'),
  unmute('Unmute', 'Turn the sound on'),
  like('Like the song', 'Like this song'),
  shuffle('Shuffle on or off', 'Shuffle songs'),
  repeatSong('Repeat the song', 'Repeat this song'),
  repeatOff('Stop repeating', 'Stop repeating'),
  faster('Play faster', 'Play faster', VoiceUnit.percent, 25),
  slower('Play slower', 'Play slower', VoiceUnit.percent, 25),
  normalSpeed('Normal speed', 'Normal speed'),
  sleepTimer('Sleep timer', 'Stop in # minutes', VoiceUnit.minutes, 30);

  final String label;
  final String phrase;
  final VoiceUnit? unit;
  final int defaultAmount;

  const VoiceAction(
    this.label,
    this.phrase, [
    this.unit,
    this.defaultAmount = 0,
  ]);

  /// The ones "Add playback controls" sets up.
  static const starters = [
    pause,
    resume,
    next,
    previous,
    forward,
    back,
    volumeUp,
    volumeDown,
  ];

  String suggestedPhrase(int amount) => phrase.replaceAll('#', '$amount');

  /// For example "Skip forward · 5 seconds".
  String describe(int amount) => switch (unit) {
    null => label,
    VoiceUnit.percent => '$label · $amount%',
    final unit when amount == 1 =>
      '$label · 1 ${unit.label.substring(0, unit.label.length - 1)}',
    final unit => '$label · $amount ${unit.label}',
  };
}
