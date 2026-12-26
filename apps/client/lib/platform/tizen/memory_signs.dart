import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// Tells when the TV runs short of memory, and of each picture that takes a lot of it. For builds for development.
class MemorySigns with WidgetsBindingObserver {
  MemorySigns(this._log) {
    WidgetsBinding.instance.addObserver(this);
    ui.Image.onCreate = _onPicture;
  }

  /// Nothing that the app shows needs as much, but for the preview pictures of a video.
  static const _large = 10 * 1000 * 1000;

  final void Function(String line) _log;
  WeakReference<ui.Image>? _last;

  @override
  void didHaveMemoryPressure() => _log('The TV is short of memory');

  /// Also comes for each further place that shows the same picture.
  void _onPicture(ui.Image picture) {
    final bytes = picture.width * picture.height * 4;
    if (bytes < _large || (_last?.target?.isCloneOf(picture) ?? false)) {
      return;
    }

    _last = WeakReference(picture);
    _log('A picture of ${picture.width}x${picture.height} was unpacked, ${bytes ~/ 1000} kB');
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ui.Image.onCreate = null;
  }
}
