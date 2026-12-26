import 'dart:typed_data';

import 'package:core/core.dart';
import 'package:jellyfin_api/jellyfin_api.dart';
import 'package:test/test.dart';

import 'names.dart';

Uint8List _pack(List<String> names) {
  final builder = NameIndexBuilder()..beginList();
  for (final (number, name) in names.indexed) {
    builder.add(newTitle(number, name));
  }
  return builder.pack(newHeader());
}

void main() {
  List<String> find(NameIndex sut, String typed, {String? libraryId, Set<String> first = const {}}) => [
    for (final hit in sut.find(typed, libraryId: libraryId, first: first).hits) hit.title.name,
  ];

  group('find', () {
    for (final (typed, name) in [
      ('dark', 'The Dark Knight'),
      ('knig', 'The Dark Knight'),
      ('the dark', 'The Dark Knight'),
      ('thedark', 'The Dark Knight'),
      ('DARK K', 'The Dark Knight'),
      ('amelie', 'Amélie'),
      ('amé', 'Amélie'),
      ('spider man', 'Spider-Man'),
      ('spiderman', 'Spider-Man'),
      ('schindlers', "Schindler's List"),
      ('avventura', "L'Avventura"),
      ('fast and', 'Fast & Furious'),
      ('24', '24'),
      ('strasse', 'Die Straße'),
      ('tokyo', '東京 Tokyo Story'),
    ]) {
      test('has "$name" for "$typed"', () => expect(find(newIndex([name, 'Zulu']), typed), [name]));
    }

    for (final (keys, name) in [
      ('3275', 'The Dark Knight'),
      ('8433275', 'The Dark Knight'),
      ('84303275', 'The Dark Knight'),
      ('24', '24'),
      ('1917', '1917'),
      ('86453', '8 Mile'),
      ('806453', '8 Mile'),
      ('73736', 'Se7en'),
      ('2001', '2001: A Space Odyssey'),
      ('2732051', 'Area 051'),
      ('9255', 'WALL·E'),
    ]) {
      test('has "$name" for the number keys $keys', () => expect(find(newIndex([name, 'Zulu']), keysOf(keys)), [name]));
    }

    test('takes number keys and letters together', () {
      expect(find(newIndex(['Dark', 'Earth', 'Fargo']), '${numberKey('3')}a'), ['Dark', 'Earth', 'Fargo']);
      expect(find(newIndex(['Dark', 'Earth', 'Fargo']), 'd${keysOf('27')}'), ['Dark']);
    });

    test('takes a digit that was not a number key for nothing else', () {
      expect(find(newIndex(['Dark', '3 Days']), '3'), ['3 Days']);
    });

    test('finds only what begins with it, and nothing inside of a word', () {
      expect(find(newIndex(['Up', 'Cup', 'Upgrade']), 'up'), ['Up', 'Upgrade']);
    });

    for (final typed in ['', ' ', '-', 'д', 'тень dark', '東京', 'xyz']) {
      test('finds nothing for "$typed"', () => expect(find(newIndex(['Dark', '東京 Tokyo Story']), typed), isEmpty));
    }

    test('knows that a word is over after a space or a zero', () {
      final sut = newIndex(['Items', 'It', 'It Follows', 'Hit It']);
      expect(find(sut, 'it '), ['It', 'It Follows', 'Hit It']);
      expect(find(sut, keysOf('480')), ['It', 'It Follows', 'Hit It']);
    });

    test('takes a zero before anything else for nothing but itself', () {
      final sut = newIndex(['Dark City', '007', 'Harbour 0']);
      expect(find(sut, keysOf('0')), ['007', 'Harbour 0']);
      expect(find(sut, keysOf('007')), ['007']);
      expect(find(sut, keysOf('02')), isEmpty);
    });

    test('begins with what is called just that, and ends with what has it further on', () {
      final sut = newIndex(['The Last Ark', 'Arkham', 'Lost Ark', 'The Arkansas Story', 'Ark']);
      expect(find(sut, 'ark'), ['Ark', 'Arkham', 'The Arkansas Story', 'The Last Ark', 'Lost Ark']);
    });

    test('has what somebody is watching in front of what fits as well', () {
      final sut = newIndex(['Dark One', 'Dark Two', 'Dark Three', 'One Dark', 'Two Dark', 'Dark']);
      expect(find(sut, 'dark', first: {idOf(2), idOf(4)}), [
        'Dark',
        'Dark Three',
        'Dark One',
        'Dark Two',
        'Two Dark',
        'One Dark',
      ]);
    });

    test('finds a title by its other names, but once', () {
      final sut =
          (NameIndexBuilder()
                ..beginList()
                ..add(newTitle(1, 'Spirited Away'), otherNames: ['Spirited Away', 'Sen to Chihiro']))
              .build();
      expect(find(sut, 'chih'), ['Spirited Away']);
      expect(find(sut, 's'), ['Spirited Away']);
    });

    test('stays in a library', () {
      final sut =
          (NameIndexBuilder()
                ..beginList()
                ..add(newTitle(1, 'Dark', libraryId: 'films'))
                ..add(newTitle(2, 'Dark Matter', libraryId: 'series')))
              .build();
      expect(find(sut, 'dark', libraryId: 'series'), ['Dark Matter']);
      expect(find(sut, 'dark', libraryId: 'music'), isEmpty);
    });

    test('has a title once that is in several libraries', () {
      final sut =
          (NameIndexBuilder()
                ..beginList()
                ..add(newTitle(1, 'Dark', libraryId: 'films'))
                ..beginList()
                ..add(newTitle(1, 'Dark', libraryId: 'classics'))
                ..add(newTitle(2, 'Dark Matter', libraryId: 'classics')))
              .build();
      expect(find(sut, 'dark'), ['Dark', 'Dark Matter']);
      expect(find(sut, 'dark', libraryId: 'films'), ['Dark']);
      expect(find(sut, 'dark', libraryId: 'classics'), ['Dark', 'Dark Matter']);
    });

    test('has no more than asked for', () {
      final sut = newIndex([for (var i = 0; i < 50; i++) 'Dark $i']);
      expect(sut.find('dark', most: 6).hits, hasLength(6));
    });

    test('says how it reads the number keys, and which words are meant', () {
      final hits = newIndex(['The Dark Knight', 'Fargo', 'Earthsea']).find(keysOf('327')).hits;
      expect(
        [for (final hit in hits) (hit.reading, hit.word)],
        [('dar', 'dark'), ('far', 'fargo'), ('ear', 'earthsea')],
      );
      final (:reading, :word) = switch (newIndex(['The Dark Knight']).find(keysOf('32755')).hits.single) {
        NameHit(:final reading, :final word) => (reading: reading, word: word),
      };
      expect((reading, word), ('dark k', 'dark knight'));
    });

    test('knows what can follow', () {
      final sut = newIndex(['Dark', 'Dart', 'Da Vinci', 'Zulu']);
      expect(sut.find('da').next, {'r', 'v'});
      expect(sut.find('dark').next, isEmpty);
    });
  });

  test('has all that a card needs', () {
    final sut =
        (NameIndexBuilder()
              ..beginList()
              ..add(newTitle(7, 'Дом Tower', kind: BaseItemKind.series, year: 2019)))
            .build();
    final item = sut.find('tower').hits.single.title.toItem();
    expect((item.id, item.name, item.type, item.productionYear), (idOf(7), 'Дом Tower', BaseItemKind.series, 2019));
  });

  test('mixes its lists, the first of each one first', () {
    final builder = NameIndexBuilder();
    for (final names in [
      ['Dark 1', 'Dark 2', 'Dark 3'],
      ['Dark A'],
    ]) {
      builder.beginList();
      for (final name in names) {
        builder.add(newTitle(name.hashCode & 0xff, name));
      }
    }
    expect(find(builder.build(), 'dark'), ['Dark 1', 'Dark A', 'Dark 2', 'Dark 3']);
  });

  test('leaves out what nobody can type, and what is no title', () {
    final sut = NameIndexBuilder()
      ..beginList()
      ..add(newTitle(1, '東京物語'))
      ..add(newTitle(2, ''))
      ..add(newTitle(3, 'Dark', kind: BaseItemKind.genre))
      ..add(const NamedTitle(id: 'short', name: 'Dark', kind: BaseItemKind.movie));
    expect(sut.length, 0);
    expect(find(sut.build(), 'dark'), isEmpty);
  });

  test('changes a few titles and keeps the rest', () {
    final old = newIndex(['Dark', 'Dune', 'Dogma']);
    final sut =
        (NameIndexBuilder(old)
              ..beginList()
              ..add(newTitle(1, 'Dune: Part One'))
              ..add(newTitle(9, 'Drive', libraryId: 'more'))
              ..addAll(old, without: {idOf(1), idOf(2)}))
            .build();
    expect(find(sut, 'd'), ['Dune: Part One', 'Dark', 'Drive']);
    expect(find(sut, 'd', libraryId: 'films'), ['Dark', 'Dune: Part One'].reversed);
    expect(find(sut, 'd', libraryId: 'more'), ['Drive']);
  });

  group('read', () {
    test('is the same as before', () {
      final header = newHeader();
      final sut = NameIndex.read(_pack(['Dark', 'Dune']))!;
      expect(find(sut, 'd'), ['Dark', 'Dune']);
      expect((sut.header.limit, sut.header.loadedAt), (header.limit, header.loadedAt.toLocal()));
    });

    for (final (what, spoil) in <(String, Uint8List Function(Uint8List))>[
      ('nothing', (_) => Uint8List(0)),
      ('only its beginning', (bytes) => bytes.sublist(0, 90)),
      ('something else', (bytes) => bytes..[0] = 0),
      ('a header that says nothing', (bytes) => bytes..fillRange(20, 30, 0xff)),
      ('a header without its facts', (bytes) => bytes..setAll(20, '{"limit":0      '.codeUnits)),
    ]) {
      test('has nothing of $what', () {
        expect(NameIndex.read(spoil(_pack(['Dark', 'Dune']))), isNull);
      });
    }
  });
}
