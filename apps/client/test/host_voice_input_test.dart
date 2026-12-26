import 'dart:io';

import 'package:client/platform/platform.dart';
import 'package:client/platform/shared/host_voice_input.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _channel = MethodChannel('client/voice');

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  void answer(String method, Object? Function() answer) =>
      messenger.setMockMethodCallHandler(_channel, (call) async => call.method == method ? answer() : null);

  Future<void> say(String text) => messenger.handlePlatformMessage(
    _channel.name,
    const StandardMethodCodec().encodeMethodCall(MethodCall('text', text)),
    (_) {},
  );

  test('knows who does it, and when nobody does', () async {
    final sut = HostVoiceInput();
    answer('find', () => null);
    expect(await sut.find(), isNull);

    answer('find', () => {'way': 'handedOn', 'name': 'Voices'});
    expect(
      await sut.find(),
      isA<Transcriber>().having((by) => (by.way, by.name), 'who', (VoiceWay.handedOn, 'Voices')),
    );
  });

  test('says what is understood until it is over', () async {
    final sut = HostVoiceInput();
    final texts = <String>[];
    answer('listen', () async {
      await say('dark');
      return ['dark city', 'dark citi'];
    });

    expect(await sut.listen(onText: texts.add), ['dark city', 'dark citi']);
    await say('later');
    expect(texts, ['dark']);
  });

  test('says why it does not listen', () async {
    answer('listen', () => throw PlatformException(code: 'voice', message: 'Another app has it'));

    await expectLater(
      HostVoiceInput().listen(onText: (_) {}),
      throwsA(isA<VoiceFailure>().having((failure) => failure.reason, 'reason', 'Another app has it')),
    );
  });

  for (final host in ['android/app/src/main/kotlin/org/everyfin/VoiceInput.kt', 'apple/neighbours/VoiceInput.swift']) {
    group(host.split('/').last, () {
      final code = File(host).readAsStringSync();
      Set<String> find(String pattern, String text) => {
        for (final match in RegExp(pattern).allMatches(text)) match[1]!,
      };

      test('answers all that is asked', () {
        final asked = find(
          r"_channel\s*\.invoke\w+(?:<.+>)?\(\s*'(\w+)'",
          File('lib/platform/shared/host_voice_input.dart').readAsStringSync(),
        );

        expect(asked, hasLength(6));
        expect(find(r'(?:case )?"(\w+)"(?: ->|:\n)', code), containsAll(asked));
        expect(code, contains(_channel.name));
        expect(code, contains('invokeMethod("text"'));
      });

      test('says where it goes in words that are known here', () {
        final ways = find('"way"(?: to |: )(.*)', code).expand((words) => find(r'"(\w+)"', words)).toSet()
          ..removeAll({'name', 'Apple'});

        expect({for (final way in VoiceWay.values) way.name}, containsAll(ways));
        expect(ways, isNotEmpty);
      });
    });
  }

  test('VoiceInput.swift answers with what the app knows', () {
    final swift = File('apple/neighbours/VoiceInput.swift').readAsStringSync();
    final answers = RegExp(r'isAllowed \? "(\w+)" : isFirst \? "(\w+)" : "(\w+)"').firstMatch(swift)!;

    expect([for (var i = 1; i <= 3; i++) AccessAnswer.values.byName(answers[i]!)], AccessAnswer.values);
  });

  for (final info in ['ios/Runner/Info.plist', 'macos/Info.plist']) {
    test('$info says what the voice is for, or Apple ends the app', () {
      final text = File(info).readAsStringSync();

      expect(text, contains('<key>NSMicrophoneUsageDescription</key>'));
      expect(text, contains('<key>NSSpeechRecognitionUsageDescription</key>'));
    });
  }
}
