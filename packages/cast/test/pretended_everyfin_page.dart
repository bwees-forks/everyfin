import 'dart:async';

import 'package:cast/cast.dart';

import 'pretended_device.dart';

/// Our own page as far as an app sees it. site/public/cast/ has the real one, and tool/cast_page_words.json what both say.
class PretendedEveryfinPage extends PretendedPage {
  /// It hears nothing before it is up, which takes as long as it [wakes], and never when that is null. [ask] says what is
  /// wrong when it wants something from the server, such as `serverAway`, or null. [onReport] hears what it tells the
  /// server, which takes the [reportTime] to hear of an end.
  PretendedEveryfinPage({
    required this.now,
    required this.ask,
    required this.onReport,
    required this.reportTime,
    Duration? wakes = const Duration(milliseconds: 500),
  }) : super('Everyfin') {
    if (wakes != null) {
      Timer(wakes, () {
        _isUp = true;
        _tell(isWhole: true);
      });
    }
  }

  static const namespace = 'urn:x-cast:org.everyfin.cast';
  static const _tells = Duration(seconds: 5);
  static const _triesAgain = Duration(seconds: 5);

  final DateTime Function() now;
  final String? Function(Json play) ask;
  final void Function(Json play, {required String id, required double at, required bool isOver}) onReport;
  final Duration Function() reportTime;

  /// How long each title takes to move, and how long it is, in seconds.
  Duration loads = const Duration(seconds: 1);
  double length = 40 * 60;

  /// Everything that it was asked, without the greetings.
  final asked = <Json>[];
  int greetings = 0;

  /// Hears everything and says nothing.
  bool isDeaf = false;
  bool _isUp = false;
  Json play = const {};
  List<String> items = const [];
  int index = 0;
  String phase = 'ready';
  String? trouble;
  String? offer;
  double? aim;
  bool isTold = true;
  int audio = 1;
  int subtitle = -1;
  double _place = 0;
  late DateTime _since = now();
  Timer? _next;
  Timer? _beat;
  String? _told;

  double get place =>
      _place + (phase == 'playing' ? now().difference(_since).inMicroseconds / Duration.microsecondsPerSecond : 0);

  @override
  void hear(String sender, String namespace, Json words) {
    if (!_isUp || isDeaf || namespace != PretendedEveryfinPage.namespace) {
      return;
    }

    if (words['type'] == 'hello') {
      greetings++;
      return _tell(isWhole: true);
    }

    asked.add(words);
    switch (words) {
      case {'type': 'play', 'items': final List<Object?> items}:
        play = words;
        this.items = [...items.cast<String>()];
        _open(words['index']! as int, from: (words['at']! as num).toDouble(), tracks: words['tracks']! as Json);
      case {'type': 'add', 'items': final List<Object?> more}:
        items.insertAll(words['isNext'] == true ? index + 1 : items.length, more.cast<String>());
        phase == 'ready' ? _open(index + 1) : _tell(isWhole: true);
      case {'type': 'go', 'index': final int index}:
        _open(index);
      case {'type': 'seek', 'at': final num at}:
        aim = null;
        offer = null;
        change(phase, at: at.toDouble());
      case {'type': 'aim'}:
        aim = (words['at'] as num?)?.toDouble();
      case {'type': 'pause'}:
        change('paused');
      case {'type': 'resume'}:
        change('playing');
      case {'type': 'skip'}:
        offer = null;
        change(phase, at: place + 60);
      case {'type': 'tracks'}:
        _open(
          index,
          from: place,
          tracks: {'audio': words['audio'] ?? audio, 'subtitle': words['subtitle'] ?? subtitle},
        );
      case {'type': 'stop'}:
        finish();
    }
  }

  void change(String phase, {double? at}) {
    _place = at ?? place;
    _since = now();
    this.phase = phase;
    _beat?.cancel();
    if (phase == 'playing' || phase == 'paused') {
      onReport(play, id: items[index], at: _place, isOver: false);
      _beat = phase == 'playing' ? Timer.periodic(_tells, (_) => _tell()) : null;
    }
    _tell();
  }

  void offerToSkip(String? type) {
    offer = type;
    _tell();
  }

  /// The title comes to its end, and the next one begins by itself.
  void endTitle() {
    _place = length;
    _since = now();
    index + 1 < items.length ? _open(index + 1) : finish();
  }

  void finish() {
    _close();
    offer = null;
    change('ready');
  }

  void fail(String trouble) {
    _close();
    this.trouble = trouble;
    change('trouble');
    if (trouble == 'serverAway') {
      _next = Timer(_triesAgain, _tryAgain);
    }
  }

  /// Says nothing before it comes to something.
  void _tryAgain() {
    final last = ask(play);
    last == 'serverAway' ? _next = Timer(_triesAgain, _tryAgain) : _open(index, from: _place);
  }

  void _open(int index, {double from = 0, Json tracks = const {}}) {
    _close();
    this.index = index;
    offer = null;
    audio = tracks['audio'] as int? ?? 1;
    subtitle = tracks['subtitle'] as int? ?? -1;
    change('opening', at: from);
    _next = Timer(loads, () => ask(play) == null ? change('playing') : fail(ask(play)!));
  }

  bool get _hasTitle => const {'playing', 'paused', 'waiting'}.contains(phase);

  void _close() {
    _next?.cancel();
    trouble = null;
    if (_hasTitle) {
      isTold = false;
      final (id, at) = (items[index], place);
      Timer(reportTime(), () {
        onReport(play, id: id, at: at, isOver: true);
        isTold = true;
        _tell();
      });
    }
  }

  void _tell({bool isWhole = false}) {
    if (!_isUp) {
      return;
    }

    final hasTitle = _hasTitle;
    final told = '${play['run']} ${hasTitle ? items[index] : null}';
    final isNew = told != _told;
    _told = told;
    say(namespace, {
      'type': 'state',
      'version': 1,
      'run': play['run'],
      'phase': phase,
      'index': index,
      'trouble': trouble,
      'offer': offer,
      'isTold': isTold,
      if (hasTitle) ...{
        'item': items[index],
        'source': items[index],
        'audio': audio,
        'subtitle': subtitle,
        'end': length,
      },
      'at': phase == 'ready' ? 0 : place,
      if (isWhole || isNew) ...{
        'items': items,
        'streams': [
          if (hasTitle) ...[
            {'Type': 'Audio', 'Index': 1, 'DisplayTitle': 'English'},
            {'Type': 'Audio', 'Index': 2, 'DisplayTitle': 'French'},
            {'Type': 'Subtitle', 'Index': 3, 'DisplayTitle': 'English'},
          ],
        ],
      },
    });
  }

  @override
  void end() {
    _next?.cancel();
    _beat?.cancel();
    _isUp = false;
  }
}
