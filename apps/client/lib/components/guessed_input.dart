import 'package:core/core.dart';
import 'package:flutter/widgets.dart';

import '../i18n.dart';
import '../icons.dart';
import '../input/remote.dart';
import '../platform/platform.dart';
import '../scope.dart';
import '../theme.dart';
import 'button_row.dart';
import 'pressable.dart';
import 'text_input.dart';
import 'tv_keyboard.dart';

/// Where somebody types on a TV what they look for: with letters, or with number keys, of which each stands for several.
/// Then the line says what they most likely mean, and what else they can stands above the keys.
class GuessedInput extends StatefulWidget {
  const GuessedInput({
    super.key,
    required this.controller,
    required this.hint,
    required this.guess,
    required this.isPad,
    required this.isDialling,
    required this.focusNode,
    required this.onChanged,
    required this.onNumber,
    required this.onErase,
    required this.onTurn,
    required this.onStir,
    required this.onLeave,
    this.onListen,
  });

  final TextEditingController controller;

  /// See [TypedLine.hint].
  final String hint;

  /// About the text in [controller].
  final Guess? guess;

  /// Whether the number keys are there, and not the letters.
  final bool isPad;

  /// See [TvKeyboard.isResting].
  final bool isDialling;
  final FocusNode focusNode;

  /// Called for what is typed here, not for what is put into [controller].
  final ValueChanged<String> onChanged;
  final NumberTyped onNumber;
  final VoidCallback onErase;
  final VoidCallback onTurn;

  /// See [TvKeyboard.onStir].
  final VoidCallback onStir;

  /// See [TvKeyboard.onLeave].
  final bool Function() onLeave;

  /// Has a microphone beside the line for whoever would rather say it.
  final VoidCallback? onListen;

  /// What was [typed], in letters as far as anybody can tell.
  static String read(String typed, Guess? guess) => hasNumberKeys(typed) ? guess?.reading ?? withDigits(typed) : typed;

  @override
  State<GuessedInput> createState() => _GuessedInputState();
}

class _GuessedInputState extends State<GuessedInput> {
  static const _wordsHeight = 44.0;
  final _words = FocusNode();
  final _microphone = FocusNode();

  /// The one of the line and the keys that is not the first to go to, where the system has a keyboard.
  final _second = FocusNode();
  late final SystemKeyboard? _keyboard = ServicesScope.of(context).platform.keyboard;

  /// It stays what it was when the page opened, because the highlight stays where it is.
  late final bool _areKeysFirst = _keyboard == null || widget.isPad;

  FocusNode get _keys => _areKeysFirst ? widget.focusNode : _second;

  FocusNode get _line => _areKeysFirst ? _second : widget.focusNode;

  String get _text => widget.controller.text;

  /// Nothing to choose from when there is only one.
  List<String> get _choices => switch (widget.guess?.words) {
    final List<String> words when words.length > 1 && hasNumberKeys(_text) => words,
    _ => const [],
  };

  @override
  void dispose() {
    _words.dispose();
    _microphone.dispose();
    _second.dispose();
    super.dispose();
  }

  void _change(String text) {
    widget.controller.text = text;
    widget.onChanged(text);
  }

  /// Whoever has the text from the keyboard of the system goes there first the next time as well.
  void _answer(String text) {
    if (widget.isPad) {
      widget.onTurn();
    }
    _change(text);
  }

  void _choose(String word) {
    _change(word);
    _keys.requestFocus();
  }

  bool _onPress(RemotePress press) {
    final stops = [
      if (_keyboard != null) _line,
      if (widget.onListen != null) _microphone,
      if (_choices.isNotEmpty) _words,
      _keys,
    ];
    final at = stops.indexWhere((node) => node.hasFocus);
    switch (press.key) {
      case RemoteKey.up when at > 0:
        stops[at - 1].requestFocus();
      case RemoteKey.down when at < stops.length - 1:
        stops[at + 1].requestFocus();
      case RemoteKey.right when _words.hasFocus || _microphone.hasFocus:
        return widget.onLeave();
      case _:
        return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) => RemoteArea(
    canFocus: false,
    onPress: _onPress,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildFirstLine(),
        widget.isPad || _keyboard != null ? _buildWords() : const SizedBox(height: 18),
        _buildKeys(),
      ],
    ),
  );

  Widget _buildFirstLine() => switch (widget.onListen) {
    final VoidCallback onListen => Row(
      spacing: 10,
      children: [
        Expanded(child: _buildLine()),
        _Microphone(focusNode: _microphone, onPress: onListen),
      ],
    ),
    null => _buildLine(),
  };

  Widget _buildLine() {
    final line = TypedLine(GuessedInput.read(_text, widget.guess), hint: widget.hint);
    return switch (_keyboard) {
      final SystemKeyboard keyboard => AskingLine(
        focusNode: _line,
        isAutofocused: !_areKeysFirst,
        ask: () => keyboard.type(title: widget.hint, initial: GuessedInput.read(_text, widget.guess)),
        onAnswer: _answer,
        onLeave: widget.onLeave,
        child: line,
      ),
      null => line,
    };
  }

  /// They keep their place while there are none, so that the keys do not move, and end before what is beside them.
  Widget _buildWords() => ClipRect(
    child: Container(
      height: _wordsHeight + 18,
      alignment: AlignmentDirectional.centerStart,
      child: _choices.isEmpty
          ? null
          : ButtonRow(
              focusNode: _words,
              isQuiet: true,
              isOpenEnded: true,
              actions: [for (final word in _choices) RowAction(label: word, onSelect: () => _choose(word))],
            ),
    ),
  );

  Widget _buildKeys() => TvKeyboard(
    layout: widget.isPad || _keyboard != null ? KeyboardLayout.pad : KeyboardLayout.plain,
    focusNode: _keys,
    isAutofocused: _areKeysFirst,
    onType: (text) => _change(_text + text),
    onErase: widget.onErase,
    onNumber: widget.onNumber,
    onTurn: _keyboard == null ? widget.onTurn : null,
    next: _text.isEmpty ? null : widget.guess?.next,
    isResting: widget.isDialling,
    onStir: widget.onStir,
    onLeave: widget.onLeave,
  );
}

/// Looks like the keys below it.
class _Microphone extends StatefulWidget {
  const _Microphone({required this.focusNode, required this.onPress});

  final FocusNode focusNode;
  final VoidCallback onPress;

  @override
  State<_Microphone> createState() => _MicrophoneState();
}

class _MicrophoneState extends State<_Microphone> {
  bool _hasFocus = false;

  bool _onPress(RemotePress press) {
    if (press.key != RemoteKey.select) {
      return false;
    }

    if (!press.isRepeat) {
      widget.onPress();
    }
    return true;
  }

  @override
  Widget build(BuildContext context) => RemoteArea(
    focusNode: widget.focusNode,
    onPress: _onPress,
    onFocusChange: (hasFocus) => setState(() => _hasFocus = hasFocus),
    child: Pressable(
      onPress: widget.onPress,
      child: Container(
        width: TypedLine.height,
        height: TypedLine.height,
        decoration: BoxDecoration(
          color: _hasFocus ? Palette.focus : Palette.surfaceRaised,
          borderRadius: BorderRadius.circular(Sizes.radius),
        ),
        child: Icon(
          AppIcons.microphone,
          size: 26,
          color: _hasFocus ? Palette.onFocus : Palette.text,
          semanticLabel: t('voice_search'),
        ),
      ),
    ),
  );
}
