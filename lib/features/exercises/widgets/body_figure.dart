import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/motion/motion.dart';
import '../../../core/widgets/motion_kit.dart';

/// The parts of the simple body drawing used by the body scan.
enum BodyPart { head, neck, shoulders, chest, belly, arms, hands, legs, feet }

/// How strongly each part is lit for each body scan area (0 to 1). The keys
/// are the area titles in `kBodyScanAreas`.
const Map<String, Map<BodyPart, double>> kBodyFocus = {
  'Settle': {
    BodyPart.head: 0.4, BodyPart.neck: 0.4, BodyPart.shoulders: 0.4,
    BodyPart.chest: 0.4, BodyPart.belly: 0.4, BodyPart.arms: 0.4,
    BodyPart.hands: 0.4, BodyPart.legs: 0.4, BodyPart.feet: 0.4,
  },
  'Feet and legs': {BodyPart.legs: 1, BodyPart.feet: 1},
  'Hips and belly': {BodyPart.belly: 1},
  'Chest and back': {BodyPart.chest: 1},
  'Hands and arms': {BodyPart.arms: 1, BodyPart.hands: 1},
  'Shoulders and neck': {BodyPart.shoulders: 1, BodyPart.neck: 1},
  'Face and head': {BodyPart.head: 1},
  'Whole body': {
    BodyPart.head: 1, BodyPart.neck: 1, BodyPart.shoulders: 1,
    BodyPart.chest: 1, BodyPart.belly: 1, BodyPart.arms: 1,
    BodyPart.hands: 1, BodyPart.legs: 1, BodyPart.feet: 1,
  },
};

Map<BodyPart, double> bodyFocusFor(String area) => kBodyFocus[area] ?? const {};

/// A calm, simple figure that glows where the body scan asks you to look. When
/// the area changes, the old glow fades out while the new one fades in. With
/// Reduce motion on, the glow is steady and does not pulse.
class BodyFigure extends StatefulWidget {
  const BodyFigure({super.key, required this.area, this.height = 230});

  final String area;
  final double height;

  @override
  State<BodyFigure> createState() => _BodyFigureState();
}

class _BodyFigureState extends State<BodyFigure> {
  String? _previous;

  @override
  void didUpdateWidget(BodyFigure old) {
    super.didUpdateWidget(old);
    if (old.area != widget.area) _previous = old.area;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduced = Motion.reduced(context);
    final prev = _previous;

    return ExcludeSemantics(
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: TweenAnimationBuilder<double>(
          key: ValueKey(widget.area),
          tween: Tween<double>(begin: reduced ? 1 : 0, end: 1),
          duration: Motion.of(context, const Duration(milliseconds: 600)),
          curve: Curves.easeOut,
          builder: (context, t, _) => Ambient(
            seconds: 45,
            builder: (context, secs) {
              final pulse =
                  reduced ? 0.6 : 0.5 + 0.5 * math.sin(secs * 2 * math.pi / 4);
              return CustomPaint(
                painter: BodyPainter(
                  now: bodyFocusFor(widget.area),
                  before: prev == null ? const {} : bodyFocusFor(prev),
                  t: t,
                  pulse: pulse,
                  base: scheme.onSurfaceVariant.withValues(alpha: 0.16),
                  glow: scheme.primary,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class BodyPainter extends CustomPainter {
  BodyPainter({
    required this.now,
    required this.before,
    required this.t,
    required this.pulse,
    required this.base,
    required this.glow,
  });

  final Map<BodyPart, double> now;
  final Map<BodyPart, double> before;
  final double t;
  final double pulse;
  final Color base;
  final Color glow;

  double _strength(BodyPart p) =>
      ((now[p] ?? 0) * t + (before[p] ?? 0) * (1 - t)).clamp(0.0, 1.0);

  /// One smooth silhouette: head, neck, torso, arms, hands, legs and feet
  /// joined into a single outline.
  Path _silhouette(double cx, double h) {
    final head = Path()..addOval(Rect.fromCircle(center: Offset(cx, .10 * h), radius: .075 * h));
    final neck = Path()
      ..addRRect(RRect.fromLTRBR(
          cx - .03 * h, .165 * h, cx + .03 * h, .215 * h, Radius.circular(.02 * h)));

    final torso = Path()
      ..moveTo(cx - .06 * h, .19 * h)
      ..cubicTo(cx - .12 * h, .205 * h, cx - .19 * h, .215 * h, cx - .20 * h, .265 * h)
      ..cubicTo(cx - .19 * h, .34 * h, cx - .15 * h, .40 * h, cx - .145 * h, .46 * h)
      ..cubicTo(cx - .15 * h, .52 * h, cx - .16 * h, .565 * h, cx - .155 * h, .60 * h)
      ..lineTo(cx + .155 * h, .60 * h)
      ..cubicTo(cx + .16 * h, .565 * h, cx + .15 * h, .52 * h, cx + .145 * h, .46 * h)
      ..cubicTo(cx + .15 * h, .40 * h, cx + .19 * h, .34 * h, cx + .20 * h, .265 * h)
      ..cubicTo(cx + .19 * h, .215 * h, cx + .12 * h, .205 * h, cx + .06 * h, .19 * h)
      ..close();

    Path arm(double side) => Path()
      ..moveTo(cx + side * .19 * h, .235 * h)
      ..cubicTo(cx + side * .27 * h, .25 * h, cx + side * .30 * h, .40 * h,
          cx + side * .285 * h, .52 * h)
      ..lineTo(cx + side * .225 * h, .52 * h)
      ..cubicTo(cx + side * .235 * h, .41 * h, cx + side * .19 * h, .33 * h,
          cx + side * .175 * h, .29 * h)
      ..close();

    Path hand(double side) => Path()
      ..addOval(Rect.fromCircle(center: Offset(cx + side * .255 * h, .552 * h), radius: .034 * h));

    Path leg(double side) => Path()
      ..moveTo(cx + side * .155 * h, .59 * h)
      ..lineTo(cx + side * .015 * h, .59 * h)
      ..cubicTo(cx + side * .02 * h, .72 * h, cx + side * .03 * h, .82 * h,
          cx + side * .045 * h, .90 * h)
      ..lineTo(cx + side * .145 * h, .90 * h)
      ..cubicTo(cx + side * .15 * h, .82 * h, cx + side * .16 * h, .70 * h,
          cx + side * .155 * h, .59 * h)
      ..close();

    Path foot(double side) => Path()
      ..addOval(Rect.fromLTRB(
          cx + (side < 0 ? -.17 : .02) * h, .895 * h, cx + (side < 0 ? -.02 : .17) * h, .950 * h));

    var body = Path.combine(PathOperation.union, head, neck);
    for (final part in [torso, arm(-1), arm(1), hand(-1), hand(1), leg(-1), leg(1), foot(-1), foot(1)]) {
      body = Path.combine(PathOperation.union, body, part);
    }
    return body;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final cx = size.width / 2;
    final body = _silhouette(cx, h);

    // A soft shadow on the ground.
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, .965 * h), width: .5 * h, height: .035 * h),
      Paint()
        ..color = base.withValues(alpha: 0.5)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, .02 * h),
    );

    // The outer halo follows the strongest lit part.
    final lit = BodyPart.values.map(_strength).fold<double>(0, math.max);
    if (lit > 0) {
      canvas.drawPath(
        body,
        Paint()
          ..color = glow.withValues(alpha: 0.20 * lit * (0.5 + 0.5 * pulse))
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, .05 * h),
      );
    }

    // The body itself, shaded from top to bottom.
    canvas.drawPath(
      body,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [base.withValues(alpha: base.a * 1.5), base.withValues(alpha: base.a * 0.9)],
        ).createShader(Rect.fromLTWH(0, 0, size.width, h)),
    );

    // Lit areas: soft radial glows kept inside the silhouette.
    final glows = <(BodyPart, Offset, double)>[
      (BodyPart.head, Offset(cx, .10 * h), .12 * h),
      (BodyPart.neck, Offset(cx, .19 * h), .07 * h),
      (BodyPart.shoulders, Offset(cx, .235 * h), .21 * h),
      (BodyPart.chest, Offset(cx, .34 * h), .17 * h),
      (BodyPart.belly, Offset(cx, .50 * h), .16 * h),
      (BodyPart.arms, Offset(cx - .24 * h, .38 * h), .15 * h),
      (BodyPart.arms, Offset(cx + .24 * h, .38 * h), .15 * h),
      (BodyPart.hands, Offset(cx - .255 * h, .552 * h), .075 * h),
      (BodyPart.hands, Offset(cx + .255 * h, .552 * h), .075 * h),
      (BodyPart.legs, Offset(cx - .085 * h, .75 * h), .19 * h),
      (BodyPart.legs, Offset(cx + .085 * h, .75 * h), .19 * h),
      (BodyPart.feet, Offset(cx - .095 * h, .925 * h), .09 * h),
      (BodyPart.feet, Offset(cx + .095 * h, .925 * h), .09 * h),
    ];
    canvas.save();
    canvas.clipPath(body);
    for (final (part, center, radius) in glows) {
      final s = _strength(part);
      if (s <= 0) continue;
      final a = (0.30 + 0.55 * s) * (0.65 + 0.35 * pulse) * s.clamp(0.0, 1.0);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [glow.withValues(alpha: a.clamp(0.0, 1.0)), glow.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }
    canvas.restore();

    // A thin outline to finish the shape.
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeJoin = StrokeJoin.round
        ..color = Color.lerp(base, glow, 0.35 + 0.4 * lit)!.withValues(alpha: 0.55),
    );
  }

  @override
  bool shouldRepaint(BodyPainter old) =>
      old.t != t || old.pulse != pulse || old.now != now || old.before != before;
}
