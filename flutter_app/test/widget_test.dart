import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:explorons_mali/core/studio.dart';
import 'package:explorons_mali/ui/workspace.dart';
import 'package:explorons_mali/engine/native_video.dart';

void main() {
  test('Scene reorder and deletion keep narration and settings aligned', () {
    final s = Studio();
    s.project.addAll({
      'script': 'Première.\n\nDeuxième.',
      'images': ['a.jpg', 'b.jpg'],
      'scene_settings': [
        {'style': styles[0], 'duration': 3},
        {'style': styles[1], 'duration': 7},
      ],
      'image_credits': [
        {'title': 'a'},
        {'title': 'b'},
      ],
    });
    s.reorder(0, 2);
    expect(s.scenes, ['Deuxième.', 'Première.']);
    expect(s.images, ['b.jpg', 'a.jpg']);
    expect(s.sceneSetting(0)['duration'], 7);
    s.removeImage(0);
    expect(s.scenes, ['Première.']);
    expect(s.images, ['a.jpg']);
    s.dispose();
  });
  test('Scene creation preserves placeholders and caption chunks', () {
    final s = Studio();
    s.addScene('Un deux trois quatre. Cinq six.');
    expect(s.imageAt(0), '');
    expect(s.recordCount, 1);
    expect(s.captions, ['Un deux trois', 'quatre.', 'Cinq six.']);
    s.dispose();
  });
  test(
    'Image completeness counts empty slots and preserves scene positions',
    () async {
      final s = Studio();
      s.project['script'] = List.generate(
        10,
        (i) => 'Scène ${i + 1}.',
      ).join('\n\n');
      expect(s.missingImageIndices, List.generate(10, (i) => i));
      s.project['images'] = ['one.jpg', '', 'three.jpg'];
      expect(s.missingImageIndices, [1, 3, 4, 5, 6, 7, 8, 9]);
      expect(s.illustratedSceneCount, 2);
      await s.render();
      expect(s.status, contains('2, 4, 5, 6, 7, 8, 9, 10'));
      expect(s.status, isNot('Action interrompue.'));
      s.project['images'] = List.generate(10, (i) => 'image-$i.jpg');
      expect(s.missingImageIndices, isEmpty);
      expect(s.illustratedSceneCount, 10);
      s.dispose();
    },
  );
  test('Caption timing and rotated phone video dimensions remain correct', () {
    final counts = captionFrameCounts(['Un récit', 'du Mali'], 2.1);
    expect(counts.fold(0, (a, b) => a + b), 63);
    expect(counts.every((n) => n > 0), true);
    expect(
      NativeVideo.displayDimensions({
        'width': 1920,
        'height': 1080,
        'side_data_list': [
          {'rotation': 90},
        ],
      }),
      (1080, 1920),
    );
    expect(NativeVideo.displayDimensions({'width': 1080, 'height': 1920}), (
      1080,
      1920,
    ));
  });
  testWidgets('Scene list supports incomplete records on a small screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final s = Studio()..ready = true;
    s.project.addAll({
      'script': 'Première scène.\n\nDeuxième scène.',
      'images': ['', ''],
    });
    await tester.pumpWidget(MaterialApp(home: Workspace(studio: s)));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(find.text('Retirer la sélection (1)'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    s.dispose();
  });
  for (final size in [
    const Size(390, 844),
    const Size(1440, 1000),
    const Size(320, 640),
  ]) {
    testWidgets('Workspace lays out without overflow at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final s = Studio()..ready = true;
      await tester.pumpWidget(MaterialApp(home: Workspace(studio: s)));
      await tester.pumpAndSettle();
      expect(find.text('Le Mali mérite d’être raconté.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final transform = find
          .text(size.width >= 1000 ? 'Transformer' : 'Transformer')
          .first;
      await tester.tap(transform);
      await tester.pumpAndSettle();
      expect(find.text('Importe, compare, choisis.'), findsOneWidget);
      expect(find.text('Importer une vidéo'), findsOneWidget);
      expect(find.text('Profil automatique'), findsNothing);
      expect(find.text('Montage & cadrage'), findsNothing);
      s.variants = [
        for (final v in videoVariants)
          {
            'id': v.id,
            'name': v.name,
            'description': v.description,
            'poster': '',
            'preview_file': 'preview.mp4',
            'duration': 12.0,
            'preview_duration': 8.0,
          },
      ];
      s.selectedVariant = 'ramp';
      s.changed(persist: false);
      await tester.pumpAndSettle();
      expect(find.text('Voir'), findsNWidgets(10));
      expect(find.text('Exporter cette version'), findsOneWidget);
      expect(tester.takeException(), isNull);

      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Réglages').first);
      await tester.pumpAndSettle();
      expect(find.text('Un studio, tous tes écrans.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      s.dispose();
    });
  }
}
