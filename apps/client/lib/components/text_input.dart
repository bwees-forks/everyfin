import 'dart:async';

import 'package:flutter/widgets.dart';

import '../input/remote.dart';
import '../scope.dart';
import '../theme.dart';
import 'focus_frame.dart';
import 'tv_keyboard.dart';

/// A line of text and what it is typed with. [controller] holds the text. Where the TV has a keyboard for all apps, that
/// one opens once the line is chosen.
class TextInput extends StatelessWidget {
  const TextInput({
    super.key,
    required this.controller,
    required this.onDone,
    this.isSecret = false,
    this.shortcuts = const [],
  });

  final TextEditingController controller;
  final VoidCallback onDone;

  /// Shows only how long the text is.
  final bool isSecret;
  final List<String> shortcuts;

  @override
  Widget build(BuildContext context) {
    final line = ValueListenableBuilder(
      valueListenable: controller,
      builder: (context, value, _) => TypedLine(isSecret ? '•' * value.text.length : value.text),
    );
    if (ServicesScope.of(context).platform.keyboard case final keyboard?) {
      return AskingLine(
        ask: () => keyboard.type(title: '', initial: controller.text, isSecret: isSecret),
        onAnswer: (text) {
          controller.text = text;
          onDone();
        },
        child: line,
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 26,
      children: [
        line,
        TvKeyboard(
          shortcuts: shortcuts,
          onType: (text) => controller.text += text,
          onErase: () => controller.text = controller.text.characters.skipLast(1).string,
          onDone: onDone,
        ),
      ],
    );
  }
}

/// A line that has its text from the keyboard of the system, see [SystemKeyboard].
class AskingLine extends StatefulWidget {
  const AskingLine({
    super.key,
    required this.ask,
    required this.onAnswer,
    required this.child,
    this.focusNode,
    this.isAutofocused = true,
    this.onLeave,
  });

  final FocusNode? focusNode;
  final bool isAutofocused;
  final Future<String?> Function() ask;
  final ValueChanged<String> onAnswer;

  /// See [TvKeyboard.onLeave].
  final bool Function()? onLeave;
  final Widget child;

  @override
  State<AskingLine> createState() => _AskingLineState();
}

class _AskingLineState extends State<AskingLine> {
  bool _hasFocus = false;

  Future<void> _ask() async {
    final text = await widget.ask();
    if (text != null && mounted) {
      widget.onAnswer(text);
    }
  }

  bool _onPress(RemotePress press) {
    switch (press.key) {
      case RemoteKey.select:
        unawaited(_ask());
        return true;
      case RemoteKey.right:
        return widget.onLeave?.call() ?? false;
      case _:
        return false;
    }
  }

  @override
  Widget build(BuildContext context) => RemoteArea(
    focusNode: widget.focusNode,
    isAutofocused: widget.isAutofocused,
    onFocusChange: (hasFocus) => setState(() => _hasFocus = hasFocus),
    onPress: _onPress,
    child: FocusFrame(isFocused: _hasFocus, child: widget.child),
  );
}

/// Shows what has been typed so far, always keeping the end in view.
class TypedLine extends StatelessWidget {
  const TypedLine(this.text, {super.key, this.hint = ''});

  static const height = 58.0;

  final String text;

  /// Stands there while there is no text.
  final String hint;

  @override
  Widget build(BuildContext context) => Directionality(
    // Our keyboard types from left to right.
    textDirection: TextDirection.ltr,
    child: Container(
      height: height,
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: Palette.surface,
        borderRadius: BorderRadius.circular(Sizes.radius),
        border: Border.all(color: Palette.surfaceRaised, width: 2),
      ),
      child: Row(
        children: [
          Flexible(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              reverse: true,
              child: Text(text, style: TextStyles.heading, maxLines: 1),
            ),
          ),
          Container(width: 2, height: 26, margin: const EdgeInsets.only(left: 2, right: 8), color: Palette.accent),
          if (text.isEmpty) Text(hint, style: TextStyles.heading.copyWith(color: Palette.textMuted)),
        ],
      ),
    ),
  );
}
