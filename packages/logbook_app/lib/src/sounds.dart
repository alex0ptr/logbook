import 'package:audioplayers/audioplayers.dart';
import 'package:logbook_core/logbook_core.dart';

/// The moments of tracking that the app marks with a sound and an
/// animation. The sounds' source is `design/sounds/index.html`; the files
/// are exported from it.
enum Cue {
  /// Tracking starts after a break: a start light counts down.
  start('sounds/start.m4a'),

  /// Tracking goes on with another entry: a pen clicks.
  switchEntry('sounds/switch.m4a'),

  /// Tracking stops: a suspended chord resolves.
  stop('sounds/stop.m4a');

  const Cue(this.asset);

  /// The file under `assets/`.
  final String asset;
}

/// Plays the sounds of [Cue]s. The screen decides when, this only makes
/// them heard.
abstract interface class SoundPlayer {
  /// Plays the sound of [cue], cutting off whatever plays now.
  void play(Cue cue);

  /// Cuts off whatever plays now.
  void silence();
}

/// Plays nothing, e.g. in tests that do not listen.
final class SilentSoundPlayer implements SoundPlayer {
  const SilentSoundPlayer();

  @override
  void play(Cue cue) {}

  @override
  void silence() {}
}

/// Plays the sounds through the `audioplayers` package, one player per
/// sound, each loaded when the app starts so that it sounds without delay.
///
/// A sound that fails to load or play is logged and left out; the app goes
/// on without it.
final class AudioSoundPlayer implements SoundPlayer {
  AudioSoundPlayer({required this._log});

  final LogbookLog _log;
  final _players = <Cue, AudioPlayer>{};

  /// Loads every sound. Call it once before the first [play].
  Future<void> load() async {
    for (final sound in Cue.values) {
      final player = AudioPlayer(playerId: 'sound-${sound.name}');
      try {
        await player.setReleaseMode(ReleaseMode.stop);
        await player.setSource(AssetSource(sound.asset));
        _players[sound] = player;
      } on Object catch (e) {
        _log.error('sound_load_failed', {
          'sound': sound.name,
          'error': e.runtimeType.toString(),
        });
        await player.dispose();
      }
    }
    _log.debug('sounds_loaded', {'count': _players.length});
  }

  /// Counts every [play] and [silence], so that a sound still on its way
  /// is not started once a newer call has come.
  var _generation = 0;

  @override
  void play(Cue cue) {
    final generation = ++_generation;
    final player = _players[cue];
    if (player == null) {
      _log.warn('sound_skipped', {'sound': cue.name, 'reason': 'not_loaded'});
      return;
    }
    // A stopped player starts again from the beginning.
    _stopAll()
        .then((_) {
          if (generation != _generation) {
            _log.debug('sound_cut', {'sound': cue.name});
            return null;
          }
          _log.debug('sound_started', {'sound': cue.name});
          return player.resume();
        })
        .catchError((Object e) => _failed(cue.name, e));
  }

  @override
  void silence() {
    _generation++;
    _stopAll().catchError((Object e) => _failed('all', e));
  }

  Future<void> _stopAll() =>
      Future.wait([for (final player in _players.values) player.stop()]);

  void _failed(String sound, Object error) => _log.error('sound_failed', {
    'sound': sound,
    'error': error.runtimeType.toString(),
  });
}
