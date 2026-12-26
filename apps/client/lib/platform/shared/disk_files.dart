import 'dart:io';
import 'dart:typed_data';

import 'package:core/core.dart';

/// [SpareFiles] in a folder of their own.
class DiskFiles implements SpareFiles {
  DiskFiles(this._folder);

  /// What a file is called until all of it is there, since the power may go before that.
  static const _unfinished = '.new';

  final Directory _folder;

  /// One change after the other, so that nothing comes back that was just forgotten.
  Future<void> _changes = Future.value();

  File _fileOf(String name) => File('${_folder.path}/$name');

  @override
  Future<Uint8List?> read(String name) async {
    try {
      return await _fileOf(name).readAsBytes();
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<void> write(String name, Uint8List bytes) => _change(() async {
    final next = await File('${_fileOf(name).path}$_unfinished').create(recursive: true);
    await next.writeAsBytes(bytes);
    await next.rename(_fileOf(name).path);
  });

  @override
  Future<void> keepOnly(Set<String> names) => _change(() async {
    await for (final file in _folder.list()) {
      if (!names.contains(file.uri.pathSegments.last)) {
        await file.delete();
      }
    }
  });

  /// A full disk only means that something has to come from the server again.
  Future<void> _change(Future<void> Function() work) => _changes = _changes.then((_) async {
    try {
      await work();
    } on FileSystemException {
      return;
    }
  });
}
