import 'dart:typed_data';

import '../library/plain_names.dart';

/// Names as the index has them: small letters, digits and what is between the words.
abstract final class Plain {
  /// What follows one title, one of its names, and an article that a name begins with. Whatever comes after them begins
  /// something. A space is only between two words.
  static const titleEnd = 0;
  static const nameEnd = 1;
  static const articleEnd = 2;
  static const space = 0x20;

  static const zero = 0x30;
  static const _nine = 0x39;
  static const _a = 0x61;
  static const _z = 0x7a;

  static bool isSign(int unit) => unit >= _a && unit <= _z || unit >= zero && unit <= _nine;
}

/// Words that names begin with and that people leave out, in the languages of most titles.
const _articles = {
  ...['the', 'a', 'an'],
  ...['der', 'die', 'das', 'den', 'ein', 'eine', 'de', 'het', 'een', 'det', 'en', 'ett'],
  ...['le', 'la', 'les', 'l', 'un', 'une', 'el', 'los', 'las', 'una', 'il', 'lo', 'gli', 'os', 'uma'],
};

const _apostrophes = {0x27, 0x60, 0x2018, 0x2019};
const _and = 0x26;

/// The words of [name]. Letters of other alphabets are left out, because nobody can type them here.
List<String> plainWords(String name) {
  final isPlain = name.codeUnits.every((unit) => unit < 0x80);
  final text = isPlain ? name.toLowerCase() : plainName(name);
  final words = <String>[];
  final word = StringBuffer();
  void end() {
    if (word.isNotEmpty) {
      words.add(word.toString());
      word.clear();
    }
  }

  for (final unit in text.codeUnits) {
    if (Plain.isSign(unit)) {
      word.writeCharCode(unit);
    } else if (!_apostrophes.contains(unit)) {
      end();
      if (unit == _and) {
        words.add('and');
      }
    } else if (const {'l', 'd'}.contains(word.toString())) {
      // An article in French and Italian: "L'Avventura".
      end();
    }
  }
  end();
  return words;
}

bool isArticle(String word) => _articles.contains(word);

/// How the index keeps a name of these [words], without its end.
Uint8List packWords(List<String> words) {
  final separator = words.length > 1 && isArticle(words.first) ? Plain.articleEnd : Plain.space;
  return Uint8List.fromList([
    for (final (index, word) in words.indexed) ...[
      if (index > 0) index == 1 ? separator : Plain.space,
      ...word.codeUnits,
    ],
  ]);
}
