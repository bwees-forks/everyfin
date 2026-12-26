import 'dart:async';

import 'package:flutter/widgets.dart';

import '../constants.dart';
import '../i18n.dart';
import '../icons.dart';
import '../platform/platform.dart';
import '../scope.dart';
import '../theme.dart';
import 'button_row.dart';
import 'motion.dart';
import 'question.dart';
import 'sight_listener.dart';

/// Has the device listen to somebody, over whatever is on screen. Returns all that they can have said, the most likely
/// first, and null when they left or do not want to be heard. [by] is who turned it into text the last time anybody asked.
Future<List<String>?> listenTo(BuildContext context, VoiceInput voice, {required Transcriber by}) =>
    showOver(context, (_) => _VoicePanel(voice: voice, by: by));

enum _Stage {
  /// The device may be asking whether the app may listen.
  asking,
  listening,

  /// Nobody said anything that makes sense.
  nothing,
  broken,

  /// Only the settings of the device can change that the app may not listen.
  barred,
}

class _VoicePanel extends StatefulWidget {
  const _VoicePanel({required this.voice, required this.by});

  final VoiceInput voice;
  final Transcriber by;

  @override
  State<_VoicePanel> createState() => _VoicePanelState();
}

class _VoicePanelState extends State<_VoicePanel> {
  late final SightListener _app;
  late final AppLifecycleListener _return;
  _Stage _stage = _Stage.asking;
  late Transcriber _by = widget.by;

  /// What was understood so far.
  String _text = '';

  /// Whether somebody went to the settings of the device from here.
  bool _isAway = false;

  /// Whether the panel is on its way out.
  bool _isLeft = false;

  @override
  void initState() {
    super.initState();
    _app = SightListener(
      ServicesScope.of(context).platform,
      onHide: () => _isAway ? null : _leave(null),
      onShow: () {},
    );
    // The settings of a TV leave the app in sight.
    _return = AppLifecycleListener(onResume: () => _isAway ? unawaited(_begin()) : null);
    unawaited(_begin());
  }

  @override
  void dispose() {
    _app.dispose();
    _return.dispose();
    _stop();
    super.dispose();
  }

  /// The microphone is off from here on, and not only once the panel is gone.
  void _stop() {
    if (!_isLeft) {
      _isLeft = true;
      unawaited(widget.voice.stop());
    }
  }

  void _leave(List<String>? heard) {
    if (!_isLeft) {
      Navigator.of(context).pop(heard);
    }
  }

  void _show(_Stage stage) => _isLeft ? null : setState(() => _stage = stage);

  Future<void> _begin() async {
    _text = '';
    _isAway = false;
    _show(_Stage.asking);
    // People can choose somebody else in the settings of the device while the app is open.
    final by = await widget.voice.find();
    if (by == null || _isLeft) {
      return _show(_Stage.broken);
    }

    setState(() => _by = by);
    switch (await widget.voice.ask()) {
      case AccessAnswer.yes:
        await _listen();
      case AccessAnswer.no:
        _leave(null);
      case AccessAnswer.never:
        _show(_Stage.barred);
    }
  }

  Future<void> _listen() async {
    if (_isLeft) {
      return;
    }

    _show(_Stage.listening);
    try {
      final heard = await widget.voice.listen(onText: (text) => _isLeft ? null : setState(() => _text = text));
      heard.isEmpty ? _show(_Stage.nothing) : _leave(heard);
    } on VoiceFailure catch (failure, stack) {
      if (!_isLeft) {
        ServicesScope.of(context).logger.error('$failure', failure, stack);
        _show(_Stage.broken);
      }
    }
  }

  void _openSettings() {
    _isAway = true;
    unawaited(widget.voice.openSettings());
  }

  String get _title => switch (_stage) {
    _Stage.asking => t('voice_search'),
    _Stage.listening => _text.isEmpty ? t('voice_listening') : _text,
    _Stage.nothing => t('voice_nothing'),
    _Stage.broken => t('voice_broken'),
    _Stage.barred => t('voice_barred', {'app': appName}),
  };

  /// Where it goes stands there before anybody says a word, and until the end.
  String get _detail => switch (_stage) {
    _Stage.broken => t('voice_broken_detail'),
    _Stage.barred => t('voice_barred_detail'),
    _ => switch (_by) {
      Transcriber(way: VoiceWay.stays) => t('voice_stays'),
      Transcriber(way: VoiceWay.sent, :final name) => t('voice_sent', {'name': name}),
      Transcriber(way: VoiceWay.handedOn, :final name) => t('voice_handed_on', {'name': name}),
    },
  };

  RowAction get _action => switch (_stage) {
    _Stage.asking || _Stage.listening => RowAction(label: t('done'), onSelect: () => unawaited(widget.voice.finish())),
    _Stage.nothing || _Stage.broken => RowAction(label: t('try_again'), onSelect: () => unawaited(_begin())),
    _Stage.barred => RowAction(label: t('open_settings'), onSelect: _openSettings),
  };

  @override
  Widget build(BuildContext context) => PopScope(
    onPopInvokedWithResult: (didPop, _) => didPop ? _stop() : null,
    child: QuestionPanel(
      sign: _Ear(isOpen: _stage == _Stage.listening),
      title: _title,
      detail: _detail,
      below: ButtonRow(kind: RowKind.choices, isAutofocused: true, actions: [_action]),
    ),
  );
}

/// Shows whether somebody listens.
class _Ear extends StatefulWidget {
  const _Ear({required this.isOpen});

  final bool isOpen;

  @override
  State<_Ear> createState() => _EarState();
}

class _EarState extends State<_Ear> with SingleTickerProviderStateMixin {
  static const _size = 76.0;
  static const _breath = Duration(milliseconds: 900);

  late final _breathing = AnimationController(vsync: this, duration: _breath, lowerBound: 0.45, value: 1);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _breathe();
  }

  @override
  void didUpdateWidget(_Ear old) {
    super.didUpdateWidget(old);
    _breathe();
  }

  @override
  void dispose() {
    _breathing.dispose();
    super.dispose();
  }

  void _breathe() {
    if (!widget.isOpen || wantsLessMotion(context)) {
      _breathing.value = 1;
    } else if (!_breathing.isAnimating) {
      unawaited(_breathing.repeat(reverse: true));
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: _size,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Positioned.fill(
          child: FadeTransition(
            opacity: _breathing,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: widget.isOpen ? Palette.accent : Palette.surfaceRaised,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
        Icon(AppIcons.microphone, size: 36, color: widget.isOpen ? Palette.onFocus : Palette.textMuted),
      ],
    ),
  );
}
