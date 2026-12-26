import 'dart:math';
import 'dart:typed_data';

import 'name_index.dart';
import 'plain_text.dart';

/// Whoever writes down what is said has the choice between "Ocean's 11" and "Ocean's Eleven", or "Rocky 2" and "Rocky II".
const _numbers = {
  ...{'one': '1', 'two': '2', 'three': '3', 'four': '4', 'five': '5', 'six': '6', 'seven': '7', 'eight': '8'},
  ...{'nine': '9', 'ten': '10', 'eleven': '11', 'twelve': '12', 'thirteen': '13'},
  ...{'ii': '2', 'iii': '3', 'iv': '4', 'v': '5', 'vi': '6', 'vii': '7', 'viii': '8', 'ix': '9', 'x': '10'},
};

/// How many wrong letters a name may have, by how long what was heard is. Among short words too many are alike.
int _slipsIn(int length) => length < 4 ? 0 : min(4, length ~/ 4);

/// Finds out what somebody most likely said.
extension HeardNames on NameIndex {
  /// Out of what was [heard], the most likely first. When nothing is called like that it is the name that comes closest,
  /// as far as it goes: "Star Treck" is "star trek". Null when none does.
  String? understand(List<String> heard) {
    for (final text in heard) {
      if (find(text, most: 1).hits.isNotEmpty) {
        return text;
      }
    }

    ({String name, int slips})? best;
    for (final text in heard) {
      final said = _Said(_withoutArticle(plainWords(text)));
      // Another one has to be closer, not as close.
      final close = said.findClosest(names, slips: best == null ? _slipsIn(said.length) : best.slips - 1);
      best = close ?? best;
    }
    return best?.name;
  }
}

List<String> _withoutArticle(List<String> words) =>
    words.length > 1 && isArticle(words.first) ? words.sublist(1) : words;

/// The words that were heard, as one row of letters: "spider man" is Spiderman as well.
class _Said {
  factory _Said(List<String> words) {
    final letters = _join(words);
    return _Said._(Uint8List.fromList(letters.codeUnits), _signsIn(letters));
  }

  _Said._(this._letters, this._signs);

  final Uint8List _letters;

  /// Which letters there are, one bit each.
  final int _signs;

  int get length => _letters.length;

  static String _join(Iterable<String> words) => words.map((word) => _numbers[word] ?? word).join();

  static int _signsIn(String letters) => letters.codeUnits.fold(0, (signs, unit) => signs | 1 << (unit & 0x1f));

  static int _countBits(int bits) {
    var count = 0;
    for (var left = bits; left != 0; left &= left - 1) {
      count++;
    }
    return count;
  }

  /// The first of those that differ least, up to the end of the word where that is. Null when all have more [slips].
  ({String name, int slips})? findClosest(Iterable<List<String>> names, {required int slips}) {
    ({String name, int slips})? best;
    if (slips <= 0) {
      return null;
    }

    for (final words in names) {
      final most = best == null ? slips : best.slips - 1;
      if (_countBits(_signs & ~_signsIn(_join(words))) > most) {
        continue;
      }

      for (var start = 0; start < words.length; start++) {
        final found = _compare(words.sublist(start), most: best == null ? slips : best.slips - 1);
        best = found ?? best;
        if (best?.slips == 0) {
          return best;
        }
      }
    }
    return best;
  }

  /// How many letters have to be put in, taken out or changed to make this the beginning of [words]. Null when it takes
  /// more than [most].
  ({String name, int slips})? _compare(List<String> words, {required int most}) {
    var costs = List.generate(length + 1, (index) => index);
    ({String name, int slips})? best;
    for (final (index, word) in words.indexed) {
      for (final sign in _join([word]).codeUnits) {
        final next = List.filled(length + 1, costs.first + 1);
        for (var at = 1; at <= length; at++) {
          final change = costs[at - 1] + (_letters[at - 1] == sign ? 0 : 1);
          next[at] = min(change, min(costs[at], next[at - 1]) + 1);
        }
        costs = next;
        if (costs.reduce(min) > most) {
          return best;
        }
      }
      // Only whole words are something that people say.
      if (costs.last <= (best == null ? most : best.slips - 1)) {
        best = (name: words.take(index + 1).join(' '), slips: costs.last);
      }
    }
    return best;
  }
}
