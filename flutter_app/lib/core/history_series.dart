import 'dart:convert';

import 'types.dart';

const historySeriesName = 'Mali : aux origines d’une nation';
const historyEpisodeFormat = 'mali-origines-episode-v1';

const historySeasons = [
  (8, 'Avant même que le Mali existe'),
  (16, 'L’Empire du Ghana : le premier géant'),
  (26, 'Soumaoro Kanté et Soundiata Keïta'),
  (34, 'La construction de l’Empire du Mali'),
  (46, 'L’âge d’or de l’Empire du Mali'),
  (56, 'L’Empire songhaï'),
  (64, 'Les royaumes après les grands empires'),
  (72, 'Les derniers grands résistants'),
  (79, 'Le Mali sous la colonisation'),
  (87, 'La naissance de la République du Mali'),
  (94, 'Du régime militaire à la démocratie'),
  (100, 'Le Mali contemporain'),
];

const historyEpisodes = [
  'Quand le Sahara était vert.',
  'Les premiers habitants du territoire malien.',
  'Ounjougou, les secrets d’une civilisation ancienne.',
  'Pourquoi le Sahara est devenu un désert.',
  'La naissance des premières communautés agricoles.',
  'Les anciennes civilisations du Dhar Tichitt.',
  'Le fer, une révolution en Afrique de l’Ouest.',
  'Djenné-Djeno, une ville africaine avant les grands empires.',
  'Le Wagadou, la naissance d’une puissance.',
  'Les origines de l’Empire du Ghana.',
  'La légende du serpent Bida.',
  'Koumbi Saleh et le mystère de la capitale.',
  'L’or qui attirait les marchands du monde.',
  'Comment fonctionnait le royaume.',
  'Les Almoravides et le mystère du déclin du Ghana.',
  'La chute d’un géant et l’apparition de nouveaux royaumes.',
  'Le royaume du Sosso.',
  'Soumaoro Kanté, le roi redouté.',
  'La prophétie de la naissance de Soundiata.',
  'Sogolon, la mère du futur empereur.',
  'L’enfant qui ne pouvait pas marcher, selon l’épopée.',
  'Le jour où Soundiata se leva.',
  'L’exil du jeune prince.',
  'Le retour de Soundiata Keïta.',
  'La bataille de Kirina.',
  'La naissance de l’Empire du Mali.',
  'Comment Soundiata unifia le Mandé.',
  'La charte du Mandé et ses traditions.',
  'Les clans et l’organisation de la société.',
  'L’armée de l’Empire du Mali.',
  'Les griots, gardiens de la mémoire.',
  'Niani et le mystère de la capitale impériale.',
  'La disparition de Soundiata Keïta.',
  'La lutte pour sa succession.',
  'Les successeurs de Soundiata.',
  'Sakura, l’ancien esclave devenu empereur.',
  'Le mystérieux souverain parti explorer l’Atlantique.',
  'L’arrivée au pouvoir de Mansa Moussa.',
  'D’où venait son immense richesse ?',
  'Le pèlerinage qui stupéfia le monde.',
  'Comment son passage affecta le prix de l’or en Égypte.',
  'Tombouctou, la cité du savoir.',
  'Les manuscrits et les savants de l’empire.',
  'Ibn Battûta raconte le Mali médiéval.',
  'La mort de Mansa Moussa.',
  'Les premières fissures de l’empire.',
  'Les origines du royaume de Gao.',
  'Le déclin progressif de l’Empire du Mali.',
  'Sonni Ali Ber, le grand conquérant.',
  'La conquête de Tombouctou.',
  'Askia Mohammed et la prise du pouvoir.',
  'L’apogée de l’Empire songhaï.',
  'Les rivalités au sein de la dynastie.',
  'L’expédition marocaine.',
  'La bataille de Tondibi.',
  'La fin d’un empire.',
  'Que devient le Mali après les grands empires ?',
  'Les origines du royaume bambara de Ségou.',
  'Biton Coulibaly.',
  'Ngolo Diarra et sa dynastie.',
  'Le royaume du Kaarta.',
  'Sékou Amadou et l’Empire du Macina.',
  'Hamdallaye, une capitale religieuse.',
  'Les rivalités entre les royaumes.',
  'El Hadj Omar Tall.',
  'La naissance de l’Empire toucouleur.',
  'La conquête de Ségou.',
  'Samory Touré et l’Empire du Wassoulou.',
  'Tiéba Traoré et le royaume du Kénédougou.',
  'Babemba Traoré.',
  'La résistance de Sikasso.',
  'La fin des grands royaumes indépendants.',
  'L’arrivée des Français.',
  'La conquête coloniale.',
  'La naissance du Soudan français.',
  'La construction du chemin de fer.',
  'Le travail forcé et la vie sous la colonisation.',
  'Les tirailleurs soudanais.',
  'Les premières luttes politiques pour l’indépendance.',
  'Modibo Keïta, les débuts d’un futur président.',
  'La Fédération du Mali.',
  'La séparation avec le Sénégal.',
  'Le 22 septembre 1960.',
  'Pourquoi le pays choisit le nom Mali.',
  'La création du franc malien.',
  'Les ambitions économiques de Modibo Keïta.',
  'Le coup d’État de 1968.',
  'L’arrivée de Moussa Traoré.',
  'Les grandes sécheresses et les difficultés économiques.',
  'La montée de la contestation populaire.',
  'Les événements de mars 1991.',
  'Amadou Toumani Touré et la transition.',
  'La naissance de la Troisième République.',
  'Les années Alpha Oumar Konaré.',
  'Le retour d’Amadou Toumani Touré.',
  'La crise de 2012.',
  'Les années Ibrahim Boubacar Keïta.',
  'Les changements politiques de 2020 et 2021.',
  'Le Mali et la recomposition du Sahel.',
  'Le Mali d’aujourd’hui, héritier de plusieurs millénaires d’histoire.',
];

int historySeasonFor(int episode) =>
    historySeasons.indexWhere((season) => episode <= season.$1) + 1;

String episodeOpeningTitle(Json episode) =>
    'S${episode['season']} · É${episode['number']} / ${historyEpisodes.length}'
    '\n${episode['cover_title']}';

String projectOpeningTitle(Json project) => project['history_episode'] is Map
    ? episodeOpeningTitle(Json.from(project['history_episode']))
    : project['title']?.toString() ?? '';

({String title, String message})? episodeEnding(Json? episode) {
  final number = episode?['number'];
  if (number is! int || number < 1 || number > historyEpisodes.length) {
    return null;
  }
  if (number == historyEpisodes.length) {
    return (
      title: 'Fin de la série',
      message: 'Merci d’avoir suivi ces 100 épisodes.',
    );
  }
  return (
    title: 'À suivre…',
    message: 'Épisode ${number + 1} · ${historyEpisodes[number]}',
  );
}

Json parseHistoryEpisode(String input) {
  final raw = input.trim();
  final fenced = RegExp(
    r'^```(?:json)?\s*\n([\s\S]*?)\n\s*```$',
  ).firstMatch(raw);
  return validateHistoryEpisode(jsonDecode(fenced?.group(1) ?? raw));
}

Json validateHistoryEpisode(Object? decoded) {
  if (decoded is! Map<String, dynamic> ||
      decoded['format'] != historyEpisodeFormat) {
    throw const FormatException(
      'Le format attendu est mali-origines-episode-v1.',
    );
  }

  String stringField(Json data, String key) {
    final value = data[key];
    if (value is! String || value.trim().isEmpty) {
      throw FormatException('Le champ « $key » doit contenir du texte.');
    }
    return value.trim();
  }

  List<String> stringList(String key, {required int min, required int max}) {
    final value = decoded[key];
    if (value is! List ||
        value.length < min ||
        value.length > max ||
        !value.every((item) => item is String && item.trim().isNotEmpty)) {
      throw FormatException('Le champ « $key » attend de $min à $max textes.');
    }
    return value.cast<String>().map((item) => item.trim()).toList();
  }

  final number = decoded['number'];
  if (number is! int || number < 1 || number > historyEpisodes.length) {
    throw FormatException(
      'Le numéro doit être compris entre 1 et ${historyEpisodes.length}.',
    );
  }
  final season = historySeasonFor(number);
  if (decoded['season'] != season) {
    throw FormatException('L’épisode $number appartient à la saison $season.');
  }
  final entries = decoded['scenes'];
  if (entries is! List || entries.length < 5 || entries.length > 8) {
    throw const FormatException('Le dossier doit contenir de 5 à 8 scènes.');
  }

  final scenes = <Json>[];
  for (final (index, entry) in entries.indexed) {
    if (entry is! Map<String, dynamic>) {
      throw FormatException('La scène ${index + 1} doit être un objet.');
    }
    final narration = stringField(entry, 'narration');
    if (RegExp(r'\n\s*\n').hasMatch(narration)) {
      throw FormatException(
        'Écris un seul paragraphe pour la scène ${index + 1}.',
      );
    }
    final image = stringField(entry, 'image');
    final stem = 'scene-${(index + 1).toString().padLeft(2, '0')}';
    if (!RegExp(
      '^$stem\\.(jpg|jpeg|png|webp)\$',
      caseSensitive: false,
    ).hasMatch(image)) {
      throw FormatException(
        'La scène ${index + 1} attend un fichier $stem.jpg, .jpeg, .png ou .webp.',
      );
    }
    final kind = stringField(entry, 'image_kind');
    if (!['archive', 'reconstitution', 'carte', 'photo'].contains(kind)) {
      throw FormatException(
        'Type d’image invalide pour la scène ${index + 1}.',
      );
    }
    scenes.add({
      'narration': narration,
      'image': image,
      'image_kind': kind,
      'visual': stringField(entry, 'visual'),
      'image_credit': stringField(entry, 'image_credit'),
    });
  }
  return {
    'season': season,
    'number': number,
    'title': stringField(decoded, 'title'),
    'cover_title': stringField(decoded, 'cover_title'),
    'music': stringField(decoded, 'music'),
    'tiktok_caption': stringField(decoded, 'tiktok_caption'),
    'hashtags': stringList('hashtags', min: 0, max: 5),
    'sources': stringList('sources', min: 1, max: 12),
    'scenes': scenes,
  };
}
