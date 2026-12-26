import 'package:client/components/line_mouse.dart';
import 'package:client/screens/player/hand_buttons.dart';
import 'package:client/screens/remote/control_screen.dart';
import 'package:client/screens/remote/control_timeline.dart';
import 'package:core/core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jellyfin_api/jellyfin_api.dart';

import 'cast_context.dart';
import 'harness.dart';

/// Somebody whose film plays on our own page on a Chromecast, with the page for it open here.
Future<CastContext> _start(WidgetTester tester, {Size? phone = const Size(390, 844), double textScale = 1}) async {
  final ctx = CastContext(tester, ownPage: 'ours');
  await ctx.start(phone: phone, textScale: textScale);
  await ctx.cast();
  await ctx.play(newFilm(1));
  await ctx.settle(const Duration(seconds: 3));
  openControls(_navigatorOf(ctx));
  await ctx.settle();
  expect(find.byType(ControlScreen), findsOneWidget);
  expect(ctx.ours.items, ['m1']);
  return ctx;
}

NavigatorState _navigatorOf(CastContext ctx) => ctx.tester.state<NavigatorState>(find.byType(Navigator).first);

void main() {
  final skip = find.text('Skip intro');

  Rect findLine(WidgetTester tester) =>
      tester.getRect(find.descendant(of: find.byType(ControlTimeline), matching: find.byType(LineMouse)));

  testWidgets('the TV hears what this person likes', (tester) async {
    final ctx = CastContext(tester, ownPage: 'ours');
    await ctx.begin(phone: const Size(390, 844));
    ctx.session.preferences.segmentAction(MediaSegmentType.recap).value = SegmentAction.skip;
    await ctx.cast();
    await ctx.play(newFilm(1));
    await ctx.settle(const Duration(seconds: 3));

    final wishes = (ctx.ours.play['customData']! as Map)['wishes']! as Map<String, Object?>;
    expect(wishes['skip'], containsPair('Recap', 'skip'));
    expect(wishes['skip'], containsPair('Intro', 'ask'));
    expect((wishes['language'], wishes['is24Hour']), ('en', true));
    await ctx.finish();
  });

  testWidgets('the TV shows the place under a finger, and jumps once it is gone', (tester) async {
    final ctx = await _start(tester);
    final line = findLine(tester);

    await ctx.fingers.pull(
      line.centerLeft + const Offset(20, 0),
      line.center,
      meanwhile: () async {
        await ctx.settle();
        expect(ctx.ours.aim, closeTo(45 * 60, 120));
        expect(ctx.ours.place, lessThan(60));
      },
    );
    await ctx.settle();

    expect(ctx.ours.aim, isNull);
    expect(ctx.ours.place, closeTo(45 * 60, 120));
    expect(ctx.ours.asked.where((words) => words['type'] == 'SEEK'), hasLength(1));
    await ctx.finish();
  });

  testWidgets('the TV shows it no longer when the page here closes under the finger', (tester) async {
    final ctx = await _start(tester);
    final line = findLine(tester);

    await ctx.fingers.pull(
      line.centerLeft + const Offset(20, 0),
      line.center,
      meanwhile: () async {
        await ctx.settle();
        expect(ctx.ours.aim, isNotNull);
        _navigatorOf(ctx).pop();
        await ctx.settle(const Duration(seconds: 1));
        expect(find.byType(ControlScreen), findsNothing);
        expect(ctx.ours.aim, isNull);
      },
    );
    await ctx.finish();
  });

  for (final (what, phone, textScale) in const [
    ('on a phone', Size(390, 844), 1.0),
    ('on a small one', Size(320, 568), 1.0),
    ('on one that lies on its side', Size(844, 390), 1.0),
    ('with large texts', Size(390, 844), 2.0),
  ]) {
    testWidgets('an intro can be skipped from here $what', (tester) async {
      final ctx = await _start(tester, phone: phone, textScale: textScale);
      expect(skip, findsNothing);

      ctx.ours.offerToSkip('Intro');
      await ctx.settle();
      await ctx.shoot('cast-skip-${phone.width.round()}-$textScale');
      expect(find.byType(WhiteOffer), findsOneWidget);
      await ctx.fingers.tap(tester.getCenter(skip));
      await ctx.settle();

      expect(ctx.ours.asked.last['type'], 'skip');
      expect(skip, findsNothing);
      await ctx.finish();
    });
  }

  testWidgets('it goes from here when it is over there, and nothing comes under the thumb', (tester) async {
    final ctx = await _start(tester);
    ctx.ours.offerToSkip('Intro');
    await ctx.settle();
    final spot = tester.getCenter(skip);
    final asked = ctx.ours.asked.length;

    ctx.ours.offerToSkip(null);
    await ctx.settle();
    await ctx.fingers.tap(spot);
    await ctx.settle();

    expect(skip, findsNothing);
    expect(ctx.ours.asked, hasLength(asked));
    expect(find.byType(ControlScreen), findsOneWidget);
    expect(ctx.session.devices.current.value, isNotNull);
    await ctx.finish();
  });

  testWidgets('an intro can be skipped with a remote', (tester) async {
    final ctx = await _start(tester, phone: null);
    ctx.ours.offerToSkip('Intro');
    await ctx.settle();

    expect(skip, findsOneWidget);
    await ctx.tester.tap(skip);
    await ctx.settle();

    expect(ctx.ours.asked.last['type'], 'skip');
    await ctx.finish();
  });
}
