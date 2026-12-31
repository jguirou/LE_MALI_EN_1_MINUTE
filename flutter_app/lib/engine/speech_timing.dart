import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

class WordTiming {
  final String text;
  final double start, duration;
  const WordTiming(this.text, this.start, this.duration);
}

class CaptionCue {
  final String text;
  final int activeWord, frames;
  const CaptionCue(this.text, this.activeWord, this.frames);
}

int speechRate(dynamic value) =>
    (num.tryParse('$value') ?? 0).toDouble().isFinite
    ? (num.tryParse('$value') ?? 0).round().clamp(-30, 30)
    : 0;
double speechPause(dynamic value) {
  final n = double.tryParse('$value');
  return n != null && n.isFinite ? n.clamp(0, 1) : .2;
}

List<WordTiming> parseWordMetadata(String payload) {
  final root = jsonDecode(payload) as Map;
  return [
    for (final item in root['Metadata'] as List? ?? [])
      if (item['Type'] == 'WordBoundary')
        WordTiming(
          '${item['Data']['text']?['Text'] ?? ''}'
              .replaceAll('&amp;', '&')
              .replaceAll('&lt;', '<')
              .replaceAll('&gt;', '>')
              .replaceAll('&quot;', '"')
              .replaceAll('&apos;', "'"),
          (item['Data']['Offset'] as num).toDouble() / 10000000,
          (item['Data']['Duration'] as num).toDouble() / 10000000,
        ),
  ];
}

String _letters(String text) =>
    text.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

/// Align by normalized characters, allowing apostrophes and hyphenated words
/// to be split differently by the provider. Refuse partial/incorrect matches.
List<CaptionCue>? alignedCaptions(
  List<String> groups,
  List<WordTiming> words,
  int frames,
) {
  if (words.isEmpty || frames < 1) return null;
  var previousStart = 0.0;
  for (final word in words) {
    if (!word.start.isFinite ||
        !word.duration.isFinite ||
        word.start < previousStart ||
        word.duration < 0 ||
        word.start * 30 >= frames) {
      return null;
    }
    previousStart = word.start;
  }
  final tokens = <(String, int, int)>[];
  for (var g = 0; g < groups.length; g++) {
    final parts = groups[g].split(RegExp(r'\s+'));
    for (var w = 0; w < parts.length; w++) {
      tokens.add((_letters(parts[w]), g, w));
    }
  }
  if (tokens.map((t) => t.$1).join() !=
      words.map((w) => _letters(w.text)).join()) {
    return null;
  }
  final ends = <int>[];
  var count = 0;
  for (final word in words) {
    count += _letters(word.text).length;
    ends.add(count);
  }
  final starts = <(int, String, int)>[(0, '', -1)];
  var position = 0, word = 0;
  for (final token in tokens) {
    while (word < ends.length - 1 && ends[word] <= position) {
      word++;
    }
    if (token.$1.isNotEmpty) {
      final start = (words[word].start * 30).round().clamp(0, frames);
      if (start >= frames) break;
      final state = (start, groups[token.$2], token.$3);
      if (start == starts.last.$1) {
        starts[starts.length - 1] = state;
      } else if (start > starts.last.$1) {
        starts.add(state);
      }
    }
    position += token.$1.length;
  }
  final end = ((words.last.start + words.last.duration) * 30).ceil();
  if (end > starts.last.$1 && end < frames) starts.add((end, '', -1));
  return [
    for (var i = 0; i < starts.length; i++)
      CaptionCue(
        starts[i].$2,
        starts[i].$3,
        math.max(
          1,
          (i + 1 < starts.length ? starts[i + 1].$1 : frames) - starts[i].$1,
        ),
      ),
  ];
}

/// Keep complete short sentences together and split long sentences at a
/// punctuation break or into balanced phrases that fit the caption card.
List<String> timedSpeechPhrases(String text, {int maxWords = 9}) {
  return [
    for (final sentence in text.trim().split(RegExp(r'(?<=[.!?…])\s+')))
      if (sentence.isNotEmpty) ..._timedSentencePhrases(sentence, maxWords),
  ];
}

Iterable<String> _timedSentencePhrases(String sentence, int maxWords) sync* {
  final words = sentence.split(RegExp(r'\s+'));
  var start = 0;
  while (words.length - start > maxWords) {
    final remaining = words.length - start;
    final balanced = (remaining / (remaining / maxWords).ceil()).ceil();
    final lastBreak = words
        .sublist(start + 2, start + maxWords)
        .lastIndexWhere((word) => RegExp(r'[,;:]$').hasMatch(word));
    final size = lastBreak < 0 ? balanced : lastBreak + 3;
    yield words.sublist(start, start + size).join(' ');
    start += size;
  }
  if (start < words.length) yield words.sublist(start).join(' ');
}

const pcmSamplesPerVideoFrame = 1600;

/// Locate audible speech in 48 kHz mono PCM. Use RMS windows rather than
/// individual peaks, then leave a small guard for quiet consonants.
({int start, int end}) pcmSpeechBounds(Uint8List pcm) {
  const window = 480;
  final samples = ByteData.sublistView(pcm);
  final count = samples.lengthInBytes ~/ 2;
  final rms = <double>[];
  var peak = 0.0;
  for (var start = 0; start < count; start += window) {
    final end = math.min(count, start + window);
    var squares = 0.0;
    for (var i = start; i < end; i++) {
      final value = samples.getInt16(i * 2, Endian.little) / 32768;
      squares += value * value;
    }
    final level = math.sqrt(squares / (end - start));
    rms.add(level);
    peak = math.max(peak, level);
  }
  if (peak < .003) return (start: 0, end: count);
  final threshold = (peak * .035).clamp(.003, .015);
  final first = rms.indexWhere((level) => level >= threshold);
  final last = rms.lastIndexWhere((level) => level >= threshold);
  return (
    start: math.max(0, (first - 3) * window),
    end: math.min(count, (last + 4) * window),
  );
}

/// Keep a little natural room around each cloned phrase and show its subtitle
/// only over the detected speech, on the same frame clock as the PCM.
({Uint8List pcm, List<CaptionCue> cues}) measuredClonedCaption(
  String phrase,
  Uint8List pcm,
) {
  final bounds = pcmSpeechBounds(pcm);
  final trimStart = math.max(0, bounds.start - 1920);
  final trimEnd = math.min(pcm.lengthInBytes ~/ 2, bounds.end + 4320);
  final frameCount = ((trimEnd - trimStart) / pcmSamplesPerVideoFrame).ceil();
  final start = (bounds.start - trimStart) ~/ pcmSamplesPerVideoFrame;
  final end = ((bounds.end - trimStart) / pcmSamplesPerVideoFrame).ceil();
  return (
    pcm: Uint8List.sublistView(pcm, trimStart * 2, trimEnd * 2),
    cues: [
      if (start > 0) CaptionCue('', -1, start),
      CaptionCue(phrase, -1, end - start),
      if (end < frameCount) CaptionCue('', -1, frameCount - end),
    ],
  );
}

/// The transition lead and the narration tail carry no text. For an excerpt,
/// clip the timeline to its frame budget without moving any caption earlier.
List<CaptionCue> fitCaptionTimeline(
  List<CaptionCue> speechCues, {
  required int leadFrames,
  required int totalFrames,
}) {
  final result = <CaptionCue>[];
  var remaining = totalFrames;
  for (final cue in [CaptionCue('', -1, leadFrames), ...speechCues]) {
    if (remaining <= 0) break;
    final count = math.min(cue.frames, remaining);
    if (count <= 0) continue;
    result.add(CaptionCue(cue.text, cue.activeWord, count));
    remaining -= count;
  }
  if (remaining > 0) result.add(CaptionCue('', -1, remaining));
  return result;
}
