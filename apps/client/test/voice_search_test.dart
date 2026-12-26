import 'dart:async';

import 'package:client/components/desk_field.dart';
import 'package:client/components/text_input.dart';
import 'package:client/icons.dart';
import 'package:client/platform/platform.dart';
import 'package:core/core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jellyfin_api/jellyfin_api.dart';

import '../../../packages/core/test/names.dart' show idOf;
import 'fingers.dart';
import 'harness.dart';
import 'home_view_test.dart' show highlighted, titles;

const _names = ['Dark City', 'Fargo', 'Hereafter'];

/// Takes its time to say who listens.
class _SlowVoiceInput extends FakeVoiceInput {
  Completer<void>? held;

  @override
  Future<Transcriber?> find() async {
    await held?.future;
    return super.find();
  }
}

/// Finding a title by saying it.
void main() {
  Future<TestContext> open(WidgetTester tester, {FakeVoiceInput? voice, Size? phone, Size? window}) async {
    Map<String, Object?> newItem(int number) => {
      'Id': idOf(number),
      'Name': _names[number],
      'Type': 'Movie',
      'MediaType': 'Video',
    };
    final ctx = TestContext(tester, {
      'GET /Users/Me': {'Id': 'u1', 'Name': 'Someone', 'Policy': const <String, Object?>{}},
      'GET /Items': (ApiRequest request) {
        final ids = request.uri.queryParametersAll['ids'];
        return request.uri.queryParameters['searchTerm'] != null
            ? newPage(const [])
            : newPage([
                for (var number = 0; number < _names.length; number++)
                  if (ids?.contains(idOf(number)) ?? true) newItem(number),
              ]);
      },
      'GET /Persons': newPage(const []),
      'GET /Studios': newPage(const []),
    });
    ctx.platform.voiceInput = voice;
    await ctx.start(phone: phone, window: window);
    await ctx.settle(namesDelay);
    await ctx.settle();
    if (phone == null && window == null) {
      await ctx.press([up, left, select]);
    } else {
      await ctx.openPlace('Search');
    }
    return ctx;
  }

  final microphone = find.byIcon(AppIcons.microphone);
  Iterable<String?> terms(TestContext ctx) =>
      ctx.server.to('/Items').map((request) => request.uri.queryParameters['searchTerm']).nonNulls;
  String line(WidgetTester tester) => tester.widget<TypedLine>(find.byType(TypedLine)).text;

  testWidgets('there is no microphone where nobody writes down what is said', (tester) async {
    final ctx = await open(tester);
    expect(microphone, findsNothing);
    await ctx.finish();
  });

  testWidgets('nor where the system finds nobody at the moment', (tester) async {
    final ctx = await open(tester, voice: FakeVoiceInput()..transcriber = null);
    expect(microphone, findsNothing);
    await ctx.finish();
  });

  testWidgets('across the room it is above the keys, and what is said leads to the title', (tester) async {
    final voice = FakeVoiceInput();
    final ctx = await open(tester, voice: voice);
    expect((microphone.evaluate().length, voice.questions, voice.isOn), (1, 0, false));

    await ctx.press([up, select]);
    expect((voice.questions, voice.isOn), (1, true));
    expect(
      find.text('Voices turns what you say into text. It may send it over the internet for that.'),
      findsOneWidget,
    );
    expect(find.text('Listening…'), findsOneWidget);

    voice.hear('far');
    await tester.pump();
    expect(find.text('far'), findsOneWidget);
    expect(terms(ctx), isEmpty);

    voice.understand(['fargo', 'far go']);
    await ctx.settle();
    expect(find.text('Listening…'), findsNothing);
    expect((line(tester), highlighted(tester)), ('fargo', 'Fargo'));
    expect(terms(ctx).toSet(), {'fargo'});
    await ctx.finish();
  });

  testWidgets('it says who listens now, and not who did when the page opened', (tester) async {
    final voice = FakeVoiceInput();
    final ctx = await open(tester, voice: voice);
    voice.transcriber = const Transcriber(VoiceWay.handedOn, name: 'Other voices');
    await ctx.press([up, select]);
    expect((voice.isOn, find.textContaining('Other voices turns what you say').evaluate().length), (true, 1));

    // Somebody chooses once more while they allow it in the settings.
    voice.answer = AccessAnswer.never;
    voice.understand(const []);
    await ctx.settle();
    await ctx.press([select, select]);
    voice
      ..answer = AccessAnswer.yes
      ..transcriber = const Transcriber(VoiceWay.sent, name: 'Cloud');
    hideApp(tester);
    showApp(tester);
    await ctx.settle();
    expect((voice.isOn, find.textContaining('sent to Cloud').evaluate().length), (true, 1));
    await ctx.back();
    await ctx.finish();
  });

  testWidgets('nobody listens when who did is gone', (tester) async {
    final voice = FakeVoiceInput();
    final ctx = await open(tester, voice: voice);
    voice.transcriber = null;
    await ctx.press([up, select]);
    expect((voice.isOn, voice.questions), (false, 0));
    expect(find.text("That didn't work"), findsOneWidget);

    voice.transcriber = const Transcriber(VoiceWay.stays);
    await ctx.press([select]);
    expect(voice.isOn, isTrue);
    await ctx.back();
    await ctx.finish();
  });

  testWidgets('who has left before anybody was found is asked nothing', (tester) async {
    final voice = _SlowVoiceInput();
    final ctx = await open(tester, voice: voice);
    voice.held = Completer();
    await ctx.press([up, select]);
    await ctx.back();
    voice.held!.complete();
    await ctx.settle();

    expect((voice.questions, voice.isOn), (0, false));
    await ctx.finish();
  });

  testWidgets('a name that was heard a little wrong finds its title', (tester) async {
    final voice = FakeVoiceInput();
    final ctx = await open(tester, voice: voice);
    await ctx.press([up, select]);
    voice.understand(['dark sitty', 'dark citty']);
    await ctx.settle();

    expect((line(tester), highlighted(tester)), ('dark city', 'Dark City'));
    await ctx.finish();
  });

  testWidgets('OK says that this was all', (tester) async {
    final voice = FakeVoiceInput();
    final ctx = await open(tester, voice: voice);
    await ctx.press([up, select, select]);

    expect(voice.ends, 1);
    await ctx.finish();
  });

  testWidgets('who does not want to be heard has everything as before', (tester) async {
    final voice = FakeVoiceInput()..answer = AccessAnswer.no;
    final ctx = await open(tester, voice: voice);
    await ctx.press([select, up, select]);

    expect(find.text('Search by voice'), findsNothing);
    expect((voice.isOn, line(tester)), (false, 'a'));
    // The keys are there as they were.
    await ctx.press([down, right, select]);
    expect(line(tester), 'ab');
    await ctx.finish();
  });

  testWidgets('where the device no longer asks, its settings help', (tester) async {
    final voice = FakeVoiceInput()..answer = AccessAnswer.never;
    final ctx = await open(tester, voice: voice);
    await ctx.press([up, select]);
    expect(find.textContaining('may not use the microphone'), findsOneWidget);

    await ctx.press([select]);
    expect(voice.visits, 1);
    voice.answer = AccessAnswer.yes;
    hideApp(tester);
    showApp(tester);
    await ctx.settle();
    expect((voice.questions, voice.isOn), (2, true));
    await ctx.back();
    await ctx.finish();
  });

  testWidgets('settings that leave the app in sight help too, and no question of the device counts as them', (
    tester,
  ) async {
    final voice = FakeVoiceInput()..answer = AccessAnswer.never;
    final ctx = await open(tester, voice: voice);
    void comeBack() =>
        [AppLifecycleState.inactive, AppLifecycleState.resumed].forEach(tester.binding.handleAppLifecycleStateChanged);
    await ctx.press([up, select]);
    comeBack();
    await ctx.settle();
    expect((voice.questions, voice.isOn), (1, false));

    await ctx.press([select]);
    voice.answer = AccessAnswer.yes;
    comeBack();
    await ctx.settle();
    expect((voice.questions, voice.isOn), (2, true));
    await ctx.back();
    await ctx.finish();
  });

  testWidgets('when nobody said anything it listens again', (tester) async {
    final voice = FakeVoiceInput();
    final ctx = await open(tester, voice: voice);
    await ctx.press([up, select]);
    voice.understand(const []);
    await ctx.settle();
    expect(find.text('Nothing was understood'), findsOneWidget);

    await ctx.press([select]);
    expect(voice.isOn, isTrue);
    await ctx.back();
    await ctx.finish();
  });

  testWidgets('a failure says so, and can be tried again', (tester) async {
    final voice = FakeVoiceInput();
    final ctx = await open(tester, voice: voice);
    await ctx.press([up, select]);
    voice.fail();
    await ctx.settle();
    expect(find.text("That didn't work"), findsOneWidget);
    expect(ctx.logger.errors, hasLength(1));
    ctx.logger.errors.clear();

    await ctx.press([select]);
    expect(voice.isOn, isTrue);
    await ctx.back();
    await ctx.finish();
  });

  testWidgets('Back turns the microphone off at once, and leaves what was typed', (tester) async {
    final voice = FakeVoiceInput();
    final ctx = await open(tester, voice: voice);
    await ctx.press([select, up, select]);
    voice.hear('far');
    await ctx.back();
    expect(voice.isOn, isFalse);

    await ctx.settle();
    expect((line(tester), find.text('far').evaluate().length), ('a', 0));
    await ctx.finish();
  });

  testWidgets('nobody is heard while the app is out of sight', (tester) async {
    final voice = FakeVoiceInput();
    final ctx = await open(tester, voice: voice);
    await ctx.press([up, select]);
    hideApp(tester);
    await ctx.settle();
    expect(voice.isOn, isFalse);

    showApp(tester);
    await ctx.settle();
    expect((voice.isOn, find.text('Listening…').evaluate().length), (false, 0));
    await ctx.finish();
  });

  testWidgets('on a phone it stands in the field, and the keyboard is not there afterwards', (tester) async {
    final voice = FakeVoiceInput()..transcriber = const Transcriber(VoiceWay.stays);
    final ctx = await open(tester, voice: voice, phone: const Size(390, 844));
    await ctx.fingers.tap(tester.getCenter(microphone));
    await ctx.settle();
    expect(find.text('What you say is turned into text on this phone and does not leave it.'), findsOneWidget);
    expectTargets(tester);

    voice.understand(['here after']);
    await ctx.settle();
    expect(tester.widget<DeskField>(find.byType(DeskField)).controller.text, 'here after');
    expect(titles(tester).first, 'Best matches');
    expect(tester.testTextInput.isVisible, isFalse);
    expectTargets(tester);
    await ctx.finish();
  });

  testWidgets('the keyboard of a phone stays away also when nothing is called that', (tester) async {
    final voice = FakeVoiceInput();
    final ctx = await open(tester, voice: voice, phone: const Size(390, 844));
    await ctx.fingers.tap(tester.getCenter(microphone));
    await ctx.settle();
    voice.understand(['quicksilver']);
    await ctx.settle();

    expect(find.text('Nothing found for "quicksilver"'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
    await ctx.finish();
  });

  testWidgets('at a desk the arrows go to it, past the button that empties the field', (tester) async {
    final voice = FakeVoiceInput();
    final ctx = await open(tester, voice: voice, window: const Size(1280, 800));
    await ctx.type('dar');
    await ctx.press([right, right, select]);
    expect(voice.isOn, isTrue);
    expect(find.descendant(of: find.byType(DeskField), matching: microphone), findsOneWidget);
    voice.understand(['fargo']);
    await ctx.settle();

    expect(highlighted(tester), 'Fargo');
    await ctx.finish();
  });
}
