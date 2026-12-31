import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import '../core/types.dart';
import 'native_video.dart';
import 'editing.dart';
import 'online_services.dart';
import 'scene_painter.dart';
import 'speech_timing.dart';
import 'variant_plan.dart';
import 'variant_renderer.dart';

class LocalEngine {
  final Directory Function() storage;
  final Map<String, Json> _jobs = {};
  Future<void> _queue = Future.value();
  final VoiceSynthesizer? synthesizeVoice;
  final LocalCloneSynthesizer? synthesizeLocalClone;
  final LocalVoiceReleaser? releaseLocalVoice;
  LocalEngine(
    this.storage, {
    this.synthesizeVoice,
    this.synthesizeLocalClone,
    this.releaseLocalVoice,
  });
  Directory get media => Directory('${storage().path}/media');
  String path(String name) {
    if (name.isEmpty ||
        name.contains('/') ||
        name.contains('\\') ||
        name.startsWith('.')) {
      throw StateError(
        'Média introuvable sur cet appareil. Réimporte l’image ou la vidéo.',
      );
    }
    return '${media.path}/$name';
  }

  Future<File> asset(String name) async {
    final file = File(path(name));
    if (!await file.exists()) {
      throw StateError(
        'Média absent de cet appareil. Réimporte le fichier dans cette version autonome.',
      );
    }
    return file;
  }

  Future<String> importBytes(
    Uint8List bytes,
    String filename, {
    bool video = false,
  }) async {
    if (bytes.isEmpty) throw StateError('Le fichier sélectionné est vide.');
    await media.create(recursive: true);
    final originalExtension = filename.split('.').last.toLowerCase();
    final extension = RegExp(r'^[a-z0-9]{1,5}$').hasMatch(originalExtension)
        ? originalExtension
        : (video ? 'mp4' : 'jpg');
    final name = '${sha256.convert(bytes)}.$extension';
    final file = File(path(name));
    if (!await file.exists()) await file.writeAsBytes(bytes, flush: true);
    try {
      if (!video) {
        final image = await ScenePainter.decode(file.path);
        image.dispose();
      }
    } catch (_) {
      throw StateError(
        'Cette image ne peut pas être lue. Choisis une photo JPEG, PNG ou WebP.',
      );
    }
    return name;
  }

  String filename(String ext) => '${OnlineServices.id()}.$ext';
  Future<Uint8List> bytes(String name) async =>
      (await asset(name)).readAsBytes();
  final Set<String> _cancelledJobs = {};
  Future<Json> submit(
    Future<Json> Function(RenderProgress) run, {
    Future<Json> Function(RenderProgress, bool Function())? cancellableRun,
  }) async {
    final id = OnlineServices.id();
    _jobs[id] = {
      'state': 'queued',
      'progress': 0,
      'message': 'Préparation sur cet appareil…',
    };
    _queue = _queue.catchError((Object _) {}).then((_) async {
      _jobs[id]!['state'] = 'running';
      try {
        void report(String message, double fraction) => _jobs[id]!.addAll({
          'message': message,
          'progress': (fraction.clamp(0, 1) * 100).round(),
        });
        bool isCancelled() => _cancelledJobs.contains(id);
        final result = cancellableRun == null
            ? await run(report)
            : await cancellableRun(report, isCancelled);
        if (isCancelled()) throw StateError('cancelled');
        _jobs[id]!.addAll({
          'state': 'done',
          'progress': 100,
          'message': 'Terminé sur cet appareil',
          'result': result,
        });
      } catch (e) {
        final wasCancelled = _cancelledJobs.remove(id);
        _jobs[id]!.addAll(
          wasCancelled
              ? {
                  'state': 'cancelled',
                  'message':
                      'Arrêt demandé. Les voix déjà générées sont en cache ; relance le rendu pour reprendre.',
                }
              : {
                  'state': 'error',
                  'message': e.toString().replaceFirst('Bad state: ', ''),
                },
        );
      }
    });
    return {'job': id};
  }

  Future<Json> call(String route, [Json? payload]) async {
    final data = payload ?? {};
    await media.create(recursive: true);
    switch (route) {
      case '/health':
        return {'app': 'Explorons le Mali', 'engine': 'local'};
      case '/split':
        return {'scenes': splitShortScenes(data['script'] ?? '')};
      case '/ai':
        return OnlineServices.ai(data);
      case '/project/export':
        return exportProject(data);
      case '/project/import':
        return importProject(data);
      case '/search':
        return submit((progress) => search(data, progress));
      case '/outro-preview':
        final name = filename('png');
        await ScenePainter.outro(
          (data['text'] ?? 'Suis-nous pour la prochaine découverte.')
              .toString(),
          path(name),
          seriesTitle: data['series_title'] as String?,
          width: 432,
          height: 768,
        );
        return {'file': name};
      case '/preview':
        return preview(data);
      case '/video-preview':
        return transformed(data, (_, _) {}, preview: true);
      case '/render':
        return submit(
          (_) => render(data, (_, _) {}),
          cancellableRun: (progress, isCancelled) =>
              render(data, progress, isCancelled: isCancelled),
        );
      case '/creation-preview':
        return submit(
          (_) => render(data, (_, _) {}, shortPreview: true),
          cancellableRun: (progress, isCancelled) => render(
            data,
            progress,
            shortPreview: true,
            isCancelled: isCancelled,
          ),
        );
      case '/voice-preview':
        final selected = (data['voice'] ?? 'Henri').toString();
        final rate = speechRate(data['voice_rate']);
        final settings = Json.from(data['voice_custom_settings'] ?? {});
        final extension = selected.startsWith('localvoice:') ? 'wav' : 'mp3';
        final name =
            'voice_${sha256.convert(utf8.encode('$selected:$rate:${jsonEncode(settings)}:sample_v2'))}.$extension';
        if (!await File(path(name)).exists()) {
          await NativeVideo(
            (_, _) {},
            synthesizeVoice: synthesizeVoice,
            synthesizeLocalClone: synthesizeLocalClone,
          ).voice(
            'Bienvenue dans Explorons le Mali. Chaque lieu raconte une histoire, découvrons-la ensemble.',
            selected,
            path(name),
            rate: rate,
            cloneSettings: settings,
          );
        }
        return {'file': name};
      case '/transform':
        return submit((progress) => transformed(data, progress));
      case '/variants':
        return submit((progress) => variantGallery(data, progress));
      case '/variant-export':
        return submit((progress) => exportVariant(data, progress));
      default:
        final cancelMatch = RegExp(
          r'^/jobs/([a-f0-9]+)/cancel$',
        ).firstMatch(route);
        if (cancelMatch != null) {
          final id = cancelMatch.group(1)!;
          final job = _jobs[id];
          if (job == null || !{'queued', 'running'}.contains(job['state'])) {
            return {'ok': false};
          }
          _cancelledJobs.add(id);
          job['message'] = 'Arrêt en cours…';
          return {'ok': true};
        }
        if (route.startsWith('/jobs/')) {
          return Map<String, dynamic>.from(
            _jobs[route.substring(6)] ??
                {
                  'state': 'error',
                  'progress': 0,
                  'message':
                      'Ce traitement a été interrompu à la fermeture de l’application. Relance la génération.',
                },
          );
        }
        throw StateError('Opération locale inconnue : $route');
    }
  }

  static List<String> splitShortScenes(String script) {
    final clean = script
        .replaceAll('\r', '\n')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .trim();
    if (clean.isEmpty) return [];
    final result = <String>[];
    var current = <String>[], count = 0;
    for (final sentence in clean.split(RegExp(r'(?<=[.!?])\s+'))) {
      final size = sentence.split(RegExp(r'\s+')).length;
      if (current.isNotEmpty && count + size > 24) {
        result.add(current.join(' '));
        current = [];
        count = 0;
      }
      current.add(sentence);
      count += size;
    }
    if (current.isNotEmpty) result.add(current.join(' '));
    return result;
  }

  Future<Json> preview(Json data) async {
    final image = await asset(data['image']);
    final chunks = subtitleChunks(
      data['text'] ?? '',
      wordsPerGroup: captionGroupSize(data['caption_rhythm']),
    );
    final index = (data['chunk'] as int? ?? 0)
        .clamp(0, max(0, chunks.length - 1))
        .toInt();
    final classic = data['render_mode'] == 'Classique V2';
    final modern = data['modern_branding'] != false && !classic;
    final style =
        data['automatic_mode'] == false && sceneStyles.contains(data['style'])
        ? data['style'] as String
        : modern
        ? sceneStyles.first
        : sceneStyles[Random().nextInt(sceneStyles.length)];
    final name = filename('png');
    await ScenePainter.scene(
      image.path,
      classic ? (data['text'] ?? '') : (chunks.isEmpty ? '' : chunks[index]),
      classic || index == 0 || modern && index < 2 ? data['title'] : null,
      classic ? sceneStyles.first : style,
      path(name),
      classic: classic,
      modern: modern,
      sceneIndex: data['scene_index'] as int? ?? 0,
      sceneCount: data['scene_count'] as int? ?? 1,
      timelineProgress:
          ((data['scene_index'] as int? ?? 0) + index / max(1, chunks.length)) /
          max(1, data['scene_count'] as int? ?? 1),
      width: 432,
      height: 768,
    );
    return {'file': name};
  }

  Future<Json> render(
    Json data,
    RenderProgress progress, {
    bool shortPreview = false,
    bool Function()? isCancelled,
  }) async {
    final scenes = scriptScenes(data['script'] ?? '');
    final images = List<String>.from(data['images'] ?? []);
    if (scenes.isEmpty ||
        scenes.length != images.length ||
        images.any((s) => s.isEmpty)) {
      throw StateError('Il faut une image par scène avant le rendu.');
    }
    final paths = <String>[];
    for (final image in images) {
      paths.add((await asset(image)).path);
    }
    final temp = await Directory(
      '${storage().path}/render_${OnlineServices.id()}',
    ).create();
    final name = filename('mp4');
    try {
      final native = NativeVideo(
        progress,
        synthesizeVoice: synthesizeVoice,
        synthesizeLocalClone: synthesizeLocalClone,
        releaseLocalVoice: releaseLocalVoice,
        voiceCache: Directory('${storage().path}/voice_cache'),
      );
      await native.render(
        data,
        paths,
        path(name),
        temp,
        maxDuration: shortPreview ? 8 : null,
        isCancelled: isCancelled,
      );
      return {'file': name, 'timing_estimated': native.timingEstimated};
    } catch (_) {
      await File(path(name)).delete().catchError((_) => File(path(name)));
      rethrow;
    } finally {
      await releaseLocalVoice?.call();
      await temp.delete(recursive: true);
    }
  }

  Future<Json> transformed(
    Json data,
    RenderProgress progress, {
    bool preview = false,
  }) async {
    final source = await asset(data['source']);
    final temp = await Directory(
      '${storage().path}/transform_${OnlineServices.id()}',
    ).create();
    final name = filename(preview ? 'png' : 'mp4');
    try {
      await NativeVideo(
        progress,
      ).transform(source.path, data, path(name), temp, preview: preview);
      return {'file': name};
    } finally {
      await temp.delete(recursive: true);
    }
  }

  Future<Json> variantGallery(Json data, RenderProgress progress) async {
    final source = await asset(data['source']);
    final native = NativeVideo((_, _) {});
    final info = await native.probe(source.path);
    final duration = (info['duration'] as num).toDouble();
    planVariant(
      videoVariants.first.id,
      duration,
    ); // Validate before creating previews.
    final temp = await Directory(
      '${storage().path}/variants_${OnlineServices.id()}',
    ).create();
    final entries = <Json>[];
    try {
      for (var i = 0; i < videoVariants.length; i++) {
        final variant = videoVariants[i];
        final plan = planVariant(variant.id, duration);
        final key = sha256
            .convert(
              utf8.encode(
                jsonEncode({
                  'version': 1,
                  'source': data['source'],
                  'id': variant.id,
                  'segments': plan.segments.map((s) => s.toJson()).toList(),
                  'look': variant.look,
                  'logo': 'transparent_1',
                }),
              ),
            )
            .toString();
        final preview = 'variant_$key.mp4', poster = 'variant_$key.png';
        progress(
          'Aperçu ${i + 1}/${videoVariants.length} • ${variant.name}',
          i / videoVariants.length,
        );
        var valid = false;
        if (await File(path(preview)).exists()) {
          try {
            await native.probe(path(preview));
            valid = true;
          } catch (_) {
            /* Regenerate incomplete cache. */
          }
        }
        if (!valid) {
          final work = await Directory('${temp.path}/${variant.id}').create();
          await VariantRenderer(
            (message, fraction) => progress(
              'Aperçu ${i + 1}/${videoVariants.length} • $message',
              (i + fraction * .95) / videoVariants.length,
            ),
          ).render(source.path, variant.id, path(preview), work, preview: true);
          await work.delete(recursive: true);
        }
        final previewInfo = await native.probe(path(preview));
        if (!await File(path(poster)).exists()) {
          final at = ((previewInfo['duration'] as num).toDouble() * .4)
              .toStringAsFixed(3);
          await native.run([
            '-ss',
            at,
            '-i',
            path(preview),
            '-vf',
            'scale=216:384',
            '-frames:v',
            '1',
            '-update',
            '1',
            path(poster),
          ]);
        }
        entries.add({
          'id': variant.id,
          'name': variant.name,
          'description': variant.description,
          'preview_file': preview,
          'poster': poster,
          'duration': plan.duration,
          'preview_duration': previewInfo['duration'],
          'preview_start': plan.previewStart,
        });
      }
      return {'variants': entries, 'source': data['source']};
    } finally {
      await temp.delete(recursive: true);
    }
  }

  Future<Json> exportVariant(Json data, RenderProgress progress) async {
    final source = await asset(data['source']);
    final id = findVariant(data['variant_id']).id;
    final output = filename('mp4');
    final temp = await Directory(
      '${storage().path}/variant_export_${OnlineServices.id()}',
    ).create();
    try {
      await VariantRenderer(
        progress,
      ).render(source.path, id, path(output), temp);
      return {'file': output, 'variant_id': id, 'source': data['source']};
    } catch (_) {
      await File(path(output)).delete().catchError((_) => File(path(output)));
      rethrow;
    } finally {
      await temp.delete(recursive: true);
    }
  }

  Future<Json> search(Json data, RenderProgress progress) async {
    final scenes = scriptScenes(data['script'] ?? '');
    final images = <Json>[], avoided = <String>{};
    for (var i = 0; i < scenes.length; i++) {
      progress(
        'Recherche Wikimedia ${i + 1}/${scenes.length}',
        i / max(1, scenes.length),
      );
      final info = await OnlineServices.commons(scenes[i], avoided);
      if (info == null) {
        final name = filename('png');
        await ScenePainter.editorialCard(path(name));
        images.add({
          'file': name,
          'title': 'Carte éditoriale',
          'artist': '',
          'license': '',
          'page': '',
          'note':
              'Aucune photo suffisamment pertinente. Remplace cette carte si nécessaire.',
        });
      } else {
        avoided.add(info['title']);
        final raw = await OnlineServices.fetch(Uri.parse(info['url']));
        final name = await importBytes(raw, 'wikimedia.jpg');
        images.add({...info, 'file': name});
      }
      if (i < scenes.length - 1) {
        await Future<void>.delayed(const Duration(milliseconds: 1500));
      }
    }
    return {'images': images};
  }

  static void validateProject(Json data) {
    if (data['app'] != 'Explorons le Mali Studio' ||
        ![1, 2, 3].contains(data['version'])) {
      throw StateError('Projet Explorons le Mali v1, v2 ou v3 attendu.');
    }
    if (data['title'] != null && data['title'] is! String ||
        data['script'] != null && data['script'] is! String ||
        data['images'] is! List ||
        !(data['images'] as List).every((e) => e is String)) {
      throw StateError('Le projet contient des champs invalides.');
    }
    if (data['scene_settings'] != null &&
        (data['scene_settings'] is! List ||
            !(data['scene_settings'] as List).every((e) => e is Map))) {
      throw StateError('Réglages de scènes invalides.');
    }
  }

  Future<Json> exportProject(Json data) async {
    validateProject(data);
    final embedded = <String, String>{};
    for (final name in List<String>.from(data['images'])) {
      if (name.isNotEmpty) embedded[name] = base64Encode(await bytes(name));
    }
    return {...data, 'embedded_images': embedded};
  }

  Future<Json> importProject(Json data) async {
    validateProject(data);
    final embedded = Json.from(data['embedded_images'] ?? {}),
        images = <String>[],
        missing = <int>[];
    for (final name in List<String>.from(data['images'])) {
      String restored = '';
      if (embedded[name] is String) {
        restored = await importBytes(base64Decode(embedded[name]), name);
      } else if (name.isNotEmpty) {
        if (!name.contains('/') &&
            !name.contains('\\') &&
            await File(path(name)).exists()) {
          restored = name;
        } else if (await File(name).exists()) {
          restored = await importBytes(await File(name).readAsBytes(), name);
        }
      }
      images.add(restored);
      if (restored.isEmpty) missing.add(images.length);
    }
    final result = {...data, 'images': images, 'missing_images': missing};
    result.remove('embedded_images');
    return result;
  }
}
