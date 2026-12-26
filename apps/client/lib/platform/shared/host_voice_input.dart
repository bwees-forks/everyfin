import 'package:flutter/services.dart';

import '../platform.dart';

/// Has the system listen, see `VoiceInput.kt` and `VoiceInput.swift`.
class HostVoiceInput implements VoiceInput {
  HostVoiceInput() {
    _channel.setMethodCallHandler(_hear);
  }

  static const _channel = MethodChannel('client/voice');

  void Function(String text)? _onText;

  Future<void> _hear(MethodCall call) async {
    if (call.method == 'text') {
      _onText?.call(call.arguments as String);
    }
  }

  @override
  Future<Transcriber?> find() async => switch (await _channel.invokeMapMethod<String, String>('find')) {
    {'way': final way, 'name': final name} => Transcriber(VoiceWay.values.byName(way), name: name),
    _ => null,
  };

  @override
  Future<AccessAnswer> ask() async => AccessAnswer.values.byName((await _channel.invokeMethod<String>('ask'))!);

  @override
  Future<void> openSettings() => _channel.invokeMethod('openSettings');

  @override
  Future<List<String>> listen({required void Function(String text) onText}) async {
    _onText = onText;
    try {
      return (await _channel.invokeListMethod<String>('listen'))!;
    } on PlatformException catch (error) {
      throw VoiceFailure(error.message ?? error.code);
    } finally {
      if (_onText == onText) {
        _onText = null;
      }
    }
  }

  @override
  Future<void> finish() => _channel.invokeMethod('finish');

  @override
  Future<void> stop() {
    _onText = null;
    return _channel.invokeMethod('stop');
  }
}
