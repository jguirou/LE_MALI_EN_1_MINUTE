import 'package:flutter_test/flutter_test.dart';
import 'package:explorons_mali/core/studio.dart';
import 'package:explorons_mali/engine/native_video.dart';

void main() {
  test(
    'New projects and retired voices use Henri; existing choices survive',
    () {
      expect(emptyProject()['voice'], voices.first);
      expect(voices.any((v) => v.contains('appareil')), isFalse);
      expect(normalizeVoice('Voix de l’appareil — français'), voices.first);
      expect(normalizeVoice('Denise – voix féminine française'), voices[2]);
    },
  );
  test('Caption rhythm preserves every word and sentence boundary', () {
    const value = 'Un deux trois quatre cinq. Six sept huit neuf.';
    for (final rhythm in captionRhythms) {
      final size = captionGroupSize(rhythm);
      final chunks = subtitleChunks(value, wordsPerGroup: size);
      expect(chunks.join(' '), value);
      expect(chunks.every((s) => s.split(' ').length <= size), isTrue);
      expect(captionFrameCounts(chunks, 6).reduce((a, b) => a + b), 180);
    }
  });
  test('Transition duration is bounded even for imported invalid values', () {
    expect(transitionSeconds(double.nan), .3);
    expect(transitionSeconds(100), .6);
    expect(transitionSeconds(-2), .15);
    expect(transitionFilter('Coupe franche'), isNull);
    expect(transitionFilter('Fondu enchaîné'), 'fade');
  });
  test('Alternating camera changes direction; fixed mode stays still', () {
    expect(
      cameraFilter('Travelling alterné', 90, 0),
      isNot(cameraFilter('Travelling alterné', 90, 1)),
    );
    expect(cameraFilter('Image fixe', 90, 0), contains("z='1':x='0':y='0'"));
  });
}
