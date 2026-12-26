import 'package:core/core.dart';
import 'package:test/test.dart';

import 'names.dart';

void main() {
  final sut = newIndex([
    'The Lord of the Rings: The Fellowship of the Ring',
    'Star Trek',
    "Ocean's Eleven",
    'Rocky II',
    'Amélie',
    'The Dark Knight',
    'Knives Out',
    'It',
  ]);

  for (final (heard, name) in [
    (['the dark knight'], 'the dark knight'),
    (['Dark'], 'Dark'),
    (['star treck'], 'star trek'),
    (['the dark night'], 'dark knight'),
    (['lord of the wrings'], 'lord of the rings'),
    (["Ocean's 11"], 'oceans eleven'),
    (['Rocky 2'], 'rocky ii'),
    (['a melee', 'amelie'], 'amelie'),
    (['knifes out'], 'knives out'),
    (['nights out', 'knifes out'], 'knives out'),
  ]) {
    test('takes "${heard.join('" or "')}" for "$name"', () => expect(sut.understand(heard), name));
  }

  for (final heard in [
    <String>[],
    ['what is on tonight'],
    ['ot'],
    ['тень'],
  ]) {
    test('makes nothing of $heard', () => expect(sut.understand(heard), isNull));
  }
}
