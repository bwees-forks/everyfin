import 'package:core/core.dart';
import 'package:flutter/services.dart';

/// The settings and sign-ins on an Apple TV, where no file of an app is safe, see `Kept.swift`. They are kept as a whole.
class KeptStore implements KeyValueStore {
  KeptStore._(this._values);

  static const _channel = MethodChannel('client/kept');

  /// tvOS ends an app that keeps a megabyte in there, and warns it from half of that on. These are characters, and few of them
  /// take more than a byte.
  static const _most = 400 << 10;

  static Future<KeptStore> open() async => KeptStore._((await _channel.invokeMapMethod<String, String>('recall'))!);

  final Map<String, String> _values;
  Future<void> _lastWrite = Future.value();

  @override
  String? read(String key) => _values[key];

  @override
  Future<void> write(String key, String? value) async {
    if (value == null) {
      _values.remove(key);
    } else {
      _requireRoom(key, value);
      _values[key] = value;
    }
    await _save();
  }

  @override
  Future<void> removeAll(String prefix) {
    _values.removeWhere((key, _) => key.startsWith(prefix));
    return _save();
  }

  @override
  Future<void> flush() => _lastWrite.onError((_, _) {});

  /// What is too long never gets in, or nothing else could be kept from then on.
  void _requireRoom(String key, String value) {
    final others = _values.entries.where((entry) => entry.key != key);
    final length = others.fold(key.length + value.length, (sum, entry) => sum + entry.key.length + entry.value.length);
    if (length > _most) {
      throw PlatformException(code: 'full', message: 'No room to keep $key: $length');
    }
  }

  Future<void> _save() => _lastWrite = _channel.invokeMethod<void>('keep', _values);
}
