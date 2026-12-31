import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:explorons_mali/core/studio.dart';
import 'package:explorons_mali/ui/theme.dart';
import 'package:explorons_mali/ui/workspace.dart';

void main() {
  const enabled = bool.fromEnvironment('GENERATE_PREVIEWS');
  testWidgets('Generate visual review images', (tester) async {
    await tester.runAsync(() async {
      final loader = FontLoader('Roboto');
      loader.addFont(
        Future.value(
          ByteData.sublistView(
            await File(
              '/System/Library/Fonts/Supplemental/Arial.ttf',
            ).readAsBytes(),
          ),
        ),
      );
      await loader.load();
      final icons = FontLoader('MaterialIcons');
      icons.addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await icons.load();
    });
    for (final size in [const Size(1440, 1000), const Size(390, 844)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      final s = Studio()..ready = true;
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: studioTheme(),
          home: RepaintBoundary(
            key: key,
            child: Workspace(studio: s),
          ),
        ),
      );
      await tester.runAsync(() async {
        await precacheImage(
          const AssetImage('assets/logo.png'),
          key.currentContext!,
        );
        await precacheImage(
          const AssetImage('assets/cover.jpg'),
          key.currentContext!,
        );
      });
      await tester.pumpAndSettle();
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(
          'docs/${size.width > 1000 ? 'desktop' : 'mobile'}.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
      if (size.width < 1000) {
        for (final entry in [
          (find.widgetWithText(ChoiceChip, 'Documentaire'), 'mobile_ambiances'),
          (find.text('Débit de la voix · 0 % = normal'), 'mobile_voix'),
        ]) {
          await Scrollable.ensureVisible(
            tester.element(entry.$1),
            alignment: .08,
          );
          await tester.pumpAndSettle();
          await tester.runAsync(() async {
            final image = await boundary.toImage();
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File(
              'docs/${entry.$2}.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
      }
      if (size.width < 1000) {
        await tester.tap(find.text('Transformer').first);
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            'docs/mobile_transformer.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
      await tester.pumpWidget(const SizedBox.shrink());
      s.dispose();
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  }, skip: !enabled);
}
