import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:fluidaudio_dart/fluidaudio_dart.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import '../engine/local_engine.dart';
import '../engine/native_video.dart';
import '../engine/online_services.dart';
import 'types.dart';
import 'history_series.dart';
export 'types.dart';
export '../engine/editing.dart';
export '../engine/variant_plan.dart';
import '../engine/variant_plan.dart';
import '../engine/editing.dart';

const styles = [
  'Or & forêt',
  'Sable & nuit',
  'Bleu documentaire',
  'Rouge reportage',
  'Minimal lumineux',
];
const voices = [
  'Henri – voix masculine française',
  'Remy – voix masculine française',
  'Denise – voix féminine française',
  'Vivienne — voix féminine française',
  'Eloïse — voix féminine française',
];
const formats = ['Vertical 9:16', 'Carré 1:1', 'Paysage 16:9', 'Original'];
const filters = ['Aucun', 'Noir et blanc', 'Sépia', 'Chaud', 'Froid'];

String normalizeVoice(dynamic value) =>
    voices.contains(value) ||
        value is String && RegExp(r'^localvoice:[a-f0-9]{32}$').hasMatch(value)
    ? value as String
    : voices.first;

Json emptyProject() => {
  'app': 'Explorons le Mali Studio',
  'version': 3,
  'title': '',
  'script': '',
  'images': <String>[],
  'voice': voices.first,
  'voice_rate': 0,
  'voice_pause': .2,
  'voice_custom_settings': <String, dynamic>{
    'temperature': .7,
    'speed': 1.0,
    'volume': 1.0,
    'pause': .18,
    'normalize': true,
  },
  'automatic_mode': true,
  'scene_settings': <Json>[],
  'topic': '',
  'preparation_mode': 'Manuel',
  'ai_duration': '60 secondes',
  'ai_style': 'Documentaire',
  'ai_pace': 'Dynamique',
  'dialogue_mode': false,
  'voice2': voices[2],
  'render_mode': 'Sous-titres animés',
  'modern_branding': true,
  'transition': 'Fondu enchaîné',
  'transition_duration': .3,
  'camera_motion': 'Travelling alterné',
  'caption_rhythm': 'Naturel · 3 mots',
  'outro_card': true,
  'outro_text': 'Suis-nous pour la prochaine découverte.',
  'ai_extras': '',
  'image_credits': <Json>[],
};

List<String> splitScript(String text) => text
    .trim()
    .split(RegExp(r'\n\s*\n'))
    .where((s) => s.trim().isNotEmpty)
    .map((s) => s.trim())
    .toList();

class Studio extends ChangeNotifier {
  final VoiceSynthesizer? synthesizeVoice;
  Studio({this.synthesizeVoice});
  Json project = emptyProject();
  Json transform = {
    'source': '',
    'start': 0.0,
    'end': 0.0,
    'speed': 1.0,
    'target_duration': null,
    'format': formats.first,
    'filter': filters.first,
    'brightness': 1.0,
    'contrast': 1.0,
    'saturation': 1.0,
    'text': '',
    'text_position': 'Bas',
    'preview_time': 0.0,
  };
  String endpoint = 'https://api.openai.com/v1/chat/completions',
      model = '',
      apiKey = '';
  FluidPocketTts? _pocketTts;
  final Map<String, FluidPocketVoice> _loadedClones = {};
  List<Json> customVoiceProfiles = [];
  Json? localVoiceHealth;
  String status = 'Studio autonome • prêt à raconter le Mali.',
      error = '',
      preview = '',
      videoPreview = '';
  List<Json> variants = [];
  String selectedVariant = '',
      variantSource = '',
      exportedVariant = '',
      exportedVariantSource = '';
  bool get hasVariantExport =>
      output.isNotEmpty &&
      selectedVariant.isNotEmpty &&
      selectedVariant == exportedVariant &&
      variantSource == exportedVariantSource;
  String outroPreview = '';
  String creationPreview = '', voicePreview = '';
  bool previewTimingEstimated = false;
  String _pendingPreviewSignature = '', _creationPreviewSignature = '';
  bool get hasCurrentCreationPreview =>
      creationPreview.isNotEmpty &&
      _creationPreviewSignature == jsonEncode(project);
  String editPrompt = '', editResult = '', sourceName = '';
  String output = '', job = '', jobKind = '', projectName = 'Nouveau projet';
  bool busy = false, ready = false;
  double progress = 0;
  int selected = 0, caption = 0, revision = 0;
  Timer? _saveTimer;
  bool _disposed = false;
  late Directory storage;
  late final LocalEngine engine = LocalEngine(
    () => storage,
    synthesizeVoice: synthesizeVoice,
    synthesizeLocalClone: _synthesizeLocalClone,
    releaseLocalVoice: _releasePocketTts,
  );
  bool get localVoiceConnected => localVoiceHealth != null;

  Future<void> _synthesizeLocalClone(
    String text,
    String profileId,
    String output,
    Json settings,
    RenderProgress renderProgress,
  ) async {
    final tts =
        _pocketTts ??
        await _createPocketTts(
          report: (message, fraction) =>
              renderProgress(message, fraction * .06),
        );
    renderProgress('Préparation de la référence vocale…', .07);
    final voice =
        _loadedClones[profileId] ??
        await _loadClone(profileId, tts, renderProgress);
    renderProgress('Synthèse locale de la narration…', .1);
    final audio = await tts.synthesizeWithVoice(
      text,
      voice,
      temperature: (settings['temperature'] as num? ?? .7).toDouble(),
    );
    await File(output).writeAsBytes(audio, flush: true);
  }

  Future<FluidPocketTts> _createPocketTts({
    void Function(String message, double fraction)? report,
  }) async {
    final tts = await FluidPocketTts.create(
      onProgress: (update) {
        progress = update.fraction;
        final message = switch (update.phase) {
          DownloadPhase.compiling => 'Préparation du modèle vocal français…',
          DownloadPhase.downloading =>
            'Téléchargement du modèle vocal français…',
          DownloadPhase.listing => 'Recherche du modèle vocal français…',
          DownloadPhase.completed => 'Modèle vocal français chargé.',
          DownloadPhase.failed =>
            update.errorMessage ?? 'Échec du modèle vocal.',
        };
        status = message;
        changed();
        report?.call(message, update.fraction);
      },
    );
    _pocketTts = tts;
    progress = 0;
    localVoiceHealth = {'device': Platform.isIOS ? 'iPhone' : 'cet appareil'};
    return tts;
  }

  Future<void> _releasePocketTts() async {
    final tts = _pocketTts;
    _pocketTts = null;
    await tts?.dispose();
  }

  Future<Json> connectLocalVoice() async {
    if (_pocketTts == null) await _createPocketTts();
    await refreshLocalVoices();
    return localVoiceHealth!;
  }

  Future<void> refreshLocalVoices() async {
    final file = File('${storage.path}/voice_profiles.json');
    if (await file.exists()) {
      customVoiceProfiles = [
        for (final item in jsonDecode(await file.readAsString()) as List)
          Json.from(item),
      ];
      var migrated = false;
      for (final profile in customVoiceProfiles) {
        if (profile['local_filename'] == null) {
          final oldPath = profile['local_file']?.toString() ?? '';
          profile['local_filename'] = oldPath.split(RegExp(r'[/\\]')).last;
          profile.remove('local_file');
          migrated = true;
        }
      }
      if (migrated) await _saveLocalVoices();
    } else {
      customVoiceProfiles = [];
    }
    changed();
  }

  Future<void> _saveLocalVoices() async {
    await File(
      '${storage.path}/voice_profiles.json',
    ).writeAsString(jsonEncode(customVoiceProfiles), flush: true);
  }

  String _voiceAudioPath(Json profile) {
    final storedName =
        profile['local_filename']?.toString() ??
        profile['local_file']?.toString() ??
        '${profile['id']}.${profile['original_extension'] ?? 'wav'}';
    final filename = storedName.split(RegExp(r'[/\\]')).last;
    if (filename.isEmpty || filename == '.' || filename == '..') {
      throw StateError(
        'Le profil ne contient pas de nom d’échantillon valide.',
      );
    }
    return '${storage.path}/voice_profiles/$filename';
  }

  Future<void> createCustomVoice({
    required String name,
    required String filename,
    required Uint8List audio,
    required bool consent,
  }) async {
    if (!consent) throw StateError('Autorisation vocale requise.');
    final id = OnlineServices.id();
    final extension = filename.split('.').last.toLowerCase();
    final directory = Directory('${storage.path}/voice_profiles');
    await directory.create(recursive: true);
    final localFile = File('${directory.path}/$id.$extension');
    await localFile.writeAsBytes(audio, flush: true);
    customVoiceProfiles.add({
      'id': id,
      'name': name,
      'original_extension': extension,
      'duration': '',
      'local_filename': localFile.uri.pathSegments.last,
    });
    await _saveLocalVoices();
    await refreshLocalVoices();
  }

  Future<void> renameCustomVoice(String id, String name) async {
    for (final profile in customVoiceProfiles) {
      if (profile['id'] == id) profile['name'] = name;
    }
    await _saveLocalVoices();
    await refreshLocalVoices();
  }

  Future<void> deleteCustomVoice(String id) async {
    final profile = customVoiceProfiles.where((p) => p['id'] == id).firstOrNull;
    if (profile != null) {
      final path = _voiceAudioPath(profile);
      if (await File(path).exists()) await File(path).delete();
    }
    final normalized = File('${storage.path}/voice_profiles/$id.reference.wav');
    if (await normalized.exists()) await normalized.delete();
    customVoiceProfiles.removeWhere((p) => p['id'] == id);
    _loadedClones.remove(id);
    await _saveLocalVoices();
    if (project['voice'] == 'localvoice:$id') project['voice'] = voices.first;
    await refreshLocalVoices();
    changed();
  }

  Future<void> previewCustomVoiceOriginal(String id) async {
    final profile = customVoiceProfiles.firstWhere((p) => p['id'] == id);
    final path = _voiceAudioPath(profile);
    if (!await File(path).exists()) {
      throw StateError(
        'L’échantillon de ce profil est absent. Réimporte le fichier audio pour recréer la voix.',
      );
    }
    final extension = profile['original_extension']?.toString() ?? 'wav';
    final bytes = await File(path).readAsBytes();
    final name = 'reference_$id.$extension';
    final media = Directory('${storage.path}/media');
    await media.create(recursive: true);
    await File('${media.path}/$name').writeAsBytes(bytes, flush: true);
    await openMedia(name);
  }

  Future<void> previewCustomVoice(String id, String text, Json settings) async {
    final tts = _pocketTts ?? await _createPocketTts();
    final voice = _loadedClones[id] ?? await _loadClone(id, tts);
    final bytes = await tts.synthesizeWithVoice(
      text,
      voice,
      temperature: (settings['temperature'] as num? ?? .7).toDouble(),
    );
    final name = 'clone_preview_${OnlineServices.id()}.wav';
    final media = Directory('${storage.path}/media');
    await media.create(recursive: true);
    await File('${media.path}/$name').writeAsBytes(bytes, flush: true);
    await openMedia(name);
  }

  Future<FluidPocketVoice> _loadClone(
    String id,
    FluidPocketTts tts, [
    RenderProgress? renderProgress,
  ]) async {
    final profile = customVoiceProfiles.firstWhere((p) => p['id'] == id);
    final source = _voiceAudioPath(profile);
    if (!await File(source).exists()) {
      throw StateError(
        'L’échantillon « ${profile['name']} » est introuvable sur cet appareil. Réimporte le fichier audio pour recréer ce profil.',
      );
    }
    final normalized = '${storage.path}/voice_profiles/$id.reference.wav';
    final normalizedFile = File(normalized);
    if (await normalizedFile.exists()) await normalizedFile.delete();
    renderProgress?.call('Normalisation de l’échantillon audio…', .075);
    final session = await FFmpegKit.executeWithArguments([
      '-y',
      '-i',
      source,
      '-vn',
      '-ac',
      '1',
      '-ar',
      '24000',
      '-c:a',
      'pcm_s16le',
      '-t',
      '10',
      '-f',
      'wav',
      normalized,
    ]);
    if (!ReturnCode.isSuccess(await session.getReturnCode())) {
      await normalizedFile.delete().catchError((_) => normalizedFile);
      final logs = await session.getAllLogsAsString() ?? '';
      throw StateError(
        'Impossible de préparer l’échantillon audio : ${logs.substring(logs.length > 700 ? logs.length - 700 : 0)}',
      );
    }
    renderProgress?.call('Clonage de la voix locale…', .085);
    final voice = await tts.cloneVoiceFromFile(normalized);
    _loadedClones[id] = voice;
    return voice;
  }

  Json? get historyEpisode => project['history_episode'] is Map
      ? Json.from(project['history_episode'])
      : null;

  Json historyVisualAt(int i) {
    final visuals = historyEpisode?['scenes'] as List? ?? [];
    return i < visuals.length ? Json.from(visuals[i]) : {};
  }

  void _updateHistoryVisuals(List<Json> visuals) {
    final episode = historyEpisode;
    if (episode != null) {
      project['history_episode'] = {...episode, 'scenes': visuals};
    }
  }

  void importHistoryEpisode(Json episode) {
    final entries = List<Json>.from(episode['scenes']);
    project = {
      ...emptyProject(),
      'voice': project['voice'],
      'voice_rate': project['voice_rate'],
      'voice_pause': project['voice_pause'],
      'voice_custom_settings': project['voice_custom_settings'],
      'title': episode['title'],
      'script': entries.map((entry) => entry['narration']).join('\n\n'),
      'images': List.filled(entries.length, ''),
      'history_episode': {
        ...episode,
        'scenes': [
          for (final entry in entries) {...entry}..remove('narration'),
        ],
      },
      'outro_card': false,
    };
    projectName = 'S${episode['season']} · É${episode['number']}';
    selected = caption = 0;
    preview = creationPreview = '';
    output = exportedVariant = exportedVariantSource = '';
    error = '';
    revision++;
    status = 'Épisode importé. Ajoute les images des scènes.';
    changed();
  }

  Future<void> addEpisodeImages() => action(() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.image,
      allowMultiple: true,
    );
    if (picked == null) return;
    final slots = <String, int>{
      for (var i = 0; i < scenes.length; i++)
        if (historyVisualAt(i)['image'] case final String name)
          name.toLowerCase(): i,
    };
    final files = <int, PlatformFile>{};
    for (final file in picked.files) {
      final slot = slots[file.name.toLowerCase()];
      if (slot == null) {
        throw StateError('« ${file.name} » ne correspond à aucun nom attendu.');
      }
      if (files.containsKey(slot)) {
        throw StateError('Plusieurs fichiers pour la scène ${slot + 1}.');
      }
      files[slot] = file;
    }
    final list = List.generate(recordCount, imageAt);
    final credits = List.generate(list.length, (i) {
      final previous = project['image_credits'] as List;
      return i < previous.length ? Json.from(previous[i]) : <String, dynamic>{};
    });
    for (final entry in files.entries) {
      final file = entry.value;
      list[entry.key] = await engine.importBytes(
        file.bytes ?? await File(file.path!).readAsBytes(),
        file.name,
      );
      final visual = historyVisualAt(entry.key);
      credits[entry.key] = {
        'title': visual['image_kind'],
        'note': visual['image_credit'],
      };
      project['images'] = List<String>.of(list);
      project['image_credits'] = List<Json>.of(credits);
      preview = '';
    }
    status = '$illustratedSceneCount/${scenes.length} scènes illustrées.';
  });

  String mediaPath(String name) => engine.path(name);
  List<String> get scenes => splitScript(project['script'] as String);
  List<String> get images => List<String>.from(project['images']);
  int get recordCount =>
      scenes.length > images.length ? scenes.length : images.length;
  String imageAt(int i) => i >= 0 && i < images.length ? images[i] : '';
  List<int> get missingImageIndices => [
    for (var i = 0; i < scenes.length; i++)
      if (imageAt(i).trim().isEmpty) i,
  ];
  int get illustratedSceneCount => scenes.length - missingImageIndices.length;
  List<String> get captions {
    if (selected >= scenes.length) return [''];
    final result = subtitleChunks(
      scenes[selected],
      wordsPerGroup: captionGroupSize(project['caption_rhythm']),
    );
    return result.isEmpty ? [''] : result;
  }

  void addScene(String text) {
    final count = recordCount;
    final texts = List.generate(
      count,
      (i) => i < scenes.length ? scenes[i] : 'Texte à compléter.',
    );
    final list = List.generate(count, imageAt);
    texts.add(text);
    list.add('');
    project.addAll({'script': texts.join('\n\n'), 'images': list});
    revision++;
    changed();
  }

  Json sceneSetting(int i) {
    final values = List<dynamic>.from(project['scene_settings']);
    return i < values.length
        ? Json.from(values[i])
        : {'style': null, 'duration': null};
  }

  void changed({bool persist = true}) {
    if (_disposed) return;
    notifyListeners();
    if (persist && ready) {
      _saveTimer?.cancel();
      _saveTimer = Timer(const Duration(milliseconds: 500), () async {
        try {
          await _persist();
        } catch (_) {
          /* Explicit save remains available. */
        }
      });
    }
  }

  Future<void> _saveQueue = Future<void>.value();
  Future<void> flush() => ready ? _persist() : Future<void>.value();
  Future<void> _persist() {
    final next = _saveQueue
        .catchError((Object _) {})
        .then((_) => _writeDraft());
    _saveQueue = next;
    return next;
  }

  Future<void> _writeDraft() async {
    final file = File('${storage.path}/studio.json');
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(
      jsonEncode({
        'project': project,
        'transform': transform,
        'engine': 'local',
        'endpoint': endpoint,
        'model': model,
        'job': job,
        'jobKind': jobKind,
        'output': output,
        'projectName': projectName,
        'sourceName': sourceName,
        'variants': variants,
        'variantSource': variantSource,
        'selectedVariant': selectedVariant,
        'exportedVariant': exportedVariant,
        'exportedVariantSource': exportedVariantSource,
      }),
    );
    if (Platform.isWindows && await file.exists()) await file.delete();
    await temporary.rename(file.path);
  }

  Future<void> init() async {
    try {
      storage = await getApplicationSupportDirectory();
      await storage.create(recursive: true);
      final file = File('${storage.path}/studio.json');
      if (await file.exists()) {
        final saved = Json.from(jsonDecode(await file.readAsString()));
        project = {...emptyProject(), ...Json.from(saved['project'])};
        project['voice'] = normalizeVoice(project['voice']);
        transform.addAll(Json.from(saved['transform'] ?? {}));

        endpoint = saved['endpoint'] ?? endpoint;
        model = saved['model'] ?? '';
        job = saved['job'] ?? '';
        jobKind = saved['jobKind'] ?? '';
        output = saved['output'] ?? '';
        projectName = saved['projectName'] ?? projectName;
        sourceName = saved['sourceName'] ?? '';
        variants = [
          for (final v in saved['variants'] as List? ?? []) Json.from(v),
        ];
        variantSource = saved['variantSource'] ?? '';
        selectedVariant = saved['selectedVariant'] ?? '';
        exportedVariant = saved['exportedVariant'] ?? '';
        exportedVariantSource = saved['exportedVariantSource'] ?? '';
        if (variantSource != transform['source']) {
          variants = [];
          selectedVariant = '';
        }
        status = 'Brouillon restauré • montage sur cet appareil.';
        if (saved['engine'] != 'local') {
          final backup = File('${storage.path}/studio_before_local.json');
          if (!await backup.exists()) await file.copy(backup.path);
          final oldImages = List<String>.from(project['images']);
          final migrated = <String>[];
          for (final name in oldImages) {
            String local = '';
            final candidates = [
              if (name.isNotEmpty) name,
              if (Platform.isMacOS && name.isNotEmpty)
                '${Directory.current.parent.path}/flutter_backend/data/$name',
            ];
            for (final candidate in candidates) {
              final source = File(candidate);
              if (await source.exists()) {
                local = await engine.importBytes(
                  await source.readAsBytes(),
                  name,
                );
                break;
              }
            }
            migrated.add(local);
          }
          project['legacy_images'] = oldImages;
          project['images'] = migrated;
          if (missingImageIndices.isNotEmpty) {
            status =
                'Script restauré. Réimporte les images de l’ancien projet pour les conserver sur cet appareil.';
          }
          output = '';
          transform['source'] = '';
        }
        if (job.isNotEmpty) {
          job = '';
          status =
              'Brouillon restauré. Relance le traitement interrompu à la fermeture de l’application.';
        }
      }
      await refreshLocalVoices();
    } catch (e) {
      error = 'Restauration du brouillon impossible : $e';
    }
    ready = true;
    changed(persist: false);
  }

  void setProject(String key, dynamic value) {
    project[key] = value;
    changed();
  }

  void setTransform(String key, dynamic value) {
    transform[key] = value;
    changed();
  }

  Future<Uint8List> request(String path) async {
    if (!path.startsWith('/assets/')) {
      throw StateError('Lecture locale inconnue.');
    }
    return engine.bytes(path.substring(8));
  }

  Future<Json> api(String path, [Json? data]) => engine.call(path, data);
  Future<void> action(Future<void> Function() run) async {
    if (busy) return;
    busy = true;
    error = '';
    progress = 0;
    changed();
    try {
      await run();
    } catch (e) {
      if (e is SocketException || e is TimeoutException) {
        final usesLocalVoice =
            (project['voice']?.toString() ?? '').startsWith('localvoice:') ||
            (project['voice2']?.toString() ?? '').startsWith('localvoice:');
        error = usesLocalVoice
            ? 'Échec de la synthèse locale. Vérifie que le modèle vocal français a été préparé sur cet appareil. Détail : $e'
            : 'Connexion Internet indisponible pour cette fonction en ligne. Le montage reste sur cet appareil. Détail : $e';
      } else {
        error = '$e'.replaceFirst('Bad state: ', '');
      }
      status = error;
    } finally {
      busy = false;
      changed();
    }
  }

  Future<void> resumeJob() => action(poll);

  Future<void> cancelActiveJob() async {
    if (job.isEmpty) return;
    await api('/jobs/$job/cancel');
    status =
        'Arrêt demandé. Le rendu s’arrêtera à la fin de la scène en cours.';
    changed();
  }

  Future<Json?> pickUpload({bool video = false}) async {
    final picked = await FilePicker.platform.pickFiles(
      type: video ? FileType.video : FileType.image,
    );
    if (picked == null) return null;
    final file = picked.files.single;
    final raw = file.bytes ?? await File(file.path!).readAsBytes();
    final result = await apiUpload(raw, file.name);
    return {...result, 'name': file.name};
  }

  Future<Json> apiUpload(Uint8List raw, String name) async {
    final video = RegExp(
      r'\.(mp4|mov|mkv|avi|m4v)$',
      caseSensitive: false,
    ).hasMatch(name);
    final file = await engine.importBytes(raw, name, video: video);
    if (video) {
      return {
        'file': file,
        ...await NativeVideo((_, _) {}).probe(mediaPath(file)),
      };
    }
    return {'file': file};
  }

  Future<void> addImages() => action(() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.image,
      allowMultiple: true,
    );
    if (picked == null) return;
    final list = images;
    for (final file in picked.files) {
      status = 'Import de ${file.name}…';
      changed();
      final result = await apiUpload(
        file.bytes ?? await File(file.path!).readAsBytes(),
        file.name,
      );
      final missing = list.indexOf('');
      if (missing >= 0) {
        list[missing] = result['file'];
      } else {
        list.add(result['file']);
      }
      project['images'] = List<String>.from(
        list,
      ); // Keep successfully uploaded media on partial failure.
    }
    status =
        '$illustratedSceneCount/${scenes.length} scènes illustrées. Images importées.';
  });
  Future<void> replaceImage(int i) => action(() async {
    final value = await pickUpload();
    if (value == null) return;
    final list = images;
    while (list.length <= i) {
      list.add('');
    }
    list[i] = value['file'];
    project['images'] = list;
    preview = '';
    final credits = List<dynamic>.from(project['image_credits'] ?? []);
    if (i < credits.length) credits[i] = {};
    project['image_credits'] = credits;
    selected = i;
    caption = 0;
    status =
        'Image de la scène ${i + 1} enregistrée • '
        '$illustratedSceneCount/${scenes.length} scènes illustrées.';
  });
  void reorder(int oldIndex, int newIndex) {
    if (newIndex > oldIndex) newIndex--;
    final texts = scenes, list = List.generate(recordCount, imageAt);
    final paired = texts.length == list.length;
    final opts = List.generate(list.length, sceneSetting);
    final credits = List.generate(list.length, (i) {
      final c = project['image_credits'] as List;
      return i < c.length ? c[i] : <String, dynamic>{};
    });
    if (historyEpisode != null) {
      final visuals = List.generate(list.length, historyVisualAt);
      visuals.insert(newIndex, visuals.removeAt(oldIndex));
      _updateHistoryVisuals(visuals);
    }
    list.insert(newIndex, list.removeAt(oldIndex));
    opts.insert(newIndex, opts.removeAt(oldIndex));
    credits.insert(newIndex, credits.removeAt(oldIndex));
    if (paired) {
      texts.insert(newIndex, texts.removeAt(oldIndex));
      project['script'] = texts.join('\n\n');
      revision++;
    }
    project.addAll({
      'images': list,
      'scene_settings': opts,
      'image_credits': credits,
    });
    selected = newIndex;
    preview = '';
    changed();
  }

  void removeImage(int i) {
    final list = List.generate(recordCount, imageAt), texts = scenes;
    if (texts.length == list.length) {
      texts.removeAt(i);
      project['script'] = texts.join('\n\n');
      revision++;
    }
    if (historyEpisode != null) {
      _updateHistoryVisuals(
        List.generate(list.length, historyVisualAt)..removeAt(i),
      );
    }
    final opts = List.generate(list.length, sceneSetting)..removeAt(i);
    final credits = List<dynamic>.from(project['image_credits'] ?? []);
    if (i < credits.length) credits.removeAt(i);
    list.removeAt(i);
    project.addAll({
      'images': list,
      'scene_settings': opts,
      'image_credits': credits,
    });
    selected = 0;
    preview = '';
    changed();
  }

  void clearImages() {
    project.addAll({
      'images': <String>[],
      'scene_settings': <Json>[],
      'image_credits': <Json>[],
    });
    preview = '';
    selected = 0;
    changed();
  }

  void editScene(
    int i, {
    String? text,
    String? style,
    double? duration,
    bool clearDuration = false,
    bool automaticStyle = false,
  }) {
    if (text != null) {
      final texts = scenes;
      if (i == texts.length) {
        texts.add(text);
      } else {
        texts[i] = text;
      }
      project['script'] = texts.join('\n\n');
      revision++;
    }
    final opts = List.generate(
      scenes.length > images.length ? scenes.length : images.length,
      sceneSetting,
    );
    if (automaticStyle) {
      opts[i]['style'] = null;
    } else if (style != null) {
      opts[i]['style'] = style;
    }
    if (duration != null || clearDuration) opts[i]['duration'] = duration;
    project['scene_settings'] = opts;
    preview = '';
    changed();
  }

  Future<void> previewOutro() => action(() async {
    final ending = episodeEnding(historyEpisode);
    final result = await api('/outro-preview', {
      'text': ending?.message ?? project['outro_text'],
      'series_title': ending?.title,
    });
    outroPreview = result['file'];
    status = 'Aperçu de la carte de fin.';
  });
  Future<void> previewScene(int i) => action(() async {
    if (imageAt(i).isEmpty) throw StateError('Ajoute une image à cette scène.');
    selected = i;
    status = 'Préparation de l’aperçu de la scène ${i + 1}…';
    changed();
    final result = await api('/preview', {
      'image': imageAt(i),
      'text': i < scenes.length ? scenes[i] : '',
      'title': i == 0 ? projectOpeningTitle(project) : '',
      'style': sceneSetting(i)['style'],
      'automatic_mode': project['automatic_mode'],
      'chunk': caption,
      'render_mode': project['render_mode'],
      'modern_branding': project['modern_branding'],
      'caption_rhythm': project['caption_rhythm'],
      'scene_index': i,
      'scene_count': scenes.length,
    });
    preview = result['file'];
    status = 'Aperçu de la scène ${i + 1}.';
  });
  Future<void> startJob(String path, Json data, String kind) async {
    if (job.isNotEmpty) {
      throw StateError(
        'Un rendu est déjà en cours. Reprends son suivi dans la barre de statut.',
      );
    }
    final result = await api(path, data);
    job = result['job'];
    jobKind = kind;
    await _persist();
    await poll();
  }

  Future<void> poll() async {
    while (job.isNotEmpty && !_disposed) {
      final result = await api('/jobs/$job');
      progress = (result['progress'] as num? ?? 0).toDouble() / 100;
      status = result['message'] ?? '';
      changed();
      if (result['state'] == 'error') {
        job = '';
        throw StateError(status);
      }
      if (result['state'] == 'cancelled') {
        job = '';
        status = result['message'] ?? 'Rendu arrêté.';
        break;
      }
      if (result['state'] == 'done') {
        final data = Json.from(result['result']);
        if (jobKind == 'search') {
          final values = List<Json>.from(
            (data['images'] as List).map((e) => Json.from(e)),
          );
          project['images'] = values.map((e) => e['file'] as String).toList();
          project['image_credits'] = values;
          preview = '';
        } else if (jobKind == 'variants') {
          variants = [for (final v in data['variants'] as List) Json.from(v)];
          variantSource = data['source'];
          selectedVariant = '';
          status =
              'Dix variantes prêtes. Compare les aperçus et choisis ta version.';
        } else if (jobKind == 'variant-export') {
          output = data['file'];
          exportedVariant = data['variant_id'];
          exportedVariantSource = data['source'];
          status =
              'Vidéo ${findVariant(exportedVariant).name} prête à enregistrer.';
        } else if (jobKind == 'creation-preview') {
          creationPreview = data['file'];
          _creationPreviewSignature = _pendingPreviewSignature;
          previewTimingEstimated = data['timing_estimated'] == true;
          status = previewTimingEstimated
              ? 'Aperçu prêt • synchronisation estimée (repères vocaux indisponibles).'
              : 'Aperçu prêt • sous-titres synchronisés avec la voix.';
        } else {
          output = data['file'];
          exportedVariant = '';
          exportedVariantSource = '';
          if (data['timing_estimated'] == true) {
            status =
                'Vidéo prête • synchronisation estimée (repères vocaux indisponibles).';
          }
        }
        job = '';
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
  }

  String get currentAmbiance {
    if (project['render_mode'] == 'Classique V2' ||
        project['modern_branding'] == false) {
      return 'Personnalisée';
    }
    for (final entry in editingPresets.entries) {
      if (entry.value.entries.every((v) => project[v.key] == v.value)) {
        return entry.key;
      }
    }
    return 'Personnalisée';
  }

  void applyAmbiance(String name) {
    final preset = editingPresets[name];
    if (preset == null) return;
    project.addAll({
      ...preset,
      'modern_branding': true,
      'render_mode': 'Sous-titres animés',
    });
    caption = 0;
    preview = '';
    status = 'Ambiance $name appliquée. Les réglages restent modifiables.';
    changed();
  }

  Future<void> openMedia(String name) async {
    final file = await engine.asset(name);
    final result = await OpenFilex.open(file.path);
    if (result.type != ResultType.done) throw StateError(result.message);
  }

  Future<void> listenVoice() => action(() async {
    status = 'Préparation de l’extrait vocal…';
    changed();
    final result = await api('/voice-preview', {
      'voice': project['voice'],
      'voice_rate': project['voice_rate'],
      'voice_custom_settings': Json.from(
        project['voice_custom_settings'] ?? {},
      ),
    });
    voicePreview = result['file'];
    await openMedia(voicePreview);
    status = 'Extrait de la voix sélectionnée • débit actuel.';
  });

  Future<void> previewCreation({bool open = true}) => action(() async {
    if (scenes.isEmpty || imageAt(0).isEmpty) {
      throw StateError(
        'Ajoute le texte et l’image du premier plan pour créer un aperçu.',
      );
    }
    var count = 0;
    while (count < scenes.length && imageAt(count).isNotEmpty) {
      count++;
    }
    _pendingPreviewSignature = jsonEncode(project);
    await startJob('/creation-preview', {
      ...project,
      'script': scenes.take(count).join('\n\n'),
      'images': images.take(count).toList(),
    }, 'creation-preview');
    if (open && creationPreview.isNotEmpty) await openMedia(creationPreview);
  });

  Future<void> replayCreationPreview() => action(() async {
    if (!hasCurrentCreationPreview) {
      throw StateError('Régénère l’aperçu avec les réglages actuels.');
    }
    await openMedia(creationPreview);
  });

  Future<void> render() => action(() async {
    if (scenes.isEmpty) {
      throw StateError('Écris le script avant de générer la vidéo.');
    }
    final missing = missingImageIndices;
    if (missing.isNotEmpty) {
      throw StateError(
        'Image manquante pour les scènes : '
        '${missing.map((i) => i + 1).join(', ')}. '
        'Choisis « Remplacer l’image » pour chacune de ces scènes.',
      );
    }
    if (images.length > scenes.length) {
      throw StateError(
        '${images.length - scenes.length} image(s) sans scène. '
        'Ajoute leur narration ou retire ces images avant le rendu.',
      );
    }
    await startJob('/render', project, 'render');
  });
  Future<void> searchImages() => action(() async {
    if (scenes.isEmpty) {
      throw StateError('Écris ton script avant la recherche.');
    }
    await startJob('/search', {'script': project['script']}, 'search');
  });
  Future<void> prepareArticle() => action(() async {
    final text = project['script'].toString().trim();
    if (text.isEmpty) throw StateError('Colle ton actualité dans le script.');
    const intro = 'Bienvenue dans Le Mali en une minute !';
    final result = await api('/split', {
      'script': text.toLowerCase().startsWith(intro.toLowerCase())
          ? text
          : '$intro\n\n$text',
    });
    project['script'] = (result['scenes'] as List).join('\n\n');
    revision++;
    await startJob('/search', {'script': project['script']}, 'search');
  });
  Future<void> splitScenes() => action(() async {
    final result = await api('/split', {'script': project['script']});
    project['script'] = (result['scenes'] as List).join('\n\n');
    revision++;
    status = 'Scènes courtes préparées. Vérifie la correspondance des images.';
  });
  Json get aiConfig => {'endpoint': endpoint, 'model': model, 'key': apiKey};
  Future<void> generateAi() => action(() async {
    if ((project['topic'] as String).trim().isEmpty) {
      throw StateError('Indique un sujet.');
    }
    status = 'L’assistant prépare le script…';
    changed();
    final data = await api('/ai', {
      ...aiConfig,
      'topic': project['topic'],
      'duration': project['ai_duration'],
      'style': project['ai_style'],
      'pace': project['ai_pace'],
    });
    project.addAll({
      'title': data['title'],
      'script': data['script'],
      'ai_extras': data['extras'],
      'images': <String>[],
      'scene_settings': <Json>[],
      'image_credits': <Json>[],
    });
    project['preparation_mode'] = "IA — à partir d'un sujet";
    preview = '';
    revision++;
    status = 'Script prêt. Vérifie les faits et ajoute les illustrations.';
  });
  Future<void> importVideo() => action(() async {
    final result = await pickUpload(video: true);
    if (result == null) return;
    sourceName = result['name'];
    transform.addAll({
      'source': result['file'],
      'start': 0.0,
      'end': result['duration'],
      'source_duration': result['duration'],
      'preview_time': 0.0,
    });
    revision++;
    await _previewVideo();
    status =
        'Vidéo importée • ${(result['duration'] as num).toStringAsFixed(1)} s';
  });
  Future<void> _previewVideo() async {
    final data = await api('/video-preview', transform);
    videoPreview = data['file'];
  }

  Future<void> previewVideo() => action(_previewVideo);
  Future<void> transformVideo() => action(() async {
    if (transform['source'] == '') throw StateError('Importe une vidéo.');
    await startJob('/transform', transform, 'transform');
  });
  Future<void> prepareVideoVariants({bool pickVideo = true}) =>
      action(() async {
        if (pickVideo) {
          final result = await pickUpload(video: true);
          if (result == null) return;
          sourceName = result['name'];
          transform.addAll({
            'source': result['file'],
            'source_duration': result['duration'],
          });
        }
        if ((transform['source'] ?? '').toString().isEmpty) {
          throw StateError('Importe une vidéo pour comparer les variantes.');
        }
        variants = [];
        selectedVariant = '';
        exportedVariant = '';
        variantSource = transform['source'];
        videoPreview = '';
        await startJob('/variants', {'source': variantSource}, 'variants');
      });

  void chooseVariant(String id) {
    findVariant(id);
    if (!variants.any((v) => v['id'] == id)) return;
    selectedVariant = id;
    status =
        '${findVariant(id).name} sélectionnée. Tu peux exporter cette version.';
    changed();
  }

  Future<void> playVariant(String id) => action(() async {
    final entry = variants.firstWhere(
      (v) => v['id'] == id,
      orElse: () => throw StateError('Prépare à nouveau les aperçus.'),
    );
    await openMedia(entry['preview_file']);
  });

  Future<void> exportSelectedVariant() => action(() async {
    if (selectedVariant.isEmpty || variantSource.isEmpty) {
      throw StateError('Choisis une variante après avoir comparé les aperçus.');
    }
    await startJob('/variant-export', {
      'source': variantSource,
      'variant_id': selectedVariant,
    }, 'variant-export');
  });

  Future<void> transformAutomatically({bool pickVideo = true}) => action(
    () async {
      if (pickVideo) {
        final result = await pickUpload(video: true);
        if (result == null) return;
        sourceName = result['name'];
        transform.addAll({
          'source': result['file'],
          'source_duration': result['duration'],
        });
      }
      if ((transform['source'] ?? '').toString().isEmpty) {
        throw StateError('Choisis une vidéo pour commencer.');
      }
      transform.addAll({
        'start': 0.0,
        'end': transform['source_duration'],
        'format': formats.first,
        'filter': 'Chaud',
        'brightness': 1.05,
        'contrast': 1.10,
        'saturation': 1.08,
        'speed': 1.0,
        'target_duration': null,
        'text': '',
        'preview_time': 0.0,
        'explorons_relook': true,
      });
      videoPreview = '';
      revision++;
      status = 'Nouveau cadrage, rythme visuel et signature Explorons…';
      changed();
      await startJob('/transform', transform, 'transform');
      await _previewVideo();
      status =
          'Transformation terminée • logo Explorons présent du début à la fin.';
    },
  );

  Future<void> suggestEdit() => action(() async {
    if (editPrompt.trim().isEmpty) {
      throw StateError('Décris ton objectif de montage.');
    }
    final result = await api('/ai', {
      ...aiConfig,
      'task': 'edit',
      'prompt': editPrompt,
    });
    editResult = result['text'];
  });
  Future<void> saveProject() => action(() async {
    final data = images.any((e) => e.isNotEmpty)
        ? await api('/project/export', project)
        : project;
    final raw = Uint8List.fromList(
      utf8.encode(const JsonEncoder.withIndent('  ').convert(data)),
    );
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Enregistrer le projet portable',
      fileName: switch (historyEpisode) {
        final Json episode =>
          'mali-origines-S${episode['season']}-E${episode['number']}.json',
        null => 'explorons_mali.json',
      },
      type: FileType.custom,
      allowedExtensions: ['json'],
      bytes: raw,
    );
    if (path != null) {
      if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
        await File(path).writeAsBytes(raw);
      }
      projectName = path.split(Platform.pathSeparator).last;
      status = 'Projet enregistré avec ses images.';
    }
  });
  Future<void> loadProject({bool episodeOnly = false}) => action(() async {
    final picked = await FilePicker.platform.pickFiles(
      dialogTitle: episodeOnly ? 'Sélectionner un fichier d’épisode' : null,
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (picked == null) return;
    final file = picked.files.single;
    final raw = file.bytes ?? await File(file.path!).readAsBytes();
    final content = jsonDecode(utf8.decode(raw));
    if (content is! Json) {
      throw const FormatException('Le fichier doit contenir un objet JSON.');
    }
    if (content['format'] == historyEpisodeFormat) {
      importHistoryEpisode(validateHistoryEpisode(content));
      return;
    }
    if (episodeOnly && content['history_episode'] is! Map) {
      throw const FormatException('Sélectionne un fichier JSON de la série.');
    }
    final data = await api('/project/import', content);
    project = {...emptyProject(), ...data};
    project['voice'] = normalizeVoice(project['voice']);
    projectName = file.name;
    selected = caption = 0;
    preview = '';
    if (historyEpisode != null) {
      creationPreview = '';
      output = exportedVariant = exportedVariantSource = '';
    }
    revision++;
    final missing = data['missing_images'] as List? ?? [];
    status = missing.isEmpty
        ? 'Projet ouvert.'
        : 'Images à réimporter aux scènes : ${missing.join(", ")}.';
  });
  Future<void> download({bool open = false}) => action(() async {
    if (output.isEmpty) throw StateError('Aucune vidéo exportée.');
    status = 'Enregistrement de la vidéo sur cet appareil…';
    changed();
    final file = await engine.asset(output);
    if (open) {
      final result = await OpenFilex.open(file.path);
      if (result.type != ResultType.done) throw StateError(result.message);
    } else {
      final raw = await file.readAsBytes();
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Enregistrer la vidéo',
        fileName: 'explorons_mali.mp4',
        bytes: raw,
        type: FileType.custom,
        allowedExtensions: ['mp4'],
      );
      if (path != null &&
          (Platform.isMacOS || Platform.isWindows || Platform.isLinux)) {
        await file.copy(path);
      }
    }
    status = 'Vidéo disponible.';
  });
  void reset() {
    project = emptyProject();
    projectName = 'Nouveau projet';
    selected = 0;
    preview = '';
    revision++;
    creationPreview = '';
    voicePreview = '';
    status = 'Nouveau projet.';
    changed();
  }

  @override
  void dispose() {
    _disposed = true;
    _saveTimer?.cancel();
    _pocketTts?.dispose();
    super.dispose();
  }
}
