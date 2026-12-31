import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:explorons_mali/core/studio.dart';
import 'package:explorons_mali/engine/native_video.dart';

class NoNetwork extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      throw StateError('Network forbidden: creation must run on the device.');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Create, preview, save and transform a video with fixture or live narration',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(child: Text('Vérification du studio autonome…')),
          ),
        ),
      );
      await tester.runAsync(() async {
        final root = await getTemporaryDirectory();
        await root.create(recursive: true);
        final temp = await root.createTemp('mali_autonomous_');
        const liveVoice = bool.fromEnvironment('ONLINE_VOICE_TEST');
        final studio = Studio(
          synthesizeVoice: liveVoice
              ? null
              : (text, selected, output) async {
                  // The offline integration test uses a deterministic audio fixture.
                  // Real provider narration is exercised with ONLINE_VOICE_TEST.
                  await NativeVideo((_, _) {}).run([
                    '-f',
                    'lavfi',
                    '-i',
                    'sine=frequency=440:sample_rate=24000',
                    '-t',
                    '2',
                    '-c:a',
                    'pcm_s16le',
                    '-f',
                    'wav',
                    output,
                  ]);
                },
        )..storage = temp;
        final previous = HttpOverrides.current;
        if (!liveVoice) HttpOverrides.global = NoNetwork();
        try {
          final raw = await rootBundle.load('assets/cover.jpg');
          final imported = await studio.apiUpload(
            Uint8List.sublistView(raw),
            'photo.jpg',
          );
          studio.project.addAll({
            'title': 'Explorons le Mali',
            'script':
                'Bienvenue dans Explorons le Mali. Partons ensemble à la découverte de ses paysages, de son histoire et des traditions qui nous rassemblent.\n\nChaque lieu raconte une histoire.',
            'images': [imported['file'], imported['file']],
            'transition': 'Fondu enchaîné',
            'camera_motion': 'Coupes rythmées',
            'caption_rhythm': 'Punchy · 2 mots',
            'voice': voices.first,
            'automatic_mode': false,
            'scene_settings': [
              {'style': 'Or & forêt', 'duration': null},
            ],
          });
          await studio.previewOutro();
          expect(studio.error, isEmpty);
          expect(studio.outroPreview, isNotEmpty);
          await studio.previewScene(0);
          expect(studio.error, isEmpty);
          expect(studio.preview, isNotEmpty);
          expect(
            (await studio.request('/assets/${studio.preview}')).length,
            greaterThan(1000),
          );
          final portable = await studio.api('/project/export', studio.project);
          final restored = await studio.api('/project/import', portable);
          expect(restored['missing_images'], isEmpty);
          await studio.render();
          expect(studio.error, isEmpty);
          expect(studio.output, endsWith('.mp4'));
          await File(
            studio.mediaPath(studio.output),
          ).copy('${root.path}/mali_modern_showcase.mp4');
          final native = NativeVideo((message, fraction) {
            debugPrint(message);
          });
          final info = await native.probe(studio.mediaPath(studio.output));
          expect(info['width'], 1080);
          expect(info['height'], 1920);
          expect(info['duration'], greaterThan(.5));
          expect(
            info['video_duration'],
            closeTo(info['duration'] as double, .12),
          );
          expect(info['audio'], true);
          final fullOutput = studio.output;
          await studio.previewCreation(open: false);
          expect(studio.error, isEmpty);
          expect(studio.output, fullOutput);
          expect(studio.hasCurrentCreationPreview, true);
          final short = await native.probe(
            studio.mediaPath(studio.creationPreview),
          );
          expect(short['duration'], lessThanOrEqualTo(8.12));
          expect(
            short['video_duration'],
            closeTo(short['duration'] as double, .12),
          );
          expect(short['audio'], true);
          if (liveVoice) {
            expect(
              studio.previewTimingEstimated,
              false,
              reason:
                  'Provider word boundaries must align with the actual script.',
            );
          }
          studio.project['voice_rate'] = 10;
          expect(studio.hasCurrentCreationPreview, false);
          studio.project['voice_rate'] = 0;
          final sample = await studio.api('/voice-preview', {
            'voice': voices.first,
            'voice_rate': 10,
          });
          expect(
            await File(studio.mediaPath(sample['file'])).length(),
            greaterThan(1000),
          );

          studio.transform.addAll({
            'source': studio.output,
            'source_duration': info['duration'],
            'start': 0.0,
            'end': info['duration'],
            'format': 'Carré 1:1',
            'filter': 'Chaud',
            'text': 'Mali',
            'text_position': 'Centre',
            'preview_time': 0.0,
          });
          await studio.previewVideo();
          expect(studio.error, isEmpty);
          expect(studio.videoPreview, isNotEmpty);
          await studio.transformVideo();
          expect(studio.error, isEmpty);
          final transformed = await native.probe(
            studio.mediaPath(studio.output),
          );
          expect(transformed['width'], 1080);
          expect(transformed['height'], 1080);
          expect(transformed['audio'], true);
          final result = File('${root.path}/mali_autonomous_test_result.txt');
          await result.writeAsString(
            'PASS: local import, preview, portable project, fixture or live narration, H.264/AAC creation and transformation.',
          );
        } finally {
          HttpOverrides.global = previous;
          studio.dispose();
          await temp.delete(recursive: true);
        }
      });
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
