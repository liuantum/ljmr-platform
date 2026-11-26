import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'site_style.dart';

/// Landscape with mountains, a sun, a winding road and the JMR truck, drawn in code.
/// [closeUp] shows the truck larger, side-on, on a dashed road (Services page).
class RoadScene extends StatelessWidget {
  const RoadScene({super.key, this.closeUp = false});
  final bool closeUp;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _RoadScenePainter(closeUp: closeUp),
    child: const SizedBox.expand(),
  );
}

class _RoadScenePainter extends CustomPainter {
  _RoadScenePainter({required this.closeUp});
  final bool closeUp;

  Path _ridge(Size s, List<Offset> pts, {double bottom = 1}) {
    final Path p = Path()..moveTo(0, s.height * bottom);
    for (final Offset o in pts) {
      p.lineTo(o.dx * s.width, o.dy * s.height);
    }
    p
      ..lineTo(s.width, s.height * bottom)
      ..close();
    return p;
  }

  Path _wave(Size s, double y0, List<(double, double, double, double)> curves) {
    final Path p = Path()..moveTo(0, y0 * s.height);
    for (final (double cx, double cy, double x, double y) in curves) {
      p.quadraticBezierTo(cx * s.width, cy * s.height, x * s.width, y * s.height);
    }
    p
      ..lineTo(s.width, s.height)
      ..lineTo(0, s.height)
      ..close();
    return p;
  }

  void _truck(Canvas c, Offset origin, double scale) {
    final Paint p = Paint()..isAntiAlias = true;
    c.save();
    c.translate(origin.dx, origin.dy);
    c.scale(scale);
    // Shadow
    p.color = Colors.black.withValues(alpha: 0.18);
    c.drawOval(const Rect.fromLTWH(-6, 96, 236, 16), p);
    // Cargo box
    p.color = const Color(0xFFEDEAE6);
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 150, 96), const Radius.circular(3)), p);
    p.color = const Color(0xFFDCD7D1);
    c.drawRect(const Rect.fromLTWH(10, 14, 130, 1.6), p);
    c.drawRect(const Rect.fromLTWH(10, 30, 130, 1.2), p);
    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: 'JMR',
        style: Site.text(20, weight: FontWeight.w700, color: const Color(0xFF4E4A63), spacing: 3),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, Offset(75 - tp.width / 2, 48 - tp.height / 2));
    // Cab
    p.color = Site.red;
    final Path cab = Path()
      ..moveTo(150, 30)
      ..lineTo(196, 30)
      ..quadraticBezierTo(204, 30, 210, 40)
      ..lineTo(226, 62)
      ..lineTo(226, 96)
      ..lineTo(150, 96)
      ..close();
    c.drawPath(cab, p);
    p.color = const Color(0xFFE3EAEA);
    final Path window = Path()
      ..moveTo(162, 40)
      ..lineTo(195, 40)
      ..lineTo(210, 60)
      ..lineTo(162, 60)
      ..close();
    c.drawPath(window, p);
    // Wheels
    for (final double x in <double>[36, 160, 204]) {
      p.color = const Color(0xFF26282A);
      c.drawCircle(Offset(x, 98), 17, p);
      p.color = const Color(0xFF9C9EA0);
      c.drawCircle(Offset(x, 98), 7, p);
    }
    c.restore();
  }

  @override
  void paint(Canvas canvas, Size s) {
    final Rect all = Offset.zero & s;
    final Paint p = Paint()..isAntiAlias = true;
    p.shader = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: <Color>[Color(0xFFF4EEE6), Color(0xFFE9DFD4)],
    ).createShader(all);
    canvas.drawRect(all, p);
    p.shader = null;

    // Sun
    p.color = Site.sun;
    canvas.drawCircle(Offset(s.width * (closeUp ? 0.79 : 0.77), s.height * (closeUp ? 0.1 : 0.25)), s.width * (closeUp ? 0.105 : 0.1), p);

    if (!closeUp) {
      // Far ridges
      p.color = Site.ridgeFar;
      canvas.drawPath(
        _ridge(s, const <Offset>[
          Offset(0, 0.46),
          Offset(0.1, 0.38),
          Offset(0.2, 0.44),
          Offset(0.31, 0.28),
          Offset(0.45, 0.47),
          Offset(0.52, 0.42),
          Offset(0.6, 0.35),
          Offset(0.72, 0.48),
          Offset(0.82, 0.37),
          Offset(0.92, 0.43),
          Offset(1, 0.36),
        ]),
        p,
      );
      p.color = Site.ridgeMid;
      canvas.drawPath(
        _ridge(s, const <Offset>[
          Offset(0, 0.56),
          Offset(0.14, 0.47),
          Offset(0.27, 0.57),
          Offset(0.4, 0.5),
          Offset(0.53, 0.6),
          Offset(0.66, 0.5),
          Offset(0.8, 0.59),
          Offset(0.92, 0.52),
          Offset(1, 0.56),
        ]),
        p,
      );
      // Hills
      p.color = Site.hill;
      canvas.drawPath(_wave(s, 0.67, const <(double, double, double, double)>[(0.2, 0.58, 0.42, 0.66), (0.62, 0.73, 0.8, 0.6), (0.92, 0.52, 1, 0.56)]), p);
      p.color = Site.hillDeep;
      canvas.drawPath(_wave(s, 0.86, const <(double, double, double, double)>[(0.3, 0.7, 0.58, 0.76), (0.82, 0.82, 1, 0.66)]), p);

      // Road: from bottom-left, winding up to the horizon on the right.
      final Path road = Path()
        ..moveTo(s.width * 0.25, s.height)
        ..cubicTo(s.width * 0.36, s.height * 0.8, s.width * 0.5, s.height * 0.66, s.width * 0.66, s.height * 0.57)
        ..cubicTo(s.width * 0.69, s.height * 0.555, s.width * 0.71, s.height * 0.545, s.width * 0.735, s.height * 0.54)
        ..lineTo(s.width * 0.745, s.height * 0.545)
        ..cubicTo(s.width * 0.69, s.height * 0.6, s.width * 0.6, s.height * 0.76, s.width * 0.51, s.height);
      p.color = Site.road;
      canvas.drawPath(road, p);
      // Centre dashes
      final Path centre = Path()
        ..moveTo(s.width * 0.38, s.height)
        ..cubicTo(s.width * 0.47, s.height * 0.8, s.width * 0.6, s.height * 0.65, s.width * 0.74, s.height * 0.542);
      final Paint dash = Paint()
        ..color = const Color(0xFFEDE3D3)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.6, s.width * 0.003);
      for (final ui.PathMetric m in centre.computeMetrics()) {
        for (double d = 0; d < m.length; d += 22) {
          canvas.drawPath(m.extractPath(d, math.min(d + 11, m.length)), dash);
        }
      }
      // Road edge line
      final Paint edge = Paint()
        ..color = const Color(0xFFEDE3D3).withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;
      canvas.drawPath(
        Path()
          ..moveTo(s.width * 0.16, s.height)
          ..cubicTo(s.width * 0.3, s.height * 0.78, s.width * 0.48, s.height * 0.64, s.width * 0.66, s.height * 0.56),
        edge,
      );
      _truck(canvas, Offset(s.width * 0.62, s.height * 0.62), s.width / 720 * 1.0);
    } else {
      p.color = Site.ridgeMid;
      canvas.drawPath(
        _ridge(s, const <Offset>[
          Offset(0, 0.62),
          Offset(0.13, 0.48),
          Offset(0.27, 0.62),
          Offset(0.44, 0.28),
          Offset(0.62, 0.55),
          Offset(0.8, 0.4),
          Offset(1, 0.6),
        ]),
        p,
      );
      p.color = Site.hill;
      canvas.drawPath(_wave(s, 0.74, const <(double, double, double, double)>[(0.3, 0.6, 0.6, 0.72), (0.85, 0.82, 1, 0.7)]), p);
      p.color = Site.hillDeep;
      canvas.drawPath(_wave(s, 0.86, const <(double, double, double, double)>[(0.35, 0.74, 0.62, 0.84), (0.85, 0.92, 1, 0.82)]), p);
      // Truck shadow strip and dashed road
      p.color = Colors.black.withValues(alpha: 0.12);
      canvas.drawOval(Rect.fromLTWH(s.width * 0.28, s.height * 0.78, s.width * 0.5, s.height * 0.06), p);
      final Paint dash = Paint()
        ..color = const Color(0xFFEDE3D3)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      final Path line = Path()
        ..moveTo(s.width * 0.25, s.height * 1.02)
        ..quadraticBezierTo(s.width * 0.5, s.height * 0.78, s.width * 1.0, s.height * 0.92);
      for (final ui.PathMetric m in line.computeMetrics()) {
        for (double d = 0; d < m.length; d += 20) {
          canvas.drawPath(m.extractPath(d, math.min(d + 10, m.length)), dash);
        }
      }
      _truck(canvas, Offset(s.width * 0.31, s.height * 0.43), s.width / 600 * 1.3);
    }
  }

  @override
  bool shouldRepaint(covariant _RoadScenePainter old) => old.closeUp != closeUp;
}

/// "Vehicle file" illustration: a tilted record card with document rows, plus a small card and an icon badge.
class VehicleFileArt extends StatelessWidget {
  const VehicleFileArt({super.key, required this.number, required this.icon, this.tilt = -0.06, this.accentCard = Site.redDeep});
  final int number;
  final IconData icon;
  final double tilt;
  final Color accentCard;

  Widget _row(String label) => Container(
    padding: const EdgeInsets.symmetric(vertical: 7),
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: Color(0xFFEDEAE5))),
    ),
    child: Row(
      children: <Widget>[
        Expanded(
          child: Text(
            label,
            style: Site.text(8.5, weight: FontWeight.w500, color: Site.soft, spacing: 0.4),
          ),
        ),
        Text(
          'UP TO DATE',
          style: Site.text(7.5, weight: FontWeight.w700, color: Site.good, spacing: 0.6),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    // Drawn at a fixed 400 x 208 design size and scaled to fit, so it looks the same at every width.
    const double w = 400;
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: w,
          height: 208,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: <Widget>[
              Positioned.fill(child: Container(color: const Color(0xFFEDE8E1))),
              Positioned(
                right: w * 0.08,
                top: -w * 0.1,
                child: Container(
                  width: w * 0.32,
                  height: w * 0.32,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Site.peach),
                ),
              ),
              Positioned(
                left: -w * 0.2,
                bottom: -w * 0.22,
                child: Container(
                  width: w * 1.3,
                  height: w * 0.42,
                  decoration: BoxDecoration(color: const Color(0xFFDDD6CC), borderRadius: BorderRadius.circular(w)),
                ),
              ),
              Positioned(left: 14, top: 14, child: NumberTag(number)),
              Positioned(
                right: 16,
                top: 16,
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: <BoxShadow>[BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 8)],
                  ),
                  child: Icon(icon, size: 21, color: Site.ink),
                ),
              ),
              // Record card
              Positioned(
                left: w * 0.215,
                top: 22,
                width: w * 0.55,
                child: Transform.rotate(
                  angle: tilt,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: <BoxShadow>[BoxShadow(color: Colors.black.withValues(alpha: 0.10), blurRadius: 22, offset: const Offset(0, 10))],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(color: Site.rose, borderRadius: BorderRadius.circular(4)),
                              child: const Icon(Icons.lock_outline, size: 18, color: Site.red),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    'VEHICLE FILE',
                                    style: Site.text(6.5, weight: FontWeight.w600, color: Site.soft, spacing: 1),
                                  ),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      'AP 05 AB 1234',
                                      style: Site.text(12, weight: FontWeight.w700, color: Site.ink, spacing: 1),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        _row('INSURANCE'),
                        _row('FITNESS'),
                        _row('PUC CERTIFICATE'),
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: SizedBox(
                            height: 4,
                            child: Row(
                              children: <Widget>[
                                Expanded(
                                  flex: 78,
                                  child: Container(
                                    decoration: const BoxDecoration(gradient: LinearGradient(colors: <Color>[Site.red, Site.redDeep])),
                                  ),
                                ),
                                Expanded(flex: 22, child: Container(color: const Color(0xFFF0ECE7))),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Small card
              Positioned(
                right: w * 0.1,
                bottom: 18,
                width: w * 0.19,
                child: Transform.rotate(
                  angle: 0.06,
                  child: AspectRatio(
                    aspectRatio: 1.35,
                    child: Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: accentCard,
                        borderRadius: BorderRadius.circular(5),
                        boxShadow: <BoxShadow>[BoxShadow(color: Colors.black.withValues(alpha: 0.16), blurRadius: 14, offset: const Offset(0, 6))],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Container(
                            width: 11,
                            height: 11,
                            decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFE9C79B)),
                          ),
                          const Spacer(),
                          Container(height: 2, color: Colors.white38),
                          const SizedBox(height: 4),
                          FractionallySizedBox(widthFactor: 0.6, child: Container(height: 2, color: Colors.white38)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Soft gradient tile with concentric rings and an icon in a white square (Services page cards).
class ServiceTileArt extends StatelessWidget {
  const ServiceTileArt({super.key, required this.number, required this.icon, required this.label, this.glow = const Alignment(0.4, -0.4)});
  final int number;
  final IconData icon;
  final String label;
  final Alignment glow;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(center: glow, radius: 0.9, colors: <Color>[Site.peach.withValues(alpha: 0.9), const Color(0xFFE4E1DA)]),
            ),
          ),
        ),
        Positioned.fill(child: CustomPaint(painter: _RingsPainter())),
        Center(
          child: Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: const Color(0xFFFBF9F6),
              borderRadius: BorderRadius.circular(16),
              boxShadow: <BoxShadow>[BoxShadow(color: Colors.black.withValues(alpha: 0.07), blurRadius: 16, offset: const Offset(0, 6))],
            ),
            child: Icon(icon, size: 30, color: Site.ink),
          ),
        ),
        Positioned(right: 14, top: 14, child: NumberTag(number)),
        Positioned(
          left: 16,
          bottom: 14,
          child: Text(
            label.toUpperCase(),
            style: Site.text(9.5, weight: FontWeight.w500, color: Site.body, spacing: 1.6),
          ),
        ),
      ],
    );
  }
}

class _RingsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final Paint p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.white.withValues(alpha: 0.55);
    final Offset c = s.center(Offset.zero);
    canvas.drawCircle(c, s.height * 0.62, p);
    canvas.drawCircle(c, s.height * 0.95, p..color = Colors.white.withValues(alpha: 0.3));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
