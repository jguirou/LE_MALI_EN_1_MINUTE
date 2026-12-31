import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'dart:math' as math;
import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import '../core/types.dart';
import '../core/history_series.dart';
import 'online_services.dart';
import 'scene_painter.dart';
import 'editing.dart';
import 'speech_timing.dart';

List<String> scriptScenes(String value) => value
    .trim()
    .split(RegExp(r'\n\s*\n'))
    .map((s) => s.trim())
    .where((s) => s.isNotEmpty)
    .toList();

({String text, String voice}) _dialogueLine(
  String line,
  String voice1,
  String voice2,
) {
  final match = RegExp(
    r'^\s*Voix\s*([12])\s*:\s*(.*)$',
    caseSensitive: false,
  ).firstMatch(line);
  if (match == null) return (text: line.trim(), voice: voice1);
  return (
    text: match.group(2)!.trim(),
    voice: match.group(1) == '2' ? voice2 : voice1,
  );
}

String _sceneSpeech(String value, bool dialogue) => dialogue
    ? value
          .split('\n')
          .map((line) => _dialogueLine(line, '', '').text)
          .where((line) => line.isNotEmpty)
          .join(' ')
    : value;

String _brandedOpening(String title) {
  final subject = title.trim();
  if (subject.isEmpty) {
    return 'Une minute au Mali, une histoire à découvrir. Reste jusqu’au bout : le Mali te réserve un détour inattendu !';
  }
  return 'Aujourd’hui, on découvre $subject. Reste jusqu’au bout : le Mali te réserve un détour inattendu !';
}

List<String> subtitleChunks(String value, {int wordsPerGroup = 3}) => [
  for (final sentence in value.split(RegExp(r'(?<=[.!?])\s+')))
    ..._groups(sentence, wordsPerGroup),
];
List<String> _groups(String value, int size) {
  size = size.clamp(1, 8);
  final words = value.trim().split(RegExp(r'\s+'));
  return [
    for (var i = 0; i < words.length; i += size)
      words.skip(i).take(size).join(' '),
  ];
}

List<int> captionFrameCounts(List<String> captions, double duration) {
  final total = math.max(captions.length, (duration * 30).ceil());
  final weights = captions
      .map((s) => math.max(1, s.replaceAll(' ', '').length))
      .toList();
  final sum = weights.fold(0, (a, b) => a + b);
  var position = 0, cumulative = 0;
  return List.generate(captions.length, (i) {
    cumulative += weights[i];
    final end = i == captions.length - 1
        ? total
        : math.min(
            total - (captions.length - i - 1),
            math.max(position + 1, (total * cumulative / sum).round()),
          );
    final count = end - position;
    position = end;
    return count;
  });
}

String concatFile(String path) => "file '${path.replaceAll("'", "'\\''")}'";

typedef VoiceSynthesizer =
    Future<void> Function(String text, String selected, String output);
typedef LocalCloneSynthesizer =
    Future<void> Function(
      String text,
      String profileId,
      String output,
      Json settings,
      RenderProgress progress,
    );
typedef LocalVoiceReleaser = Future<void> Function();

class _PreparedNarration {
  const _PreparedNarration({
    required this.directory,
    required this.speech,
    required this.duration,
    required this.frames,
    required this.leadFrames,
    required this.clonedVoice,
    required this.cues,
  });

  final Directory directory;
  final String speech;
  final double duration;
  final int frames, leadFrames;
  final bool clonedVoice;
  final List<CaptionCue> cues;
}

class NativeVideo {
  final RenderProgress progress;
  final VoiceSynthesizer? synthesizeVoice;
  final LocalCloneSynthesizer? synthesizeLocalClone;
  final LocalVoiceReleaser? releaseLocalVoice;
  final Directory? voiceCache;
  NativeVideo(
    this.progress, {
    this.synthesizeVoice,
    this.synthesizeLocalClone,
    this.releaseLocalVoice,
    this.voiceCache,
  });
  String? _encoder;
  bool timingEstimated = false;
  Future<String> run(
    List<String> args, {
    double? duration,
    void Function(double)? onProgress,
  }) async {
    final done = Completer<void>();
    String logs = '';
    await FFmpegKit.executeWithArgumentsAsync(
      ['-hide_banner', '-nostdin', '-y', ...args],
      (session) async {
        try {
          final code = await session.getReturnCode();
          if (!ReturnCode.isSuccess(code)) {
            final output = await session.getAllLogsAsString() ?? '';
            throw StateError(
              'Export local impossible : ${output.substring(math.max(0, output.length - 1800))}',
            );
          }
          if (!done.isCompleted) done.complete();
        } catch (e, st) {
          if (!done.isCompleted) done.completeError(e, st);
        }
      },
      (log) {
        logs = log.getMessage();
      },
      (stat) {
        if (duration != null && duration > 0) {
          onProgress?.call((stat.getTime() / 1000 / duration).clamp(0, 1));
        }
      },
    );
    await done.future;
    // Release native session history periodically; media files remain on disk.
    return logs;
  }

  static (int, int) displayDimensions(Json properties) {
    var rotation =
        double.tryParse('${properties['tags']?['rotate'] ?? 0}') ?? 0;
    for (final value in properties['side_data_list'] as List? ?? []) {
      if (value is Map && value['rotation'] != null) {
        rotation = double.tryParse('${value['rotation']}') ?? rotation;
      }
    }
    final width = (properties['width'] as num? ?? 0).toInt(),
        height = (properties['height'] as num? ?? 0).toInt();
    return ((rotation.abs() % 180) - 90).abs() < .1
        ? (height, width)
        : (width, height);
  }

  Future<Json> probe(String path) async {
    final session = await FFprobeKit.getMediaInformation(path);
    final info = session.getMediaInformation();
    if (info == null) {
      throw StateError(
        'Impossible de lire ce média sur l’appareil. Réimporte un fichier compatible.',
      );
    }
    final streams = info.getStreams();
    final video = streams.where((s) => s.getType() == 'video').firstOrNull;
    final properties = Json.from(video?.getAllProperties() ?? {});
    final audioProperties = Json.from(
      streams
              .where((s) => s.getType() == 'audio')
              .firstOrNull
              ?.getAllProperties() ??
          {},
    );
    final size = displayDimensions(properties);
    return {
      'duration': double.tryParse(info.getDuration() ?? '0') ?? 0,
      'width': size.$1,
      'height': size.$2,
      'codec': properties['codec_name'],
      'video_duration': double.tryParse('${properties['duration'] ?? 0}') ?? 0,
      'audio': streams.any((s) => s.getType() == 'audio'),
      'audio_channels': (audioProperties['channels'] as num? ?? 0).toInt(),
    };
  }

  Future<List<String>> encoding() async {
    if (_encoder == null) {
      final session = await FFmpegKit.executeWithArguments([
        '-hide_banner',
        '-encoders',
      ]);
      final available = await session.getAllLogsAsString() ?? '';
      final candidates = [
        if (Platform.isIOS || Platform.isMacOS) 'h264_videotoolbox',
        if (Platform.isAndroid) 'h264_mediacodec',
        if (Platform.isWindows) 'h264_mf',
        'libx264',
        'libopenh264',
      ];
      for (final codec in candidates) {
        if (available.contains(codec)) {
          _encoder = codec;
          break;
        }
      }
      if (_encoder == null) {
        throw StateError('Aucun encodeur H.264 disponible sur cet appareil.');
      }
    }
    return [
      '-c:v',
      _encoder!,
      '-b:v',
      '6000k',
      if (_encoder == 'h264_videotoolbox') ...['-allow_sw', '1'],
      '-pix_fmt',
      'yuv420p',
      '-r',
      '30',
    ];
  }

  Future<List<WordTiming>> voice(
    String text,
    String selected,
    String output, {
    int rate = 0,
    Json cloneSettings = const {},
  }) async {
    if (selected.startsWith('localvoice:')) {
      final synthesize = synthesizeLocalClone;
      if (synthesize == null) {
        throw StateError(
          'Le moteur vocal local n’est pas prêt. Prépare le modèle dans « Gérer les voix personnalisées ».',
        );
      }
      await synthesize(
        text,
        selected.substring('localvoice:'.length),
        output,
        Json.from(cloneSettings),
        progress,
      );
      return [];
    }
    if (synthesizeVoice != null) {
      await synthesizeVoice!(text, selected, output);
      return [];
    }
    final id = switch (selected.split(RegExp(r' [–—]')).first) {
      'Remy' => 'fr-FR-RemyMultilingualNeural',
      'Denise' => 'fr-FR-DeniseNeural',
      'Vivienne' => 'fr-FR-VivienneMultilingualNeural',
      'Eloïse' => 'fr-FR-EloiseNeural',
      _ => 'fr-FR-HenriNeural',
    };
    final key = sha256
        .convert(utf8.encode('$id:$rate:word_v1:$text'))
        .toString();
    final cached = voiceCache == null
        ? null
        : File('${voiceCache!.path}/$key.mp3');
    final metadata = voiceCache == null
        ? null
        : File('${voiceCache!.path}/$key.json');
    if (cached != null &&
        metadata != null &&
        await cached.exists() &&
        await metadata.exists()) {
      try {
        final values = jsonDecode(await metadata.readAsString()) as List;
        final words = values
            .map(
              (v) => WordTiming(
                v['text'] as String,
                (v['start'] as num).toDouble(),
                (v['duration'] as num).toDouble(),
              ),
            )
            .toList();
        await cached.copy(output);
        return words;
      } on FormatException {
        /* An incomplete cache is regenerated. */
      }
    }
    final words = await OnlineServices.edgeVoice(text, id, output, rate: rate);
    if (cached != null && metadata != null) {
      await voiceCache!.create(recursive: true);
      await File(output).copy(cached.path);
      await metadata.writeAsString(
        jsonEncode([
          for (final w in words)
            {'text': w.text, 'start': w.start, 'duration': w.duration},
        ]),
        flush: true,
      );
    }
    return words;
  }

  // Keep narration lossless until delivery. A short fade removes discontinuities
  // at scene boundaries; conservative denoising avoids metallic speech artifacts.
  static String narrationFilter(double duration) =>
      'aresample=48000,highpass=f=70,afftdn=nr=6:nf=-50,'
      'alimiter=limit=0.89:level=false:latency=true,'
      'afade=t=in:d=0.005,'
      'afade=t=out:st=${math.max(0, duration - .008)}:d=0.008,apad';

  static const narrationEncoding = [
    '-c:a',
    'aac',
    '-b:a',
    '192k',
    '-ar',
    '48000',
    '-ac',
    '1',
  ];

  // At 48 kHz mono PCM, one 30 fps video frame is exactly 1600 samples.
  static const _pcmBytesPerFrame = pcmSamplesPerVideoFrame * 2;

  Future<({String speech, List<CaptionCue> cues})> _renderTimedPhrases(
    List<({String text, String voice})> lines,
    Directory directory, {
    required int rate,
    required Json voiceSettings,
    bool Function()? isCancelled,
  }) async {
    final pcm = File('${directory.path}/phrases.pcm');
    final audio = await pcm.open(mode: FileMode.write);
    final cues = <CaptionCue>[];
    try {
      for (final line in lines) {
        final cloned = line.voice.startsWith('localvoice:');
        for (final phrase in timedSpeechPhrases(
          line.text,
          maxWords: cloned ? 6 : 9,
        )) {
          if (isCancelled?.call() == true) throw StateError('cancelled');
          final extension = cloned ? 'wav' : 'mp3';
          final stem = '${directory.path}/phrase_${cues.length}';
          final part = '$stem.$extension';
          await voice(
            phrase,
            line.voice,
            part,
            rate: rate,
            cloneSettings: voiceSettings,
          );
          final normalized = '$stem.pcm';
          await run([
            '-i',
            part,
            '-map',
            '0:a:0',
            '-ar',
            '48000',
            '-ac',
            '1',
            '-f',
            's16le',
            normalized,
          ]);
          final bytes = await File(normalized).readAsBytes();
          if (bytes.isEmpty)
            throw StateError('Un passage de la narration est vide.');
          final measured = cloned
              ? measuredClonedCaption(phrase, bytes)
              : (
                  pcm: bytes,
                  cues: [
                    CaptionCue(
                      phrase,
                      -1,
                      (bytes.length / _pcmBytesPerFrame).ceil(),
                    ),
                  ],
                );
          final frames = measured.cues.fold(0, (sum, cue) => sum + cue.frames);
          await audio.writeFrom(measured.pcm);
          final pad = frames * _pcmBytesPerFrame - measured.pcm.length;
          if (pad > 0) await audio.writeFrom(Uint8List(pad));
          cues.addAll(measured.cues);
        }
      }
    } finally {
      await audio.close();
    }
    final speech = '${directory.path}/timed_narration.wav';
    await run([
      '-f',
      's16le',
      '-ar',
      '48000',
      '-ac',
      '1',
      '-i',
      pcm.path,
      '-c:a',
      'pcm_s16le',
      speech,
    ]);
    return (speech: speech, cues: cues);
  }

  Future<void> render(
    Json project,
    List<String> images,
    String output,
    Directory temp, {
    double? maxDuration,
    bool Function()? isCancelled,
  }) async {
    final scenes = scriptScenes(project['script'] ?? '');
    var elapsed = 0.0;
    final clips = <String>[];
    final lengths = <double>[];
    final transition = project['transition'] ?? 'Coupe franche';
    final effect = transitionFilter(transition);
    final fadeToBlack = transition == 'Fondu au noir';
    final episode = project['history_episode'] != null;
    final transitionDuration = transitionSeconds(
      project['transition_duration'],
    );
    final settings = project['scene_settings'] as List? ?? [];
    final automatic = project['automatic_mode'] != false;
    final classic = project['render_mode'] == 'Classique V2';
    final modern = project['modern_branding'] != false && !classic;
    final selected = project['voice'] as String;
    final voiceSettings = Json.from(project['voice_custom_settings'] ?? {});
    final dialogue = project['dialogue_mode'] == true;
    final secondVoice =
        project['voice2'] as String? ?? 'Denise – voix féminine française';
    final encoder = await encoding();
    final preparedNarrations = <_PreparedNarration>[];
    for (var i = 0; i < scenes.length; i++) {
      if (isCancelled?.call() == true) {
        throw StateError('cancelled');
      }
      if (maxDuration != null && elapsed >= maxDuration - 1 / 30) break;
      final dir = await Directory('${temp.path}/scene_$i').create();
      progress(
        'Narration ${i + 1}/${scenes.length} • ${selected.startsWith('localvoice:') ? 'voix locale sur cet appareil' : 'voix française en ligne'}',
        i / scenes.length * .9,
      );
      var speech =
          '${dir.path}/speech.${selected.startsWith('localvoice:') ? 'wav' : 'mp3'}';
      final sceneText = i == 0 && !episode
          ? '${dialogue ? 'Voix 1 : ' : ''}${_brandedOpening(project['title']?.toString() ?? '')}\n${scenes[i]}'
          : scenes[i];
      final spokenText = _sceneSpeech(sceneText, dialogue);
      final rate = speechRate(project['voice_rate']);
      final lines = dialogue
          ? sceneText
                .split('\n')
                .map((line) => _dialogueLine(line, selected, secondVoice))
                .toList()
          : [(text: spokenText, voice: selected)];
      final clonedVoice = lines.any(
        (line) => line.text.isNotEmpty && line.voice.startsWith('localvoice:'),
      );
      final hasKnownUntimedVoice =
          clonedVoice || episode && synthesizeVoice != null;
      final measuredTimeline = episode || clonedVoice;
      var words = <WordTiming>[];
      if (!hasKnownUntimedVoice &&
          dialogue &&
          sceneText
              .split('\n')
              .any(
                (line) => RegExp(
                  r'^\s*Voix\s*[12]\s*:',
                  caseSensitive: false,
                ).hasMatch(line),
              )) {
        var offset = 0.0;
        final files = <String>[];
        var utterance = 0;
        for (final line in sceneText.split('\n')) {
          if (isCancelled?.call() == true) {
            throw StateError('cancelled');
          }
          final parsed = _dialogueLine(line, selected, secondVoice);
          if (parsed.text.isEmpty) continue;
          final partVoice = parsed.voice;
          final part =
              '${dir.path}/part_${utterance++}.${partVoice.startsWith('localvoice:') ? 'wav' : 'mp3'}';
          final timings = await voice(
            parsed.text,
            partVoice,
            part,
            rate: rate,
            cloneSettings: voiceSettings,
          );
          final partDuration = (await probe(part))['duration'] as double;
          files.add(part);
          words.addAll(
            timings.map(
              (w) => WordTiming(w.text, w.start + offset, w.duration),
            ),
          );
          offset += partDuration;
        }
        final manifest = '${dir.path}/dialogue.ffconcat';
        await File(manifest).writeAsString(
          'ffconcat version 1.0\n${files.map(concatFile).join('\n')}\n',
        );
        // Encode the mixed online/local utterances to a single AAC scene track.
        await run([
          '-f',
          'concat',
          '-safe',
          '0',
          '-i',
          manifest,
          '-c:a',
          'aac',
          '-b:a',
          '192k',
          '-ar',
          '48000',
          '-ac',
          '1',
          speech,
        ]);
      } else if (!hasKnownUntimedVoice) {
        words = await voice(
          spokenText,
          selected,
          speech,
          rate: rate,
          cloneSettings: voiceSettings,
        );
      }
      var duration = hasKnownUntimedVoice
          ? 0.0
          : (await probe(speech))['duration'] as double;
      final opts = i < settings.length
          ? Json.from(settings[i])
          : <String, dynamic>{};
      final wanted = automatic || classic
          ? 0.0
          : double.tryParse('${opts['duration'] ?? 0}') ?? 0;
      final chunks = classic && !episode
          ? [spokenText]
          : subtitleChunks(
              spokenText,
              wordsPerGroup: captionGroupSize(project['caption_rhythm']),
            );
      final speechFrames = (duration * 30).ceil();
      var aligned = episode
          ? alignedCaptions(chunks, words, speechFrames)
          : null;
      if (measuredTimeline && aligned == null) {
        final measured = await _renderTimedPhrases(
          lines,
          dir,
          rate: rate,
          voiceSettings: voiceSettings,
          isCancelled: isCancelled,
        );
        speech = measured.speech;
        aligned = measured.cues;
        duration = aligned.fold<int>(0, (sum, cue) => sum + cue.frames) / 30;
      }
      if (duration <= 0) {
        throw StateError('La narration de la scène ${i + 1} est vide.');
      }
      final leadFrames = measuredTimeline && i > 0
          ? ((effect != null
                        ? transitionDuration
                        : fadeToBlack
                        ? transitionDuration / 2
                        : 0) *
                    30)
                .ceil()
          : 0;
      final counts = captionFrameCounts(chunks, duration);
      final narrationFrames = (duration * 30).ceil();
      final pause = math.max(
        i < scenes.length - 1 ? speechPause(project['voice_pause']) : 0.0,
        measuredTimeline && fadeToBlack ? transitionDuration / 2 : 0.0,
      );
      var frames = math.max(
        measuredTimeline
            ? leadFrames + narrationFrames
            : counts.fold(0, (a, b) => a + b),
        (math.max(wanted, duration + pause + leadFrames / 30) * 30).ceil(),
      );
      if (maxDuration != null) {
        frames = math.min(frames, ((maxDuration - elapsed) * 30).round());
      }
      // Measured cues stay on the same clock as speech and any transition.
      final List<CaptionCue> cues;
      if (measuredTimeline) {
        cues = fitCaptionTimeline(
          aligned!,
          leadFrames: leadFrames,
          totalFrames: frames,
        );
      } else {
        final regularAligned = classic
            ? null
            : alignedCaptions(chunks, words, frames);
        if (!classic && regularAligned == null) timingEstimated = true;
        var fallbackRemaining = frames;
        cues =
            regularAligned ??
            [
              for (var c = 0; c < chunks.length && fallbackRemaining > 0; c++)
                CaptionCue(chunks[c], -1, () {
                  final count = c == chunks.length - 1
                      ? fallbackRemaining
                      : math.min(counts[c], fallbackRemaining);
                  fallbackRemaining -= count;
                  return count;
                }()),
            ];
      }
      preparedNarrations.add(
        _PreparedNarration(
          directory: dir,
          speech: speech,
          duration: duration,
          frames: frames,
          leadFrames: leadFrames,
          clonedVoice: clonedVoice,
          cues: cues,
        ),
      );
      elapsed += frames / 30;
    }

    // Release Core ML before the memory-heavy image and video encoding pass.
    await releaseLocalVoice?.call();
    elapsed = 0;
    for (var i = 0; i < preparedNarrations.length; i++) {
      if (isCancelled?.call() == true) {
        throw StateError('cancelled');
      }
      final narration = preparedNarrations[i];
      final dir = narration.directory;
      final speech = narration.speech;
      final duration = narration.duration;
      final frames = narration.frames;
      final cues = narration.cues;
      final opts = i < settings.length
          ? Json.from(settings[i])
          : <String, dynamic>{};
      final style = classic
          ? sceneStyles.first
          : (!automatic && sceneStyles.contains(opts['style'])
                ? opts['style'] as String
                : modern
                ? sceneStyles.first
                : sceneStyles[math.Random().nextInt(sceneStyles.length)]);
      final manifest = StringBuffer('ffconcat version 1.0\n');
      var captionPosition = 0;
      for (var c = 0; c < cues.length; c++) {
        progress(
          'Sous-titres • scène ${i + 1}/${scenes.length}',
          (i + (c / cues.length) * .2) / scenes.length * .9,
        );
        final png = '${dir.path}/caption_$c.png';
        await ScenePainter.scene(
          images[i],
          cues[c].text,
          i == 0 && (classic || captionPosition < 90)
              ? projectOpeningTitle(project)
              : null,
          style,
          png,
          classic: classic,
          modern: modern,
          activeWord:
              episode || narration.clonedVoice || cues[c].activeWord >= 0
              ? cues[c].activeWord
              : null,
          overlayOnly: modern,
          sceneIndex: i,
          sceneCount: scenes.length,
          timelineProgress: (i + c / cues.length) / scenes.length,
        );
        manifest.writeln(concatFile(png));
        manifest.writeln(
          'duration ${(cues[c].frames / 30).toStringAsFixed(9)}',
        );
        captionPosition += cues[c].frames;
        manifest.writeln('option framerate 30');
        if (c == cues.length - 1) {
          manifest.writeln(concatFile(png));
          manifest.writeln('option framerate 30');
        }
      }
      final manifestPath = '${dir.path}/frames.ffconcat';
      await File(manifestPath).writeAsString(manifest.toString());
      final clip = '${temp.path}/scene_$i.mov';
      final length = frames / 30;
      final camera = cameraFilter(project['camera_motion'], frames, i);
      final fadeTime = math.min(transitionDuration / 2, length / 3);
      final fadeOut = math.max(0, length - fadeTime).toStringAsFixed(6);
      final fade = fadeToBlack
          ? '${(episode || narration.clonedVoice) && i == 0 ? '' : ',fade=t=in:st=0:d=$fadeTime'}'
                ',fade=t=out:st=$fadeOut:d=$fadeTime'
          : '';
      final filters = classic
          ? 'fps=30,tpad=stop_mode=clone:stop_duration=$length$fade,format=yuv420p'
          : 'fps=30,$camera,tpad=stop_mode=clone:stop_duration=$length$fade,format=yuv420p';
      final List<String> videoInputs;
      if (modern) {
        final background = '${dir.path}/background.png';
        await ScenePainter.background(images[i], background);
        final graph =
            "[0:v]$camera[bg];[1:v]fps=30[graphics];[bg][graphics]overlay=0:0:eof_action=repeat:repeatlast=1:format=auto$fade,format=yuv420p[out]";
        videoInputs = [
          '-loop',
          '1',
          '-framerate',
          '30',
          '-i',
          background,
          '-f',
          'concat',
          '-safe',
          '0',
          '-i',
          manifestPath,
          '-i',
          speech,
          '-filter_complex',
          graph,
          '-map',
          '[out]',
          '-map',
          '2:a:0',
        ];
      } else {
        videoInputs = [
          '-f',
          'concat',
          '-safe',
          '0',
          '-i',
          manifestPath,
          '-i',
          speech,
          '-map',
          '0:v:0',
          '-map',
          '1:a:0',
          '-vf',
          filters,
        ];
      }
      await run(
        [
          ...videoInputs,
          '-af',
          (narration.clonedVoice ? 'apad' : narrationFilter(duration)) +
              (narration.leadFrames == 0
                  ? ''
                  : ',adelay=${narration.leadFrames * pcmSamplesPerVideoFrame}S'),
          '-t',
          length.toStringAsFixed(6),
          ...encoder,
          '-c:a',
          'pcm_s16le',
          '-ar',
          '48000',
          '-ac',
          '1',
          '-movflags',
          '+faststart',
          clip,
        ],
        duration: length,
        onProgress: (p) => progress(
          'Encodage sur l’appareil • scène ${i + 1}/${scenes.length}',
          (i + .2 + p * .8) / scenes.length * .9,
        ),
      );
      clips.add(clip);
      lengths.add(length);
      elapsed += length;
      await dir.delete(recursive: true);
    }
    final ending = episodeEnding(
      episode ? Json.from(project['history_episode']) : null,
    );
    final outroKey = ending == null ? 'outro_card' : 'series_outro_card';
    if (maxDuration == null && project[outroKey] != false) {
      final outroDuration = ending == null ? 2.2 : 3.2;
      progress('Signature de fin • Explorons le Mali', .93);
      final png = '${temp.path}/outro.png', clip = '${temp.path}/outro.mov';
      await ScenePainter.outro(
        ending?.message ??
            (project['outro_text'] ?? 'Suis-nous pour la prochaine découverte.')
                .toString(),
        png,
        seriesTitle: ending?.title,
      );
      await run([
        '-loop',
        '1',
        '-framerate',
        '30',
        '-i',
        png,
        '-f',
        'lavfi',
        '-i',
        'anullsrc=r=48000:cl=mono',
        '-t',
        '$outroDuration',
        '-vf',
        'fade=t=in:st=0:d=0.18,fade=t=out:st=${(outroDuration - .2).toStringAsFixed(1)}:d=0.2,format=yuv420p',
        ...encoder,
        '-c:a',
        'pcm_s16le',
        '-ar',
        '48000',
        '-ac',
        '1',
        '-movflags',
        '+faststart',
        clip,
      ]);
      clips.add(clip);
      lengths.add(outroDuration);
    }
    if (effect != null && clips.length > 1) {
      await joinWithTransitions(
        clips,
        lengths,
        effect,
        transitionDuration,
        output,
        temp,
        encoder,
      );
      progress('Vidéo terminée • enregistrée sur cet appareil', 1);
      return;
    }
    progress('Assemblage du MP4 sur cet appareil…', .97);
    final concat = '${temp.path}/video.ffconcat';
    await File(concat).writeAsString(clips.map(concatFile).join('\n'));
    await run([
      '-f',
      'concat',
      '-safe',
      '0',
      '-i',
      concat,
      '-map',
      '0:v:0',
      '-map',
      '0:a:0',
      '-c:v',
      'copy',
      ...narrationEncoding,
      '-movflags',
      '+faststart',
      output,
    ]);
    progress('Vidéo terminée • enregistrée sur cet appareil', 1);
  }

  /// Only two clips are decoded at once, including on mobile. Pad the outgoing
  /// picture instead of overlapping narration: every spoken word is retained.
  Future<void> joinWithTransitions(
    List<String> clips,
    List<double> lengths,
    String effect,
    double seconds,
    String output,
    Directory temp,
    List<String> encoder,
  ) async {
    var current = clips.first;
    var elapsed = lengths.first;
    for (var i = 1; i < clips.length; i++) {
      final destination = i == clips.length - 1
          ? output
          : '${temp.path}/join_$i.mov';
      final transition = math.min(seconds, lengths[i] / 2);
      // xfade must receive a frame beyond the final transition timestamp.
      // Exact padding can end one frame early and truncate the video track
      // while the audio continues. The final -t trims the extra guard frames.
      final padding = transition + .1;
      final total = elapsed + lengths[i];
      final graph =
          '[0:v]tpad=stop_mode=clone:stop_duration=$padding,setpts=PTS-STARTPTS,fps=30,settb=AVTB[a];'
          '[1:v]setpts=PTS-STARTPTS,fps=30,settb=AVTB[b];'
          '[a][b]xfade=transition=$effect:duration=$transition:offset=$elapsed,format=yuv420p[v];'
          '[0:a]atrim=duration=$elapsed,asetpts=PTS-STARTPTS[a0];'
          '[1:a]atrim=duration=${lengths[i]},asetpts=PTS-STARTPTS[a1];'
          '[a0][a1]concat=n=2:v=0:a=1[audio]';
      await run(
        [
          '-i',
          current,
          '-i',
          clips[i],
          '-filter_complex',
          graph,
          '-map',
          '[v]',
          '-map',
          '[audio]',
          '-t',
          '$total',
          ...encoder,
          if (i == clips.length - 1)
            ...narrationEncoding
          else ...[
            '-c:a',
            'pcm_s16le',
            '-ar',
            '48000',
            '-ac',
            '1',
          ],
          '-movflags',
          '+faststart',
          destination,
        ],
        duration: total,
        onProgress: (p) => progress(
          'Enchaînements • $i/${clips.length - 1}',
          .94 + .05 * ((i - 1 + p) / (clips.length - 1)),
        ),
      );
      final info = await probe(destination);
      if ((info['video_duration'] as double) < total - .1) {
        throw StateError(
          'L’enchaînement a produit une piste vidéo incomplète. '
          'Choisis « Coupe franche » et relance l’export.',
        );
      }
      if (current != clips.first) await File(current).delete();
      current = destination;
      elapsed = total;
    }
  }

  static Json transformSettings(Json data, Json info) {
    double number(String name, double fallback) =>
        double.tryParse('${data[name] ?? fallback}') ?? double.nan;
    final duration = (info['duration'] as num).toDouble(),
        start = number('start', 0),
        end = number('end', duration),
        speed = number('speed', 1);
    if (!start.isFinite ||
        !end.isFinite ||
        start < 0 ||
        end <= start ||
        end > duration + .01) {
      throw StateError(
        'La plage doit être comprise entre 0 et ${duration.toStringAsFixed(2)} secondes.',
      );
    }
    if (!speed.isFinite || speed < .5 || speed > 2) {
      throw StateError('Vitesse invalide.');
    }
    final limit = data['target_duration'] as num?;
    final outputLength = math.min(
      (end - start) / speed,
      limit?.toDouble() ?? double.infinity,
    );
    final size = switch (data['format']) {
      'Vertical 9:16' => (1080, 1920),
      'Carré 1:1' => (1080, 1080),
      'Paysage 16:9' => (1920, 1080),
      _ => (info['width'] as int, info['height'] as int),
    };
    for (final key in ['brightness', 'contrast', 'saturation']) {
      final value = number(key, 1);
      if (!value.isFinite ||
          value < (key == 'saturation' ? 0 : .5) ||
          value > (key == 'saturation' ? 2 : 1.8)) {
        throw StateError('Réglage couleur invalide.');
      }
    }
    return {
      ...data,
      'start': start,
      'end': end,
      'speed': speed,
      'length': outputLength,
      'width': size.$1,
      'height': size.$2,
    };
  }

  static String saturationMatrix(double s) {
    final r = .299 * (1 - s), g = .587 * (1 - s), b = .114 * (1 - s);
    return 'colorchannelmixer=rr=${r + s}:rg=$g:rb=$b:gr=$r:gg=${g + s}:gb=$b:br=$r:bg=$g:bb=${b + s}';
  }

  static String colorFilters(Json data) {
    final b = data['brightness'] ?? 1,
        contrast = data['contrast'] ?? 1,
        saturation = data['saturation'] ?? 1;
    final filters = <String>[];
    switch (data['filter']) {
      case 'Noir et blanc':
        filters.add(saturationMatrix(0));
      case 'Sépia':
        filters.add(saturationMatrix(0));
        filters.add(
          "lutrgb=r='56+val*0.6902':g='39+val*0.6353':b='25+val*0.5059'",
        );
      case 'Chaud':
        filters.add('colorchannelmixer=rr=1.08:gg=1.02:bb=0.92');
      case 'Froid':
        filters.add('colorchannelmixer=rr=0.92:gg=1.0:bb=1.10');
    }
    filters.add('colorchannelmixer=rr=$b:gg=$b:bb=$b');
    filters.add(
      "lutrgb=r='clip((val-128)*$contrast+128,0,255)':g='clip((val-128)*$contrast+128,0,255)':b='clip((val-128)*$contrast+128,0,255)'",
    );
    filters.add(saturationMatrix((saturation as num).toDouble()));
    return filters.join(',');
  }

  Future<void> transform(
    String source,
    Json data,
    String output,
    Directory temp, {
    bool preview = false,
    Size? renderSize,
    bool pcmAudio = false,
    double? exactLength,
    double timelineOffset = 0,
  }) async {
    final info = await probe(source);
    final opts = transformSettings(data, info);
    final width = renderSize?.width.toInt() ?? opts['width'] as int,
        height = renderSize?.height.toInt() ?? opts['height'] as int;
    final speed = opts['speed'] as double,
        length = exactLength ?? opts['length'] as double;
    final text = (opts['text'] ?? '').toString();
    if ((info['width'] as int) < 1 || (info['height'] as int) < 1) {
      throw StateError('Ce fichier ne contient pas de piste vidéo lisible.');
    }
    final relook = opts['explorons_relook'] == true;
    final factor = math.min(
      width * .88 / (info['width'] as int),
      height * .78 / (info['height'] as int),
    );
    final frameWidth = math.max(
      2,
      ((info['width'] as int) * factor / 2).floor() * 2,
    );
    final frameHeight = math.max(
      2,
      ((info['height'] as int) * factor / 2).floor() * 2,
    );
    final overlay = '${temp.path}/explorons_overlay.png';
    await ScenePainter.overlay(
      text,
      width,
      height,
      opts['text_position'] ?? 'Bas',
      overlay,
      frame: relook
          ? Size(frameWidth.toDouble(), frameHeight.toDouble())
          : null,
    );
    final time = double.tryParse('${opts['preview_time'] ?? 0}') ?? 0;
    if (preview && (!time.isFinite || time < 0 || time >= length)) {
      throw StateError(
        'La position de l’aperçu doit être comprise entre 0 et ${length.toStringAsFixed(2)} s.',
      );
    }
    final seek = (opts['start'] as double) + (preview ? time * speed : 0);
    final frameOffset = ((timelineOffset + (preview ? time : 0)) * 30).round();
    final clock = '(on+$frameOffset)';
    final motion = opts['variant_motion'] ?? (relook ? 'punch' : 'fixed');
    final zoom = motion == 'smooth'
        ? '1.035+0.02*sin($clock/90)'
        : motion == 'punch'
        ? '1.02+0.08*mod(floor($clock/75),2)'
        : '1';
    String camera(int w, int h) =>
        "zoompan=z='$zoom':x='(iw-iw/zoom)*(0.5+0.2*sin($clock/45))':"
        "y='ih/2-ih/zoom/2':d=1:s=${w}x$h:fps=30";
    final tail = pcmAudio
        ? ',tpad=stop_mode=clone:stop_duration=0.12,trim=duration=$length'
        : '';
    final graph = relook
        ? '[0:v]setpts=(PTS-STARTPTS)/$speed,fps=30,setsar=1,${colorFilters(opts)},split=2[bg][fg];'
              '[bg]scale=$width:$height:force_original_aspect_ratio=increase,crop=$width:$height,scale=48:86:flags=area,scale=$width:$height:flags=bilinear[back];'
              '[fg]scale=$frameWidth:$frameHeight,${camera(frameWidth, frameHeight)}[front];'
              '[back][front]overlay=(W-w)/2:(H-h)/2:format=auto[styled];'
              '[styled][1:v]overlay=0:0:eof_action=repeat:repeatlast=1:format=auto$tail,format=yuv420p[out]'
        : '[0:v]setpts=(PTS-STARTPTS)/$speed,scale=$width:$height:force_original_aspect_ratio=increase,'
              'crop=$width:$height,setsar=1,fps=30,${colorFilters(opts)},${camera(width, height)}[styled];'
              '[styled][1:v]overlay=0:0:eof_action=repeat:repeatlast=1:format=auto$tail,format=yuv420p[out]';
    final args = [
      '-ss',
      '$seek',
      '-i',
      source,
      '-loop',
      '1',
      '-i',
      overlay,
      '-filter_complex',
      graph,
      '-map',
      '[out]',
    ];
    if (preview) {
      args.addAll(['-frames:v', '1', '-update', '1', output]);
    } else {
      if (info['audio'] == true) {
        args.addAll([
          '-map',
          '0:a:0',
          '-af',
          pcmAudio
              ? 'atempo=$speed,aresample=48000,apad,atrim=duration=$length,asetpts=PTS-STARTPTS'
              : 'atempo=$speed,aresample=async=1',
          '-c:a',
          pcmAudio ? 'pcm_s16le' : 'aac',
          if (pcmAudio) ...['-ar', '48000', '-ac', '2'],
        ]);
      }
      args.addAll([
        '-t',
        '$length',
        ...await encoding(),
        if (renderSize != null) ...['-b:v', '1200k'],
        '-movflags',
        '+faststart',
        output,
      ]);
    }
    await run(
      args,
      duration: preview ? null : length,
      onProgress: (p) => progress('Export de la vidéo sur cet appareil…', p),
    );
  }
}
