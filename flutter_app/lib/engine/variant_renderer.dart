import 'dart:io';
import 'dart:ui' show Size;
import '../core/types.dart';
import 'native_video.dart';
import 'variant_plan.dart';

class VariantRenderer {
  final RenderProgress progress;
  VariantRenderer(this.progress);

  Future<Json> render(
    String source,
    String id,
    String output,
    Directory temp, {
    bool preview = false,
  }) async {
    final native = NativeVideo((_, _) {});
    final info = await native.probe(source);
    final variant = findVariant(id);
    final plan = planVariant(id, (info['duration'] as num).toDouble());
    final segments = preview ? plan.preview() : plan.segments;
    final size = preview ? const Size(432, 768) : null;
    final audio = info['audio'] == true;
    final clips = <String>[];
    var cursor = preview ? plan.previewStart : 0.0;
    final duration = segments.fold(0.0, (n, s) => n + s.duration);
    var completed = 0.0;
    for (var i = 0; i < segments.length; i++) {
      final s = segments[i];
      progress(
        '${variant.name} • passage ${i + 1}/${segments.length}',
        completed / duration * .9,
      );
      var input = source;
      if (s.freeze) {
        final picture = '${temp.path}/still_$i.png';
        input = '${temp.path}/hold_$i.mov';
        await native.run([
          '-ss',
          '${s.start}',
          '-i',
          source,
          '-frames:v',
          '1',
          '-update',
          '1',
          picture,
        ]);
        await native.run([
          '-loop',
          '1',
          '-framerate',
          '30',
          '-i',
          picture,
          if (audio) ...['-f', 'lavfi', '-i', 'anullsrc=r=48000:cl=stereo'],
          '-t',
          '${s.duration}',
          ...await native.encoding(),
          if (audio) ...['-c:a', 'pcm_s16le', '-ar', '48000', '-ac', '2'],
          input,
        ]);
      }
      final clip = '${temp.path}/part_$i.mov';
      final data = <String, dynamic>{
        'start': s.freeze ? 0.0 : s.start,
        'end': s.freeze ? s.duration : s.end,
        'speed': s.speed,
        'format': 'Vertical 9:16',
        'filter': 'Aucun',
        'brightness': 1.03,
        'contrast': 1.04,
        'saturation': 1.02,
        'text': '',
        'explorons_relook': false,
        ...variant.look,
      };
      await native.transform(
        input,
        data,
        clip,
        temp,
        renderSize: size,
        pcmAudio: true,
        exactLength: s.duration,
        timelineOffset: cursor,
      );
      clips.add(clip);
      completed += s.duration;
      cursor += s.duration;
      if (s.freeze) await File(input).delete();
    }
    progress('Assemblage • ${variant.name}', .94);
    final manifest = '${temp.path}/variant.ffconcat';
    await File(manifest).writeAsString(clips.map(concatFile).join('\n'));
    await native.run([
      '-f',
      'concat',
      '-safe',
      '0',
      '-i',
      manifest,
      '-map',
      '0:v:0',
      if (audio) ...['-map', '0:a:0'],
      '-c:v',
      'copy',
      if (audio) ...['-c:a', 'aac', '-ar', '48000', '-ac', '2'] else '-an',
      '-t',
      '$duration',
      '-movflags',
      '+faststart',
      output,
    ]);
    final result = await native.probe(output);
    if ((result['video_duration'] as double) < duration - .15) {
      throw StateError(
        'La piste vidéo de cette variante est incomplète. Réessaie l’aperçu.',
      );
    }
    progress('${variant.name} • terminé', 1);
    return {
      'file': output,
      'duration': result['duration'],
      'full_duration': plan.duration,
      'preview_start': preview ? plan.previewStart : 0.0,
    };
  }
}
