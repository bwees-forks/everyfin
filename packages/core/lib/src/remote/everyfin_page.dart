import 'package:cast/cast.dart';
import 'package:jellyfin_api/jellyfin_api.dart';

import '../playback/playback.dart';
import '../preferences.dart';
import 'cast_page.dart';

/// The channel on which our own page takes what it should do, and says how it is. docs/design.md has all of it.
const everyfinNamespace = 'urn:x-cast:org.everyfin.cast';

/// Another phase counts as [opening], as nothing is known of it but that something goes on.
enum EveryfinPhase { ready, opening, playing, paused, waiting, trouble }

/// What the page needs to know of the person, because it does by itself what the player here does.
class CastWishes {
  const CastWishes({this.skip = const {}, this.is24Hour = true, this.language = 'en'});

  final Map<MediaSegmentType, SegmentAction> skip;
  final bool is24Hour;
  final String language;

  Json toJson() => {
    'skip': {for (final MapEntry(:key, :value) in skip.entries) key.value: value.name},
    'is24Hour': is24Hour,
    'language': language,
  };
}

/// Has [items] played there, in place of whatever is on. [run] names this wish, and the page repeats it with everything
/// that it says.
Json writePlay({
  required String run,
  required CastSender sender,
  required String version,
  required List<String> items,
  required int index,
  required Duration from,
  required TrackChoice tracks,
  required CastWishes wishes,
}) => {
  'type': 'play',
  'run': run,
  'server': {'address': '${sender.server}', 'user': sender.userId, 'token': sender.token},
  'device': {'name': sender.device, 'id': sender.deviceId, 'version': version},
  'items': items,
  'index': index,
  'at': toSeconds(from),
  'tracks': {'source': ?tracks.sourceId, 'audio': ?tracks.audioIndex, 'subtitle': ?tracks.subtitleIndex},
  'limit': sender.bitrate,
  'wishes': wishes.toJson(),
};

double toSeconds(Duration time) => time.inMilliseconds / Duration.millisecondsPerSecond;

/// How the page says that it is.
class EveryfinState {
  const EveryfinState._({
    required this.run,
    required this.phase,
    required this.trouble,
    required this.offer,
    required this.isTold,
    required this.index,
    required this.itemId,
    required this.tracks,
    required this.end,
    required this.place,
    required this.items,
    required this.streams,
  });

  /// Null when [message] is about something else.
  static EveryfinState? read(CastMessage message) => switch (message) {
    CastMessage(namespace: everyfinNamespace, words: {'type': 'state'} && final Json words) => EveryfinState._(
      run: words._find('run'),
      phase: EveryfinPhase.values.asNameMap()[words['phase']] ?? EveryfinPhase.opening,
      trouble: words._find('trouble'),
      offer: PersonPreferences.segmentTypes.where((type) => type.value == words['offer']).firstOrNull,
      isTold: words['isTold'] != false,
      index: words._find('index') ?? 0,
      itemId: words._find('item'),
      tracks: TrackChoice(
        sourceId: words._find('source'),
        audioIndex: words._find('audio'),
        subtitleIndex: words._find('subtitle'),
      ),
      end: words._findTime('end'),
      place: words._findTime('at'),
      items: words._find<List<Object?>>('items')?.whereType<String>().toList(),
      streams: words._find<List<Object?>>('streams')?.whereType<Json>().toList(),
    ),
    _ => null,
  };

  /// Null when nobody has sent anything yet.
  final String? run;
  final EveryfinPhase phase;

  /// `serverAway`, `signedOut`, `notAllowed` or `cannotPlay`.
  final String? trouble;

  /// What can be passed over right now. The next title is offered there as well, but here it has a button of its own.
  final MediaSegmentType? offer;

  /// Whether the server knows of everything that is over there.
  final bool isTold;
  final int index;
  final String? itemId;
  final TrackChoice tracks;
  final Duration end;
  final Duration place;

  /// Null when it is what the page said before.
  final List<String>? items;
  final List<Json>? streams;
}

extension on Json {
  T? _find<T>(String name) => switch (this[name]) {
    final T value => value,
    _ => null,
  };

  Duration _findTime(String name) => switch (this[name]) {
    final num seconds when seconds.isFinite => Duration(
      milliseconds: (seconds * Duration.millisecondsPerSecond).round(),
    ),
    _ => Duration.zero,
  };
}
