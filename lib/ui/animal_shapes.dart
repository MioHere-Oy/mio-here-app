import 'dart:typed_data';
import 'package:flutter/material.dart';

/// Native adaptation of Animal Island UI's flat five-pixel primary stack.
class AnimalButtonBorder extends OutlinedBorder {
  const AnimalButtonBorder({
    this.depth = 5,
    super.side = const BorderSide(color: Color(0xff9f927d), width: 1.5),
  });
  final double depth;
  @override
  OutlinedBorder copyWith({BorderSide? side}) =>
      AnimalButtonBorder(depth: depth, side: side ?? this.side);
  @override
  ShapeBorder scale(double t) =>
      AnimalButtonBorder(depth: depth * t, side: side.scale(t));
  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()
        ..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(50)));
  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect);
  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (depth > 0) {
      final shadow = getOuterPath(rect.shift(Offset(0, depth)));
      canvas.drawPath(
        Path.combine(PathOperation.difference, shadow, getOuterPath(rect)),
        Paint()..color = const Color(0xffbdaea0),
      );
    }
    canvas.drawPath(
      getOuterPath(rect.deflate(side.width / 2)),
      Paint()
        ..color = side.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = side.width,
    );
  }

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is AnimalButtonBorder
      ? AnimalButtonBorder(depth: a.depth + (depth - a.depth) * t)
      : super.lerpFrom(a, t);
}

/// Exact normalized blob outline from the library's Modal pixel specification.
class AnimalModalBorder extends ShapeBorder {
  const AnimalModalBorder();
  @override
  EdgeInsetsGeometry get dimensions =>
      const EdgeInsets.symmetric(horizontal: 10, vertical: 8);
  @override
  ShapeBorder scale(double t) => this;
  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final p = Path()
      ..moveTo(.501, .005)
      ..lineTo(.523, .005)
      ..lineTo(.549, .006)
      ..cubicTo(.704, .01, .796, .017, .825, .027)
      ..lineTo(.827, .028)
      ..cubicTo(.872, .045, .939, .044, .978, .17)
      ..cubicTo(1, .254, 1, .365, .99, .505)
      ..lineTo(.988, .513)
      ..cubicTo(.979, .558, .971, .598, .965, .633)
      ..cubicTo(.956, .689, .979, .77, .964, .865)
      ..cubicTo(.953, .928, .921, .966, .869, .979)
      ..cubicTo(.821, .986, .773, .992, .726, .995)
      ..lineTo(.712, .996)
      ..lineTo(.694, .997)
      ..cubicTo(.648, 1, .586, 1, .507, 1)
      ..lineTo(.501, 1)
      ..lineTo(.464, 1)
      ..cubicTo(.385, 1, .325, .998, .283, .995)
      ..cubicTo(.234, .992, .184, .987, .133, .979)
      ..cubicTo(.081, .966, .05, .928, .039, .865)
      ..cubicTo(.023, .77, .047, .689, .037, .633)
      ..cubicTo(.031, .595, .023, .552, .013, .505)
      ..cubicTo(-.006, .365, -.002, .254, .024, .17)
      ..cubicTo(.064, .045, .13, .045, .174, .028)
      ..lineTo(.175, .028)
      ..cubicTo(.204, .017, .303, .009, .474, .005)
      ..lineTo(.501, .005)
      ..close();
    return p.transform(
      Float64List.fromList([
        rect.width,
        0,
        0,
        0,
        0,
        rect.height,
        0,
        0,
        0,
        0,
        1,
        0,
        rect.left,
        rect.top,
        0,
        1,
      ]),
    );
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect.deflate(1));
  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}
}

class AnimalRibbon extends CustomClipper<Path> {
  const AnimalRibbon();
  @override
  Path getClip(Size s) => Path()
    ..moveTo(0, 0)
    ..lineTo(s.width, 0)
    ..lineTo(s.width - 12, s.height / 2)
    ..lineTo(s.width, s.height)
    ..lineTo(0, s.height)
    ..lineTo(12, s.height / 2)
    ..close();
  @override
  bool shouldReclip(AnimalRibbon oldClipper) => false;
}
