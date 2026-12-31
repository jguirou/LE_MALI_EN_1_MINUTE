import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:explorons_mali/engine/edge_token.dart';
import 'package:explorons_mali/engine/online_services.dart';

void main() {
  test('Edge token matches the upstream v2 reference vectors', () {
    expect(
      edgeToken(0),
      '52BC7A17B50DFEC9-28C4394775C8751CD2F6859C030C06DB1489ACAB3B3A7651831FC26895177ED6',
    );
    expect(
      edgeToken(1700000000),
      '2CD23A2CA0B2595A-F3C846C370E05F9CC83ACC5F995C5F5D87A4D0F14CE8936A0F902E64099E38A2',
    );
    expect(
      edgeToken(1794222000),
      '950D7948D0320FD3-37442DCEDCD0F504724CA18C85C465D3F05212870C6ACE88531C79787E3D9E2A',
    );
  });
  test(
    'French online voice works directly from Dart',
    () async {
      final dir = await Directory.systemTemp.createTemp('mali-online-voice-');
      try {
        final path = '${dir.path}/voice.mp3';
        final words = await OnlineServices.edgeVoice(
          'Bienvenue dans Explorons le Mali.',
          'fr-FR-HenriNeural',
          path,
        );
        expect(await File(path).length(), greaterThan(1000));
        expect(words.length, greaterThanOrEqualTo(5));
        expect(words.every((w) => w.duration > 0 && w.start >= 0), isTrue);
        for (var i = 1; i < words.length; i++) {
          expect(words[i].start, greaterThanOrEqualTo(words[i - 1].start));
        }
      } finally {
        await dir.delete(recursive: true);
      }
    },
    skip: !const bool.fromEnvironment('ONLINE_VOICE_TEST'),
  );
}
