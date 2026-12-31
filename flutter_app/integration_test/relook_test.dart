import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:explorons_mali/core/studio.dart';
import 'package:explorons_mali/engine/native_video.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'One action restyles a moving video and preserves sound and duration',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Text('Transformation…'))),
      );
      await tester.runAsync(() async {
        final root = await getTemporaryDirectory();
        await root.create(recursive: true);
        final temp = await root.createTemp('mali_relook_');
        final studio = Studio()..storage = temp;
        try {
          final native = NativeVideo((_, _) {});
          final source = '${temp.path}/source.mp4';
          await native.run([
            '-f',
            'lavfi',
            '-i',
            'testsrc2=s=640x360:r=30',
            '-f',
            'lavfi',
            '-i',
            'sine=frequency=440:sample_rate=24000',
            '-t',
            '4',
            ...await native.encoding(),
            '-c:a',
            'aac',
            source,
          ]);
          final name = await studio.engine.importBytes(
            await File(source).readAsBytes(),
            'source.mp4',
            video: true,
          );
          studio.transform.addAll({
            'source': name,
            'source_duration': 4.0,
            'speed': 2.0,
            'start': 1.0,
            'target_duration': 1,
          });
          await studio.transformAutomatically(pickVideo: false);
          expect(studio.error, isEmpty);
          expect(studio.videoPreview, isNotEmpty);
          final info = await native.probe(studio.mediaPath(studio.output));
          expect(info['width'], 1080);
          expect(info['height'], 1920);
          expect(info['audio'], true);
          expect(info['duration'], closeTo(4, .12));
          expect(info['video_duration'], closeTo(4, .08));
          expect(studio.transform['speed'], 1.0);
          expect(studio.transform['target_duration'], isNull);
          await File(
            studio.mediaPath(studio.output),
          ).copy('${root.path}/mali_relook_showcase.mp4');
          await File(
            studio.mediaPath(studio.videoPreview),
          ).copy('${root.path}/mali_relook_preview.png');
        } finally {
          studio.dispose();
          await temp.delete(recursive: true);
        }
      });
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
