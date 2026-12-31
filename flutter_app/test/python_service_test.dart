// Regression coverage for the former server-backed project format.
// Native creation is verified by integration_test/local_creation_test.dart.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:explorons_mali/engine/local_engine.dart';

void main() {
  test(
    'Portable project export and missing legacy media are handled locally',
    () async {
      final temp = await Directory.systemTemp.createTemp('mali-portable-');
      final engine = LocalEngine(() => temp);
      try {
        final project = await engine.importProject({
          'app': 'Explorons le Mali Studio',
          'version': 3,
          'title': 'Mali',
          'script': 'Texte conservé.',
          'images': ['old-server-image.jpg'],
        });
        expect(project['images'], ['']);
        expect(project['missing_images'], [1]);
        expect(project['script'], 'Texte conservé.');
        final portable = await engine.exportProject(project);
        expect(portable['embedded_images'], isEmpty);
        expect(
          await engine.call('/jobs/interrupted'),
          containsPair('state', 'error'),
        );
      } finally {
        await temp.delete(recursive: true);
      }
    },
  );
}
