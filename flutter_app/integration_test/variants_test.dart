import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:explorons_mali/core/studio.dart';
import 'package:explorons_mali/engine/native_video.dart';

class NoNetwork extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      throw StateError('Variants must run offline.');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Ten playable previews, cached regeneration, selection and full export offline',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Text('Dix variantes…'))),
      );
      await tester.runAsync(() async {
        final root = await getTemporaryDirectory();
        await root.create(recursive: true);
        final temp = await root.createTemp('mali_variants_');
        final studio = Studio()..storage = temp;
        final previous = HttpOverrides.current;
        HttpOverrides.global = NoNetwork();
        try {
          final native = NativeVideo((_, _) {});
          final source = '${temp.path}/source.mp4';
          await native.run([
            '-f',
            'lavfi',
            '-i',
            'testsrc2=s=320x568:r=30',
            '-f',
            'lavfi',
            '-i',
            'sine=frequency=440:sample_rate=24000',
            '-t',
            '6',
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
          studio.transform.addAll({'source': name, 'source_duration': 6.0});
          studio.output = 'previous_export.mp4';
          await studio.prepareVideoVariants(pickVideo: false);
          expect(studio.error, isEmpty);
          expect(studio.variants.length, 10);
          expect(studio.output, 'previous_export.mp4');
          for (final entry in studio.variants) {
            final info = await native.probe(
              studio.mediaPath(entry['preview_file']),
            );
            expect(info['width'], 432, reason: entry['name']);
            expect(info['height'], 768);
            expect(info['audio'], true);
            expect(info['duration'], lessThanOrEqualTo(8.12));
            final plan = planVariant(entry['id'], 6);
            final expected = plan.preview().fold(0.0, (n, s) => n + s.duration);
            expect(
              info['video_duration'],
              closeTo(expected, .1),
              reason: entry['name'],
            );
            expect(
              await File(studio.mediaPath(entry['poster'])).length(),
              greaterThan(100),
            );
          }
          final before = studio.variants.map((v) => v['preview_file']).toList();
          await studio.prepareVideoVariants(pickVideo: false);
          expect(studio.error, isEmpty);
          expect(
            studio.variants.map((v) => v['preview_file']).toList(),
            before,
          );
          studio.chooseVariant('ramp');
          await studio.exportSelectedVariant();
          expect(studio.error, isEmpty);
          expect(studio.hasVariantExport, true);
          final full = await native.probe(studio.mediaPath(studio.output));
          expect(full['width'], 1080);
          expect(full['height'], 1920);
          expect(full['audio'], true);
          expect(
            full['video_duration'],
            closeTo(planVariant('ramp', 6).duration, .12),
          );
          studio.chooseVariant('freeze');
          expect(studio.hasVariantExport, false);
        } finally {
          HttpOverrides.global = previous;
          studio.dispose();
          await temp.delete(recursive: true);
        }
      });
    },
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
