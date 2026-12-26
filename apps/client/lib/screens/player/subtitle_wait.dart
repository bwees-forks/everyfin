import 'package:flutter/widgets.dart';

import '../../components/spoken_heading.dart';
import '../../i18n.dart';
import '../../theme.dart';

/// Says that the server still gets the subtitles out of the film. For large ones that takes minutes, and nobody wants to
/// look at it for so long. So it is one of the controls: it stands right above the others, and comes and goes with them.
/// A time beside it would read as what is left.
class SubtitleWait extends StatelessWidget {
  const SubtitleWait({super.key, this.style});

  /// On a picture, which may be bright.
  static final onPicture = TextStyles.small.copyWith(color: Palette.text, shadows: TextStyles.subtitle.shadows);

  /// That of the smallest words, unless it says otherwise.
  final TextStyle? style;

  static double heightIn(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(TextStyles.small.fontSize!) * TextStyles.small.height!;

  @override
  Widget build(BuildContext context) => SpokenAside(
    child: Text(
      t('player_subtitles_wait'),
      style: style ?? TextStyles.small,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  );
}
