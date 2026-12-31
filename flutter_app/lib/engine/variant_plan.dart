import 'dart:math' as math;

class VideoVariant {
  final String id, name, description;
  final Map<String, Object> look;
  const VideoVariant(
    this.id,
    this.name,
    this.description, [
    this.look = const {},
  ]);
}

const videoVariants = <VideoVariant>[
  VideoVariant(
    'dynamic',
    'Dynamique',
    'Vitesse normale et accélérations en alternance.',
  ),
  VideoVariant(
    'slow',
    'Ralenti d’impact',
    'Un passage central ralenti à 0,5×.',
  ),
  VideoVariant(
    'ramp',
    'Montée de vitesse',
    'Accélération et retour progressifs par paliers.',
  ),
  VideoVariant(
    'cuts',
    'Coupes rythmées',
    'De courts intervalles retirés à plusieurs endroits.',
  ),
  VideoVariant(
    'zoom',
    'Zooms d’accentuation',
    'Plans rapprochés réguliers, son à vitesse normale.',
    {'variant_motion': 'punch'},
  ),
  VideoVariant(
    'cinema',
    'Cinématique',
    'Rythme plus doux, cadrage flottant et couleurs chaudes.',
    {
      'explorons_relook': true,
      'variant_motion': 'smooth',
      'filter': 'Chaud',
      'saturation': .94,
    },
  ),
  VideoVariant(
    'flashback',
    'Flashback',
    'Un court passage rejoué avec son son.',
  ),
  VideoVariant(
    'freeze',
    'Arrêt sur image',
    'Une image figée avec une pause sonore d’une seconde.',
  ),
  VideoVariant(
    'short',
    'Version courte',
    'Trois extraits assemblés, jusqu’à 30 secondes.',
  ),
  VideoVariant(
    'remix',
    'Remix complet',
    'Vitesses contrastées, répétition et zooms.',
    {
      'variant_motion': 'punch',
      'filter': 'Chaud',
      'contrast': 1.12,
      'saturation': 1.12,
    },
  ),
];

VideoVariant findVariant(String id) => videoVariants.firstWhere(
  (v) => v.id == id,
  orElse: () => throw StateError('Cette variante n’est plus disponible.'),
);

class EditSegment {
  final double start, end, speed;
  final bool freeze;
  final int frames;
  EditSegment(
    this.start,
    this.end, {
    this.speed = 1,
    this.freeze = false,
    double? hold,
  }) : frames = math.max(1, (((hold ?? (end - start)) / speed) * 30).round());
  EditSegment._(this.start, this.end, this.speed, this.freeze, this.frames);
  double get duration => frames / 30;
  Map<String, Object> toJson() => {
    'start': start,
    'end': end,
    'speed': speed,
    'freeze': freeze,
    'frames': frames,
  };
}

class VariantPlan {
  final List<EditSegment> segments;
  final double highlight;
  const VariantPlan(this.segments, this.highlight);
  double get duration => segments.fold(0.0, (n, s) => n + s.duration);
  double get previewStart =>
      math.min(math.max(0, highlight - 2), math.max(0, duration - 8));

  /// An excerpt of the *same output timeline*, including speed-adjusted seeks,
  /// repeated intervals and frozen frames. Preview does not plan a second edit.
  List<EditSegment> preview({double seconds = 8}) {
    final begin = (previewStart * 30).round();
    final finish = math.min(
      (duration * 30).round(),
      begin + (seconds * 30).round(),
    );
    var position = 0;
    final result = <EditSegment>[];
    for (final s in segments) {
      final from = math.max(begin, position),
          to = math.min(finish, position + s.frames);
      if (to > from) {
        final offset = (from - position) / 30;
        final start = s.freeze
            ? s.start
            : math.min(s.end - .000001, s.start + offset * s.speed);
        final end = s.freeze
            ? s.end
            : math.min(s.end, start + (to - from) / 30 * s.speed);
        result.add(EditSegment._(start, end, s.speed, s.freeze, to - from));
      }
      position += s.frames;
      if (position >= finish) break;
    }
    return result;
  }
}

VariantPlan planVariant(String id, double duration) {
  findVariant(id);
  if (!duration.isFinite || duration < 1) {
    throw StateError(
      'Choisis une vidéo d’au moins une seconde pour comparer les variantes.',
    );
  }
  final d = duration;
  final s = <EditSegment>[];
  var highlight = 0.0;
  void part(double a, double b, [double speed = 1]) {
    if (b - a > .00001) s.add(EditSegment(a, b, speed: speed));
  }

  switch (id) {
    case 'dynamic':
      for (var i = 0; i < 8; i++) {
        part(d * i / 8, d * (i + 1) / 8, i.isEven ? 1 : 1.6);
      }
      highlight = s.first.duration;
    case 'slow':
      part(0, d * .4);
      part(d * .4, d * .6, .5);
      part(d * .6, d);
      highlight = s.first.duration;
    case 'ramp':
      final span = math.min(6.0, d * .5),
          start = (d - math.min(6.0, d * .5)) / 2;
      part(0, start);
      highlight = s.fold(0.0, (n, e) => n + e.duration);
      const speeds = [.75, 1.0, 1.25, 1.75, 1.25, 1.0, .75];
      for (var i = 0; i < speeds.length; i++) {
        part(
          start + span * i / speeds.length,
          start + span * (i + 1) / speeds.length,
          speeds[i],
        );
      }
      part(start + span, d);
    case 'cuts':
      for (var i = 0; i < 8; i++) {
        part(d * i / 8, i == 7 ? d : d * (i + .82) / 8);
      }
      highlight = s.first.duration;
    case 'cinema':
      part(0, d, .85);
    case 'flashback':
      final a = d * .45, b = d * .45 + math.min(1.2, d * .15);
      part(0, b);
      highlight = s.first.duration;
      part(a, b);
      part(b, d);
    case 'freeze':
      final a = d * .45;
      part(0, a);
      highlight = s.first.duration;
      s.add(EditSegment(a, a, freeze: true, hold: 1));
      part(a, d);
    case 'short':
      final length = math.min(30.0, d * .65) / 3;
      part(0, length);
      part((d - length) / 2, (d + length) / 2);
      part(d - length, d);
      highlight = s.first.duration;
    case 'remix':
      const speeds = [1.35, .7, 1.6, 1.0, .85];
      for (var i = 0; i < 5; i++) {
        part(d * i / 5, d * (i + 1) / 5, speeds[i]);
        if (i == 2) {
          part(d * .5, d * .6);
        }
      }
      highlight = s.first.duration;
    default:
      part(0, d);
  }
  return VariantPlan(s, highlight);
}
