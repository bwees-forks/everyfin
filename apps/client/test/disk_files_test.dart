import 'dart:io';
import 'dart:typed_data';

import 'package:client/platform/shared/disk_files.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory folder;
  late DiskFiles sut;

  final some = Uint8List.fromList([1, 2, 3]);

  setUp(() {
    folder = Directory.systemTemp.createTempSync('spare');
    sut = DiskFiles(Directory('${folder.path}/names'));
  });
  tearDown(() => folder.deleteSync(recursive: true));

  List<String> listed() => [
    for (final file in Directory('${folder.path}/names').listSync()) file.uri.pathSegments.last,
  ];

  test('has nothing at first', () async => expect(await sut.read('a'), isNull));

  test('reads what was written last', () async {
    await sut.write('a', Uint8List(9));
    await sut.write('a', some);

    expect(await sut.read('a'), some);
    expect(listed(), ['a']);
  });

  test('forgets all but what it is told', () async {
    await sut.write('a', some);
    await sut.write('b', some);
    await sut.keepOnly({'b'});

    expect(listed(), ['b']);
  });

  test('forgets what was still being written', () async {
    await [sut.write('a', some), sut.keepOnly(const {})].wait;

    expect(listed(), isEmpty);
  });

  test('gets over a disk that takes nothing', () async {
    File('${folder.path}/names').createSync();
    await sut.write('a', some);
    await sut.keepOnly(const {});

    expect(await sut.read('a'), isNull);
  });
}
