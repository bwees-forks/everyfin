import 'dart:async';

import 'package:client/components/button_row.dart';
import 'package:client/components/button_tiles.dart';
import 'package:client/components/hand_button.dart';
import 'package:client/constants.dart';
import 'package:client/icons.dart';
import 'package:client/screens/player/hand_buttons.dart';
import 'package:client/screens/player/offer_view.dart';
import 'package:client/screens/player/subtitle_wait.dart';
import 'package:client/screens/player/timeline.dart';
import 'package:client/screens/player_controls.dart';
import 'package:core/core.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'episodes.dart';
import 'harness.dart';
import 'live_tv_server.dart';
import 'test_mouse.dart';

const _upright = Size(390, 844);
const _lying = Size(844, 390);
const _tablet = Size(1180, 820);
const _window = Size(1280, 800);
const _narrowWindow = Size(700, 800);

/// Has its timeline as high up as [_narrowWindow].
const _lowWindow = Size(1280, 625);

/// Every form that the controls have, with the notch of a phone at one of its sides.
const _screens = <({String name, Size? window, Size? phone, EdgeInsets edges, double textScale})>[
  (name: 'a TV', window: null, phone: null, edges: EdgeInsets.zero, textScale: 1),
  (name: 'a computer', window: _window, phone: null, edges: EdgeInsets.zero, textScale: 1),
  (name: 'a narrow window', window: _narrowWindow, phone: null, edges: EdgeInsets.zero, textScale: 1),
  (name: 'a low window', window: Size(1000, 420), phone: null, edges: EdgeInsets.zero, textScale: 1),
  (name: 'a phone that lies', window: null, phone: _lying, edges: EdgeInsets.only(left: 47, bottom: 21), textScale: 1),
  (name: 'a small one', window: null, phone: Size(568, 320), edges: EdgeInsets.only(right: 47), textScale: 1),
  (name: 'one with large texts', window: null, phone: Size(640, 360), edges: EdgeInsets.zero, textScale: 2),
  (name: 'a phone held upright', window: null, phone: _upright, edges: EdgeInsets.only(top: 47), textScale: 1),
  (name: 'one with large texts', window: null, phone: _upright, edges: EdgeInsets.zero, textScale: 2),
  (name: 'a tablet that lies', window: null, phone: _tablet, edges: EdgeInsets.zero, textScale: 1),
  (name: 'one held upright', window: null, phone: Size(820, 1180), edges: EdgeInsets.zero, textScale: 1),
];

void main() {
  final line = find.byType(SubtitleWait);
  final picture = find.byKey(const ValueKey('video'));

  /// An episode whose Danish subtitles come when the test says so.
  Future<(TestContext, Completer<Object?>)> watch(
    WidgetTester tester, {
    Size? window,
    Size? phone,
    EdgeInsets edges = EdgeInsets.zero,
    double textScale = 1,
  }) async {
    final held = Completer<Object?>();
    final ctx = TestContext(tester, {...newSeriesAnswers(), 'GET /Videos/e1/e1/Subtitles/3/0/Stream.js': held});
    await ctx.start(window: window, phone: phone, edges: edges, textScale: textScale);
    await ctx.play(newEpisode(1));
    return (ctx, held);
  }

  Playback playback(TestContext ctx) => ctx.session.player.playback;

  /// So many [seconds] of the video. One that stands still for long is opened again.
  Future<void> watchFor(TestContext ctx, int seconds) async {
    for (var i = 0; i < seconds; i++) {
      ctx.platform.player.sessions.last.position += const Duration(seconds: 1);
      await ctx.settle();
    }
  }

  /// As the settings of somebody do.
  void turnOn(TestContext ctx) => unawaited(ctx.session.player.selectSubtitle(3));

  Future<void> chooseInMenu(TestContext ctx) async {
    final button = find.byIcon(AppIcons.subtitles);
    if (!ctx.platform.isNear) {
      await ctx.press([up, down, right, select]);
      await ctx.press([down, select]);
    } else if (ctx.platform.atHand.value.touch) {
      await ctx.fingers.tap(ctx.tester.getCenter(button));
      await ctx.settle();
      await ctx.fingers.tap(ctx.tester.getCenter(find.text('Danish')));
      await ctx.tester.pump();
    } else {
      final mouse = TestMouse(ctx);
      await mouse.click(button);
      await mouse.click(find.text('Danish'));
    }
  }

  Future<void> showControls(TestContext ctx) async {
    if (ctx.platform.atHand.value.touch) {
      await ctx.fingers.tap(ctx.tester.getCenter(picture));
      await ctx.settle();
    } else {
      await ctx.press([down]);
    }
  }

  /// Everything that has a place of its own on the screen.
  List<Rect> findPlaces(WidgetTester tester) => [
    for (final kind in [Timeline, ButtonRow, ButtonTile, HandButton, BroadButton, WhiteOffer, OfferView])
      for (final element in find.byType(kind).evaluate()) tester.getRect(find.byElementPredicate((e) => e == element)),
    for (final words in ['Episode 1', 'The Series · S1 E1']) ...[
      if (find.text(words).evaluate().isNotEmpty) tester.getRect(find.text(words).first),
    ],
  ];

  void expectClear(WidgetTester tester) {
    final own = find.descendant(of: line, matching: find.byType(RichText)).evaluate();
    final place = tester.getRect(find.byElementPredicate((element) => element == own.single));
    for (final element in find.byType(RichText).evaluate()) {
      if (element != own.single) {
        final other = tester.getRect(find.byElementPredicate((e) => e == element));
        final text = (element.widget as RichText).text.toPlainText();
        expect(place.overlaps(other), isFalse, reason: '"$text" at $other is on the line at $place');
      }
    }
    for (final kind in [TimelineTrack, BroadButton, ButtonTile, HandButton]) {
      for (final element in find.byType(kind).evaluate()) {
        final other = tester.getRect(find.byElementPredicate((e) => e == element));
        expect(place.overlaps(other), isFalse, reason: '$kind at $other is on the line at $place');
      }
    }
  }

  for (final (:name, :window, :phone, :edges, :textScale) in _screens) {
    final where = 'on $name${textScale > 1 ? ', $textScale' : ''} (${window ?? phone ?? 'TV'})';

    testWidgets('the line has room of its own $where, and nothing moves for it', (tester) async {
      final (ctx, held) = await watch(tester, window: window, phone: phone, edges: edges, textScale: textScale);
      final before = findPlaces(tester);
      turnOn(ctx);
      await tester.pump(const Duration(milliseconds: 100));
      expect(line, findsNothing);

      await ctx.settle(subtitlePatience);

      expect(find.text('Getting subtitles…'), findsOneWidget);
      expectClear(tester);
      expect(findPlaces(tester), before);
      await ctx.shoot('wait_${window ?? phone ?? 'tv'}_$textScale');
      held.complete(newSubtitleLines('Goddag'));
      await ctx.settle();
      expect(line, findsNothing);
      expect(findPlaces(tester), before);
      await ctx.finish();
    });

    for (final (moment, position) in [
      ('the intro', const Duration(seconds: 31)),
      ('the end', episodeLength - const Duration(seconds: 20)),
    ]) {
      testWidgets('what is offered in $moment stays clear of it $where', (tester) async {
        final (ctx, _) = await watch(tester, window: window, phone: phone, edges: edges, textScale: textScale);
        ctx.platform.player.sessions.last.position = position;
        await ctx.settle();
        if (find.byType(Timeline).evaluate().isEmpty) {
          await showControls(ctx);
        }
        final before = findPlaces(tester);

        turnOn(ctx);
        await ctx.settle(subtitlePatience + const Duration(milliseconds: 100));

        expect(ctx.session.player.offer.value, isNotNull);
        expect(line, findsOneWidget);
        expectClear(tester);
        expect(findPlaces(tester), before);
        await ctx.shoot('offer_${position.inSeconds}_${window ?? phone ?? 'tv'}_$textScale');
        await ctx.finish();
      });
    }
  }

  group('the line comes and goes with the controls', () {
    for (final (name, window, phone) in [('a TV', null, null), ('a phone that lies', null, _lying)]) {
      testWidgets('on $name, which subtitles that are on their way never bring', (tester) async {
        final (ctx, held) = await watch(tester, window: window, phone: phone);
        await watchFor(ctx, 6);
        expect(find.byType(Timeline), findsNothing);

        turnOn(ctx);
        await watchFor(ctx, 6);
        expect(find.byType(Timeline), findsNothing);
        expect(line, findsNothing);

        await showControls(ctx);
        expect(line, findsOneWidget);
        await watchFor(ctx, 6);
        expect(find.byType(Timeline), findsNothing);
        expect(line, findsNothing);

        await showControls(ctx);
        held.complete(newSubtitleLines('Goddag'));
        await ctx.settle();
        expect(find.text('Goddag'), findsOneWidget);
        expect(find.byType(Timeline), findsOneWidget);
        expect(line, findsNothing);
        await ctx.finish();
      });
    }

    for (final (name, window, phone) in [('a phone that lies', null, _lying), ('a tablet that lies', null, _tablet)]) {
      testWidgets('and stays where it is while those fade, on $name', (tester) async {
        final (ctx, _) = await watch(tester, window: window, phone: phone);
        turnOn(ctx);
        await ctx.settle(subtitlePatience);
        if (find.byType(Timeline).evaluate().isEmpty) {
          await showControls(ctx);
        }
        final place = tester.getRect(line);

        await ctx.fingers.tap(tester.getCenter(picture) - const Offset(0, 100));
        var isFading = false;
        for (var i = 0; i < 60 && line.evaluate().isNotEmpty; i++) {
          isFading = isFading || !_isWhole(tester, line);
          expect(tester.getRect(line), place);
          await tester.pump(const Duration(milliseconds: 16));
        }

        expect(isFading, isTrue);
        expect(line, findsNothing);
        await ctx.finish();
      });
    }

    testWidgets('and those stay no longer for subtitles that nobody has chosen just now', (tester) async {
      final (ctx, _) = await watch(tester);
      await ctx.press([down]);
      turnOn(ctx);
      await ctx.settle(controlsTimeout - const Duration(milliseconds: 500));
      expect(line, findsOneWidget);

      await ctx.settle(const Duration(milliseconds: 600));

      expect(line, findsNothing);
      await ctx.finish();
    });

    testWidgets('and is not drawn anew while the server is busy, which may be for minutes', (tester) async {
      final (ctx, _) = await watch(tester, phone: _upright);
      turnOn(ctx);
      await ctx.settle(subtitlePatience);
      final text = find.descendant(of: line, matching: find.byType(Text));
      final drawn = tester.widget(text);

      await tester.pump(const Duration(milliseconds: 1500));

      expect(tester.widget(text), same(drawn));
      await ctx.finish();
    });

    testWidgets('but below the picture they are always there, and it is with them and not on the picture', (
      tester,
    ) async {
      final (ctx, _) = await watch(tester, phone: _upright);
      turnOn(ctx);

      await watchFor(ctx, 12);

      expect(line, findsOneWidget);
      expect(tester.getRect(line).top, greaterThan(tester.getRect(picture).bottom));
      expect(tester.getRect(line).bottom, lessThanOrEqualTo(tester.getRect(find.byType(Timeline)).top));
      await ctx.finish();
    });
  });

  group('whoever chose subtitles in the menu', () {
    for (final (name, window, phone) in [
      ('a TV', null, null),
      ('a computer', _window, null),
      ('a phone that lies', null, _lying),
    ]) {
      testWidgets('sees the line for as long as the controls usually stay, on $name', (tester) async {
        final (ctx, _) = await watch(tester, window: window, phone: phone);

        await chooseInMenu(ctx);
        expect(playback(ctx).subtitleWait.value, isNotNull);
        while (playback(ctx).subtitlesWaited < subtitlePatience) {
          expect(find.byType(Timeline), findsOneWidget);
          expect(line, findsNothing);
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.pump(const Duration(milliseconds: 100));
        await ctx.settle(controlsTimeout - const Duration(milliseconds: 500));
        expect(line, findsOneWidget);
        await ctx.settle(const Duration(seconds: 1));

        expect(find.byType(Timeline), findsNothing);
        expect(line, findsNothing);
        await ctx.finish();
      });
    }

    testWidgets('hears nothing of those that come at once, and the controls go as ever', (tester) async {
      final (ctx, held) = await watch(tester);
      await chooseInMenu(ctx);
      held.complete(newSubtitleLines('Goddag'));
      for (var i = 0; i < 45; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(line, findsNothing);
      }

      expect(find.byType(PlayerControls), findsNothing);
      await ctx.finish();
    });

    testWidgets('and put the controls away does not get them back', (tester) async {
      final (ctx, _) = await watch(tester);
      await chooseInMenu(ctx);
      await ctx.back();
      expect(find.byType(PlayerControls), findsNothing);

      await ctx.settle(subtitlePatience * 2);

      expect(find.byType(PlayerControls), findsNothing);
      await ctx.finish();
    });
  });

  group('while someone looks for a place, that has the room', () {
    testWidgets('on a TV', (tester) async {
      final (ctx, _) = await watch(tester);
      turnOn(ctx);
      await ctx.settle(subtitlePatience);
      expect(_isSeen(tester, line), isTrue);

      await sendKey(tester, right);
      await tester.pump();
      expect(_isSeen(tester, line), isFalse);
      await ctx.settle(const Duration(seconds: 2));

      expect(_isSeen(tester, line), isTrue);
      await ctx.finish();
    });

    for (final (name, window, phone) in [
      ('a computer', _window, null),
      ('a narrow window', _narrowWindow, null),
      ('a tablet', null, _tablet),
    ]) {
      testWidgets('and with a mouse as soon as that is on the timeline, on $name', (tester) async {
        final (ctx, _) = await watch(tester, window: window, phone: phone);
        final mouse = TestMouse(ctx);
        final away = tester.getCenter(picture) + const Offset(0, 60);
        await mouse.moveTo(away);
        turnOn(ctx);
        await ctx.settle(subtitlePatience);
        expect(_isSeen(tester, line), isTrue);

        final track = tester.getRect(find.byType(TimelineTrack));
        await mouse.moveTo(track.centerLeft + const Offset(60, 0));
        expect(_isSeen(tester, line), isFalse);
        await mouse.moveTo(away);

        expect(_isSeen(tester, line), isTrue);
        await ctx.finish();
      });
    }

    testWidgets('and is there again with controls that went from under the mouse', (tester) async {
      final (ctx, _) = await watch(tester, window: _window);
      final mouse = TestMouse(ctx);
      await mouse.moveTo(tester.getCenter(find.byType(TimelineTrack)));
      turnOn(ctx);
      await watchFor(ctx, 6);
      expect(find.byType(PlayerControls), findsNothing);

      await mouse.moveTo(const Offset(640, 300));

      expect(_isSeen(tester, line), isTrue);
      await ctx.finish();
    });

    for (final (name, from, to, places) in [
      ('gets narrow', _lowWindow, _narrowWindow, (away: 640.0, there: 300.0)),
      ('gets wide', _narrowWindow, _lowWindow, (away: 100.0, there: 300.0)),
    ]) {
      testWidgets('and no longer than the mouse has the timeline of a window that $name', (tester) async {
        final (ctx, _) = await watch(tester, window: from);
        final mouse = TestMouse(ctx);
        await ctx.session.player.pause();
        turnOn(ctx);
        await ctx.settle(subtitlePatience);

        for (final (place, isThere) in [(places.away, false), (places.there, true)]) {
          await mouse.moveTo(Offset(place, tester.getCenter(find.byType(TimelineTrack)).dy));
          expect(_isSeen(tester, line), isFalse);

          tester.view.physicalSize = to;
          await ctx.settle();

          expect(tester.getRect(find.byType(TimelineTrack)).contains(mouse.place), isThere);
          expect(_isSeen(tester, line), !isThere);
          tester.view.physicalSize = from;
          await ctx.settle();
        }
        await ctx.finish();
      });
    }

    testWidgets('and under a finger', (tester) async {
      final (ctx, _) = await watch(tester, phone: _lying);
      turnOn(ctx);
      await ctx.settle(subtitlePatience);
      expect(_isSeen(tester, line), isTrue);

      final track = tester.getRect(find.byType(TimelineTrack));
      await ctx.fingers.pull(
        track.centerLeft,
        track.center,
        meanwhile: () async {
          await ctx.settle();
          expect(_isSeen(tester, line), isFalse);
        },
      );
      await ctx.settle();

      expect(_isSeen(tester, line), isTrue);
      await ctx.finish();
    });
  });

  for (final (name, phone) in [('a TV', null), ('a phone that lies', _lying)]) {
    testWidgets('subtitles in one language stay clear of the line about the other, on $name', (tester) async {
      final (ctx, _) = await watch(tester, phone: phone);
      await ctx.session.player.selectSubtitle(4);
      unawaited(ctx.session.player.selectSecondSubtitle(3));
      ctx.platform.player.sessions.last.position = const Duration(seconds: 2);
      await ctx.settle(subtitlePatience + const Duration(milliseconds: 100));

      expect(find.text('Guten Tag'), findsOneWidget);
      expect(line, findsOneWidget);
      expect(tester.getRect(find.text('Guten Tag')).bottom, lessThanOrEqualTo(tester.getRect(line).top));
      await ctx.shoot('second_${phone ?? 'tv'}');
      await ctx.finish();
    });
  }

  group('on a channel and in a recording that still runs', () {
    for (final (name, phone) in [('a TV', null), ('a phone that lies', _lying), ('one held upright', _upright)]) {
      for (final isRecording in [false, true]) {
        testWidgets('the line is with the controls as well, on $name, recorded: $isRecording', (tester) async {
          final server = LiveTvServer(tester);
          final ctx = server.context;
          final relay = ctx.platform.relay = FakeRelay();
          if (isRecording) {
            server.record();
            relay.pieces = 700;
          }
          await ctx.start(phone: phone);
          await ctx.play(isRecording ? newRecording(server) : newChannel(2));
          ctx.platform.player.sessions.last.position = const Duration(minutes: 1);
          await ctx.settle();
          if (find.byType(Timeline).evaluate().isEmpty) {
            await showControls(ctx);
          }
          final before = findPlaces(tester);

          playback(ctx).subtitleWait.value = ctx.services.clock.steadyNow();
          await ctx.settle(subtitlePatience + const Duration(milliseconds: 100));

          expectClear(tester);
          expect(findPlaces(tester), before);
          await ctx.shoot('live_${isRecording}_${phone ?? 'tv'}');
          await ctx.finish();
        });
      }
    }
  });

  group('read aloud', () {
    Iterable<SemanticsNode> findSaid(WidgetTester tester) => tester.semantics.simulatedAccessibilityTraversal().where(
      (node) => node.getSemanticsData().flagsCollection.isLiveRegion && node.label.contains('Getting subtitles'),
    );

    testWidgets('it is said once as it begins, also without the controls, and no more after that', (tester) async {
      final semantics = tester.ensureSemantics();
      final (ctx, _) = await watch(tester);
      await watchFor(ctx, 6);
      expect(find.byType(PlayerControls), findsNothing);

      turnOn(ctx);
      await ctx.settle(const Duration(seconds: 1));
      expect(findSaid(tester), isEmpty);
      await ctx.settle(const Duration(milliseconds: 1500));
      expect(findSaid(tester).single.label, 'Getting subtitles…');
      final said = findSaid(tester).single.id;
      await ctx.press([down]);
      await tester.pump(const Duration(seconds: 1));
      expect(findSaid(tester).single.id, said, reason: 'a new one would be said again');
      expect(findSaid(tester).single.label, 'Getting subtitles…');
      await watchFor(ctx, noticeDuration.inSeconds);
      expect(findSaid(tester), isEmpty);

      await ctx.press([down]);
      expect(line, findsOneWidget);
      expect(findSaid(tester), isEmpty);
      expect(tester.getSemantics(line).label, 'Getting subtitles…');
      semantics.dispose();
      await ctx.finish();
    });
  });

  testWidgets('the small window has no room for it', (tester) async {
    final (ctx, _) = await watch(tester, phone: _lying);
    ctx.platform.smallWindow!.isOn.value = true;
    turnOn(ctx);
    await ctx.settle(subtitlePatience);
    expect(line, findsNothing);

    ctx.platform.smallWindow!.isOn.value = false;
    await ctx.settle();
    expect(line, findsOneWidget);
    await ctx.finish();
  });
}

/// Whether [what] is drawn, and not only there to keep its room.
bool _isSeen(WidgetTester tester, Finder what) {
  if (what.evaluate().isEmpty) {
    return false;
  }

  final hidden = find.ancestor(
    of: what,
    matching: find.byWidgetPredicate(
      (widget) => widget is Visibility && !widget.visible || widget is FadeTransition && widget.opacity.value == 0,
    ),
  );
  return hidden.evaluate().isEmpty;
}

/// Whether [what] is neither coming nor going.
bool _isWhole(WidgetTester tester, Finder what) => tester
    .widgetList<FadeTransition>(find.ancestor(of: what, matching: find.byType(FadeTransition)))
    .every((fade) => fade.opacity.value == 1);
