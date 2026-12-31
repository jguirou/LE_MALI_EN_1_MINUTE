import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'core/studio.dart';
import 'ui/workspace.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    for (final entry in {
      'edge-tts (Dart token port)': 'edge_tts.txt',
      'FFmpegKit minimal': 'ffmpeg_kit_lgpl.txt',
      'Manrope (SIL Open Font License)': 'manrope_ofl.txt',
      'FFmpeg GPL text referenced by LGPL': 'gpl_v3.txt',
    }.entries) {
      yield LicenseEntryWithLineBreaks([
        entry.key,
      ], await rootBundle.loadString('assets/licenses/${entry.value}'));
    }
  });
  runApp(const MaliApp());
}

class MaliApp extends StatefulWidget {
  const MaliApp({super.key});
  @override
  State<MaliApp> createState() => _MaliAppState();
}

class _MaliAppState extends State<MaliApp> {
  final studio = Studio();
  @override
  void initState() {
    super.initState();
    studio.init();
  }

  @override
  void dispose() {
    studio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Explorons le Mali • Studio',
    debugShowCheckedModeBanner: false,
    locale: const Locale('fr'),
    supportedLocales: const [Locale('fr')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: studioTheme(),
    home: Workspace(studio: studio),
  );
}
