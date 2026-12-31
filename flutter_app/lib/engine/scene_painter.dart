import 'dart:io';
import 'package:flutter/services.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

const sceneStyles = [
  'Or & forêt',
  'Sable & nuit',
  'Bleu documentaire',
  'Rouge reportage',
  'Minimal lumineux',
];

class ScenePainter {
  static (Color, Color, Color) palette(String style) => switch (style) {
    'Sable & nuit' => (
      const Color(0xEB1F1C18),
      const Color(0xFFFFAE5C),
      const Color(0xFFFFFAEE),
    ),
    'Bleu documentaire' => (
      const Color(0xEB09223E),
      const Color(0xFF69D2E7),
      Colors.white,
    ),
    'Rouge reportage' => (
      const Color(0xEB371116),
      const Color(0xFFFF7066),
      Colors.white,
    ),
    'Minimal lumineux' => (
      const Color(0xEBF5F0DC),
      const Color(0xFF14553E),
      const Color(0xFF18221E),
    ),
    _ => (const Color(0xEB0C231B), const Color(0xFFF6CA69), Colors.white),
  };
  static void text(
    Canvas canvas,
    String text,
    Offset offset,
    double size,
    Color color,
    double width, {
    int? maxLines,
    bool bold = true,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: 'MaliDisplay',
          fontSize: size,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
          color: color,
          height: 1.32,
          shadows: const [
            Shadow(
              color: Color(0x88000000),
              blurRadius: 3,
              offset: Offset(1, 2),
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: maxLines,
      ellipsis: maxLines == null ? null : '…',
    )..layout(maxWidth: width);
    painter.paint(canvas, offset);
    painter.dispose();
  }

  static Future<ui.Image> decode(String path) async {
    final codec = await ui.instantiateImageCodec(
      await File(path).readAsBytes(),
      targetWidth: 1600,
      allowUpscaling: false,
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  static Future<void> scene(
    String imagePath,
    String subtitle,
    String? title,
    String style,
    String output, {
    bool classic = false,
    bool modern = false,
    bool overlayOnly = false,
    int? activeWord,
    int sceneIndex = 0,
    int sceneCount = 1,
    double timelineProgress = 0,
    int width = 1080,
    int height = 1920,
  }) async {
    if (modern && !classic) {
      return modernScene(
        imagePath,
        subtitle,
        title,
        style,
        output,
        width: width,
        height: height,
        overlayOnly: overlayOnly,
        activeWord: activeWord,
        sceneIndex: sceneIndex,
        sceneCount: sceneCount,
        timelineProgress: timelineProgress,
      );
    }
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final (dark, accent, foreground) = palette(style);
    final image = await decode(imagePath);
    final src = Size(image.width.toDouble(), image.height.toDouble());
    final fitted = applyBoxFit(BoxFit.cover, src, const Size(1080, 1920));
    canvas.drawImageRect(
      image,
      Alignment.center.inscribe(fitted.source, Offset.zero & src),
      const Rect.fromLTWH(0, 0, 1080, 1920),
      Paint()..filterQuality = FilterQuality.high,
    );
    canvas.drawRect(
      const Rect.fromLTWH(0, 1200, 1080, 720),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Color(0x99000000)],
        ).createShader(const Rect.fromLTWH(0, 1200, 1080, 720)),
    );
    if (!classic) {
      final wm = RRect.fromRectAndRadius(
        const Rect.fromLTWH(725, 55, 310, 64),
        const Radius.circular(18),
      );
      canvas.drawRRect(wm, Paint()..color = dark);
      canvas.drawRRect(
        wm,
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      text(
        canvas,
        '@ExploronsMali',
        const Offset(742, 68),
        29,
        foreground,
        280,
      );
    }
    if (title != null && title.trim().isNotEmpty) {
      final box = RRect.fromRectAndRadius(
        const Rect.fromLTWH(48, 190, 984, 320),
        const Radius.circular(30),
      );
      canvas.drawRRect(box, Paint()..color = dark);
      canvas.drawRRect(
        box,
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
      text(canvas, title, const Offset(88, 230), 58, accent, 900, maxLines: 3);
    }
    final Rect rect = switch (style) {
      'Sable & nuit' => const Rect.fromLTRB(42, 1370, 850, 1855),
      'Bleu documentaire' => const Rect.fromLTRB(45, 1330, 1035, 1790),
      'Rouge reportage' => const Rect.fromLTRB(0, 1450, 1080, 1920),
      'Minimal lumineux' => const Rect.fromLTRB(55, 1450, 1025, 1860),
      _ => const Rect.fromLTRB(45, 1430, 1035, 1865),
    };
    final box = RRect.fromRectAndRadius(
      rect,
      Radius.circular(style == 'Rouge reportage' ? 0 : 28),
    );
    canvas.drawRRect(box, Paint()..color = dark);
    canvas.drawRRect(
      box,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    text(
      canvas,
      'EXPLORONS LE MALI',
      Offset(rect.left + 38, rect.top + 35),
      27,
      accent,
      rect.width - 76,
    );
    text(
      canvas,
      subtitle,
      Offset(rect.left + 38, rect.top + 98),
      43,
      foreground,
      rect.width - 76,
      maxLines: 5,
    );
    final picture = recorder.endRecording();
    final full = await picture.toImage(1080, 1920);
    picture.dispose();
    image.dispose();
    ui.Image result = full;
    if (width != 1080 || height != 1920) {
      final r = ui.PictureRecorder();
      Canvas(r).drawImageRect(
        full,
        const Rect.fromLTWH(0, 0, 1080, 1920),
        Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        Paint()..filterQuality = FilterQuality.high,
      );
      final p = r.endRecording();
      result = await p.toImage(width, height);
      p.dispose();
      full.dispose();
    }
    try {
      final data = await result.toByteData(format: ui.ImageByteFormat.png);
      await File(output).writeAsBytes(data!.buffer.asUint8List());
    } finally {
      result.dispose();
    }
  }

  static Future<void> overlay(
    String value,
    int width,
    int height,
    String position,
    String output, {
    Size? frame,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final size = math.max(28.0, width * .055);
    final painter = TextPainter(
      text: TextSpan(
        text: value,
        style: TextStyle(
          fontFamily: 'MaliDisplay',
          fontSize: size,
          fontWeight: FontWeight.w700,
          height: 1.35,
          color: Colors.white,
          shadows: const [
            Shadow(color: Colors.black, blurRadius: 5, offset: Offset(2, 3)),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout(maxWidth: width * .88);
    final y = switch (position) {
      'Haut' => height * .1,
      'Centre' => (height - painter.height) / 2,
      _ => height * .78 - painter.height / 2,
    };
    painter.paint(
      canvas,
      Offset(
        (width - painter.width) / 2,
        y.clamp(0, math.max(0, height - painter.height)).toDouble(),
      ),
    );
    painter.dispose();
    if (frame != null) {
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(width / 2, height / 2),
          width: frame.width + 4,
          height: frame.height + 4,
        ),
        Paint()
          ..color = const Color(0xB3F0C56D)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
    final icon = await logo();
    final margin = width * .045;
    final iconWidth = width * .13;
    canvas.saveLayer(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = Colors.white.withValues(alpha: .86),
    );
    drawLogo(
      canvas,
      icon,
      Rect.fromLTWH(
        width - margin - iconWidth,
        margin,
        iconWidth,
        iconWidth * 1.2,
      ),
    );
    canvas.restore();
    icon.dispose();
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    picture.dispose();
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(output).writeAsBytes(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  }

  static Future<void> savePicture(
    ui.Picture picture,
    String output,
    int width,
    int height,
  ) async {
    final full = await picture.toImage(1080, 1920);
    picture.dispose();
    ui.Image result = full;
    if (width != 1080 || height != 1920) {
      final r = ui.PictureRecorder();
      Canvas(r).drawImageRect(
        full,
        const Rect.fromLTWH(0, 0, 1080, 1920),
        Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        Paint()..filterQuality = FilterQuality.high,
      );
      final p = r.endRecording();
      result = await p.toImage(width, height);
      p.dispose();
      full.dispose();
    }
    try {
      final data = await result.toByteData(format: ui.ImageByteFormat.png);
      await File(output).writeAsBytes(data!.buffer.asUint8List());
    } finally {
      result.dispose();
    }
  }

  static Future<ui.Image> logo() async {
    final bytes = await rootBundle.load('assets/logo_video.png');
    final codec = await ui.instantiateImageCodec(bytes.buffer.asUint8List());
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  static void drawLogo(Canvas canvas, ui.Image image, Rect destination) {
    final fitted = applyBoxFit(
      BoxFit.contain,
      Size(image.width.toDouble(), image.height.toDouble()),
      destination.size,
    );
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Alignment.center.inscribe(fitted.destination, destination),
      Paint()..filterQuality = FilterQuality.high,
    );
  }

  static void label(
    Canvas canvas,
    String value,
    Offset offset,
    double size,
    Color color, {
    double width = 920,
    double spacing = 2,
    bool centered = false,
  }) {
    final p = TextPainter(
      text: TextSpan(
        text: value,
        style: TextStyle(
          fontFamily: 'MaliDisplay',
          fontSize: size,
          fontWeight: FontWeight.w700,
          letterSpacing: spacing,
          height: 1.2,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: centered ? TextAlign.center : TextAlign.left,
    )..layout(minWidth: centered ? width : 0, maxWidth: width);
    p.paint(canvas, offset);
    p.dispose();
  }

  static Future<void> background(String source, String output) async {
    final image = await decode(source);
    final r = ui.PictureRecorder();
    final c = Canvas(r);
    final src = Size(image.width.toDouble(), image.height.toDouble());
    final fit = applyBoxFit(BoxFit.cover, src, const Size(1080, 1920));
    c.drawImageRect(
      image,
      Alignment.center.inscribe(fit.source, Offset.zero & src),
      const Rect.fromLTWH(0, 0, 1080, 1920),
      Paint()..filterQuality = FilterQuality.high,
    );
    await savePicture(r.endRecording(), output, 1080, 1920);
    image.dispose();
  }

  static Future<void> modernScene(
    String source,
    String subtitle,
    String? title,
    String style,
    String output, {
    int width = 1080,
    int height = 1920,
    bool overlayOnly = false,
    int? activeWord,
    int sceneIndex = 0,
    int sceneCount = 1,
    double timelineProgress = 0,
  }) async {
    final r = ui.PictureRecorder();
    final canvas = Canvas(r);
    final (dark, accent, foreground) = palette(style);
    ui.Image? image;
    if (!overlayOnly) {
      image = await decode(source);
      final src = Size(image.width.toDouble(), image.height.toDouble());
      final fit = applyBoxFit(BoxFit.cover, src, const Size(1080, 1920));
      canvas.drawImageRect(
        image,
        Alignment.center.inscribe(fit.source, Offset.zero & src),
        const Rect.fromLTWH(0, 0, 1080, 1920),
        Paint()..filterQuality = FilterQuality.high,
      );
    }
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 1080, 1920),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0x6810211B),
            Color(0x0010211B),
            Color(0x0010211B),
            Color(0x7010211B),
          ],
          stops: [0, .22, .74, 1],
        ).createShader(const Rect.fromLTWH(0, 0, 1080, 1920)),
    );
    final icon = await logo();
    drawLogo(canvas, icon, const Rect.fromLTWH(64, 112, 108, 130));
    label(
      canvas,
      'EXPLORONS',
      const Offset(198, 122),
      27,
      Colors.white,
      spacing: 3.6,
      width: 540,
    );
    label(
      canvas,
      'LE MALI',
      const Offset(194, 156),
      49,
      accent,
      spacing: 1.2,
      width: 580,
    );
    label(
      canvas,
      'DÉCOUVRIR • COMPRENDRE • PARTAGER',
      const Offset(198, 218),
      16,
      Colors.white.withValues(alpha: .75),
      spacing: 1.5,
      width: 630,
    );
    if (title != null && title.trim().isNotEmpty) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(68, 345, 72, 6),
          const Radius.circular(3),
        ),
        Paint()..color = accent,
      );
      label(canvas, 'LE RÉCIT', const Offset(68, 375), 21, accent, spacing: 4);
      final painter = TextPainter(
        text: TextSpan(
          text: title,
          style: TextStyle(
            fontFamily: 'MaliDisplay',
            fontSize: title.length > 46 ? 65 : 78,
            fontWeight: FontWeight.w800,
            color: Colors.white,
            height: 1.06,
            letterSpacing: -1.5,
            shadows: const [
              Shadow(
                color: Color(0x88000000),
                blurRadius: 14,
                offset: Offset(0, 4),
              ),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 4,
        ellipsis: '…',
      )..layout(maxWidth: 914);
      painter.paint(canvas, const Offset(64, 420));
      painter.dispose();
    }
    if (subtitle.trim().isNotEmpty) {
      final words = subtitle.trim().isEmpty
          ? <String>[]
          : subtitle.trim().split(RegExp(r'\s+'));
      final caption = TextPainter(
        text: TextSpan(
          children: [
            for (var i = 0; i < words.length; i++)
              TextSpan(
                text:
                    '${words[i].toUpperCase()}${i == words.length - 1 ? '' : ' '}',
                style: TextStyle(
                  color: i == (activeWord ?? words.length - 1)
                      ? accent
                      : foreground,
                ),
              ),
          ],
          style: const TextStyle(
            fontFamily: 'MaliDisplay',
            fontVariations: [ui.FontVariation('wght', 800)],
            fontSize: 68,
            fontWeight: FontWeight.w800,
            height: 1.1,
            letterSpacing: -.7,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 784);
      final h = caption.height + 92, top = 1640 - h;
      final card = RRect.fromRectAndRadius(
        Rect.fromLTWH(64, top, 876, h),
        const Radius.circular(28),
      );
      canvas.drawShadow(
        Path()..addRRect(card),
        Colors.black.withValues(alpha: .5),
        22,
        false,
      );
      canvas.drawRRect(card, Paint()..color = dark.withValues(alpha: .84));
      canvas.drawRRect(
        card,
        Paint()
          ..color = accent.withValues(alpha: .45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(64, top + 25, 6, h - 50),
          const Radius.circular(3),
        ),
        Paint()..color = accent,
      );
      caption.paint(canvas, Offset(108, top + 43));
      caption.dispose();
    }
    label(
      canvas,
      '@ExploronsMali',
      const Offset(68, 1730),
      27,
      Colors.white,
      spacing: .3,
    );
    label(
      canvas,
      'LES HISTOIRES QUI NOUS RASSEMBLENT',
      const Offset(68, 1780),
      15,
      Colors.white.withValues(alpha: .6),
      spacing: 2.1,
    );
    await savePicture(r.endRecording(), output, width, height);
    image?.dispose();
    icon.dispose();
  }

  static Future<void> outro(
    String message,
    String output, {
    String? seriesTitle,
    int width = 1080,
    int height = 1920,
  }) async {
    final r = ui.PictureRecorder();
    final c = Canvas(r);
    const accent = Color(0xFFF0C56D);
    c.drawRect(
      const Rect.fromLTWH(0, 0, 1080, 1920),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF264E3B), Color(0xFF10291F), Color(0xFF091D17)],
        ).createShader(const Rect.fromLTWH(0, 0, 1080, 1920)),
    );
    for (var i = 0; i < 8; i++) {
      c.drawCircle(
        Offset(1030, 180 + i * 40.0),
        360 + i * 22.0,
        Paint()
          ..color = accent.withValues(alpha: .04)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(64, 70, 952, 5),
        const Radius.circular(3),
      ),
      Paint()..color = accent,
    );
    final icon = await logo();
    drawLogo(c, icon, const Rect.fromLTWH(402, 286, 276, 336));
    label(
      c,
      'EXPLORONS LE MALI',
      const Offset(64, 715),
      34,
      accent,
      spacing: 5,
      width: 952,
      centered: true,
    );
    text(
      c,
      seriesTitle ?? 'Chaque lieu a\nune histoire.',
      const Offset(112, 810),
      96,
      Colors.white,
      900,
      maxLines: 3,
    );
    label(
      c,
      seriesTitle == null
          ? 'ET LA PROCHAINE EST AVEC TOI.'
          : 'MALI : AUX ORIGINES D’UNE NATION',
      const Offset(118, 1090),
      21,
      Colors.white.withValues(alpha: .65),
      spacing: 3,
      width: 880,
    );
    final card = RRect.fromRectAndRadius(
      const Rect.fromLTWH(108, 1324, 864, 238),
      const Radius.circular(32),
    );
    c.drawRRect(card, Paint()..color = Colors.white.withValues(alpha: .05));
    c.drawRRect(
      card,
      Paint()
        ..color = accent.withValues(alpha: .45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    text(
      c,
      message.trim().isEmpty
          ? 'Suis-nous pour la prochaine découverte.'
          : message,
      const Offset(150, 1360),
      40,
      Colors.white,
      780,
      maxLines: 3,
    );
    label(
      c,
      '@ExploronsMali',
      const Offset(64, 1640),
      36,
      accent,
      spacing: 1,
      width: 952,
      centered: true,
    );
    label(
      c,
      'DÉCOUVRIR • COMPRENDRE • PARTAGER',
      const Offset(64, 1760),
      19,
      Colors.white.withValues(alpha: .5),
      spacing: 2,
      width: 952,
      centered: true,
    );
    await savePicture(r.endRecording(), output, width, height);
    icon.dispose();
  }

  static Future<void> editorialCard(String output) async {
    final r = ui.PictureRecorder();
    final canvas = Canvas(r);
    canvas.drawColor(const Color(0xFF17372D), BlendMode.src);
    canvas.drawCircle(
      const Offset(970, 400),
      440,
      Paint()..color = const Color(0xFF23523E),
    );
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 1080, 18),
      Paint()..color = const Color(0xFFE6BE55),
    );
    final p = r.endRecording();
    final image = await p.toImage(1080, 1920);
    p.dispose();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await File(output).writeAsBytes(data!.buffer.asUint8List());
  }
}
