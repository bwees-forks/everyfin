import 'dart:async';

import 'package:core/core.dart';
import 'package:flutter/widgets.dart';

import '../../components/spoken_heading.dart';
import '../../format.dart';
import '../../i18n.dart';
import '../../theme.dart';

/// Says that the server still gets the subtitles out of the film, and for how long already. For large ones that takes
/// minutes, and nobody wants to look at it for so long. So it is one of the controls: it stands right above the others,
/// and comes and goes with them.
class SubtitleWait extends StatefulWidget {
  const SubtitleWait({super.key, required this.measure, this.style});

  /// On a picture, which may be bright.
  static final onPicture = TextStyles.small.copyWith(color: Palette.text, shadows: TextStyles.subtitle.shadows);

  /// How long somebody has waited by now, see [Playback.subtitlesWaited].
  final Duration Function() measure;

  /// That of the smallest words, unless it says otherwise.
  final TextStyle? style;

  static double heightIn(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(TextStyles.small.fontSize!) * TextStyles.small.height!;

  @override
  State<SubtitleWait> createState() => _SubtitleWaitState();
}

class _SubtitleWaitState extends State<SubtitleWait> {
  late final Timer _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SpokenAside(
    child: Text(
      '${t('player_subtitles_wait')} · ${formatClock(widget.measure())}',
      // The time would be another one each second.
      semanticsLabel: t('player_subtitles_wait'),
      style: (widget.style ?? TextStyles.small).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  );
}
