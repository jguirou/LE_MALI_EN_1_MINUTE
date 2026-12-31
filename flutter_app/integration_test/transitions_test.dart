import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:explorons_mali/engine/editing.dart';
import 'package:explorons_mali/engine/native_video.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Native transitions preserve duration, audio and frame format',
    (tester) async {
      await tester.runAsync(() async {
        final root = await getTemporaryDirectory();
        await root.create(recursive: true);
        final temp = await root.createTemp('mali_transitions_');
        try {
          final native = NativeVideo((_, _) {});
          final encoder = await native.encoding();
          final clips = <String>[];
          for (final color in ['red', 'blue', 'green']) {
            final clip = '${temp.path}/$color.mp4';
            await native.run([
              '-f',
              'lavfi',
              '-i',
              'color=c=$color:s=320x568:r=30',
              '-f',
              'lavfi',
              '-i',
              'sine=frequency=440:sample_rate=24000',
              '-t',
              '1',
              ...encoder,
              '-c:a',
              'aac',
              '-ar',
              '24000',
              '-ac',
              '1',
              clip,
            ]);
            clips.add(clip);
          }
          for (final name in transitions) {
            final effect = transitionFilter(name);
            if (effect == null) continue;
            final output = '${temp.path}/$effect.mp4';
            await native.joinWithTransitions(
              clips,
              [1, 1, 1],
              effect,
              .3,
              output,
              temp,
              encoder,
            );
            final info = await native.probe(output);
            expect(info['duration'], closeTo(3, .12), reason: name);
            expect(info['video_duration'], closeTo(3, .08), reason: name);
            expect(info['width'], 320);
            expect(info['height'], 568);
            expect(info['audio'], true);
          }
        } finally {
          await temp.delete(recursive: true);
        }
      });
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
