import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import '../core/types.dart';
import 'edge_token.dart';
import 'speech_timing.dart';

class OnlineServices {
  static String id() {
    final bytes = List.generate(16, (_) => Random.secure().nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static Future<Uint8List> fetch(Uri uri, {Json? data, String? key}) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.openUrl(data == null ? 'GET' : 'POST', uri);
      req.headers.set(
        'User-Agent',
        'ExploronsMali/1.1 (personal video studio)',
      );
      if (key != null) req.headers.set('Authorization', 'Bearer $key');
      if (data != null) {
        final raw = utf8.encode(jsonEncode(data));
        req.headers.contentType = ContentType.json;
        req.contentLength = raw.length;
        req.add(raw);
      }
      final response = await req.close().timeout(const Duration(minutes: 2));
      final body = await consolidateHttpClientResponseBytes(response);
      if (response.statusCode >= 400) {
        final detail = utf8.decode(body, allowMalformed: true);
        throw HttpException(
          'HTTP ${response.statusCode} : ${detail.substring(0, min(detail.length, 500))}',
          uri: uri,
        );
      }
      return body;
    } finally {
      client.close();
    }
  }

  static Duration _speechClockOffset = Duration.zero;
  static Future<List<WordTiming>> edgeVoice(
    String text,
    String voice,
    String output, {
    int attempt = 0,
    int rate = 0,
  }) async {
    final now = DateTime.now().toUtc().add(_speechClockOffset);
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    String two(int n) => n.toString().padLeft(2, '0');
    final timestamp =
        '${weekdays[now.weekday - 1]} ${months[now.month - 1]} ${two(now.day)} ${now.year} ${two(now.hour)}:${two(now.minute)}:${two(now.second)} GMT+0000 (Coordinated Universal Time)';
    final uri = Uri(
      scheme: 'wss',
      host: 'speech.platform.bing.com',
      port: 443,
      path: '/consumer/speech/synthesize/readaloud/edge/v1',
      queryParameters: {
        'TrustedClientToken': '6A5AA1D4EAFF4E9FB37E23D68491D6F4',
        'ConnectionId': id(),
        'Sec-MS-GEC': edgeToken(now.millisecondsSinceEpoch / 1000),
        'Sec-MS-GEC-Version': '2-143.0.3650.75',
      },
    );
    final socketClient = HttpClient()
      ..userAgent =
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36 Edg/143.0.0.0';
    late WebSocket ws;
    try {
      ws = await WebSocket.connect(
        uri.toString(),
        headers: {
          'Cookie': 'muid=${id().toUpperCase()};',
          'Accept-Language': 'en-US,en;q=0.9',
          'Origin': 'chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold',
          'Pragma': 'no-cache',
          'Cache-Control': 'no-cache',
        },
        customClient: socketClient,
      ).timeout(const Duration(seconds: 25));
    } on WebSocketException {
      socketClient.close(force: true);
      if (attempt >= 2) rethrow;
      final client = HttpClient();
      try {
        final request = await client.headUrl(
          Uri.https('speech.platform.bing.com', '/'),
        );
        final response = await request.close().timeout(
          const Duration(seconds: 15),
        );
        final date = response.headers.value('date');
        if (date != null) {
          _speechClockOffset = HttpDate.parse(
            date,
          ).difference(DateTime.now().toUtc());
        }
        await response.drain<void>();
      } finally {
        client.close();
      }
      return edgeVoice(text, voice, output, attempt: attempt + 1, rate: rate);
    }
    final audio = BytesBuilder(copy: false);
    final timings = <WordTiming>[];
    var serverStatus = '';
    final pace = speechRate(rate);
    final rateValue = "${pace >= 0 ? '+' : ''}$pace%";
    final xml = text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');
    try {
      ws.add(
        'X-Timestamp:$timestamp\r\nContent-Type:application/json; charset=utf-8\r\nPath:speech.config\r\n\r\n${jsonEncode({
          'context': {
            'synthesis': {
              'audio': {
                'metadataoptions': {'sentenceBoundaryEnabled': 'false', 'wordBoundaryEnabled': 'true'},
                'outputFormat': 'audio-24khz-48kbitrate-mono-mp3',
              },
            },
          },
        })}\r\n',
      );
      ws.add(
        'X-RequestId:${id()}\r\nContent-Type:application/ssml+xml\r\nX-Timestamp:${timestamp}Z\r\nPath:ssml\r\n\r\n<speak version="1.0" xmlns="http://www.w3.org/2001/10/synthesis" xml:lang="fr-FR"><voice name="$voice"><prosody rate="$rateValue" pitch="+0Hz" volume="+0%">$xml</prosody></voice></speak>',
      );
      await for (final event in ws.timeout(const Duration(seconds: 45))) {
        if (event is String) {
          final separator = event.indexOf('\r\n\r\n');
          final headers = separator < 0 ? event : event.substring(0, separator);
          final statusLines = headers
              .split('\r\n')
              .where((line) =>
                  line.startsWith('X-') ||
                  line.startsWith('Path:') ||
                  line.startsWith('HTTP/'))
              .join(' ');
          final body = separator < 0 ? '' : event.substring(separator + 4).trim();
          final responseDetails = [statusLines, if (body.isNotEmpty) body].join(' — ');
          if (responseDetails.isNotEmpty) {
            serverStatus = responseDetails.substring(0, min(600, responseDetails.length));
          }
          if (event.contains('Path:turn.end')) break;
        }
        if (event is String && event.contains('Path:audio.metadata')) {
          final body = event.indexOf('\r\n\r\n');
          if (body >= 0) {
            timings.addAll(parseWordMetadata(event.substring(body + 4)));
          }
        }
        if (event is List<int> && event.length >= 2) {
          final headerSize = (event[0] << 8) | event[1];
          if (headerSize + 2 <= event.length) {
            final header = utf8.decode(
              event.sublist(2, headerSize + 2),
              allowMalformed: true,
            );
            if (header.contains('Path:audio')) {
              audio.add(event.sublist(headerSize + 2));
            }
          }
        }
      }
    } finally {
      await ws.close();
      socketClient.close(force: true);
    }
    if (audio.length < 100) {
      // Edge occasionally closes a synthesis turn without sending its audio
      // frame, especially after several short dialogue utterances. Retry once.
      if (attempt < 2) {
        await Future<void>.delayed(Duration(seconds: attempt + 1));
        return edgeVoice(text, voice, output, attempt: attempt + 1, rate: rate);
      }
      throw StateError(
        'La voix en ligne ($voice) n’a renvoyé aucun son après ${attempt + 1} tentatives.${serverStatus.isEmpty ? ' Le serveur a fermé la synthèse sans statut exploitable.' : ' Réponse du serveur : $serverStatus'}',
      );
    }
    await File(output).writeAsBytes(audio.takeBytes());
    return timings;
  }

  static String normal(String text) {
    const from = 'àâäáãåéèêëîïíìôöóòõùûüúçÿœ';
    const to = 'aaaaaaeeeeiiiiooooouuuucyo';
    var result = text.toLowerCase().replaceAll('œ', 'oe');
    for (var i = 0; i < from.length - 1; i++) {
      result = result.replaceAll(from[i], to[i]);
    }
    return result;
  }

  static String? imageQuery(String scene) {
    final text = normal(scene);
    bool has(String words) => RegExp('\\b(?:$words)\\b').hasMatch(text);
    if (has('abonnez|commentaire|votre avis|dites-nous')) return null;
    if (has('informatique|logiciel|donnees|numerique')) {
      return 'geographic information system GIS computer spatial data mining';
    }
    if (has('cartographie|geologie|geologique')) {
      return 'Mali geological map mineral resources';
    }
    if (has('russie|russe|rosgeologia|cooperation')) {
      return 'Mali Russia mining cooperation flags official meeting';
    }
    if (has('or|mine|minier|miniere|exploitation')) {
      return 'Mali gold mine Sadiola open pit mining';
    }
    for (final (name, query) in [
      ('djenne', 'Djenne mosque Mali'),
      ('tombouctou', 'Timbuktu Mali manuscripts'),
      ('bamako', 'Bamako Mali'),
      ('dogon', 'Dogon Mali Bandiagara'),
      ('niger', 'Niger river Mali'),
    ]) {
      if (text.contains(name)) return query;
    }
    final words = text
        .split(RegExp(r'[^a-z0-9]+'))
        .where(
          (w) =>
              w.length > 4 &&
              !{
                'cette',
                'notre',
                'votre',
                'comme',
                'leurs',
                'entre',
                'apres',
                'avant',
                'decouvrez',
                'explorons',
                'bienvenue',
              }.contains(w),
        )
        .take(5);
    return 'Mali ${words.join(' ')}';
  }

  static Future<Json?> commons(String scene, Set<String> avoided) async {
    final query = imageQuery(scene);
    if (query == null) return null;
    final uri = Uri.https('commons.wikimedia.org', '/w/api.php', {
      'action': 'query',
      'format': 'json',
      'formatversion': '2',
      'generator': 'search',
      'gsrsearch': 'filetype:bitmap $query',
      'gsrnamespace': '6',
      'gsrlimit': '20',
      'prop': 'imageinfo',
      'iiprop': 'url|extmetadata',
      'iiurlwidth': '1400',
    });
    Json? best;
    var bestScore = 1;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final result = jsonDecode(utf8.decode(await fetch(uri))) as Map;
        if (result['error'] != null) {
          throw StateError('Wikimedia : ${result['error']['info']}');
        }
        final pages = result['query']?['pages'] as List? ?? [];
        for (final page in pages) {
          final title = page['title'].toString();
          if (avoided.contains(title)) continue;
          final info = (page['imageinfo'] as List?)?.first as Map?;
          if (info == null) continue;
          final metadata = Json.from(info['extmetadata'] ?? {});
          String plain(String key) =>
              metadata[key]?['value']
                  ?.toString()
                  .replaceAll(RegExp('<[^>]+>'), '')
                  .trim() ??
              '';
          final candidate = normal(
            '$title ${plain('ImageDescription')} ${plain('Categories')}',
          );
          if ([
            'blue marble',
            'planet earth',
            'bakery',
            'historic wall map',
            '18th century',
          ].any(candidate.contains)) {
            continue;
          }
          var score = 0;
          for (final word in normal(
            query,
          ).split(' ').where((w) => w.length >= 4)) {
            if (normal(title).contains(word)) {
              score += 3;
            } else if (candidate.contains(word)) {
              score++;
            }
          }
          if (score > bestScore) {
            bestScore = score;
            best = {
              'url': info['thumburl'] ?? info['url'],
              'title': title,
              'artist': plain('Artist'),
              'license': plain('LicenseShortName'),
              'credit': plain('Credit'),
              'page':
                  'https://commons.wikimedia.org/wiki/${Uri.encodeComponent(title.replaceAll(' ', '_'))}',
              'note': 'Recherche : $query',
            };
          }
        }
        return best;
      } on HttpException catch (e) {
        if (attempt == 2 || !RegExp('429|503').hasMatch(e.message)) rethrow;
        await Future<void>.delayed(Duration(seconds: 2 * (attempt + 1)));
      }
    }
    return best;
  }

  static Future<Json> ai(Json data) async {
    final endpoint = Uri.tryParse(data['endpoint'] ?? '');
    if (endpoint == null ||
        !['https', 'http'].contains(endpoint.scheme) ||
        (data['key'] ?? '').isEmpty ||
        (data['model'] ?? '').isEmpty) {
      throw StateError(
        'Renseigne l’adresse API, le modèle et la clé dans Réglages.',
      );
    }
    final editing = data['task'] == 'edit';
    final system = editing
        ? 'Tu es un assistant de montage. Propose des réglages pratiques à partir du texte. Tu ne vois pas la vidéo et ne dois jamais prétendre l’avoir analysée. N’invente pas de séquences.'
        : 'Tu es un scénariste et documentaliste francophone spécialisé dans le Mali. N’invente pas de dates, citations, chiffres ou faits historiques. Signale les incertitudes dans les notes. Retourne exclusivement un objet JSON valide.';
    final prompt = editing
        ? data['prompt']
        : '''Prépare une vidéo sur ${data['topic']}.
Durée : ${data['duration']}. Style : ${data['style']}. Rythme : ${data['pace']}.
Public francophone, ton accessible. Propose trois accroches courtes, une introduction, des scènes faciles à illustrer, une conclusion avec appel à commenter et à s’abonner à Explorons le Mali. Adapte la longueur à la durée. Donne une suggestion d’image réaliste par scène, une description TikTok et 5 à 8 hashtags. N’ajoute pas de musique.
JSON obligatoire : {"title":"titre","hooks":["accroche"],"intro":"narration","scenes":[{"text":"narration","image_prompt":"description"}],"conclusion":"narration","tiktok_description":"description","hashtags":["#Mali"],"notes":"précautions factuelles"}''';
    final payload = {
      'model': data['model'],
      'messages': [
        {'role': 'system', 'content': system},
        {'role': 'user', 'content': prompt},
      ],
      'temperature': .7,
      if (!editing) 'response_format': {'type': 'json_object'},
    };
    final result = jsonDecode(
      utf8.decode(await fetch(endpoint, data: payload, key: data['key'])),
    );
    final content = result['choices']?[0]?['message']?['content'];
    if (content is! String) throw StateError('Réponse IA inexploitable.');
    if (editing) return {'text': content};
    final generated = Json.from(
      jsonDecode(
        content.replaceAll(RegExp(r'^```(?:json)?\s*|\s*```$'), '').trim(),
      ),
    );
    final sceneData = generated['scenes'];
    if (sceneData is! List || sceneData.isEmpty) {
      throw StateError('Le service IA n’a fourni aucune scène.');
    }
    final texts = <String>[
      if ((generated['intro'] ?? '').toString().trim().isNotEmpty)
        generated['intro'].toString(),
      ...sceneData
          .whereType<Map>()
          .map((e) => (e['text'] ?? '').toString())
          .where((e) => e.trim().isNotEmpty),
      if ((generated['conclusion'] ?? '').toString().trim().isNotEmpty)
        generated['conclusion'].toString(),
    ];
    if (texts.isEmpty) throw StateError('Le script généré est vide.');
    return {
      'title': generated['title'] ?? data['topic'],
      'script': texts.join('\n\n'),
      'extras':
          'ACCROCHES\n${(generated['hooks'] as List? ?? []).join('\n')}\n\nSUGGESTIONS D’IMAGES\n${sceneData.whereType<Map>().map((e) => e['image_prompt'] ?? '').join('\n')}\n\nDESCRIPTION TIKTOK\n${generated['tiktok_description'] ?? ''}\n\nHASHTAGS\n${(generated['hashtags'] as List? ?? []).join(' ')}\n\nNOTES DE VÉRIFICATION\n${generated['notes'] ?? ''}',
      'scene_count': texts.length,
    };
  }
}
