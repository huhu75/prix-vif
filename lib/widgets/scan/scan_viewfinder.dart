// Viseur du scanner plein écran : fond assombri autour d'un cadre, coins
// néon et ligne de balayage lumineuse
import 'package:flutter/material.dart';

import '../../theme.dart';

class ScanViewfinder extends StatefulWidget {
  /// La caméra tourne : la ligne de balayage s'anime
  final bool active;

  const ScanViewfinder({super.key, required this.active});

  @override
  State<ScanViewfinder> createState() => _ScanViewfinderState();
}

class _ScanViewfinderState extends State<ScanViewfinder> with SingleTickerProviderStateMixin {
  late final AnimationController _line = AnimationController(vsync: this, duration: const Duration(seconds: 2));

  @override
  void initState() {
    super.initState();
    if (widget.active) _line.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant ScanViewfinder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_line.isAnimating) {
      _line.repeat(reverse: true);
    } else if (!widget.active && _line.isAnimating) {
      _line.stop();
    }
  }

  @override
  void dispose() {
    _line.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth * 0.78;
          final height = width * 0.62;
          final frame = Rect.fromCenter(
            center: Offset(constraints.maxWidth / 2, constraints.maxHeight * 0.44),
            width: width,
            height: height,
          );
          return AnimatedBuilder(
            animation: _line,
            builder: (_, _) => CustomPaint(
              size: Size(constraints.maxWidth, constraints.maxHeight),
              painter: _ViewfinderPainter(frame: frame, line: widget.active ? _line.value : null),
            ),
          );
        },
      ),
    );
  }
}

class _ViewfinderPainter extends CustomPainter {
  final Rect frame;

  /// Position de la ligne de balayage (0 en haut, 1 en bas), `null` sans ligne
  final double? line;

  _ViewfinderPainter({required this.frame, required this.line});

  @override
  void paint(Canvas canvas, Size size) {
    final radius = const Radius.circular(22);
    final frameRRect = RRect.fromRectAndRadius(frame, radius);

    // Fond assombri autour du cadre
    final outside = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(frameRRect)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(outside, Paint()..color = Colors.black.withValues(alpha: 0.55));

    // Coins néon (halo puis trait)
    const corner = 34.0;
    final corners = Path();
    final l = frame.left, t = frame.top, r = frame.right, b = frame.bottom;
    corners
      ..moveTo(l, t + corner)
      ..lineTo(l, t + 14)
      ..quadraticBezierTo(l, t, l + 14, t)
      ..lineTo(l + corner, t)
      ..moveTo(r - corner, t)
      ..lineTo(r - 14, t)
      ..quadraticBezierTo(r, t, r, t + 14)
      ..lineTo(r, t + corner)
      ..moveTo(r, b - corner)
      ..lineTo(r, b - 14)
      ..quadraticBezierTo(r, b, r - 14, b)
      ..lineTo(r - corner, b)
      ..moveTo(l + corner, b)
      ..lineTo(l + 14, b)
      ..quadraticBezierTo(l, b, l, b - 14)
      ..lineTo(l, b - corner);
    canvas.drawPath(
      corners,
      Paint()
        ..color = AppTheme.accent.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    canvas.drawPath(
      corners,
      Paint()
        ..color = AppTheme.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );

    // Ligne de balayage
    final position = line;
    if (position != null) {
      final y = frame.top + 18 + (frame.height - 36) * position;
      final start = Offset(frame.left + 18, y);
      final end = Offset(frame.right - 18, y);
      canvas.drawLine(
        start,
        end,
        Paint()
          ..color = AppTheme.primary.withValues(alpha: 0.6)
          ..strokeWidth = 8
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
      canvas.drawLine(start, end, Paint()..color = AppTheme.accent..strokeWidth = 2);
    }
  }

  @override
  bool shouldRepaint(covariant _ViewfinderPainter old) => old.frame != frame || old.line != line;
}
