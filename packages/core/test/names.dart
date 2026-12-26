import 'package:core/core.dart';
import 'package:jellyfin_api/jellyfin_api.dart';

final namesAt = DateTime.utc(2026, 6, 10, 20);

String idOf(int number) => number.toRadixString(16).padLeft(32, '0');

NamedTitle newTitle(
  int number,
  String name, {
  BaseItemKind kind = BaseItemKind.movie,
  int? year,
  String libraryId = 'films',
}) => NamedTitle(id: idOf(number), name: name, kind: kind, year: year, libraryId: libraryId);

NamesHeader newHeader() => NamesHeader(limit: '[]', loadedAt: namesAt, checkedAt: namesAt);

extension Build on NameIndexBuilder {
  NameIndex build() => NameIndex.read(pack(newHeader()))!;
}

/// Titles with their place among these [names] as their number.
NameIndex newIndex(List<String> names) {
  final builder = NameIndexBuilder()..beginList();
  for (final (number, name) in names.indexed) {
    builder.add(newTitle(number, name));
  }
  return builder.build();
}

/// What the number keys with these [digits] type.
String keysOf(String digits) => digits.split('').map(numberKey).join();
