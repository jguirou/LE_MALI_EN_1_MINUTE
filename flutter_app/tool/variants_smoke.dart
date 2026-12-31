// Device smoke-test entry point. The normal application never imports this file.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:explorons_mali/core/studio.dart';
import 'package:explorons_mali/engine/native_video.dart';
import 'package:explorons_mali/engine/variant_renderer.dart';

class NoNetwork extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      throw StateError('Unexpected network access.');
}

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final label = ValueNotifier(
    'Vérification des dix variantes sur cet appareil…',
  );
  runApp(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ValueListenableBuilder<String>(
              valueListenable: label,
              builder: (_, text, _) => Text(text),
            ),
          ),
        ),
      ),
    ),
  );
  final root = await getTemporaryDirectory();
  await root.create(recursive: true);
  final temp = await root.createTemp('mali_variants_device_');
  final studio = Studio()..storage = temp;
  studio.addListener(() {
    label.value = studio.status;
  });
  HttpOverrides.global = NoNetwork();
  var success = false;
  final report = File('${root.path}/mali_variants_smoke_result.json');
  await report.writeAsString(
    jsonEncode({'status': 'running', 'root': root.path}),
  );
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
      '12',
      ...await native.encoding(),
      '-c:a',
      'aac',
      source,
    ]);
    final sourceInfo = await native.probe(source);
    final d = (sourceInfo['duration'] as num).toDouble();
    final name = await studio.engine.importBytes(
      await File(source).readAsBytes(),
      'test.mp4',
      video: true,
    );
    studio.transform.addAll({'source': name, 'source_duration': d});
    await studio.prepareVideoVariants(pickVideo: false);
    check(studio.error.isEmpty, studio.error);
    check(studio.variants.length == 10, 'Ten previews expected.');
    for (final v in studio.variants) {
      final info = await native.probe(studio.mediaPath(v['preview_file']));
      final plan = planVariant(v['id'], d);
      final seconds = plan.preview().fold(0.0, (n, s) => n + s.duration);
      check(
        info['width'] == 432 && info['height'] == 768,
        'Preview resolution: ${v['id']}',
      );
      check(
        info['audio'] == true && info['audio_channels'] == 2,
        'Stereo audio missing: ${v['id']}',
      );
      check(
        (info['duration'] as double) <= 8.12,
        'Preview too long: ${v['id']}',
      );
      check(
        ((info['video_duration'] as double) - seconds).abs() < .12,
        'Video duration: ${v['id']}',
      );
    }
    studio.chooseVariant('ramp');
    await studio.exportSelectedVariant();
    check(studio.error.isEmpty, studio.error);
    final full = await native.probe(studio.mediaPath(studio.output));
    check(
      full['width'] == 1080 && full['height'] == 1920 && full['audio'] == true,
      'Full export format.',
    );
    check(
      ((full['video_duration'] as double) - planVariant('ramp', d).duration)
              .abs() <
          .12,
      'Full ramp video track duration.',
    );
    final silent = '${temp.path}/silent.mp4';
    await native.run(['-i', source, '-t', '2', '-an', '-c:v', 'copy', silent]);
    final silentWork = await Directory('${temp.path}/silent_work').create();
    final silentOutput = '${temp.path}/silent_freeze.mp4';
    await VariantRenderer(
      (_, _) {},
    ).render(silent, 'freeze', silentOutput, silentWork, preview: true);
    final silentInfo = await native.probe(silentOutput);
    check(silentInfo['audio'] == false, 'Silent source should remain silent.');
    success = true;
    await report.writeAsString(
      jsonEncode({
        'status': 'pass',
        'previews': 10,
        'ramp': full,
        'silent_freeze': silentInfo,
      }),
    );
    stdout.writeln(
      'MALI_VARIANTS_SMOKE_PASS ${jsonEncode({'previews': 10, 'ramp': full, 'silent_freeze': silentInfo})}',
    );
  } catch (e, st) {
    await report.writeAsString(
      jsonEncode({'status': 'fail', 'error': '$e', 'stack': '$st'}),
    );
    stdout.writeln('MALI_VARIANTS_SMOKE_FAIL $e\n$st');
  } finally {
    studio.dispose();
    await temp.delete(recursive: true);
    await stdout.flush();
    label.value = success
        ? 'Vérification réussie • dix variantes et export.'
        : 'Vérification interrompue • diagnostic enregistré.';
  }
}
