import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:explorons_mali/engine/scene_painter.dart';

void main() {
  testWidgets('Watermark stays transparent outside the original logo', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final temp = await Directory.systemTemp.createTemp(
        'mali_transparent_logo_',
      );
      try {
        final path = '${temp.path}/overlay.png';
        await ScenePainter.overlay('', 200, 360, 'Bas', path);
        final image = await ScenePainter.decode(path);
        try {
          final pixels = (await image.toByteData())!.buffer.asUint8List();
          // The former white card covered this point, outside the logo artwork.
          expect(pixels[(12 * 200 + 169) * 4 + 3], lessThan(30));
          expect(pixels[(30 * 200 + 180) * 4 + 3], greaterThan(180));
        } finally {
          image.dispose();
        }
      } finally {
        await temp.delete(recursive: true);
      }
    });
  });
  testWidgets('Export artwork never exposes editing scene counters', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final temp = await Directory.systemTemp.createTemp('mali_clean_artwork_');
      try {
        final first = '${temp.path}/first.png';
        final second = '${temp.path}/second.png';
        await ScenePainter.scene(
          'assets/cover.jpg',
          'Le Mali',
          null,
          'Or & forêt',
          first,
          modern: true,
          width: 108,
          height: 192,
          sceneIndex: 0,
          sceneCount: 10,
          timelineProgress: .1,
        );
        await ScenePainter.scene(
          'assets/cover.jpg',
          'Le Mali',
          null,
          'Or & forêt',
          second,
          modern: true,
          width: 108,
          height: 192,
          sceneIndex: 9,
          sceneCount: 10,
          timelineProgress: 1,
        );
        expect(
          await File(first).readAsBytes(),
          await File(second).readAsBytes(),
        );
      } finally {
        await temp.delete(recursive: true);
      }
    });
  });
  testWidgets(
    'Render branded video artwork for visual review',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.runAsync(() async {
        final loader = FontLoader('MaliDisplay');
        loader.addFont(rootBundle.load('assets/fonts/Manrope.ttf'));
        await loader.load();
        await ScenePainter.scene(
          'assets/cover.jpg',
          'Des histoires incroyables.',
          'Le Mali comme tu ne l’as jamais vu',
          'Or & forêt',
          'docs/video_modern_scene.png',
          modern: true,
          sceneIndex: 0,
          sceneCount: 4,
          timelineProgress: .15,
        );
        await ScenePainter.outro(
          'Suis-nous pour la prochaine découverte.',
          'docs/video_modern_outro.png',
        );
        expect(
          await File('docs/video_modern_scene.png').length(),
          greaterThan(10000),
        );
      });
    },
    skip: !const bool.fromEnvironment('GENERATE_ARTWORK'),
  );
}
