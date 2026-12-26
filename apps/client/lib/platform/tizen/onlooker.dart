import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import '../../constants.dart';

/// A thread of the app that only looks on, for builds for development. It goes on where the one that draws stands still, and
/// has a way of its own to the PC and to the disk. So what happened last is known, also when the TV has ended the app.
class Onlooker {
  Onlooker._(this.lines, this._isolate);

  /// How much of the end of the note is told after the next start, below its first line.
  static const _toldLines = 10;

  /// [note] is a file that is there for as long as somebody uses the app. One from last time means that the app has not
  /// ended by itself, and [onLeftOpen] gets the end of it.
  static Future<Onlooker> begin({
    required File note,
    required Uri bridge,
    required void Function(String last) onLeftOpen,
  }) async {
    if (note.existsSync()) {
      final lines = const LineSplitter().convert(await note.readAsString());
      onLeftOpen([...lines.take(1), ...lines.skip(max(1, lines.length - _toldLines))].join('\n  '));
    }
    final hello = ReceivePort();
    final isolate = await Isolate.spawn(_Look.new, (note.path, bridge, hello.sendPort));
    return Onlooker._(await hello.first as SendPort, isolate)..lines.send('The app was opened');
  }

  /// Takes lines for the note, from any thread of the app.
  final SendPort lines;
  final Isolate _isolate;

  /// The thread that draws is alive.
  void beat() => lines.send(_Word.beat);

  /// Something is about to happen, so it looks closely for [lookTime].
  void look() => lines.send(_Word.look);

  /// Nobody sees the app any more, and the TV may end it without a word. Comes back once that is told and noted.
  Future<void> leave() async {
    final noted = ReceivePort();
    lines.send((_Word.leave, noted.sendPort));
    await noted.first.timeout(longPulse, onTimeout: () => null);
    noted.close();
  }

  void comeBack() => lines.send(_Word.comeBack);

  /// Nothing plays any more, so nobody says that they are alive.
  void rest() => lines.send(_Word.rest);

  Future<void> end() async {
    final exit = ReceivePort();
    _isolate
      ..addOnExitListener(exit.sendPort)
      ..kill();
    await exit.first;
  }
}

enum _Word { beat, look, rest, leave, comeBack }

/// What goes on in that thread.
class _Look {
  _Look((String, Uri, SendPort) given) : _note = File(given.$1), _bridge = given.$2 {
    final port = ReceivePort()..listen(_hear);
    given.$3.send(port.sendPort);
    Timer.periodic(pulse, (_) => _turn());
  }

  static const _between = Duration(milliseconds: 250);
  static const _apart = Duration(seconds: 1);

  /// The thread that draws has the number of the program.
  static final _drawing = '/proc/self/task/$pid';

  final File _note;
  final Uri _bridge;

  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
  final _sinceTurn = Stopwatch()..start();
  final _sinceSample = Stopwatch()..start();
  final _sincePost = Stopwatch()..start();
  final _sinceLook = Stopwatch();

  /// Runs while the thread that draws is expected to say that it is alive.
  final _sinceBeat = Stopwatch();
  final _samples = <String>[];
  bool _isAway = false;

  /// What it counted at the last look, or null where that is long ago.
  ({int faults, int ticks, int read, int written})? _before;

  void _hear(Object? word) {
    switch (word) {
      case _Word.beat:
        _sinceBeat
          ..start()
          ..reset();
      case _Word.look:
        _sinceLook
          ..start()
          ..reset();
      case _Word.rest:
        _sinceBeat
          ..stop()
          ..reset();
      case (_Word.leave, final SendPort noted):
        _isAway = true;
        if (_note.existsSync()) {
          _note.deleteSync();
        }
        _post('Somebody left the app').whenComplete(() => noted.send(null)).ignore();
      case _Word.comeBack:
        _isAway = false;
        _write('Somebody came back to the app');
        unawaited(_post('Somebody came back to the app'));
      case final String line:
        _write(line);
    }
  }

  /// A line of what goes on ends what was noted of the time before it.
  void _write(String line) => _keep('${_clock()} $line', isNew: line.startsWith('A player goes'));

  void _keep(String line, {bool isNew = false}) {
    if (!_isAway) {
      _note.writeAsStringSync('$line\n', mode: isNew ? FileMode.write : FileMode.append);
    }
  }

  void _turn() {
    final gap = _sinceTurn.elapsed;
    _sinceTurn.reset();
    if (gap > longPulse) {
      _post('Another thread of the app stood still for ${gap.inMilliseconds} ms');
    }
    final isStill = _sinceBeat.isRunning && _sinceBeat.elapsed > longPulse;
    final isLooking = _sinceLook.isRunning && _sinceLook.elapsed < lookTime;
    if (!isStill && !isLooking) {
      _before = null;
    } else if (_sinceSample.elapsed >= _between) {
      _sinceSample.reset();
      final sample = _look(isStill ? _sinceBeat.elapsed : null);
      _samples.add(sample);
      _keep(sample);
    }
    if (_samples.isNotEmpty && _sincePost.elapsed >= _apart) {
      _sincePost.reset();
      _post('Looked on: ${_samples.join(' | ')}');
      _samples.clear();
    }
  }

  /// Memory in MB, with a `?` for what an old Linux does not count, and what the thread that draws does: `R` runs, `S` waits, and `D` waits for the disk or for memory.
  String _look(Duration? standstill) {
    final (memory, app, pages) = (_read('/proc/meminfo'), _read('/proc/self/status'), _read('/proc/vmstat'));
    String mb(String name, String table) => switch (_number('$name:', table)) {
      null => '?',
      final kb => '${kb ~/ 1000}',
    };
    // The name of the thread may have spaces in it.
    final facts = _read('$_drawing/stat').split(') ').last.split(' ');
    final now = (
      faults: int.tryParse(facts.elementAtOrNull(9) ?? '') ?? 0,
      ticks:
          (int.tryParse(facts.elementAtOrNull(11) ?? '') ?? 0) + (int.tryParse(facts.elementAtOrNull(12) ?? '') ?? 0),
      read: _number('pswpin', pages) ?? 0,
      written: _number('pswpout', pages) ?? 0,
    );
    final before = _before ?? now;
    _before = now;
    return [
      '${_clock()} free ${mb('MemAvailable', memory)}, swap free ${mb('SwapFree', memory)}, '
          'taken ${mb('VmRSS', app)}, own ${mb('RssAnon', app)}, files ${mb('RssFile', app)}, swapped ${mb('VmSwap', app)}',
      'pages from swap ${now.read - before.read}, to swap ${now.written - before.written}',
      'drawing thread ${facts.first}, ${now.ticks - before.ticks} ticks, ${now.faults - before.faults} faults',
      if (standstill != null) 'stands still for ${standstill.inMilliseconds} ms in ${_read('$_drawing/wchan')}',
    ].join('; ');
  }

  static String _clock() => DateTime.now().toIso8601String().substring(11, 22);

  static int? _number(String name, String table) =>
      int.tryParse(RegExp('^${RegExp.escape(name)}\\s*(\\d+)', multiLine: true).firstMatch(table)?[1] ?? '');

  static String _read(String path) {
    try {
      return File(path).readAsStringSync();
    } on FileSystemException {
      return '';
    }
  }

  Future<void> _post(String line) async {
    try {
      final request = await _client.postUrl(_bridge.resolve('/log'));
      request.headers.contentType = ContentType('text', 'plain', charset: 'utf-8');
      final body = utf8.encode(line);
      request.contentLength = body.length;
      request.add(body);
      await (await request.close()).drain<void>();
    } on IOException {
      // The note has it all the same.
    }
  }
}
