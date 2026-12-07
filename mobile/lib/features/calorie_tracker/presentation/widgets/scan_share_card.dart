// lib/features/calorie_tracker/presentation/widgets/scan_share_card.dart
//
// Renders a clean 1080x1350 (4:5, Instagram-friendly) PNG of a scan result —
// food photo, calories, macros and the Aura name — and opens the system
// share sheet. Drawn directly on a canvas so it doesn't depend on the
// on-screen layout.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class ScanShareData {
  const ScanShareData({
    required this.foodName,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fats,
    this.photo,
  });

  final String foodName;
  final int calories;
  final int protein;
  final int carbs;
  final int fats;
  final File? photo;
}

class ScanShareCard {
  ScanShareCard._();

  static const double _w = 1080;
  static const double _h = 1350;
  static const _green = Color(0xFF235A42);
  static const _mint = Color(0xFFEAF5EE);
  static const _ink = Color(0xFF1C2B1E);
  static const _muted = Color(0xFF5A6E5D);

  /// Builds the PNG bytes for [data].
  static Future<List<int>> render(ScanShareData data) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, _w, _h));

    // Background
    canvas.drawRect(const Rect.fromLTWH(0, 0, _w, _h), Paint()..color = const Color(0xFFF6F8F5));

    // Photo (top 60%, cover-fit, rounded)
    const photoRect = Rect.fromLTWH(60, 60, _w - 120, 760);
    final rrect = RRect.fromRectAndRadius(photoRect, const Radius.circular(48));
    canvas.save();
    canvas.clipRRect(rrect);
    final photo = await _decode(data.photo);
    if (photo != null) {
      paintImage(canvas: canvas, rect: photoRect, image: photo, fit: BoxFit.cover);
    } else {
      canvas.drawRect(photoRect, Paint()..color = _mint);
      _text(canvas, '🍽️', photoRect.center - const Offset(80, 90), 150);
    }
    canvas.restore();

    // Aura badge on the photo
    final badge = RRect.fromRectAndRadius(const Rect.fromLTWH(96, 96, 210, 72), const Radius.circular(36));
    canvas.drawRRect(badge, Paint()..color = Colors.white.withValues(alpha: 0.92));
    _text(canvas, 'Aura', const Offset(140, 106), 40, color: _green, weight: FontWeight.w800);

    // Food name
    _text(canvas, data.foodName, const Offset(60, 860), 58,
        color: _ink, weight: FontWeight.w800, maxWidth: _w - 120, maxLines: 2);

    // Calories
    _text(canvas, '${data.calories}', const Offset(60, 1010), 110, color: _green, weight: FontWeight.w900);
    final calWidth = _measure('${data.calories}', 110, FontWeight.w900);
    _text(canvas, 'kcal', Offset(60 + calWidth + 16, 1062), 44, color: _muted, weight: FontWeight.w600);

    // Macro pills
    final macros = [
      ('Protein', '${data.protein}g'),
      ('Carbs', '${data.carbs}g'),
      ('Fat', '${data.fats}g'),
    ];
    const pillW = (_w - 120 - 2 * 24) / 3;
    for (var i = 0; i < macros.length; i++) {
      final left = 60 + i * (pillW + 24);
      final r = RRect.fromRectAndRadius(Rect.fromLTWH(left, 1160, pillW, 120), const Radius.circular(28));
      canvas.drawRRect(r, Paint()..color = _mint);
      _text(canvas, macros[i].$2, Offset(left + 28, 1176), 46, color: _ink, weight: FontWeight.w800);
      _text(canvas, macros[i].$1, Offset(left + 28, 1232), 28, color: _muted, weight: FontWeight.w600);
    }

    // Footer
    _text(canvas, 'Scanned with Aura · AI calorie tracker', const Offset(60, 1300), 26, color: _muted);

    final picture = recorder.endRecording();
    final image = await picture.toImage(_w.toInt(), _h.toInt());
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  }

  /// Renders the card and opens the share sheet. [origin] is needed on iPad.
  static Future<void> share(ScanShareData data, {Rect? origin}) async {
    final png = await render(data);
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/aura_scan_${DateTime.now().millisecondsSinceEpoch}.png');
    await file.writeAsBytes(png, flush: true);
    await SharePlus.instance.share(ShareParams(
      files: [XFile(file.path, mimeType: 'image/png')],
      text: '${data.foodName}: ${data.calories} kcal · P ${data.protein}g · C ${data.carbs}g · F ${data.fats}g, scanned with Aura',
      sharePositionOrigin: origin,
    ));
  }

  static Future<ui.Image?> _decode(File? f) async {
    if (f == null || !await f.exists()) return null;
    try {
      final codec = await ui.instantiateImageCodec(await f.readAsBytes(), targetWidth: 1080);
      return (await codec.getNextFrame()).image;
    } catch (_) {
      return null;
    }
  }

  static TextPainter _painter(String text, double size, FontWeight weight, Color color, {int? maxLines}) {
    return TextPainter(
      text: TextSpan(text: text, style: TextStyle(fontSize: size, fontWeight: weight, color: color, height: 1.15)),
      textDirection: TextDirection.ltr,
      maxLines: maxLines,
      ellipsis: maxLines != null ? '…' : null,
    );
  }

  static double _measure(String text, double size, FontWeight weight) =>
      (_painter(text, size, weight, _ink)..layout()).width;

  static void _text(
    Canvas canvas,
    String text,
    Offset at,
    double size, {
    Color color = _ink,
    FontWeight weight = FontWeight.w500,
    double maxWidth = _w,
    int? maxLines,
  }) {
    final tp = _painter(text, size, weight, color, maxLines: maxLines)..layout(maxWidth: maxWidth);
    tp.paint(canvas, at);
  }
}
