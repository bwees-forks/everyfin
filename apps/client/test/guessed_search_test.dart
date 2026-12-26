import 'dart:async';

import 'package:client/components/button_row.dart';
import 'package:client/components/guessed_input.dart';
import 'package:client/components/item_card.dart';
import 'package:client/components/text_input.dart';
import 'package:client/components/tv_keyboard.dart';
import 'package:client/constants.dart';
import 'package:core/core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jellyfin_api/jellyfin_api.dart';

import '../../../packages/core/test/names.dart' show idOf;
import 'harness.dart';
import 'home_view_test.dart' show highlighted, titles;

const _names = ['Dark City', 'East of Eden', 'Dark Waters', 'Fargo', '1917', 'Amélie'];

const _digits = [
  LogicalKeyboardKey.digit0,
  LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4,
  LogicalKeyboardKey.digit5,
  LogicalKeyboardKey.digit6,
  LogicalKeyboardKey.digit7,
  LogicalKeyboardKey.digit8,
  LogicalKeyboardKey.digit9,
];

/// Somebody with an age limit.
const _limited = {
  'Id': 'u1',
  'Name': 'Someone',
  'Policy': {'MaxParentalRating': 6},
};

/// The number keys of a remote.
List<LogicalKeyboardKey> _keys(String digits) => [for (final digit in digits.split('')) _digits[int.parse(digit)]];

Map<String, Object?> _newItem(int number) => {
  'Id': idOf(number),
  'Name': _names[number],
  'Type': 'Movie',
  'MediaType': 'Video',
};

/// Names from this device under what somebody types, with letters and with the number keys of a remote.
void main() {
  /// Opens the search once the names are there. The server has something of its own for each term.
  Future<TestContext> open(
    WidgetTester tester, {
    Map<String, Object?> policy = const {},
    Object? Function(ApiRequest request)? cards,
    void Function(TestContext ctx)? prepare,
    Size? phone,
  }) async {
    final ctx = TestContext(tester, {
      'GET /Users/Me': {'Id': 'u1', 'Name': 'Someone', 'Policy': policy},
      'GET /Items': (ApiRequest request) {
        final query = request.uri.queryParameters;
        final ids = request.uri.queryParametersAll['ids'];
        return switch (query['searchTerm']) {
          null when ids != null =>
            cards?.call(request) ??
                newPage([
                  for (var number = 0; number < _names.length; number++)
                    if (ids.contains(idOf(number))) _newItem(number),
                ]),
          null => newPage([for (var number = 0; number < _names.length; number++) _newItem(number)]),
          final term when query['includeItemTypes'] == 'Movie' => newPage([
            newFilm(7, extra: {'Name': 'About $term'}),
          ]),
          _ => newPage(const []),
        };
      },
      'GET /Items/${idOf(0)}': _newItem(0),
      'GET /Persons': newPage(const []),
      'GET /Studios': newPage(const []),
    });
    prepare?.call(ctx);
    await ctx.start(phone: phone);
    await ctx.settle(namesDelay);
    await ctx.settle();
    if (phone == null) {
      await ctx.press([up, left, select]);
    }
    return ctx;
  }

  String line(WidgetTester tester) => tester.widget<TypedLine>(find.byType(TypedLine)).text;

  List<String> words(WidgetTester tester) => [
    for (final row in tester.widgetList<ButtonRow>(
      find.descendant(of: find.byType(GuessedInput), matching: find.byType(ButtonRow)),
    ))
      for (final action in row.actions) action.label,
  ];

  List<String> cards(WidgetTester tester) => [
    for (final card in tester.widgetList<ItemCard>(find.byType(ItemCard))) card.item.name!,
  ];

  Iterable<String?> terms(TestContext ctx) =>
      ctx.server.to('/Items').map((request) => request.uri.queryParameters['searchTerm']).nonNulls;

  testWidgets('names are there with the first letter, and what the server finds comes below them', (tester) async {
    final ctx = await open(tester);

    await tester.sendKeyEvent(select);
    await tester.pump();
    expect(titles(tester), ['Best matches']);
    expect(cards(tester), ['Amélie']);
    expect(terms(ctx), isEmpty);

    await ctx.settle(searchDelay);
    await ctx.settle();
    expect(titles(tester), ['Best matches', 'Films']);
    expect(terms(ctx).toSet(), {'a'});
    await ctx.finish();
  });

  testWidgets('the digits of a remote are letters here, and OK goes to what they found', (tester) async {
    final ctx = await open(tester);

    await ctx.press(_keys('327'));
    expect(line(tester), 'dar');
    expect(find.text('abc'), findsOneWidget);
    expect(words(tester), ['dark', 'east', 'fargo']);
    expect(cards(tester), containsAll(['Dark City', 'Dark Waters', 'East of Eden']));

    expect(terms(ctx).last, 'dar');
    await ctx.press([select]);
    expect(highlighted(tester), 'Dark City');
    await ctx.finish();
  });

  testWidgets('Back takes one away for as long as the remote types, and leaves after that', (tester) async {
    final ctx = await open(tester);
    await ctx.press(_keys('32'));

    await ctx.back();
    expect(line(tester), 'd');
    await ctx.back();
    expect((line(tester), find.byType(TvKeyboard).evaluate().length), ('', 1));

    // Whoever uses the keys on the screen has one for that there.
    await ctx.press([..._keys('32'), down]);
    await ctx.back();
    expect(line(tester), 'da');
    await ctx.finish();
  });

  testWidgets('a digit goes to the search from what was found, too', (tester) async {
    final ctx = await open(tester);
    await ctx.press([..._keys('32'), select]);
    expect(highlighted(tester), 'Dark City');

    await ctx.press(_keys('7'));
    expect((line(tester), highlighted(tester)), ('dar', null));
    await ctx.finish();
  });

  testWidgets('a word above the keys takes the place of what was typed', (tester) async {
    final ctx = await open(tester);
    await ctx.press([..._keys('327'), up, up, up, right, select]);

    expect(line(tester), 'east');
    expect(cards(tester).first, 'East of Eden');
    expect(words(tester), isEmpty);
    await ctx.settle(searchDelay);
    expect(terms(ctx).last, 'east');

    // Letters and digits go together.
    await ctx.press(_keys('6'));
    expect(line(tester), 'east o');
    await ctx.finish();
  });

  testWidgets('a digit counts as itself as well', (tester) async {
    final ctx = await open(tester);

    await ctx.press(_keys('1917'));
    expect((line(tester), cards(tester).first), ('1917', '1917'));
    await ctx.finish();
  });

  testWidgets('what fits to no name goes to the server as digits', (tester) async {
    final ctx = await open(tester);

    await ctx.press(_keys('9999'));
    await ctx.settle(searchDelay);
    expect(line(tester), '9999');
    expect(titles(tester), ['Films']);
    expect(terms(ctx).last, '9999');
    await ctx.finish();
  });

  testWidgets('the keys that somebody used last are there the next time', (tester) async {
    final ctx = await open(tester);
    expect(find.text('abc'), findsNothing);

    // The key for the others is the first of the last row.
    await ctx.press([down, down, down, down, down, down, select]);
    expect(find.text('abc'), findsOneWidget);
    // It begins in the middle.
    await ctx.press([select]);
    expect(line(tester), withDigits('5'));

    expect(ctx.session.preferences.isSearchPadOn.value, isTrue);
    await ctx.press([down, down, left, select]);
    expect(find.text('abc'), findsNothing);
    await ctx.finish();
  });

  testWidgets('keys that lead nowhere are faint, and type all the same', (tester) async {
    final ctx = await open(tester);
    double strengthOf(String key) =>
        tester.widget<Text>(find.descendant(of: find.byType(TvKeyboard), matching: find.text(key))).style!.color!.a;
    expect(strengthOf('z'), 1);

    // Down to D, for Dark.
    await ctx.press([right, right, right, select]);
    expect([strengthOf('a'), strengthOf('z')], [1, lessThan(1)]);

    await ctx.press([left, left, left, down, down, down, down, right, select]);
    await ctx.settle(searchDelay);
    expect(line(tester), 'dz');
    // Nobody knows what the server makes of it.
    expect(strengthOf('q'), 1);
    await ctx.finish();
  });

  testWidgets('somebody with an age limit sees no name before the server has shown it to them', (tester) async {
    final held = Completer<Object?>();
    final ctx = await open(tester, policy: {'MaxParentalRating': 6}, cards: (_) => held.future);

    await ctx.press(_keys('327'));
    expect(line(tester), '327');
    expect(find.byType(ItemCard), findsNothing);
    expect(words(tester), isEmpty);

    held.complete(newPage([_newItem(3)]));
    await ctx.settle();
    expect(line(tester), 'far');
    expect(cards(tester).first, 'Fargo');
    await ctx.finish();
  });

  testWidgets('names that have nothing to do with it leave what somebody with an age limit sees as it is', (
    tester,
  ) async {
    final ctx = await open(tester, policy: {'MaxParentalRating': 6});
    await ctx.press(_keys('327'));
    await ctx.settle();
    expect(line(tester), 'dar');

    ctx.server.answers['GET /Items'] = (ApiRequest request) => fail('Nobody asks for ${request.uri}');
    unawaited(ctx.session.names.forget({idOf(4)}));
    await ctx.settle();
    expect(line(tester), 'dar');
    expect(words(tester), ['dark', 'east', 'fargo']);
    ctx.server.answers['GET /Items'] = newPage(const []);
    await ctx.finish();
  });

  testWidgets('nothing that was found stays when somebody may see less, also while they choose', (tester) async {
    final held = Completer<Object?>();
    final ctx = await open(tester);
    await ctx.press([..._keys('3275'), select]);
    expect((highlighted(tester), line(tester)), ('Dark City', 'dark'));

    ctx.server.answers['GET /Users/Me'] = _limited;
    ctx.server.answers['GET /Items'] = (ApiRequest request) => held.future;
    unawaited(ctx.session.profile.reload());
    await ctx.settle();
    expect(find.byType(ItemCard), findsNothing);
    expect(line(tester), '3275');

    held.complete(newPage([_newItem(3)]));
    await ctx.settle();
    expect(cards(tester).toSet(), {'Fargo'});
    await ctx.press([left, left]);
    expect(tester.widget<TvKeyboard>(find.byType(TvKeyboard)).focusNode!.hasFocus, isTrue);
    await ctx.finish();
  });

  testWidgets('a search on a phone that is not in front withdraws at once, and asks when it is again', (tester) async {
    final ctx = await open(tester, phone: const Size(390, 844));
    await ctx.openPlace('Search');
    await ctx.type('dark');
    await ctx.openPlace('Home');
    Iterable<ItemCard> kept() => tester
        .widgetList<ItemCard>(find.byType(ItemCard, skipOffstage: false))
        .where((card) => card.item.name == 'About dark');
    expect(kept(), isNotEmpty);

    ctx.server.answers['GET /Users/Me'] = _limited;
    final asked = terms(ctx).length;
    unawaited(ctx.session.profile.reload());
    await ctx.settle();
    expect(kept(), isEmpty);
    expect(terms(ctx), hasLength(asked));

    await ctx.openPlace('Search');
    await ctx.settle();
    expect(kept(), isNotEmpty);
    await ctx.finish();
  });

  testWidgets('what was typed before the names were there is asked again once they say what it means', (tester) async {
    final held = Completer<void>();
    final ctx = await open(
      tester,
      prepare: (ctx) {
        final answer = ctx.server.answers['GET /Items']! as Object? Function(ApiRequest);
        ctx.server.answers['GET /Items'] = (ApiRequest request) =>
            request.uri.queryParameters['enableImages'] == 'false'
            ? held.future.then((_) => answer(request))
            : answer(request);
      },
    );
    await ctx.press(_keys('3275'));
    await ctx.settle(searchDelay);
    await ctx.settle();
    expect(line(tester), '3275');
    expect(cards(tester), ['About 3275']);

    held.complete();
    await ctx.settle();
    await ctx.settle(searchDelay);
    await ctx.settle();
    expect(line(tester), 'dark');
    expect(cards(tester), ['Dark City', 'Dark Waters', 'About dark']);
    await ctx.finish();
  });

  testWidgets('a search with number keys is remembered by the word that led somewhere', (tester) async {
    final ctx = await open(tester);
    await ctx.press([..._keys('327'), select, select]);

    expect(ctx.session.preferences.searches.value, ['dark']);
    await ctx.finish();
  });

  testWidgets('a TV with a keyboard of its own has the number keys below the line', (tester) async {
    final ctx = await open(tester, prepare: (ctx) => ctx.platform.keyboard = FakeKeyboard()..answers.addAll(['fargo']));
    expect(find.text('abc'), findsOneWidget);

    // Three on the keys, and past the words back up to the line.
    await ctx.press([down, up, right, select]);
    expect(words(tester), contains('fargo'));
    await ctx.press([up, up, select]);
    await ctx.settle();
    expect(line(tester), 'fargo');
    expect(cards(tester).first, 'Fargo');
    await ctx.finish();
  });

  testWidgets('a phone has the names while somebody types as well', (tester) async {
    final ctx = await open(tester, phone: const Size(390, 844));
    await ctx.openPlace('Search');
    await ctx.type('dar');
    expect(titles(tester).first, 'Best matches');
    expect(cards(tester).take(2), ['Dark City', 'Dark Waters']);
    await ctx.finish();
  });
}
