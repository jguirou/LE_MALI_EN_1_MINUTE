import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:explorons_mali/engine/native_video.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Narration cleaning preserves speech and removes rumble without clipping',
    (tester) async {
      await tester.runAsync(() async {
        final root = await getTemporaryDirectory();
        final temp = await root.createTemp('mali_audio_');
        try {
          final native = NativeVideo((_, _) {});
          final raw = '${temp.path}/clean.f32';
          await native.run([
            '-f',
            'lavfi',
            '-i',
            'aevalsrc=0.85*sin(2*PI*1000*t)+0.3*sin(2*PI*20*t):s=48000:d=3',
            '-af',
            NativeVideo.narrationFilter(3),
            '-t',
            '3',
            '-c:a',
            'pcm_f32le',
            '-f',
            'f32le',
            raw,
          ]);
          final bytes = ByteData.sublistView(await File(raw).readAsBytes());
          double peak = 0;
          double amplitude(double frequency) {
            double real = 0, imaginary = 0;
            // Exclude filter startup and boundary fades.
            const start = 48000, count = 48000;
            for (var i = 0; i < count; i++) {
              final value = bytes.getFloat32((start + i) * 4, Endian.little);
              final phase = 2 * math.pi * frequency * i / 48000;
              real += value * math.cos(phase);
              imaginary += value * math.sin(phase);
            }
            return 2 * math.sqrt(real * real + imaginary * imaginary) / count;
          }

          for (var i = 0; i < bytes.lengthInBytes; i += 4) {
            final sample = bytes.getFloat32(i, Endian.little);
            expect(sample.isFinite, true);
            peak = math.max(peak, sample.abs());
          }
          expect(peak, lessThanOrEqualTo(.891));
          expect(amplitude(20), lessThan(.03));
          expect(amplitude(1000), greaterThan(.5));
          final delivered = '${temp.path}/delivery.m4a';
          await native.run([
            '-f',
            'f32le',
            '-ar',
            '48000',
            '-ac',
            '1',
            '-i',
            raw,
            ...NativeVideo.narrationEncoding,
            delivered,
          ]);
          final info = await native.probe(delivered);
          expect(info['audio'], true);
          expect(info['duration'], closeTo(3, .1));
        } finally {
          await temp.delete(recursive: true);
        }
      });
    },
  );
}
