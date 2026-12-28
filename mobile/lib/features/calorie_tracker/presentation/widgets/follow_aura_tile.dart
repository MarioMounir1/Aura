// Links to Aura's own social pages, plus the logos they use.

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';

class FollowAuraTile extends StatelessWidget {
  const FollowAuraTile({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.auraTheme;
    return Material(
      color: t.card,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _row(
            context,
            name: 'Instagram',
            handle: '@aura_ai_coach',
            url: 'https://www.instagram.com/aura_ai_coach/',
            logo: InstagramLogoPainter(color: t.primary),
          ),
          Divider(height: 1, indent: 16, endIndent: 16, color: t.border),
          _row(
            context,
            name: 'TikTok',
            handle: '@aura_fitness30',
            url: 'https://www.tiktok.com/@aura_fitness30',
            logo: TikTokLogoPainter(color: t.primary),
          ),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context, {
    required String name,
    required String handle,
    required String url,
    required CustomPainter logo,
  }) {
    final t = context.auraTheme;
    return ListTile(
      onTap: () => _open(context, name, url),
      leading: CustomPaint(size: const Size.square(24), painter: logo),
      title: Text(name,
          style: AppType.bodyStrong.copyWith(color: t.textPrimary)),
      subtitle: Text(handle,
          textDirection: TextDirection.ltr,
          style: AppType.caption.copyWith(color: t.textSecondary)),
      trailing: Icon(Icons.chevron_right_rounded, color: t.textSecondary),
    );
  }

  /// Opens the page in its own app when installed, otherwise in the browser.
  Future<void> _open(BuildContext context, String name, String url) async {
    var opened = false;
    try {
      opened = await launchUrl(Uri.parse(url),
          mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('Could not open $url: $e');
    }
    if (opened || !context.mounted) return;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(isArabic ? 'تعذّر فتح $name' : "Couldn't open $name"),
    ));
  }
}

/// Authentic official vector Instagram camera logo
class InstagramLogoPainter extends CustomPainter {
  final Color color;
  const InstagramLogoPainter({this.color = Colors.white});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24.0, size.height / 24.0);

    final strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    final fillPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    // Outer rounded square
    final outerRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(3.0, 3.0, 18.0, 18.0),
      const Radius.circular(5.5),
    );
    canvas.drawRRect(outerRect, strokePaint);

    // Inner camera lens circle
    canvas.drawCircle(const Offset(12.0, 12.0), 4.5, strokePaint);

    // Top-right camera dot
    canvas.drawCircle(const Offset(16.8, 7.2), 1.25, fillPaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant InstagramLogoPainter oldDelegate) => oldDelegate.color != color;
}

/// TikTok's note logo, drawn on a 24 x 24 grid.
class TikTokLogoPainter extends CustomPainter {
  final Color color;
  const TikTokLogoPainter({required this.color});

  static final _note = Path()
    ..moveTo(12.525, 0.02)
    ..relativeCubicTo(1.31, -0.02, 2.61, -0.01, 3.91, -0.02)
    ..relativeCubicTo(0.08, 1.53, 0.63, 3.09, 1.75, 4.17)
    ..relativeCubicTo(1.12, 1.11, 2.7, 1.62, 4.24, 1.79)
    ..relativeLineTo(0, 4.03)
    ..relativeCubicTo(-1.44, -0.05, -2.89, -0.35, -4.2, -0.97)
    ..relativeCubicTo(-0.57, -0.26, -1.1, -0.59, -1.62, -0.93)
    ..relativeCubicTo(-0.01, 2.92, 0.01, 5.84, -0.02, 8.75)
    ..relativeCubicTo(-0.08, 1.4, -0.54, 2.79, -1.35, 3.94)
    ..relativeCubicTo(-1.31, 1.92, -3.58, 3.17, -5.91, 3.21)
    ..relativeCubicTo(-1.43, 0.08, -2.86, -0.31, -4.08, -1.03)
    ..relativeCubicTo(-2.02, -1.19, -3.44, -3.37, -3.65, -5.71)
    ..relativeCubicTo(-0.02, -0.5, -0.03, -1.0, -0.01, -1.49)
    ..relativeCubicTo(0.18, -1.9, 1.12, -3.72, 2.58, -4.96)
    ..relativeCubicTo(1.66, -1.44, 3.98, -2.13, 6.15, -1.72)
    ..relativeCubicTo(0.02, 1.48, -0.04, 2.96, -0.04, 4.44)
    ..relativeCubicTo(-0.99, -0.32, -2.15, -0.23, -3.02, 0.37)
    ..relativeCubicTo(-0.63, 0.41, -1.11, 1.04, -1.36, 1.75)
    ..relativeCubicTo(-0.21, 0.51, -0.15, 1.07, -0.14, 1.61)
    ..relativeCubicTo(0.24, 1.64, 1.82, 3.02, 3.5, 2.87)
    ..relativeCubicTo(1.12, -0.01, 2.19, -0.66, 2.77, -1.61)
    ..relativeCubicTo(0.19, -0.33, 0.4, -0.67, 0.41, -1.06)
    ..relativeCubicTo(0.1, -1.79, 0.06, -3.57, 0.07, -5.36)
    ..relativeCubicTo(0.01, -4.03, -0.01, -8.05, 0.02, -12.07)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    canvas.drawPath(_note, Paint()..color = color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant TikTokLogoPainter oldDelegate) =>
      oldDelegate.color != color;
}
