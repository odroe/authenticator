import 'package:cupertino_ui/cupertino_ui.dart';

class const VaultMark({super.key, final double size = 40})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: const MarkPainter());
}

/// The open arc, key and mint dot recur on the code timer and launcher icons.
class const MarkPainter({final bool square = false}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100);
    final bounds = RRect.fromRectAndRadius(
      const Rect.fromLTWH(0, 0, 100, 100),
      Radius.circular(square ? 0 : 24),
    );
    canvas.drawRRect(
      bounds,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff7786ff), Color(0xff5144ee), Color(0xff29249d)],
          stops: [0, .52, 1],
        ).createShader(bounds.outerRect),
    );
    canvas.clipRRect(bounds);
    canvas.drawCircle(
      const Offset(40, -50),
      108,
      Paint()..color = const Color(0x17ffffff),
    );
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 10
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xffffffff), Color(0xffcbd6ff)],
      ).createShader(bounds.outerRect);
    canvas.drawArc(const Rect.fromLTWH(19, 19, 62, 62), .05, 4.95, false, arc);
    final key = Path()
      ..moveTo(43, 54)
      ..cubicTo(35, 47, 39, 34, 50, 34)
      ..cubicTo(61, 34, 65, 47, 57, 54)
      ..lineTo(60, 63)
      ..quadraticBezierTo(61, 66, 57, 66)
      ..lineTo(43, 66)
      ..quadraticBezierTo(39, 66, 40, 63)
      ..close();
    canvas.drawPath(key, Paint()..color = const Color(0xffffffff));
    canvas.drawCircle(
      const Offset(74.5, 30.8),
      7.2,
      Paint()..color = const Color(0xff60f4d7),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(MarkPainter oldDelegate) => oldDelegate.square != square;
}
