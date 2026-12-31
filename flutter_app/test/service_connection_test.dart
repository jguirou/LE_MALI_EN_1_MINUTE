import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:explorons_mali/core/studio.dart';

void main() {
  test(
    'Local asset reads do not require a connection, an address or a token',
    () async {
      final temp = await Directory.systemTemp.createTemp('mali-local-read-');
      final studio = Studio()..storage = temp;
      try {
        await Directory('${temp.path}/media').create();
        await File('${temp.path}/media/photo.jpg').writeAsBytes([1, 2, 3]);
        expect(await studio.request('/assets/photo.jpg'), [1, 2, 3]);
        expect((await studio.api('/health'))['engine'], 'local');
        expect(
          await studio.api('/split', {'script': 'Bonjour. Une autre phrase.'}),
          {
            'scenes': ['Bonjour. Une autre phrase.'],
          },
        );
      } finally {
        studio.dispose();
        await temp.delete(recursive: true);
      }
    },
  );
}
