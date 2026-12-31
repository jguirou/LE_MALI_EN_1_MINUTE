/// Deterministic editing choices. No model or network is involved.
const transitions = [
  'Coupe franche',
  'Fondu enchaîné',
  'Balayage doux',
  'Glissement latéral',
  'Fondu au noir',
];
const cameraMotions = [
  'Zoom doux',
  'Travelling alterné',
  'Coupes rythmées',
  'Image fixe',
];
const captionRhythms = ['Naturel · 3 mots', 'Punchy · 2 mots', 'Posé · 5 mots'];

const editingPresets = <String, Map<String, Object>>{
  'Documentaire': {
    'transition': 'Fondu enchaîné',
    'transition_duration': .3,
    'camera_motion': 'Travelling alterné',
    'caption_rhythm': 'Naturel · 3 mots',
  },
  'Reportage': {
    'transition': 'Coupe franche',
    'transition_duration': .15,
    'camera_motion': 'Zoom doux',
    'caption_rhythm': 'Naturel · 3 mots',
  },
  'Voyage': {
    'transition': 'Fondu enchaîné',
    'transition_duration': .6,
    'camera_motion': 'Travelling alterné',
    'caption_rhythm': 'Posé · 5 mots',
  },
  'Dynamique': {
    'transition': 'Coupe franche',
    'transition_duration': .15,
    'camera_motion': 'Coupes rythmées',
    'caption_rhythm': 'Punchy · 2 mots',
  },
};

int captionGroupSize(dynamic value) => switch (value) {
  'Punchy · 2 mots' => 2,
  'Posé · 5 mots' => 5,
  _ => 3,
};

String? transitionFilter(dynamic value) => switch (value) {
  'Fondu enchaîné' => 'fade',
  'Balayage doux' => 'wipeleft',
  'Glissement latéral' => 'slideleft',
  _ => null,
};

double transitionSeconds(dynamic value) {
  final number = double.tryParse('$value');
  return number != null && number.isFinite ? number.clamp(.15, .6) : .3;
}

/// Coordinates are bounded; text and branding are composited afterwards.
String cameraFilter(dynamic motion, int frames, int scene) {
  final n = frames < 1 ? 1 : frames;
  final reverse = scene.isOdd;
  final (z, x, y) = switch (motion) {
    'Image fixe' => ('1', '0', '0'),
    'Travelling alterné' => (
      '1.08',
      reverse ? '(iw-iw/zoom)*(1-on/$n)' : '(iw-iw/zoom)*on/$n',
      'ih/2-ih/zoom/2',
    ),
    // Alternate tight and wide framing every 2.5 s, without cutting speech.
    'Coupes rythmées' => (
      '1+0.075*mod(floor(on/75),2)+0.015*mod(on,75)/75',
      'iw/2-iw/zoom/2',
      'ih/2-ih/zoom/2',
    ),
    _ => (
      reverse ? '1.045-0.035*on/$n' : '1.01+0.035*on/$n',
      'iw/2-iw/zoom/2',
      'ih/2-ih/zoom/2',
    ),
  };
  return "zoompan=z='$z':x='$x':y='$y':d=1:s=1080x1920:fps=30";
}
