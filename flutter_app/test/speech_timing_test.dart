import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:explorons_mali/engine/speech_timing.dart';
import 'package:explorons_mali/core/studio.dart';

void main() {
  test(
    'Provider ticks drive captions, including silence and split apostrophes',
    () {
      final cues = alignedCaptions(
        ["L’histoire du", 'Mali.'],
        const [
          WordTiming('L’', .1, .05),
          WordTiming('histoire', .15, .45),
          WordTiming('du', .7, .2),
          WordTiming('Mali', 1.1, .4),
        ],
        60,
      )!;
      expect(cues.first.text, '');
      expect(cues.first.frames, 3);
      expect(cues[1].activeWord, 0);
      expect(cues[1].frames, 18); // First word stays active until "du" at .7 s.
      expect(cues[2].activeWord, 1);
      expect(cues[3].text, 'Mali.');
      expect(cues.last.text, '');
      expect(cues.fold(0, (sum, cue) => sum + cue.frames), 60);
      expect(
        alignedCaptions(['2026'], const [WordTiming('deux', 0, 1)], 30),
        isNull,
      );
    },
  );
  test('historical captions preserve all words across short phrases', () {
    const script =
        'Le Sahara a connu des périodes humides, avec de vastes lacs et des rivières. '
        'Les traces sont encore visibles.';
    final phrases = timedSpeechPhrases(script);
    expect(phrases.join(' '), script);
    expect(phrases.first, 'Le Sahara a connu des périodes humides,');
    expect(phrases.last, 'Les traces sont encore visibles.');
    expect(phrases.every((phrase) => phrase.split(' ').length <= 9), isTrue);
  });

  test('cloned subtitle appears on voiced PCM, after leading silence', () {
    final pcm = Uint8List(48000 * 2 * 3);
    final samples = ByteData.sublistView(pcm);
    // One second of speech follows one second of generated leading silence.
    // Include a quiet initial consonant before the louder speech.
    for (var i = 48000; i < 96000; i++) {
      final level = i < 49440 ? 300 : 3000;
      samples.setInt16(i * 2, i.isEven ? level : -level, Endian.little);
    }

    final bounds = pcmSpeechBounds(pcm);
    expect(bounds.start, 46560);
    expect(bounds.end, 97440);

    final part = measuredClonedCaption('La voix commence ici.', pcm);
    expect(part.pcm.length, lessThan(pcm.length ~/ 2));
    expect(part.cues.first.text, isEmpty);
    expect(part.cues.first.frames, 1);
    expect(part.cues[1].text, 'La voix commence ici.');
    expect(part.cues.last.text, isEmpty);
    expect(
      part.cues.fold(0, (total, cue) => total + cue.frames),
      (part.pcm.length / (pcmSamplesPerVideoFrame * 2)).ceil(),
    );
    expect(
      timedSpeechPhrases(
        'Le Sahara a connu des périodes humides avec de vastes lacs.',
        maxWords: 6,
      ).every((phrase) => phrase.split(' ').length <= 6),
      isTrue,
    );
  });

  test('caption frames leave a silent lead for scene transitions', () {
    const phrases = [
      CaptionCue('Le Sahara était vert.', -1, 23),
      CaptionCue('Puis le climat a changé.', -1, 36),
    ];
    final full = fitCaptionTimeline(phrases, leadFrames: 9, totalFrames: 74);
    expect(full.map((cue) => cue.frames), [9, 23, 36, 6]);
    expect(full.first.text, isEmpty);
    expect(full.last.text, isEmpty);
    final preview = fitCaptionTimeline(phrases, leadFrames: 9, totalFrames: 41);
    expect(preview.map((cue) => cue.frames), [9, 23, 9]);
    expect(preview[1].text, phrases.first.text);
  });

  test('alignment refuses timestamps that skip the first spoken phrase', () {
    expect(
      alignedCaptions(
        ['Le Mali'],
        const [WordTiming('Le', .8, .2), WordTiming('Mali', .2, .4)],
        30,
      ),
      isNull,
    );
    expect(
      alignedCaptions(
        ['Le Mali'],
        const [WordTiming('Le', 1, .2), WordTiming('Mali', 1.2, .4)],
        30,
      ),
      isNull,
    );
  });

  test('Metadata parsing decodes ticks and XML entities', () {
    final words = parseWordMetadata(
      '''{"Metadata":[{"Type":"WordBoundary","Data":{"Offset":1000000,"Duration":2000000,"text":{"Text":"l&apos;or"}}}]}''',
    );
    expect(words.single.text, "l'or");
    expect(words.single.start, .1);
    expect(words.single.duration, .2);
    expect(speechRate(500), 30);
    expect(speechRate(double.nan), 0);
    expect(speechPause(-2), 0);
  });
  test('Ambiances preserve content and voice; manual edits become custom', () {
    final studio = Studio();
    studio.project.addAll({
      'title': 'Mali',
      'script': 'Bonjour.',
      'images': ['photo.jpg'],
      'voice': voices[2],
      'voice_rate': -10,
    });
    expect(studio.currentAmbiance, 'Documentaire');
    studio.applyAmbiance('Dynamique');
    expect(studio.currentAmbiance, 'Dynamique');
    expect(studio.project['voice'], voices[2]);
    expect(studio.project['voice_rate'], -10);
    expect(studio.project['script'], 'Bonjour.');
    expect(studio.images, ['photo.jpg']);
    studio.project['transition'] = 'Balayage doux';
    expect(studio.currentAmbiance, 'Personnalisée');
    studio.dispose();
  });
}
