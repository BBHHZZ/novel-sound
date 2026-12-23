import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../services/api_client.dart';
import '../services/poster_cache.dart';
import 'home/home_design.dart';

/// A decorative landscape for empty artwork. Real covers and portraits always
/// win. Use a stable palette so a title keeps its colours after reordering.
class DramaArtwork extends StatelessWidget {
  const DramaArtwork({
    super.key,
    this.url = '',
    this.seed = '',
    this.banner = false,
  });
  final String url;
  final String seed;
  final bool banner;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final fallback = CustomPaint(
      painter: _Landscape(
        scene: banner
            ? 0
            : seed.runes.fold<int>(0, (n, c) => (n * 37 + c) & 0x7fffffff) % 5,
        dark: palette.dark,
        banner: banner,
      ),
      child: const SizedBox.expand(),
    );
    if (url.isEmpty) return fallback;
    return CachedNetworkImage(
      imageUrl: ApiClient.instance.absoluteUrl(url),
      cacheManager: PosterCache.instance,
      memCacheWidth: 480,
      fit: BoxFit.cover,
      placeholder: (_, _) => fallback,
      errorWidget: (_, _, _) => fallback,
    );
  }
}

class DramaPortrait extends StatelessWidget {
  const DramaPortrait({
    super.key,
    required this.url,
    required this.initial,
    this.size = 72,
  });
  final String url;
  final String initial;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xffe99477), Color(0xff9f3b34)],
        ),
      ),
      child: Center(
        child: Text(
          initial,
          maxLines: 1,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontFamily: 'Home Serif',
            color: Colors.white,
            fontSize: size * .45,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size > 50 ? 3 : 1),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: HomePalette.of(context).surface,
        boxShadow: const [
          BoxShadow(
            color: Color(0x20ab6451),
            blurRadius: 14,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: ClipOval(
        child: url.isEmpty
            ? fallback
            : CachedNetworkImage(
                imageUrl: ApiClient.instance.absoluteUrl(url),
                cacheManager: PosterCache.instance,
                memCacheWidth: (size * 3).round(),
                fit: BoxFit.cover,
                placeholder: (_, _) => fallback,
                errorWidget: (_, _, _) => fallback,
              ),
      ),
    );
  }
}

class _Landscape extends CustomPainter {
  const _Landscape({
    required this.scene,
    required this.dark,
    required this.banner,
  });
  final int scene;
  final bool dark;
  final bool banner;

  static const _palettes = [
    [Color(0xffefa18a), Color(0xffffe7c2), Color(0xff8f4140)],
    [Color(0xff88b4b1), Color(0xfff7edc9), Color(0xff164952)],
    [Color(0xff7193c5), Color(0xfff0cece), Color(0xff273960)],
    [Color(0xffb0b17f), Color(0xffffe1a8), Color(0xff355340)],
    [Color(0xffb395b4), Color(0xffffd6c2), Color(0xff553854)],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final [sky, horizon, ink] = _palettes[scene];
    final paint = Paint();
    final bounds = Offset.zero & size;
    canvas.save();
    canvas.clipRect(bounds);
    paint.shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [sky, horizon, Color.lerp(sky, ink, .3)!],
      stops: const [0, .64, 1],
    ).createShader(bounds);
    canvas.drawRect(bounds, paint);
    paint.shader = null;
    final sx =
        w *
        (banner
            ? .82
            : scene.isEven
            ? .69
            : .32);
    final sy = h * (banner ? 0.30 : .34);
    final r = math.min(w, h) * (banner ? 0.13 : .135);
    paint.color = const Color(0xfffff4d4);
    canvas.drawCircle(Offset(sx, sy), r, paint);
    final rng = math.Random(scene + 41);
    // Sunlight on the water.
    for (var i = 0; i < 24; i++) {
      final y = h * (.65 + rng.nextDouble() * .32);
      paint.color = Colors.white.withValues(alpha: .42 * rng.nextDouble());
      canvas.drawRect(
        Rect.fromLTWH(
          sx + (rng.nextDouble() - .65) * r * 1.6,
          y,
          r * rng.nextDouble(),
          .8,
        ),
        paint,
      );
    }
    for (var layer = 0; layer < 4; layer++) {
      final edge = layer.isEven ? 1.0 : -1.0;
      final ridge = Path()..moveTo(0, h);
      for (var i = 0; i <= 96; i++) {
        final x = i / 96;
        final t = x * 6 + layer * 2.2 + scene;
        final rise =
            .09 * math.sin(t) +
            .031 * math.sin(3 * t) +
            .011 * math.cos(7 * t) +
            .013 * rng.nextDouble();
        final y = .59 + layer * .135 + rise + edge * (x - .5) * .28;
        ridge.lineTo(x * w, y * h);
      }
      ridge.lineTo(w, h);
      ridge.close();
      paint.color = Color.lerp(horizon, ink, .21 + layer * .23)!;
      canvas.drawPath(ridge, paint);
    }
    if (!banner) {
      // A small pavilion on the headland, or a grove of evergreens.
      final anchor = w * (scene.isEven ? 0.19 : .81);
      final base = h * .81;
      paint.color = ink;
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(anchor, base + h * .21),
          width: w * .83,
          height: h * .46,
        ),
        paint,
      );
      if (scene == 0 || scene == 2) {
        final unit = math.min(w, h) * .075;
        for (var i = 0; i < 3; i++) {
          final y = base - i * unit * 1.22;
          final half = unit * (1.65 - i * .31);
          canvas.drawRect(
            Rect.fromLTRB(
              anchor - half * .52,
              y - unit,
              anchor + half * .52,
              y + 1,
            ),
            paint,
          );
          canvas.drawPath(
            Path()
              ..moveTo(anchor - half, y - unit * .83)
              ..quadraticBezierTo(
                anchor - half * .5,
                y - unit * .74,
                anchor,
                y - unit * 1.65,
              )
              ..quadraticBezierTo(
                anchor + half * .5,
                y - unit * .74,
                anchor + half,
                y - unit * .83,
              )
              ..close(),
            paint,
          );
        }
        canvas.drawRect(
          Rect.fromLTWH(anchor - .6, base - 4.7 * unit, 1.2, unit),
          paint,
        );
      } else {
        for (var i = 0; i < 14; i++) {
          final x = anchor + w * (rng.nextDouble() - .5) * .4;
          final height = h * (.1 + rng.nextDouble() * .28);
          for (var j = 0; j < 3; j++) {
            final y = base - height + height * j * .22;
            final span = height * (.13 + .04 * j);
            canvas.drawPath(
              Path()
                ..moveTo(x, y)
                ..lineTo(x - span, y + height * .61)
                ..lineTo(x + span, y + height * .61)
                ..close(),
              paint,
            );
          }
        }
      }
    }
    paint
      ..color = ink.withValues(alpha: .82)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) {
      final x = sx - r * (1.25 + i * .57),
          y = sy + r * (i == 1 ? -.4 : .18 + i * .14);
      final b = r * (i == 0 ? 0.35 : .19);
      canvas.drawPath(
        Path()
          ..moveTo(x - b, y - b * .3)
          ..quadraticBezierTo(x - b * .3, y - b * .35, x, y + b * .17)
          ..quadraticBezierTo(x + b * .22, y - b * .44, x + b, y - b * .6),
        paint,
      );
    }
    if (banner) {
      final paper = dark ? const Color(0xff322828) : const Color(0xfffff3e9);
      canvas.drawRect(
        bounds,
        Paint()
          ..shader = LinearGradient(
            colors: [
              paper,
              paper.withValues(alpha: .94),
              paper.withValues(alpha: dark ? 0.38 : .05),
            ],
            stops: const [0, .45, 1],
          ).createShader(bounds),
      );
      canvas.drawRect(
        bounds,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [paper.withValues(alpha: 0), paper.withValues(alpha: .96)],
            stops: const [.32, 1],
          ).createShader(bounds),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Landscape oldDelegate) =>
      scene != oldDelegate.scene ||
      dark != oldDelegate.dark ||
      banner != oldDelegate.banner;
}
