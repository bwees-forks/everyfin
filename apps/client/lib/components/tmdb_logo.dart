import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// The short logo of The Movie Database, as https://www.themoviedb.org/about/logos-attribution has it. They let nobody change
/// its colours or its shape.
class TmdbLogo extends StatelessWidget {
  const TmdbLogo({super.key, required this.width});

  static const _size = Size(273.42, 35.52);

  final double width;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: 'TMDB',
    child: CustomPaint(size: _size * (width / _size.width), painter: const _TmdbPainter()),
  );
}

class _TmdbPainter extends CustomPainter {
  const _TmdbPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const full = TmdbLogo._size;
    canvas
      ..scale(size.width / full.width)
      ..drawPath(
        _logo,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(full.width, 0),
            const [Color(0xFF90CEA1), Color(0xFF3CBEC9), Color(0xFF00B3E5)],
            const [0, 0.56, 1],
          ),
      );
  }

  @override
  bool shouldRepaint(_TmdbPainter old) => false;
}

final _logo = Path()
  ..moveTo(191.85, 35.37)
  ..lineTo(255.75, 35.37)
  ..arcToPoint(const Offset(273.42, 17.7), radius: const Radius.circular(17.67), clockwise: false)
  ..lineTo(273.42, 17.7)
  ..arcToPoint(const Offset(255.75, 0), radius: const Radius.circular(17.67), clockwise: false)
  ..lineTo(191.85, 0)
  ..arcToPoint(const Offset(174.18, 17.7), radius: const Radius.circular(17.67), clockwise: false)
  ..lineTo(174.18, 17.7)
  ..arcToPoint(const Offset(191.85, 35.37), radius: const Radius.circular(17.67), clockwise: false)
  ..close()
  ..moveTo(10.1, 35.42)
  ..lineTo(17.9, 35.42)
  ..lineTo(17.9, 6.92)
  ..lineTo(28, 6.92)
  ..lineTo(28, 0)
  ..lineTo(0, 0)
  ..lineTo(0, 6.9)
  ..lineTo(10.1, 6.9)
  ..close()
  ..moveTo(38.2, 35.42)
  ..lineTo(46, 35.42)
  ..lineTo(46, 8.25)
  ..lineTo(46.1, 8.25)
  ..lineTo(55.05, 35.4)
  ..lineTo(61.05, 35.4)
  ..lineTo(70.3, 8.25)
  ..lineTo(70.4, 8.25)
  ..lineTo(70.4, 35.4)
  ..lineTo(78.2, 35.4)
  ..lineTo(78.2, 0)
  ..lineTo(66.45, 0)
  ..lineTo(58.25, 23.1)
  ..lineTo(58.15, 23.1)
  ..lineTo(50, 0)
  ..lineTo(38.2, 0)
  ..close()
  ..moveTo(89.14, 0.12)
  ..lineTo(100.84, 0.12)
  ..arcToPoint(const Offset(108.92, 1.12), radius: const Radius.circular(33.56))
  ..arcToPoint(const Offset(115.59, 4.2), radius: const Radius.circular(18.52))
  ..arcToPoint(const Offset(120.12, 9.72), radius: const Radius.circular(15.09))
  ..arcToPoint(const Offset(121.79, 17.97), radius: const Radius.circular(18.5))
  ..arcToPoint(const Offset(120.17, 25.55), radius: const Radius.circular(16.91))
  ..arcToPoint(const Offset(115.79, 31.05), radius: const Radius.circular(16.3))
  ..arcToPoint(const Offset(109.44, 34.42), radius: const Radius.circular(19.24))
  ..arcToPoint(const Offset(101.89, 35.57), radius: const Radius.circular(24.53))
  ..lineTo(89.14, 35.57)
  ..close()
  ..moveTo(96.94, 28.32)
  ..lineTo(100.94, 28.32)
  ..arcToPoint(const Offset(105.94, 27.77), radius: const Radius.circular(21.66), clockwise: false)
  ..arcToPoint(const Offset(110, 26), radius: const Radius.circular(10.58), clockwise: false)
  ..arcToPoint(const Offset(112.68, 22.65), radius: const Radius.circular(8.73), clockwise: false)
  ..arcToPoint(const Offset(113.68, 17.57), radius: const Radius.circular(11.9), clockwise: false)
  ..arcToPoint(const Offset(112.68, 13.05), radius: const Radius.circular(9.87), clockwise: false)
  ..arcToPoint(const Offset(110.05, 9.87), radius: const Radius.circular(9.17), clockwise: false)
  ..arcToPoint(const Offset(106.22, 8), radius: const Radius.circular(11.61), clockwise: false)
  ..arcToPoint(const Offset(101.54, 7.37), radius: const Radius.circular(17.06), clockwise: false)
  ..lineTo(96.94, 7.37)
  ..close()
  ..moveTo(133.09, 0.12)
  ..lineTo(146.29, 0.12)
  ..arcToPoint(const Offset(150.92, 0.45), radius: const Radius.circular(32.87))
  ..arcToPoint(const Offset(155.09, 1.75), radius: const Radius.circular(12.66))
  ..arcToPoint(const Offset(158.09, 4.47), radius: const Radius.circular(7.94))
  ..arcToPoint(const Offset(159.24, 9.12), radius: const Radius.circular(8.34))
  ..arcToPoint(const Offset(157.57, 14.12), radius: const Radius.circular(7.48))
  ..arcToPoint(const Offset(153.14, 16.94), radius: const Radius.circular(9.13))
  ..lineTo(153.14, 17)
  ..arcToPoint(const Offset(156.32, 18), radius: const Radius.circular(10.28))
  ..arcToPoint(const Offset(158.77, 19.85), radius: const Radius.circular(8.51))
  ..arcToPoint(const Offset(160.34, 22.47), radius: const Radius.circular(7.79))
  ..arcToPoint(const Offset(160.89, 25.67), radius: const Radius.circular(9.16))
  ..arcToPoint(const Offset(159.69, 30.35), radius: const Radius.circular(8.52))
  ..arcToPoint(const Offset(156.59, 33.35), radius: const Radius.circular(9.32))
  ..arcToPoint(const Offset(152.32, 35), radius: const Radius.circular(13.38))
  ..arcToPoint(const Offset(147.59, 35.5), radius: const Radius.circular(22.5))
  ..lineTo(133.09, 35.5)
  ..close()
  ..moveTo(140.89, 14.27)
  ..lineTo(146.54, 14.27)
  ..arcToPoint(const Offset(148.32, 14.07), radius: const Radius.circular(7.65), clockwise: false)
  ..arcToPoint(const Offset(149.89, 13.42), radius: const Radius.circular(4.78), clockwise: false)
  ..arcToPoint(const Offset(151.02, 12.22), radius: const Radius.circular(3.43), clockwise: false)
  ..arcToPoint(const Offset(151.44, 10.42), radius: const Radius.circular(3.63), clockwise: false)
  ..arcToPoint(const Offset(151, 8.6), radius: const Radius.circular(3.3), clockwise: false)
  ..arcToPoint(const Offset(149.77, 7.47), radius: const Radius.circular(3.42), clockwise: false)
  ..arcToPoint(const Offset(148, 6.9), radius: const Radius.circular(6.07), clockwise: false)
  ..arcToPoint(const Offset(146.15, 6.72), radius: const Radius.circular(9.9), clockwise: false)
  ..lineTo(140.85, 6.72)
  ..close()
  ..moveTo(140.89, 28.92)
  ..lineTo(147.89, 28.92)
  ..arcToPoint(const Offset(149.72, 28.72), radius: const Radius.circular(8.27), clockwise: false)
  ..arcToPoint(const Offset(151.39, 28.02), radius: const Radius.circular(4.67), clockwise: false)
  ..arcToPoint(const Offset(152.62, 26.72), radius: const Radius.circular(3.93), clockwise: false)
  ..arcToPoint(const Offset(153.09, 24.77), radius: const Radius.circular(3.8), clockwise: false)
  ..arcToPoint(const Offset(152.47, 22.77), radius: const Radius.circular(3.16), clockwise: false)
  ..arcToPoint(const Offset(150.89, 21.59), radius: const Radius.circular(4), clockwise: false)
  ..arcToPoint(const Offset(148.89, 21.04), radius: const Radius.circular(8.23), clockwise: false)
  ..arcToPoint(const Offset(146.84, 20.89), radius: const Radius.circular(15.12), clockwise: false)
  ..lineTo(140.94, 20.89)
  ..close();
