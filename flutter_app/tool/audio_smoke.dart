// Isolated device validation; the production entry point never imports this file.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:explorons_mali/engine/native_video.dart';
import 'package:explorons_mali/core/studio.dart' show emptyProject;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final label = ValueNotifier('Vérification audio…');
  runApp(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: ValueListenableBuilder<String>(
            valueListenable: label,
            builder: (_, text, _) => Text(text),
          ),
        ),
      ),
    ),
  );
  final root = await getTemporaryDirectory();
  final temp = await root.createTemp('mali_audio_device_');
  final report = File('${root.path}/mali_audio_smoke_result.json');
  await report.writeAsString(jsonEncode({'status': 'running'}));
  try {
    final native = NativeVideo(
      (message, _) {
        label.value = message;
      },
      synthesizeVoice: (_, _, output) async {
        await NativeVideo((_, _) {}).run([
          '-f',
          'lavfi',
          '-i',
          'aevalsrc=0.85*sin(2*PI*1000*t)+0.3*sin(2*PI*20*t):s=48000:d=2',
          '-c:a',
          'pcm_f32le',
          '-f',
          'wav',
          output,
        ]);
      },
    );
    final asset = await rootBundle.load('assets/cover.jpg');
    final image = File('${temp.path}/image.jpg');
    await image.writeAsBytes(Uint8List.sublistView(asset));
    final output = '${temp.path}/result.mp4';
    await native.render(
      {
        ...emptyProject(),
        'script': 'Découvrons le Mali.\n\nBienvenue dans notre voyage.',
        'voice': 'Henri',
        'transition': 'Fondu enchaîné',
        'outro_card': true,
      },
      [image.path, image.path],
      output,
      temp,
    );
    final info = await native.probe(output);
    if (info['audio'] != true || (info['duration'] as double) < 6) {
      throw StateError('Piste audio ou durée incorrecte : $info');
    }
    await report.writeAsString(jsonEncode({'status': 'pass', 'result': info}));
    label.value = 'Vérification audio réussie';
  } catch (e, st) {
    await report.writeAsString(
      jsonEncode({'status': 'fail', 'error': '$e', 'stack': '$st'}),
    );
    label.value = 'Erreur : $e';
  } finally {
    await temp.delete(recursive: true);
  }
}
