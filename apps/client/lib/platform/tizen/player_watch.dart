import 'dart:async';
import 'dart:io';

import 'package:video_player_videohole/video_player_platform_interface.dart' show ClosedStep;

import '../../constants.dart';
import '../shared/playlist_relay.dart';
import 'onlooker.dart';

/// Writes down what the player of a TV takes long over, and what else was going on then.
class PlayerWatch {
  PlayerWatch({
    required void Function(String line) log,
    required LoopbackRelay relay,
    required int Function() countEvents,
    String Function() describeHeld = _nothing,
    this.isThorough = false,
    Future<String> Function(String path) read = _readFile,
    DateTime Function() now = DateTime.now,
  }) : _log = log,
       _relay = relay,
       _countEvents = countEvents,
       _describeHeld = describeHeld,
       _read = read,
       _now = now {
    if (isThorough) {
      relay.onAnswered = (answer) => unawaited(_tell('The app gave the player $answer'));
    }
  }

  /// What is always written down by a thorough one. The rest comes too often.
  static const _told = {'create', 'prepare', 'dispose', 'seekTo'};

  /// What is always written down, because nobody knows which TVs want it.
  static const _rare = 'create on the thread that draws';

  /// A place in the video that the player is still on its way to. How long that takes is in the log already.
  static const _jump = 'jump';

  /// When a thorough one looks again after a player has gone: some of its memory comes back late.
  static const _lookAgain = [Duration(seconds: 1), Duration(seconds: 5)];

  final void Function(String line) _log;
  final LoopbackRelay _relay;

  /// What the player has said by itself until now.
  final int Function() _countEvents;

  /// What the app has in memory for pages and players.
  final String Function() _describeHeld;
  final Future<String> Function(String path) _read;
  final DateTime Function() _now;

  /// Also writes down what does not take long, and when the app stood still. Only for development builds.
  final bool isThorough;

  /// What the player was asked and has not answered yet.
  final _calls = <({String name, DateTime since})>[];
  late final _pulse = Pulse(_log, onBeat: () => onlooker?.beat());
  Timer? _rest;

  /// Only a thorough one has it, once it is there.
  Onlooker? onlooker;

  /// The player was asked [name], and [time] is what it takes over that.
  Future<void> follow(String name, Future<Duration> time) async {
    final call = (name: name, since: _now());
    _calls.add(call);
    _keepAwake();
    if (name == _jump) {
      await time;
      _calls.remove(call);
      return;
    }

    final patience = Timer.periodic(longCall, (timer) {
      // After one second, two, four and so on.
      if (timer.tick & (timer.tick - 1) == 0) {
        unawaited(_tell('The player still works on $name'));
      }
    });
    final taken = await time;
    patience.cancel();
    _calls.remove(call);
    if (taken > slowCall || name == _rare) {
      _log('The player took ${taken.inMilliseconds} ms over $name');
    }
    if (isThorough && _told.contains(name)) {
      await _tell('The player is done with $name after ${taken.inMilliseconds} ms');
    }
  }

  /// A player goes, by these [steps].
  Future<void> followClosing(Future<List<ClosedStep>> steps) async {
    if (isThorough) {
      onlooker?.look();
      unawaited(_tell('A player goes'));
    }
    final done = await steps;
    for (final (:step, :code, time: _) in done) {
      if (code != 0) {
        _log('The TV answered $code when it was told to ${step.name} its player');
      }
    }
    if (!isThorough) {
      return;
    }

    final taken = [for (final (:step, :time, code: _) in done) '${step.name} ${time.inMilliseconds} ms'];
    await _tell('The player is gone (${taken.join(', ')})');
    for (final wait in _lookAgain) {
      Timer(wait, () => unawaited(_tell('A player was gone ${showSeconds(wait)} ago')));
    }
  }

  /// Nobody asks a player anything while it is paused, or gone.
  void _keepAwake() {
    if (!isThorough) {
      return;
    }

    _rest?.cancel();
    _rest = Timer(pulseRest, rest);
    _pulse.start();
  }

  void rest() {
    _rest?.cancel();
    _pulse.stop();
    onlooker?.rest();
  }

  Future<void> _tell(String what) async {
    final now = _now();
    final calls = [for (final (:name, :since) in _calls) '$name for ${showSeconds(now.difference(since))}'];
    final answers = [for (final answer in _relay.answers) '$answer'];
    final events = _countEvents();
    final held = _describeHeld();
    final [memory, app, load] = await Future.wait(
      const ['/proc/meminfo', '/proc/self/status', '/proc/loadavg'].map(_read),
    );
    final line =
        '$what, at ${now.toIso8601String().substring(11, 23)}. Open: ${_list(calls)}. The app answers: ${_list(answers)}. '
        '${held.isEmpty ? '' : 'It holds: $held. '}'
        'Free: ${_find('MemAvailable', memory)}, taken: ${_find('VmRSS', app)}, swapped: ${_find('VmSwap', app)}. '
        'Busy: ${load.split(' ').first}. Events: $events';
    onlooker?.lines.send(line);
    _log(line);
  }

  static String _nothing() => '';

  static String _list(List<String> what) => what.isEmpty ? 'nothing' : what.join(', ');

  static String _find(String name, String table) =>
      RegExp('^$name:\\s*(\\d+ kB)', multiLine: true).firstMatch(table)?[1] ?? 'unknown';

  static Future<String> _readFile(String path) async {
    try {
      return await File(path).readAsString();
    } on FileSystemException {
      return '';
    }
  }
}

/// Says when the thread that draws did not get to do anything for a while. See [Onlooker] for the others: where they stand
/// still as well, the TV has no time for the app.
class Pulse {
  Pulse(this._log, {required void Function() onBeat}) : _onBeat = onBeat;

  final void Function(String line) _log;
  final void Function() _onBeat;
  Timer? _timer;

  void start() {
    if (_timer != null) {
      return;
    }

    final watch = Stopwatch()..start();
    _timer = Timer.periodic(pulse, (_) {
      final gap = watch.elapsed;
      watch.reset();
      _onBeat();
      if (gap > longPulse) {
        _log('The app stood still for ${gap.inMilliseconds} ms');
      }
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
