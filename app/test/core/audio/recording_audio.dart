// A fake for tests that assert *what* would have played, not just that
// nothing crashed. `SilentAudio` alone cannot answer that — it remembers
// nothing — so this wraps the same no-op behaviour with a log
// (`PLAN-phase-5.md` §4.2).

import 'package:zibo_games/core/audio/app_audio.dart';
import 'package:zibo_games/core/audio/motif.dart';
import 'package:zibo_games/core/storage/save_data.dart';

/// Records every [Motif] played or looped, in order, instead of making a
/// sound. [applySettings] silences it exactly as it does the real wrapper, so a test can assert an empty log rather than reading
/// the setting itself.
class RecordingAudio implements AppAudio {
  final List<Motif> played = [];

  /// The gain of each entry in [played], in step with it.
  final List<double> gains = [];
  final Set<Motif> looping = {};
  final Set<Motif> preloaded = {};
  AppSettings _settings = const AppSettings();

  @override
  void play(Motif motif, {double gain = 1.0}) {
    if (!motif.isAllowedBy(_settings)) return;
    played.add(motif);
    gains.add(gain);
  }

  @override
  void startLoop(Motif motif) {
    if (!motif.isAllowedBy(_settings)) return;
    looping.add(motif);
  }

  @override
  void stopLoop(Motif motif) => looping.remove(motif);

  @override
  void stopAll() => looping.clear();

  @override
  void preload(Iterable<Motif> motifs) => preloaded.addAll(motifs);

  @override
  void applySettings(AppSettings settings) => _settings = settings;
}
