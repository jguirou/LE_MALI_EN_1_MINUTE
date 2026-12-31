import 'dart:math' as math;
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import '../core/studio.dart';
import '../core/history_series.dart';
import 'theme.dart' show forest, gold;

class Workspace extends StatefulWidget {
  const Workspace({super.key, required this.studio});
  final Studio studio;
  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> with WidgetsBindingObserver {
  Studio get s => widget.studio;
  int page = 0;
  final selectedRows = <int>{};
  final scroll = ScrollController();
  final voiceRecorder = AudioRecorder();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      s.flush().catchError((Object _) {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    scroll.dispose();
    voiceRecorder.dispose();
    super.dispose();
  }

  void navigate(int value) {
    setState(() => page = value);
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> confirm(String title, String message, VoidCallback run) async {
    final answer = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Continuer'),
          ),
        ],
      ),
    );
    if (answer == true) run();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: s,
    builder: (context, _) => LayoutBuilder(
      builder: (context, box) {
        final desktop = box.maxWidth >= 1000;
        return Scaffold(
          body: SafeArea(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (desktop) sidebar(),
                Expanded(
                  child: Column(
                    children: [
                      topbar(desktop),
                      Expanded(
                        child: !s.ready
                            ? const Center(child: CircularProgressIndicator())
                            : SingleChildScrollView(
                                controller: scroll,
                                padding: EdgeInsets.all(desktop ? 32 : 18),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 1500,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (s.error.isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            bottom: 18,
                                          ),
                                          child: Material(
                                            color: const Color(0xFFFFEAE5),
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            child: Padding(
                                              padding: const EdgeInsets.all(16),
                                              child: Row(
                                                children: [
                                                  const Icon(
                                                    Icons.error_outline,
                                                    color: Color(0xFFAB403A),
                                                  ),
                                                  const SizedBox(width: 12),
                                                  Expanded(
                                                    child: SelectableText(
                                                      s.error,
                                                    ),
                                                  ),
                                                  IconButton(
                                                    onPressed: () {
                                                      s.error = '';
                                                      s.changed();
                                                    },
                                                    icon: const Icon(
                                                      Icons.close,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      if (page == 0)
                                        creation(desktop)
                                      else if (page == 1)
                                        transformer(desktop)
                                      else
                                        settings(),
                                      const SizedBox(height: 24),
                                    ],
                                  ),
                                ),
                              ),
                      ),
                      statusbar(),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: desktop
              ? null
              : NavigationBar(
                  selectedIndex: page,
                  onDestinationSelected: navigate,
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.auto_awesome_motion_outlined),
                      selectedIcon: Icon(Icons.auto_awesome_motion),
                      label: 'Créer',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.tune),
                      label: 'Transformer',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.settings_outlined),
                      label: 'Réglages',
                    ),
                  ],
                ),
        );
      },
    ),
  );
  Widget sidebar() => Container(
    width: 228,
    color: forest,
    padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Image.asset('assets/logo.png', width: 64, height: 64),
        const SizedBox(height: 18),
        const Text(
          'EXPLORONS\nLE MALI',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            fontSize: 22,
            height: 1.2,
            letterSpacing: 1,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'LE STUDIO CRÉATIF',
          style: TextStyle(
            fontSize: 10,
            letterSpacing: 2,
            color: Color(0xFFDDBF7A),
          ),
        ),
        const SizedBox(height: 46),
        nav(0, Icons.auto_awesome_motion_outlined, 'Créer une vidéo'),
        const SizedBox(height: 10),
        nav(1, Icons.tune, 'Transformer'),
        const SizedBox(height: 10),
        nav(2, Icons.settings_outlined, 'Réglages'),
        const Spacer(),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: .06),
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.public, color: Color(0xFFDDBF7A)),
              SizedBox(height: 12),
              Text(
                'Une histoire.\nMille découvertes.',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(height: 8),
              Text(
                'Des récits qui font rayonner le Mali.',
                style: TextStyle(
                  color: Color(0xFFB9C9BA),
                  fontSize: 12,
                  height: 1.6,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const Text(
          'STUDIO  /  VERSION 1.6',
          style: TextStyle(
            fontSize: 9,
            letterSpacing: 1.4,
            color: Color(0xFF9CAE9F),
          ),
        ),
      ],
    ),
  );
  Widget nav(int index, IconData icon, String label) => Material(
    color: page == index ? const Color(0xFF315747) : Colors.transparent,
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      onTap: () => navigate(index),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        child: Row(
          children: [
            Icon(
              icon,
              color: page == index
                  ? const Color(0xFFE4C785)
                  : const Color(0xFFB9C9BA),
              size: 21,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: page == index ? FontWeight.w700 : FontWeight.w400,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  Widget topbar(bool desktop) => Container(
    padding: EdgeInsets.symmetric(horizontal: desktop ? 32 : 18, vertical: 14),
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(bottom: BorderSide(color: Color(0xFFE7E9E1))),
    ),
    child: Row(
      children: [
        if (!desktop) ...[
          Image.asset('assets/logo.png', width: 34, height: 34),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  'MON ESPACE DE CRÉATION',
                  'ATELIER DE MONTAGE',
                  'MON STUDIO',
                ][page],
                style: const TextStyle(
                  fontSize: 10,
                  letterSpacing: 1.8,
                  fontWeight: FontWeight.w700,
                  color: forest,
                ),
              ),
              if (desktop)
                Text(
                  s.projectName,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF7A877E),
                  ),
                ),
            ],
          ),
        ),
        const Tooltip(
          message: 'Images, montage et export sur cet appareil',
          child: Row(
            children: [
              Icon(Icons.offline_bolt_outlined, size: 17, color: forest),
              SizedBox(width: 6),
              Text('Autonome', style: TextStyle(fontSize: 12, color: forest)),
            ],
          ),
        ),
        if (page == 0) ...[
          const SizedBox(width: 12),
          IconButton(
            tooltip: 'Ouvrir un projet',
            onPressed: s.busy ? null : s.loadProject,
            icon: const Icon(Icons.folder_open_outlined),
          ),
          IconButton(
            tooltip: 'Enregistrer le projet portable',
            onPressed: s.busy ? null : s.saveProject,
            icon: const Icon(Icons.save_outlined),
          ),
        ],
      ],
    ),
  );
  Widget statusbar() => Container(
    color: Colors.white,
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (s.busy)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: LinearProgressIndicator(
              value: s.progress > 0 ? s.progress : null,
              color: gold,
              backgroundColor: const Color(0xFFEEEDE5),
            ),
          ),
        Row(
          children: [
            Icon(
              s.error.isNotEmpty
                  ? Icons.error_outline
                  : s.busy
                  ? Icons.hourglass_top
                  : Icons.check_circle_outline,
              size: 15,
              color: forest,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                s.status,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11),
              ),
            ),
            if (s.error.isNotEmpty)
              TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('L’action n’a pas abouti'),
                    content: SingleChildScrollView(
                      child: SelectableText(s.error),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Fermer'),
                      ),
                    ],
                  ),
                ),
                child: const Text('Détails'),
              ),
            if (s.job.isNotEmpty && !s.busy)
              TextButton(
                onPressed: s.resumeJob,
                child: const Text('Reprendre le suivi'),
              ),
            if (s.busy &&
                s.job.isNotEmpty &&
                (s.jobKind == 'render' || s.jobKind == 'creation-preview'))
              TextButton.icon(
                onPressed: s.cancelActiveJob,
                icon: const Icon(Icons.stop_circle_outlined, size: 16),
                label: const Text('Arrêter'),
              ),
          ],
        ),
      ],
    ),
  );
  Widget heading(String eyebrow, String title, String subtitle) => Padding(
    padding: const EdgeInsets.only(bottom: 26),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          eyebrow,
          style: const TextStyle(
            fontSize: 10,
            letterSpacing: 2,
            color: gold,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 9),
        Text(title, style: Theme.of(context).textTheme.headlineLarge),
        const SizedBox(height: 9),
        Text(
          subtitle,
          style: const TextStyle(
            color: Color(0xFF78847B),
            fontSize: 14,
            height: 1.6,
          ),
        ),
      ],
    ),
  );
  Widget card(
    String number,
    String title,
    String subtitle,
    List<Widget> children,
  ) => Container(
    margin: const EdgeInsets.only(bottom: 18),
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xFFE4E7DE)),
    ),
    child: Material(
      color: Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F0E5),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  number,
                  style: const TextStyle(
                    color: gold,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF829084),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          ...children,
        ],
      ),
    ),
  );
  Widget field(
    String label,
    String value,
    ValueChanged<String> onChanged, {
    int lines = 1,
    bool secret = false,
    String? hint,
    String? id,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextFormField(
      key: ValueKey('${id ?? label}-${s.revision}'),
      initialValue: value,
      onChanged: onChanged,
      maxLines: secret ? 1 : lines,
      obscureText: secret,
      enabled: !s.busy,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        alignLabelWithHint: lines > 1,
      ),
    ),
  );
  Widget choice(
    String label,
    dynamic value,
    List<String> values,
    ValueChanged<String> change,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: DropdownButtonFormField<String>(
      key: ValueKey('$label-$value'),
      initialValue: values.contains(value) ? value : values.first,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: values
          .map(
            (v) => DropdownMenuItem(
              value: v,
              child: Text(v, overflow: TextOverflow.ellipsis),
            ),
          )
          .toList(),
      onChanged: s.busy
          ? null
          : (v) {
              if (v != null) change(v);
            },
    ),
  );
  Widget button(
    String label,
    IconData icon,
    VoidCallback run, {
    bool primary = false,
  }) => primary
      ? FilledButton.icon(
          onPressed: s.busy ? null : run,
          icon: Icon(icon, size: 18),
          label: Text(label),
        )
      : OutlinedButton.icon(
          onPressed: s.busy ? null : run,
          icon: Icon(icon, size: 18),
          label: Text(label),
        );

  List<String> get voiceLabels => [
    ...voices,
    for (final profile in s.customVoiceProfiles)
      '🎙 ${profile['name']} · ${profile['id'].toString().substring(0, 4)}',
  ];

  String voiceLabelFor(String? id) {
    if (voices.contains(id)) return id!;
    if (id is String && id.startsWith('localvoice:')) {
      final profileId = id.substring('localvoice:'.length);
      for (final profile in s.customVoiceProfiles) {
        if (profile['id'] == profileId) {
          return '🎙 ${profile['name']} · ${profileId.substring(0, 4)}';
        }
      }
      return 'Voix locale hors ligne · ${profileId.substring(0, math.min(4, profileId.length))}';
    }
    return voices.first;
  }

  String voiceIdForLabel(String label) {
    for (final profile in s.customVoiceProfiles) {
      final id = profile['id'].toString();
      if (label == '🎙 ${profile['name']} · ${id.substring(0, 4)}') {
        return 'localvoice:$id';
      }
    }
    return label;
  }

  Widget localVoiceControls() {
    final settings = Json.from(s.project['voice_custom_settings'] ?? {});
    final temperature = (settings['temperature'] as num? ?? .7).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Expressivité · ${temperature.toStringAsFixed(2)}'),
        Slider(
          min: .2,
          max: 1.2,
          divisions: 20,
          value: temperature.clamp(.2, 1.2),
          onChanged: s.busy
              ? null
              : (v) => s.setProject('voice_custom_settings', {
                  ...settings,
                  'temperature': v,
                }),
        ),
        const Text(
          'La voix et son échantillon restent enregistrés sur cet appareil.',
        ),
      ],
    );
  }

  Future<void> prepareOfflineVoiceModel() async {
    try {
      await s.action(() async {
        final health = await s.connectLocalVoice();
        s.status = 'Moteur vocal français prêt sur ${health['device']}.';
      });
      if (s.error.isNotEmpty && mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(s.error)));
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> addVoiceProfile(Uint8List audio, String filename) async {
    final name = TextEditingController(text: filename.split('.').first);
    var consent = false;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: const Text('Créer une voix personnalisée'),
          content: SizedBox(
            width: 500,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Nom du profil'),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Échantillon recommandé : 5 à 10 secondes, une seule personne, sans musique. L’échantillon est conservé sur cet appareil et traité localement.',
                  style: TextStyle(height: 1.45),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: consent,
                  onChanged: (v) => setDialog(() => consent = v == true),
                  title: const Text(
                    'Je possède l’autorisation d’utiliser et de reproduire cette voix.',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: consent && name.text.trim().isNotEmpty
                  ? () => Navigator.pop(ctx, true)
                  : null,
              child: const Text('Créer le profil'),
            ),
          ],
        ),
      ),
    );
    if (accepted == true) {
      await s.action(() async {
        await s.createCustomVoice(
          name: name.text.trim(),
          filename: filename,
          audio: audio,
          consent: true,
        );
        s.status =
            'Profil vocal « ${name.text.trim()} » enregistré sur cet appareil.';
      });
    }
    name.dispose();
  }

  Future<void> importVoiceProfile() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['wav', 'mp3', 'm4a'],
      withData: true,
    );
    if (picked == null) return;
    final file = picked.files.single;
    final bytes =
        file.bytes ??
        (file.path != null ? await File(file.path!).readAsBytes() : null);
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Impossible de lire l’échantillon audio.');
    }
    await addVoiceProfile(bytes, file.name);
  }

  Future<void> recordVoiceProfile(StateSetter setDialog) async {
    if (!await voiceRecorder.hasPermission()) {
      throw StateError(
        'Autorise l’accès au microphone pour enregistrer une voix.',
      );
    }
    final temp = await getTemporaryDirectory();
    final file =
        '${temp.path}/mali_voice_${DateTime.now().millisecondsSinceEpoch}.wav';
    await voiceRecorder.start(
      const RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: 24000,
        numChannels: 1,
      ),
      path: file,
    );
    setDialog(() {});
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Enregistrement en cours. Arrête-le après 5 à 10 secondes.',
        ),
      ),
    );
  }

  Future<void> openVoiceManager() async {
    final testText = TextEditingController(
      text:
          'Bonjour, bienvenue dans Explorons le Mali. Découvrons ensemble une nouvelle histoire.',
    );
    String? selectedId;
    bool recording = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: const Text('Voix personnalisées'),
          content: SizedBox(
            width: 650,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    s.localVoiceConnected
                        ? 'Moteur vocal français prêt sur cet appareil.'
                        : 'Le modèle français sera préparé sur cet appareil lors de la première utilisation.',
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          try {
                            await importVoiceProfile();
                            setDialog(() {});
                          } catch (e) {
                            if (ctx.mounted) {
                              ScaffoldMessenger.of(
                                ctx,
                              ).showSnackBar(SnackBar(content: Text('$e')));
                            }
                          }
                        },
                        icon: const Icon(Icons.audio_file),
                        label: const Text('Importer WAV / MP3 / M4A'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          try {
                            await recordVoiceProfile(setDialog);
                            setDialog(() => recording = true);
                          } catch (e) {
                            if (ctx.mounted) {
                              ScaffoldMessenger.of(
                                ctx,
                              ).showSnackBar(SnackBar(content: Text('$e')));
                            }
                          }
                        },
                        icon: const Icon(Icons.mic),
                        label: const Text('Enregistrer au micro'),
                      ),
                      if (recording)
                        FilledButton.icon(
                          onPressed: () async {
                            final path = await voiceRecorder.stop();
                            setDialog(() => recording = false);
                            if (path != null) {
                              final bytes = await File(path).readAsBytes();
                              await addVoiceProfile(
                                bytes,
                                'enregistrement.wav',
                              );
                              setDialog(() {});
                            }
                          },
                          icon: const Icon(Icons.stop),
                          label: const Text('Arrêter et sauvegarder'),
                        ),
                      IconButton(
                        onPressed: () async {
                          await s.refreshLocalVoices();
                          setDialog(() {});
                        },
                        tooltip: 'Actualiser les profils',
                        icon: const Icon(Icons.refresh),
                      ),
                    ],
                  ),
                  if (recording)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'Parle 5 à 10 secondes, sans musique ni autre voix.',
                      ),
                    ),
                  const Divider(height: 24),
                  if (s.customVoiceProfiles.isEmpty)
                    const Text(
                      'Aucun profil vocal. Importe un échantillon ou enregistre une voix autorisée.',
                    ),
                  for (final profile in s.customVoiceProfiles)
                    Card(
                      child: ListTile(
                        selected: selectedId == profile['id'],
                        onTap: () => setDialog(
                          () => selectedId = profile['id'].toString(),
                        ),
                        leading: const Icon(Icons.record_voice_over),
                        title: Text(profile['name'].toString()),
                        subtitle: Text(
                          'Échantillon audio • stocké sur cet appareil',
                        ),
                        trailing: Wrap(
                          children: [
                            IconButton(
                              tooltip: 'Écouter l’original',
                              onPressed: () async {
                                try {
                                  await s.previewCustomVoiceOriginal(
                                    profile['id'].toString(),
                                  );
                                } catch (e) {
                                  ScaffoldMessenger.of(
                                    context,
                                  ).showSnackBar(SnackBar(content: Text('$e')));
                                }
                              },
                              icon: const Icon(Icons.play_circle_outline),
                            ),
                            IconButton(
                              tooltip: 'Renommer',
                              onPressed: () async {
                                final controller = TextEditingController(
                                  text: profile['name'].toString(),
                                );
                                final newName = await showDialog<String>(
                                  context: ctx,
                                  builder: (d) => AlertDialog(
                                    title: const Text('Renommer le profil'),
                                    content: TextField(controller: controller),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(d),
                                        child: const Text('Annuler'),
                                      ),
                                      FilledButton(
                                        onPressed: () => Navigator.pop(
                                          d,
                                          controller.text.trim(),
                                        ),
                                        child: const Text('Enregistrer'),
                                      ),
                                    ],
                                  ),
                                );
                                controller.dispose();
                                if (newName != null && newName.isNotEmpty) {
                                  await s.action(
                                    () => s.renameCustomVoice(
                                      profile['id'].toString(),
                                      newName,
                                    ),
                                  );
                                  setDialog(() {});
                                }
                              },
                              icon: const Icon(Icons.edit_outlined),
                            ),
                            IconButton(
                              tooltip: 'Supprimer',
                              onPressed: () async {
                                final yes = await showDialog<bool>(
                                  context: ctx,
                                  builder: (d) => AlertDialog(
                                    title: const Text('Supprimer ce profil ?'),
                                    content: const Text(
                                      'Le profil et son échantillon seront supprimés de cet appareil.',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(d, false),
                                        child: const Text('Annuler'),
                                      ),
                                      FilledButton(
                                        onPressed: () => Navigator.pop(d, true),
                                        child: const Text('Supprimer'),
                                      ),
                                    ],
                                  ),
                                );
                                if (yes == true) {
                                  await s.action(
                                    () => s.deleteCustomVoice(
                                      profile['id'].toString(),
                                    ),
                                  );
                                  if (selectedId == profile['id'])
                                    selectedId = null;
                                  setDialog(() {});
                                }
                              },
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (s.localVoiceConnected &&
                      s.customVoiceProfiles.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: testText,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Texte d’aperçu',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: selectedId == null
                              ? null
                              : () async {
                                  try {
                                    await s.action(
                                      () => s.previewCustomVoiceOriginal(
                                        selectedId!,
                                      ),
                                    );
                                  } catch (e) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text('$e')),
                                    );
                                  }
                                  setDialog(() {});
                                },
                          icon: const Icon(Icons.headphones),
                          label: const Text('Préécouter l’original'),
                        ),
                        FilledButton.icon(
                          onPressed: selectedId == null
                              ? null
                              : () async {
                                  try {
                                    await s.action(
                                      () => s.previewCustomVoice(
                                        selectedId!,
                                        testText.text.trim(),
                                        Json.from(
                                          s.project['voice_custom_settings'] ??
                                              {},
                                        ),
                                      ),
                                    );
                                  } catch (e) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text('$e')),
                                    );
                                  }
                                },
                          icon: const Icon(Icons.volume_up),
                          label: const Text('Générer et écouter'),
                        ),
                        OutlinedButton.icon(
                          onPressed: selectedId == null
                              ? null
                              : () {
                                  s.setProject(
                                    'voice',
                                    'localvoice:$selectedId',
                                  );
                                  Navigator.pop(ctx);
                                },
                          icon: const Icon(Icons.check_circle_outline),
                          label: const Text('Utiliser pour la vidéo'),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 4),
                  const Text(
                    'Les fichiers et le profil restent sur cet appareil. Ils ne sont pas inclus dans le projet vidéo.',
                    style: TextStyle(fontSize: 12, height: 1.5),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                if (recording) await voiceRecorder.stop();
                Navigator.pop(ctx);
              },
              child: const Text('Fermer'),
            ),
          ],
        ),
      ),
    );
    testText.dispose();
  }

  Widget actions(List<Widget> children) =>
      Wrap(spacing: 10, runSpacing: 10, children: children);
  Future<void> showSeriesOutline() => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text(historySeriesName),
      content: SizedBox(
        width: 520,
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: historySeasons.length,
          itemBuilder: (_, index) {
            final (end, title) = historySeasons[index];
            final start = index == 0 ? 0 : historySeasons[index - 1].$1;
            return ExpansionTile(
              title: Text('Saison ${index + 1} · $title'),
              subtitle: Text('Épisodes ${start + 1} à $end'),
              children: [
                for (var i = start; i < end; i++)
                  ListTile(
                    dense: true,
                    title: Text('${i + 1}. ${historyEpisodes[i]}'),
                  ),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Fermer'),
        ),
      ],
    ),
  );

  Future<void> openEpisodeFile() async {
    final revision = s.revision;
    await s.loadProject(episodeOnly: true);
    if (mounted && revision != s.revision) {
      setState(selectedRows.clear);
    }
  }

  Widget historySeriesPanel(Json? episode) => card(
    'SÉRIE',
    historySeriesName,
    episode == null
        ? '12 saisons · 100 épisodes, de la préhistoire au Mali contemporain'
        : 'Saison ${episode['season']} · Épisode ${episode['number']} / ${historyEpisodes.length} · ${s.project['title']}',
    [
      actions([
        button('Sommaire', Icons.list_alt, showSeriesOutline),
        button(
          'Ouvrir un fichier .json',
          Icons.file_open_outlined,
          openEpisodeFile,
          primary: true,
        ),
      ]),
      if (episode != null)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Couverture, TikTok, musique et sources'),
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Titre à l’écran'),
              subtitle: SelectableText(episodeOpeningTitle(episode)),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Ambiance musicale'),
              subtitle: SelectableText(episode['music']),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Description TikTok'),
              subtitle: SelectableText(tiktokText(episode)),
              trailing: IconButton(
                tooltip: 'Copier la description et les hashtags',
                icon: const Icon(Icons.copy),
                onPressed: () =>
                    Clipboard.setData(ClipboardData(text: tiktokText(episode))),
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Sources historiques'),
              subtitle: SelectableText(
                (episode['sources'] as List).join('\n\n'),
              ),
            ),
          ],
        ),
    ],
  );

  String tiktokText(Json episode) => [
    episode['tiktok_caption'],
    (episode['hashtags'] as List).join(' '),
  ].where((part) => part.toString().isNotEmpty).join('\n\n');

  Widget creation(bool wide) {
    final episode = s.historyEpisode;
    final ending = episodeEnding(episode);
    final outroKey = ending == null ? 'outro_card' : 'series_outro_card';
    final showEnding = s.project[outroKey] != false;
    final editor = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        historySeriesPanel(episode),
        if (episode == null)
          card(
            '01',
            'Le point de départ',
            'D’un sujet à une histoire qui se partage.',
            [
              choice(
                'Préparation',
                s.project['preparation_mode'],
                ['Manuel', "IA — à partir d'un sujet"],
                (v) => s.setProject('preparation_mode', v),
              ),
              if (s.project['preparation_mode'] != 'Manuel') ...[
                field(
                  'De quoi parle ta vidéo ?',
                  s.project['topic'],
                  (v) => s.setProject('topic', v),
                  hint: 'Ex. : les manuscrits de Tombouctou',
                ),
                choice(
                  'Durée visée',
                  s.project['ai_duration'],
                  ['30 secondes', '60 secondes', '90 secondes', '3 minutes'],
                  (v) => s.setProject('ai_duration', v),
                ),
                choice(
                  'Style éditorial',
                  s.project['ai_style'],
                  ['Documentaire', 'Historique', 'Éducatif', 'Narratif'],
                  (v) => s.setProject('ai_style', v),
                ),
                choice('Rythme', s.project['ai_pace'], [
                  'Dynamique',
                  'Calme et posé',
                ], (v) => s.setProject('ai_pace', v)),
                button(
                  'Préparer avec l’IA',
                  Icons.auto_awesome,
                  () => confirm(
                    'Préparer un nouveau script',
                    'Le nouveau contenu remplacera le script et les images du projet actuel.',
                    s.generateAi,
                  ),
                  primary: true,
                ),
                const SizedBox(height: 12),
              ],
              field(
                'Titre de la vidéo',
                s.project['title'],
                (v) => s.setProject('title', v),
                hint: 'Une histoire commence par un titre',
              ),
              field(
                'Script • un paragraphe = une scène',
                s.project['script'],
                (v) => s.setProject('script', v),
                lines: 9,
                hint:
                    'Raconte ton histoire…\n\nUne ligne vide ouvre une nouvelle scène.',
              ),
              button(
                'Préparer une actualité (V2)',
                Icons.newspaper_outlined,
                () => confirm(
                  'Préparer l’actualité',
                  'Cette préparation ajoute l’introduction, découpe le texte en scènes courtes et remplace les images par une recherche Wikimedia.',
                  s.prepareArticle,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  const Icon(Icons.notes, size: 16, color: gold),
                  Text(
                    '${s.scenes.length} scènes  ·  ${s.project['script'].toString().split(RegExp(r'\s+')).where((v) => v.isNotEmpty).length} mots',
                    style: const TextStyle(fontSize: 12),
                  ),
                  TextButton(
                    onPressed: s.busy ? null : s.splitScenes,
                    child: const Text('Découpe courte'),
                  ),
                ],
              ),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text(
                  'Accroches, idées d’images & texte TikTok',
                  style: TextStyle(fontSize: 13),
                ),
                children: [
                  field(
                    'Contenus complémentaires',
                    s.project['ai_extras'],
                    (v) => s.setProject('ai_extras', v),
                    lines: 8,
                  ),
                  button(
                    'Copier',
                    Icons.copy,
                    () => Clipboard.setData(
                      ClipboardData(text: s.project['ai_extras']),
                    ),
                  ),
                ],
              ),
            ],
          ),
        card(
          '02',
          'Le fil de ton histoire',
          'Une image par scène. Réorganise-les par glisser-déposer.',
          [
            if (episode != null)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'Touche le texte d’une scène pour modifier sa narration.',
                ),
              ),
            actions([
              button(
                episode == null
                    ? 'Importer des images'
                    : 'Importer les images nommées',
                Icons.add_photo_alternate_outlined,
                episode == null ? s.addImages : s.addEpisodeImages,
                primary: true,
              ),
              if (episode == null)
                button('Ajouter une scène', Icons.add, addSceneDialog),
              if (episode == null)
                button(
                  'Wikimedia',
                  Icons.public,
                  () => confirm(
                    'Rechercher des illustrations',
                    'Cette recherche remplacera les images actuelles. Les sources et licences seront conservées dans le projet.',
                    s.searchImages,
                  ),
                ),
              if (selectedRows.isNotEmpty)
                button(
                  'Retirer la sélection (${selectedRows.length})',
                  Icons.delete_sweep_outlined,
                  () {
                    for (final i
                        in selectedRows.toList()
                          ..sort((a, b) => b.compareTo(a))) {
                      if (i < s.recordCount) s.removeImage(i);
                    }
                    setState(selectedRows.clear);
                  },
                ),
              if (s.images.isNotEmpty)
                button(
                  'Tout retirer',
                  Icons.delete_outline,
                  () => confirm(
                    'Retirer toutes les images',
                    'Le script est conservé.',
                    s.clearImages,
                  ),
                ),
            ]),
            const SizedBox(height: 18),
            if (s.images.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(26),
                decoration: BoxDecoration(
                  color: const Color(0xFFFAFAF6),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE5E8DD)),
                ),
                child: const Column(
                  children: [
                    Icon(Icons.collections_outlined, size: 34, color: gold),
                    SizedBox(height: 10),
                    Text(
                      'Donne une image à chaque idée.',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Importe tes photos ou lance une recherche Wikimedia.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: Color(0xFF829084)),
                    ),
                  ],
                ),
              ),
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: s.recordCount,
              onReorderItem: s.busy
                  ? (_, _) {}
                  : (oldIndex, newIndex) {
                      selectedRows.clear();
                      s.reorder(
                        oldIndex,
                        newIndex > oldIndex ? newIndex + 1 : newIndex,
                      );
                    },
              itemBuilder: (context, i) => sceneTile(i),
            ),
            if (s.scenes.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  s.missingImageIndices.isEmpty
                      ? '${s.illustratedSceneCount}/${s.scenes.length} scènes illustrées • Prêt pour le rendu.'
                      : '${s.missingImageIndices.length} image(s) à ajouter • scènes ${s.missingImageIndices.map((i) => i + 1).join(', ')}.',
                  style: TextStyle(
                    color: s.missingImageIndices.isEmpty
                        ? forest
                        : const Color(0xFFAB6734),
                    fontSize: 12,
                  ),
                ),
              ),
            const SizedBox(height: 12),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Habillage automatique',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                s.project['modern_branding'] != false
                    ? 'Une signature cohérente et des durées adaptées à la narration.'
                    : 'Styles aléatoires et durées adaptées à la narration.',
                style: TextStyle(fontSize: 12),
              ),
              value: s.project['automatic_mode'],
              onChanged: s.busy
                  ? null
                  : (v) => s.setProject('automatic_mode', v),
            ),
          ],
        ),
        card(
          '03',
          'La voix & la touche finale',
          'Une narration française, un format prêt à partager.',
          [
            const Text(
              'Une ambiance en un geste',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final name in editingPresets.keys)
                  ChoiceChip(
                    label: Text(name),
                    selected: s.currentAmbiance == name,
                    onSelected: s.busy ? null : (_) => s.applyAmbiance(name),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 16),
              child: Text(
                s.currentAmbiance == 'Personnalisée'
                    ? 'Ambiance personnalisée • tes réglages sont conservés.'
                    : '${s.currentAmbiance} • transitions, caméra et sous-titres coordonnés. Tu peux affiner chaque réglage.',
                style: const TextStyle(fontSize: 12, height: 1.6),
              ),
            ),
            choice('Rendu', s.project['render_mode'], [
              'Sous-titres animés',
              'Classique V2',
            ], (v) => s.setProject('render_mode', v)),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Identité visuelle moderne',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Logo de l’app et sous-titres contrastés, sans compteur ni repère de montage.',
                style: TextStyle(fontSize: 12),
              ),
              value:
                  s.project['modern_branding'] != false &&
                  s.project['render_mode'] != 'Classique V2',
              onChanged: s.busy || s.project['render_mode'] == 'Classique V2'
                  ? null
                  : (v) => s.setProject('modern_branding', v),
            ),
            choice(
              'Enchaînement entre les plans',
              s.project['transition'] ?? transitions.first,
              transitions,
              (v) => s.setProject('transition', v),
            ),
            if (transitionFilter(s.project['transition']) != null ||
                s.project['transition'] == 'Fondu au noir')
              choice(
                'Durée de transition',
                '${s.project['transition_duration'] ?? .3} s',
                const ['0.15 s', '0.3 s', '0.45 s', '0.6 s'],
                (v) => s.setProject(
                  'transition_duration',
                  double.parse(v.split(' ').first),
                ),
              ),
            choice(
              'Mouvement des images',
              s.project['camera_motion'] ?? cameraMotions.first,
              cameraMotions,
              (v) => s.setProject('camera_motion', v),
            ),
            choice(
              'Rythme des sous-titres',
              s.project['caption_rhythm'] ?? captionRhythms.first,
              captionRhythms,
              (v) {
                s.caption = 0;
                s.setProject('caption_rhythm', v);
              },
            ),
            const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: Text(
                'Coupe franche pour un récit net, fondu pour une ambiance documentaire. '
                'Les coupes rythmées alternent les cadrages toutes les 2,5 s. '
                'La narration reste entière. Traitement sur l’appareil, sans IA.',
                style: TextStyle(fontSize: 12, height: 1.7),
              ),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(
                ending?.title ?? 'Carte de fin avec le logo',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                ending?.message ??
                    'Une signature de chaîne et un appel à suivre. Ajoute 2,2 s.',
                style: const TextStyle(fontSize: 12),
              ),
              value: showEnding,
              onChanged: s.busy ? null : (v) => s.setProject(outroKey, v),
            ),
            if (showEnding && ending == null)
              field(
                'Message de fin',
                s.project['outro_text'] ??
                    'Suis-nous pour la prochaine découverte.',
                (v) => s.setProject('outro_text', v),
                lines: 2,
              ),
            if (showEnding)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: button(
                  'Prévisualiser la carte de fin',
                  Icons.visibility_outlined,
                  showOutroPreview,
                ),
              ),
            choice(
              'Voix de narration',
              voiceLabelFor(s.project['voice']?.toString()),
              [
                ...voiceLabels,
                if (s.project['voice'] is String &&
                    s.project['voice'].toString().startsWith('localvoice:') &&
                    !voiceLabels.contains(
                      voiceLabelFor(s.project['voice'].toString()),
                    ))
                  voiceLabelFor(s.project['voice'].toString()),
              ],
              (v) => s.setProject('voice', voiceIdForLabel(v)),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: OutlinedButton.icon(
                  onPressed: s.busy ? null : openVoiceManager,
                  icon: const Icon(Icons.record_voice_over),
                  label: Text(
                    s.localVoiceConnected
                        ? 'Gérer les voix personnalisées (${s.customVoiceProfiles.length})'
                        : 'Gérer les voix personnalisées',
                  ),
                ),
              ),
            ),
            if ((s.project['voice'] as String? ?? '').startsWith('localvoice:'))
              localVoiceControls(),
            if ((s.project['voice'] as String? ?? '').startsWith(
                  'localvoice:',
                ) &&
                !s.localVoiceConnected)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'Le modèle français est téléchargé sur l’appareil la première fois, puis utilisable hors ligne.',
                  style: TextStyle(color: forest),
                ),
              ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Dialogue à deux voix'),
              subtitle: const Text(
                'Dans le script, écris « Voix 1 : … » et « Voix 2 : … », une réplique par ligne.',
              ),
              value: s.project['dialogue_mode'] == true,
              onChanged: s.busy
                  ? null
                  : (v) => s.setProject('dialogue_mode', v),
            ),
            if (s.project['dialogue_mode'] == true)
              choice(
                'Voix 2 du dialogue',
                voiceLabelFor((s.project['voice2'] ?? voices[2]).toString()),
                voiceLabels,
                (v) => s.setProject('voice2', voiceIdForLabel(v)),
              ),
            choice(
              'Débit de la voix · 0 % = normal',
              '${s.project['voice_rate'] ?? 0} %',
              const ['-30 %', '-20 %', '-10 %', '0 %', '10 %', '20 %', '30 %'],
              (v) => s.setProject('voice_rate', int.parse(v.split(' ').first)),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: button(
                'Écouter cette voix',
                Icons.volume_up_outlined,
                s.listenVoice,
              ),
            ),
            choice(
              'Pause entre les plans',
              '${s.project['voice_pause'] ?? .2} s',
              const ['0.0 s', '0.2 s', '0.4 s', '0.7 s', '1.0 s'],
              (v) =>
                  s.setProject('voice_pause', double.parse(v.split(' ').first)),
            ),
            const Padding(
              padding: EdgeInsets.only(bottom: 14),
              child: Text(
                'Sous-titres calés sur la voix avec surlignage mot à mot. '
                'L’extrait vocal utilise le débit choisi. Les extraits s’ouvrent dans le lecteur de l’appareil. Internet est nécessaire pour la voix.',
                style: TextStyle(fontSize: 12, height: 1.6),
              ),
            ),
            const Text(
              '9:16  ·  1080 × 1920  ·  30 FPS  ·  MP4',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 12,
                color: forest,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Logo, mots mis en valeur et enchaînements personnalisés. La vidéo contient la narration ; ajoute ta musique dans TikTok.',
              style: TextStyle(fontSize: 12, height: 1.7),
            ),
            const SizedBox(height: 20),
            actions([
              button(
                'Aperçu vidéo · 8 s',
                Icons.play_circle_outline,
                s.previewCreation,
              ),
              if (s.hasCurrentCreationPreview)
                button(
                  'Relire l’aperçu',
                  Icons.replay,
                  s.replayCreationPreview,
                ),
              button(
                'Générer ma vidéo',
                Icons.movie_creation_outlined,
                s.render,
                primary: true,
              ),
              button(
                'Nouveau projet',
                Icons.add,
                () => confirm(
                  'Commencer un nouveau projet',
                  'Enregistre le projet actuel si tu souhaites le conserver.',
                  s.reset,
                ),
              ),
            ]),
          ],
        ),
        exportCard(),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading(
          'CRÉATION / EXPLORONS LE MALI',
          'Le Mali mérite d’être raconté.',
          'Transforme tes idées en récits vidéo. De la première ligne au dernier sous-titre.',
        ),
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 7, child: editor),
              const SizedBox(width: 24),
              Expanded(flex: 4, child: previewPanel()),
            ],
          )
        else
          Column(children: [editor, previewPanel()]),
      ],
    );
  }

  Widget sceneTile(int i) {
    final text = i < s.scenes.length ? s.scenes[i] : 'Aucun paragraphe associé';
    final visual = s.historyVisualAt(i);
    final creditList = s.project['image_credits'] as List? ?? [];
    final credit = i < creditList.length
        ? Json.from(creditList[i])
        : <String, dynamic>{};
    return Container(
      key: ValueKey('image-$i-${s.imageAt(i)}'),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: s.selected == i ? const Color(0xFFF3F5EC) : Colors.white,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xFFE5E8DD)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              ReorderableDragStartListener(
                index: i,
                enabled: !s.busy,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 25),
                  child: Icon(
                    Icons.drag_indicator,
                    size: 20,
                    color: Color(0xFFABB6A8),
                  ),
                ),
              ),
              Checkbox(
                value: selectedRows.contains(i),
                onChanged: s.busy
                    ? null
                    : (value) => setState(() {
                        if (value == true) {
                          selectedRows.add(i);
                        } else {
                          selectedRows.remove(i);
                        }
                      }),
              ),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: media(s.imageAt(i), width: 48, height: 64),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: InkWell(
                  onTap: s.busy ? null : () => editScene(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'SCÈNE ${i + 1}'.padLeft(2, '0'),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 10,
                            color: gold,
                            letterSpacing: 1,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          text,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, height: 1.5),
                        ),
                        if (!s.project['automatic_mode'])
                          Text(
                            '${s.sceneSetting(i)['style'] ?? 'Automatique'} • ${s.sceneSetting(i)['duration'] ?? 'Auto'} s',
                            style: const TextStyle(
                              fontSize: 10,
                              color: Color(0xFF829084),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              PopupMenuButton<String>(
                enabled: !s.busy,
                tooltip: 'Actions de la scène',
                onSelected: (v) {
                  switch (v) {
                    case 'preview':
                      showScenePreview(i);
                    case 'edit':
                      editScene(i);
                    case 'replace':
                      s.replaceImage(i);
                    case 'remove':
                      s.removeImage(i);
                    case 'up':
                      s.reorder(i, i - 1);
                    case 'down':
                      s.reorder(i, i + 2);
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'preview',
                    child: Text('Prévisualiser'),
                  ),
                  const PopupMenuItem(
                    value: 'edit',
                    child: Text('Modifier la scène'),
                  ),
                  const PopupMenuItem(
                    value: 'replace',
                    child: Text('Remplacer l’image'),
                  ),
                  if (i > 0)
                    const PopupMenuItem(value: 'up', child: Text('Monter')),
                  if (i < s.recordCount - 1)
                    const PopupMenuItem(
                      value: 'down',
                      child: Text('Descendre'),
                    ),
                  const PopupMenuItem(
                    value: 'remove',
                    child: Text('Retirer la scène'),
                  ),
                ],
              ),
            ],
          ),
          if (visual.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: SelectableText(
                  "${visual['image']} · ${visual['image_kind']}\n"
                  "${visual['visual']}\nCrédit du visuel prévu · ${visual['image_credit']}",
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
          if (visual.isEmpty && credit.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: SelectableText(
                '${credit['title'] ?? ''}\n${credit['artist'] ?? ''} • ${credit['license'] ?? ''}\n${credit['page'] ?? ''}\n${credit['note'] ?? ''}',
                style: const TextStyle(fontSize: 10, color: Color(0xFF829084)),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> showOutroPreview() async {
    await s.previewOutro();
    if (!mounted || s.error.isNotEmpty || s.outroPreview.isEmpty) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Signature de fin'),
        content: SizedBox(
          width: 300,
          height: math.min(500, MediaQuery.sizeOf(ctx).height * .55),
          child: media(s.outroPreview, fit: BoxFit.contain),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
  }

  Future<void> showScenePreview(int i) async {
    await s.previewScene(i);
    if (!mounted || s.error.isNotEmpty || s.preview.isEmpty) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Aperçu de la scène ${i + 1}'),
        content: SizedBox(
          width: 300,
          height: math.min(500, MediaQuery.sizeOf(ctx).height * .55),
          child: media(s.preview, fit: BoxFit.contain),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
  }

  Widget media(
    String file, {
    double? width,
    double? height,
    BoxFit fit = BoxFit.cover,
  }) => file.isEmpty
      ? Container(
          width: width,
          height: height,
          color: const Color(0xFFDEE4D8),
          child: const Icon(Icons.image_outlined, color: gold),
        )
      : Image.file(
          File(s.mediaPath(file)),
          width: width,
          height: height,
          fit: fit,
          errorBuilder: (_, _, _) => Container(
            width: width,
            height: height,
            color: const Color(0xFFDEE4D8),
            child: const Icon(Icons.broken_image_outlined, color: gold),
          ),
        );
  Widget previewPanel() => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: const Color(0xFFEDEFE5),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Column(
      children: [
        Row(
          children: [
            const Icon(Icons.visibility_outlined, size: 18, color: forest),
            const SizedBox(width: 8),
            const Text(
              'APERÇU DU RÉCIT',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.5,
                color: forest,
              ),
            ),
            const Spacer(),
            Text(
              '9:16',
              style: TextStyle(
                color: forest.withValues(alpha: .5),
                fontSize: 11,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300),
          child: AspectRatio(
            aspectRatio: 9 / 16,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: s.preview.isNotEmpty
                  ? media(s.preview, fit: BoxFit.contain)
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        if (s.images.isNotEmpty && s.selected < s.images.length)
                          media(s.images[s.selected])
                        else
                          Image.asset('assets/cover.jpg', fit: BoxFit.cover),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Color(0x22000000),
                                Color(0x05000000),
                                Color(0xEF102D24),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          top: 22,
                          right: 16,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: forest.withValues(alpha: .8),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Text(
                              '@ExploronsMali',
                              style: TextStyle(
                                fontSize: 10,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 22,
                          right: 22,
                          bottom: 38,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'EXPLORONS LE MALI',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 2,
                                  color: Color(0xFFE6C47C),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                s.project['title'].toString().isEmpty
                                    ? 'Chaque lieu a\nune histoire.'
                                    : s.project['title'],
                                maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 26,
                                  height: 1.15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 14),
                              const SizedBox(
                                width: 36,
                                child: Divider(color: gold, thickness: 3),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          s.preview.isEmpty
              ? 'Composition indicative • génère un aperçu fidèle.'
              : 'Habillage rendu • styles aléatoires en mode automatique.',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 11, color: Color(0xFF78847B)),
        ),
        const SizedBox(height: 16),
        if (s.images.isNotEmpty) ...[
          choice(
            'Scène à prévisualiser',
            '${math.min(s.selected, s.images.length - 1) + 1}',
            List.generate(s.images.length, (i) => '${i + 1}'),
            (v) {
              s.selected = int.parse(v) - 1;
              s.caption = 0;
              s.preview = '';
              s.changed();
            },
          ),
          choice(
            'Groupe de sous-titres',
            '${s.caption + 1}',
            List.generate(s.captions.length, (i) => '${i + 1}'),
            (v) {
              s.caption = int.parse(v) - 1;
              s.preview = '';
              s.changed();
            },
          ),
          button(
            'Actualiser l’aperçu',
            Icons.refresh,
            () => s.previewScene(s.selected),
          ),
        ],
        const SizedBox(height: 18),
        const Divider(),
        const SizedBox(height: 10),
        const Row(
          children: [
            Icon(Icons.auto_awesome, size: 16, color: gold),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Pensé pour les histoires qui comptent.',
                style: TextStyle(fontSize: 11, color: forest),
              ),
            ),
          ],
        ),
      ],
    ),
  );
  Future<void> addSceneDialog() async {
    final controller = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nouvelle scène'),
        content: TextField(
          controller: controller,
          maxLines: 4,
          decoration: const InputDecoration(labelText: 'Narration de la scène'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () {
              if (controller.text.trim().isNotEmpty) {
                s.addScene(
                  controller.text.trim().replaceAll(RegExp(r'\n\s*\n'), ' '),
                );
                Navigator.pop(ctx);
              }
            },
            child: const Text('Ajouter'),
          ),
        ],
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 250));
    controller.dispose();
  }

  Future<void> editScene(int i) async {
    final text = TextEditingController(
      text: i < s.scenes.length ? s.scenes[i] : '',
    );
    final duration = TextEditingController(
      text: s.sceneSetting(i)['duration']?.toString() ?? '',
    );
    String style = s.sceneSetting(i)['style'] ?? 'Automatique';
    String? validation;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: Text('Scène ${i + 1}'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: text,
                    maxLines: 5,
                    decoration: const InputDecoration(labelText: 'Narration'),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: style,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Habillage'),
                    items: ['Automatique', ...styles]
                        .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) style = v;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: duration,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Durée minimale (1 à 300 s)',
                      helperText:
                          'Vide : durée de la voix. La narration reste entière.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Désactive l’habillage automatique pour appliquer le style et la durée choisis.',
                    style: TextStyle(fontSize: 12),
                  ),
                  if (validation != null)
                    Text(
                      validation!,
                      style: const TextStyle(color: Colors.red),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () {
                final d = double.tryParse(duration.text.replaceAll(',', '.'));
                if (text.text.trim().isEmpty ||
                    text.text.contains(RegExp(r'\n\s*\n')) ||
                    (duration.text.isNotEmpty &&
                        (d == null || d < 1 || d > 300))) {
                  setDialog(
                    () => validation =
                        'Une scène non vide, sans ligne vide, et une durée valide sont requises.',
                  );
                  return;
                }
                if (i > s.scenes.length) {
                  setDialog(
                    () => validation =
                        'Complète d’abord le texte des scènes précédentes.',
                  );
                  return;
                }
                s.editScene(
                  i,
                  text: text.text.trim(),
                  style: style == 'Automatique' ? null : style,
                  automaticStyle: style == 'Automatique',
                  duration: d,
                  clearDuration: d == null,
                );
                Navigator.pop(ctx);
              },
              child: const Text('Appliquer'),
            ),
          ],
        ),
      ),
    );
    // Controllers are owned by the dialog; dispose after its closing transition.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    text.dispose();
    duration.dispose();
  }

  Widget exportCard() => s.output.isEmpty
      ? const SizedBox.shrink()
      : card(
          '✓',
          'Ta vidéo est prête',
          'Le MP4 est créé sur cet appareil. Exporte-le dans Fichiers ou ouvre-le dans ton lecteur.',
          [
            actions([
              button(
                'Enregistrer le MP4',
                Icons.download_outlined,
                () => s.download(),
                primary: true,
              ),
              button(
                'Lire la vidéo',
                Icons.play_arrow,
                () => s.download(open: true),
              ),
            ]),
          ],
        );
  Widget transformer(bool wide) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      heading(
        'TRANSFORMER / DIX VARIANTES',
        'Importe, compare, choisis.',
        'Regarde les aperçus vidéo, puis exporte la version que tu préfères.',
      ),
      card(
        '01',
        'Ta vidéo, dix propositions',
        'Accélérations, ralentis, coupes, zooms et styles visuels.',
        [
          button(
            'Importer une vidéo',
            Icons.video_file_outlined,
            s.prepareVideoVariants,
            primary: true,
          ),
          if (s.sourceName.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(s.sourceName),
            ),
          if (s.variants.isEmpty &&
              !s.busy &&
              (s.transform['source'] ?? '') != '')
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: button(
                'Préparer les dix aperçus',
                Icons.movie_filter_outlined,
                () => s.prepareVideoVariants(pickVideo: false),
              ),
            ),
          if (s.busy && s.jobKind == 'variants') ...[
            const SizedBox(height: 18),
            LinearProgressIndicator(value: s.progress),
            const SizedBox(height: 10),
            const Text(
              'Préparation des aperçus sur cet appareil. Garde l’app ouverte.',
              style: TextStyle(fontSize: 12, height: 1.6),
            ),
          ],
          const SizedBox(height: 14),
          const Text(
            'Les aperçus montrent jusqu’à 8 secondes autour du passage modifié. '
            'Le son suit les vitesses et les coupes. Les moments sont choisis selon leur position, '
            'sans analyse du récit. Le logo reste présent sur toute la vidéo.',
            style: TextStyle(fontSize: 12, height: 1.6),
          ),
        ],
      ),
      if (s.variants.isNotEmpty)
        LayoutBuilder(
          builder: (context, box) {
            final columns = box.maxWidth >= 850
                ? 3
                : box.maxWidth >= 300
                ? 2
                : 1;
            final width = (box.maxWidth - (columns - 1) * 12) / columns;
            return Wrap(
              spacing: 12,
              runSpacing: 16,
              children: [
                for (final entry in s.variants)
                  SizedBox(width: width, child: variantCard(entry)),
              ],
            );
          },
        ),
      if (s.selectedVariant.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 22),
          child: card(
            '✓',
            '${s.variants.firstWhere((v) => v['id'] == s.selectedVariant)['name']} sélectionnée',
            'L’export utilise le même montage que l’aperçu, sur la vidéo complète.',
            [
              button(
                'Exporter cette version',
                Icons.movie_creation_outlined,
                s.exportSelectedVariant,
                primary: true,
              ),
            ],
          ),
        ),
      if (s.hasVariantExport && !s.busy) exportCard(),
    ],
  );

  Widget variantCard(Json entry) {
    final id = entry['id'] as String;
    final selected = s.selectedVariant == id;
    final previewSeconds = (entry['preview_duration'] as num).toDouble();
    final duration = (entry['duration'] as num).toDouble();
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: selected ? forest : const Color(0xFFE0E4DC),
          width: selected ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: s.busy ? null : () => s.playVariant(id),
            child: Stack(
              alignment: Alignment.center,
              children: [
                AspectRatio(
                  aspectRatio: 9 / 16,
                  child: media(entry['poster'], fit: BoxFit.cover),
                ),
                Container(
                  width: 48,
                  height: 48,
                  decoration: const BoxDecoration(
                    color: Color(0xB3183E32),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 36,
                  ),
                ),
                Positioned(
                  left: 8,
                  bottom: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xC0183E32),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Aperçu ${previewSeconds.toStringAsFixed(1)} s',
                      style: const TextStyle(color: Colors.white, fontSize: 10),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 40,
                  child: Text(
                    entry['name'],
                    maxLines: 2,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                    ),
                  ),
                ),
                SizedBox(
                  height: 58,
                  child: Text(
                    entry['description'],
                    maxLines: 3,
                    style: const TextStyle(fontSize: 11, height: 1.5),
                  ),
                ),
                Text(
                  'Résultat : ${duration.toStringAsFixed(1)} s',
                  style: const TextStyle(
                    fontSize: 11,
                    color: forest,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                TextButton.icon(
                  onPressed: s.busy ? null : () => s.playVariant(id),
                  icon: const Icon(Icons.play_circle_outline, size: 17),
                  label: const Text('Voir'),
                ),
                OutlinedButton(
                  onPressed: s.busy ? null : () => s.chooseVariant(id),
                  child: Text(selected ? '✓ Choisie' : 'Choisir'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget number(String label, String key) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextFormField(
      key: ValueKey('number-$key-${s.revision}'),
      initialValue: '${s.transform[key]}',
      enabled: !s.busy,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: (v) {
        final d = double.tryParse((v ?? '').replaceAll(',', '.'));
        return d == null || !d.isFinite || d < 0
            ? 'Nombre positif ou nul requis'
            : null;
      },
      onChanged: (v) {
        final d = double.tryParse(v.replaceAll(',', '.'));
        s.setTransform(key, d != null && d.isFinite ? d : -1.0);
      },
    ),
  );
  Widget slider(String label, String key, double min, double max) => Column(
    children: [
      Row(
        children: [
          Text(label, style: const TextStyle(fontSize: 13)),
          const Spacer(),
          Text(
            (s.transform[key] as num).toStringAsFixed(2),
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: forest,
            ),
          ),
        ],
      ),
      Slider(
        value: (s.transform[key] as num).toDouble().clamp(min, max),
        min: min,
        max: max,
        onChanged: s.busy ? null : (v) => s.setTransform(key, v),
      ),
    ],
  );
  Widget settings() => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 800),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading(
          'RÉGLAGES / CONNEXIONS',
          'Un studio, tous tes écrans.',
          'Crée tes vidéos sur cet appareil. Configure ton assistant IA si tu souhaites l’utiliser.',
        ),
        card(
          '01',
          'Création sur cet appareil',
          'Aucune connexion à un ordinateur.',
          [
            const Row(
              children: [
                Icon(Icons.offline_bolt, color: forest),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Voix personnalisées hors ligne sur cet appareil',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const Text(
              'Les images, le montage et l’export restent sur cet appareil. Les voix personnalisées sont synthétisées ici, sans Mac ni service distant. Les voix françaises standard et certaines fonctions IA utilisent Internet.',
            ),
          ],
        ),
        card(
          '02',
          'Assistant IA',
          'Compatible avec les API Chat Completions configurables.',
          [
            field('Adresse API', s.endpoint, (v) {
              s.endpoint = v;
              s.changed();
            }),
            field('Modèle', s.model, (v) {
              s.model = v;
              s.changed();
            }, hint: 'Identifiant fourni par ton service IA'),
            field('Clé API', s.apiKey, (v) {
              s.apiKey = v;
            }, secret: true),
            const Text(
              'La clé IA reste en mémoire pendant cette session. Les requêtes sont envoyées directement au fournisseur IA configuré ; aucun ordinateur intermédiaire n’est utilisé. La clé ne figure jamais dans les projets.',
              style: TextStyle(fontSize: 12, height: 1.7),
            ),
          ],
        ),
        card(
          '03',
          'Voix personnalisées hors ligne',
          'Le modèle français et les profils sont gérés directement par cet appareil.',
          [
            const Text(
              'À la première utilisation, l’app prépare le modèle français sur cet appareil. Ensuite, l’import, l’enregistrement et la génération des voix personnalisées se font localement. Aucun Mac, serveur, adresse réseau ou jeton n’est nécessaire.',
              style: TextStyle(fontSize: 13, height: 1.8),
            ),
            button(
              s.localVoiceConnected
                  ? 'Modèle prêt sur cet appareil'
                  : 'Préparer le modèle vocal',
              Icons.record_voice_over,
              prepareOfflineVoiceModel,
              primary: true,
            ),
          ],
        ),
        card(
          '04',
          'Tes projets te suivent',
          'Un brouillon local et des projets portables.',
          [
            const Text(
              'Le brouillon est sauvegardé automatiquement sur cet appareil. Utilise « Enregistrer » pour créer un fichier JSON contenant les images et reprendre le projet sur un autre appareil. Les anciens projets Python v1, v2 et v3 peuvent être ouverts ; les images introuvables restent à réimporter.',
              style: TextStyle(fontSize: 13, height: 1.8),
            ),
            const SizedBox(height: 12),
            const Text(
              'Le montage est local. L’IA, Wikimedia et les voix standard utilisent Internet. Les voix personnalisées utilisent le modèle français embarqué et ne contactent pas de service de synthèse distant.',
              style: TextStyle(fontSize: 12, height: 1.8),
            ),
            TextButton.icon(
              onPressed: () => showLicensePage(
                context: context,
                applicationName: 'Explorons le Mali',
                applicationVersion: '1.6.1',
              ),
              icon: const Icon(Icons.info_outline),
              label: const Text('À propos et licences'),
            ),
          ],
        ),
      ],
    ),
  );
}
