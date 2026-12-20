import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// A stack of collector cards with a download arrow cut into the front card.
class CollectionMark extends CustomPainter {
  const CollectionMark({
    this.illustration = false,
    this.accent = const Color(0xff2362d7),
  });
  final bool illustration;
  final Color accent;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 160, size.height / 160);
    if (illustration) {
      final halo = Paint()..color = accent.withValues(alpha: .07);
      canvas.drawCircle(const Offset(80, 80), 77, halo);
      halo
        ..color = accent.withValues(alpha: .18)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      canvas.drawCircle(const Offset(80, 80), 64, halo);
      canvas.translate(34, 34);
      canvas.scale(.575);
    }
    canvas.translate(80, 80);
    void card(double x, double y, double angle, Color start, Color end) {
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(math.pi * angle / 180);
      const bounds = Rect.fromLTWH(-48, -62, 96, 124);
      final shape = RRect.fromRectAndRadius(bounds, const Radius.circular(17));
      canvas.drawShadow(
        Path()..addRRect(shape),
        const Color(0x66315d86),
        4,
        true,
      );
      canvas.drawRRect(
        shape,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [start, end],
          ).createShader(bounds),
      );
      canvas.drawRRect(
        shape,
        Paint()
          ..color = const Color(0x70ffffff)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      canvas.restore();
    }

    card(-17, -3, -16, const Color(0xff5ce1cb), const Color(0xff108eac));
    card(3, -8, 3, const Color(0xffc0f3ff), const Color(0xff59bcff));
    card(15, 8, 12, const Color(0xff458aff), const Color(0xff194ac8));
    canvas.translate(15, 8);
    canvas.rotate(math.pi / 15);
    final stroke = Paint()
      ..color = const Color(0xffffffff)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(0, -30)
        ..lineTo(0, 12)
        ..moveTo(-18, -5)
        ..lineTo(0, 13)
        ..lineTo(18, -5)
        ..moveTo(-20, 31)
        ..lineTo(20, 31),
      stroke,
    );
    if (illustration) {
      for (final point in [
        const Offset(-120, -38),
        const Offset(66, -108),
        const Offset(102, 33),
      ]) {
        final p = Path();
        for (int i = 0; i < 8; i++) {
          final angle = math.pi * i / 4;
          final r = i.isEven ? 12 : 4;
          final x = point.dx + math.cos(angle) * r,
              y = point.dy + math.sin(angle) * r;
          if (i == 0) {
            p.moveTo(x, y);
          } else {
            p.lineTo(x, y);
          }
        }
        p.close();
        canvas.drawPath(p, Paint()..color = accent.withValues(alpha: .65));
      }
    }
  }

  @override
  bool shouldRepaint(CollectionMark old) =>
      old.illustration != illustration || old.accent != accent;
}

/// A small Windows glyph with a solid silhouette and a single download arrow.
/// The rear card stays visible in the 16 px window icon.
class WindowsMark extends CustomPainter {
  const WindowsMark();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 16, size.height / 16);
    final rear = RRect.fromRectAndRadius(
      const Rect.fromLTRB(3, 0, 13, 10),
      const Radius.circular(2),
    );
    canvas.drawRRect(rear, Paint()..color = const Color(0xff5ed4d1));
    const rect = Rect.fromLTRB(1, 2, 15, 16);
    final face = RRect.fromRectAndRadius(rect, const Radius.circular(3));
    const blue = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xff1486eb), Color(0xff1452c5)],
    );
    canvas.drawRRect(face, Paint()..shader = blue.createShader(rect));
    final ink = Paint()
      ..color = const Color(0xffffffff)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.75
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(8, 5)
        ..lineTo(8, 10)
        ..moveTo(5.5, 7.75)
        ..lineTo(8, 10.25)
        ..lineTo(10.5, 7.75)
        ..moveTo(5, 13)
        ..lineTo(11, 13),
      ink,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(WindowsMark oldDelegate) => false;
}
