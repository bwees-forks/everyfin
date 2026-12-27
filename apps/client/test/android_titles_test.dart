import 'dart:io';

import 'package:client/platform/android/android_titles.dart';
import 'package:client/platform/platform.dart';
import 'package:core/core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../packages/core/test/fake_folder.dart';
import 'harness.dart';

/// What Android is told of downloads. What it does with that is tested in `TitlesTest.kt`.
void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('client/titles');

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('what comes by itself waits until Android has time for it, and whenever that is over', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    Future<void> hold({required bool isHeld}) async {
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('hold', isHeld)),
        (_) {},
      );
      await pumpEventQueue();
    }

    FetchOrder newOrder(String name, {bool isAsked = false}) => FetchOrder(
      name: name,
      uri: Uri.parse('http://server/$name'),
      authorization: 'me',
      lane: FetchLane.videos,
      isAsked: isAsked,
    );

    final sut = AndroidTitles(MemoryLogger(), isLineCostly: () => false);
    final fetcher = sut.openFetcher(MemoryFolder(), now: () => DateTime(2026));
    final begun = <String>[];
    fetcher.reports.where((report) => report.phase == FetchPhase.running).listen((report) => begun.add(report.name));

    await fetcher.want([newOrder('film', isAsked: true), newOrder('episode')]);
    await pumpEventQueue();
    expect(begun, ['film']);

    await hold(isHeld: false);
    expect(begun, ['film', 'episode']);

    await hold(isHeld: true);
    await fetcher.want([newOrder('other')]);
    await pumpEventQueue();
    expect(begun, ['film', 'episode']);
  });

  test('Android hears what somebody pressed for apart from what comes by itself, in words that it knows', () async {
    final told = <Object?>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'tell') {
        told.add(call.arguments);
      }
      return null;
    });
    const film = DownloadNews(title: 'A film', kind: 'Downloads', isRunning: true, mayCost: false, pause: 'Pause');
    const written = {
      'title': 'A film',
      'detail': null,
      'kind': 'Downloads',
      'share': null,
      'isRunning': true,
      'mayCost': false,
      'pause': 'Pause',
    };
    final sut = AndroidTitles(MemoryLogger(), isLineCostly: () => false);

    await sut.tell(asked: film, unasked: null);
    await sut.tell(asked: null, unasked: film);

    expect(told, [
      {'asked': written, 'unasked': null},
      {'asked': null, 'unasked': written},
    ]);
    final kotlin = File('android/app/src/main/kotlin/org/everyfin/Titles.kt').readAsStringSync();
    expect(
      {for (final match in RegExp(r'said\["(\w+)"\]').allMatches(kotlin)) match[1]},
      {'asked', 'unasked', ...written.keys},
    );
  });
}
