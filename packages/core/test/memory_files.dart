import 'dart:typed_data';

import 'package:core/core.dart';

class MemoryFiles implements SpareFiles {
  final files = <String, Uint8List>{};

  @override
  Future<Uint8List?> read(String name) async => files[name];

  @override
  Future<void> write(String name, Uint8List bytes) async => files[name] = bytes;

  @override
  Future<void> keepOnly(Set<String> names) async => files.removeWhere((name, _) => !names.contains(name));
}
