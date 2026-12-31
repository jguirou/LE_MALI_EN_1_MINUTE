import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/core/history_series.dart';
import '../lib/core/studio.dart';
import '../lib/ui/workspace.dart';

Map<String, dynamic> episodeData() => {
  'format': historyEpisodeFormat,
  'season': 1,
  'number': 1,
  'title': 'Quand le Sahara était vert',
  'cover_title': 'Le Sahara vert',
  'music': 'Ambiance instrumentale',
  'tiktok_caption': 'Épisode 1',
  'hashtags': ['#ExploronsLeMali'],
  'sources': ['Note de recherche'],
  'scenes': [
    for (var i = 1; i <= 5; i++)
      {
        'narration': 'Narration $i.',
        'image': 'scene-0$i.jpg',
        'image_kind': 'reconstitution',
        'visual': 'Plan $i',
        'image_credit': 'Reconstitution à créer',
      },
  ],
};

class EpisodeFilePicker extends FilePicker {
  Map<String, dynamic> content = {};

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    expect(type, FileType.custom);
    expect(allowedExtensions, ['json']);
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(content)));
    return FilePickerResult([
      PlatformFile(name: 'episode.json', size: bytes.length, bytes: bytes),
    ]);
  }
}

void main() {
  test('imports fenced JSON and preserves scene-to-image pairing', () {
    final studio = Studio();
    addTearDown(studio.dispose);
    final episode = parseHistoryEpisode(
      '```json\n${jsonEncode(episodeData())}\n```',
    );
    studio.importHistoryEpisode(episode);

    expect(studio.scenes.first, 'Narration 1.');
    expect(studio.missingImageIndices, [0, 1, 2, 3, 4]);
    expect(
      projectOpeningTitle(studio.project),
      'S1 · É1 / 100\nLe Sahara vert',
    );

    studio.reorder(0, 3);
    expect(studio.scenes[2], 'Narration 1.');
    expect(studio.historyVisualAt(2)['image'], 'scene-01.jpg');
    studio.removeImage(0);
    studio.clearImages();
    expect(studio.scenes.first, 'Narration 3.');
    expect(studio.historyVisualAt(0)['image'], 'scene-03.jpg');
  });

  test(
    'rejects a wrong season, an out-of-order filename and blank paragraphs',
    () {
      final wrongSeason = episodeData()..['season'] = 2;
      expect(
        () => parseHistoryEpisode(jsonEncode(wrongSeason)),
        throwsFormatException,
      );

      final wrongImage = episodeData();
      wrongImage['scenes'][0]['image'] = 'scene-02.jpg';
      expect(
        () => parseHistoryEpisode(jsonEncode(wrongImage)),
        throwsFormatException,
      );

      final wrongNarration = episodeData();
      wrongNarration['scenes'][0]['narration'] = 'Premier.\n\nDeuxième.';
      expect(
        () => parseHistoryEpisode(jsonEncode(wrongNarration)),
        throwsFormatException,
      );
    },
  );

  testWidgets('the studio imports an episode on a small screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final studio = Studio()..ready = true;
    studio.project['script'] = 'Brouillon précédent.';
    await tester.pumpWidget(MaterialApp(home: Workspace(studio: studio)));
    await tester.pumpAndSettle();
    final picker = EpisodeFilePicker();
    FilePicker.platform = picker;
    final open = find.text('Ouvrir un fichier .json');
    await tester.ensureVisible(open);
    await tester.pumpAndSettle();
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(studio.scenes, ['Brouillon précédent.']);
    expect(studio.error, contains('Sélectionne un fichier JSON de la série'));

    picker.content = episodeData();
    await tester.ensureVisible(open);
    await tester.pumpAndSettle();
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(studio.scenes, hasLength(5));
    expect(find.text('Importer les images nommées'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    studio.dispose();
  });

  test('series ending announces the next episode and closes the series', () {
    expect(episodeEnding({'number': 1}), (
      title: 'À suivre…',
      message: 'Épisode 2 · Les premiers habitants du territoire malien.',
    ));
    expect(episodeEnding({'number': 100})?.title, 'Fin de la série');
    expect(episodeEnding(null), isNull);
  });

  test('catalogue matches global numbering across seasons', () {
    expect(historyEpisodes, hasLength(100));
    expect(historySeasons, hasLength(12));
    expect(historySeasonFor(8), 1);
    expect(historySeasonFor(9), 2);
    expect(historySeasonFor(100), 12);
  });
}
