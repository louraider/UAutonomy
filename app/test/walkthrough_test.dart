// Обхід усіх екранів, щоб перевірити вигляд: телефон і ПК, світла й темна
// тема, українська й англійська. Не для CI, лише знімки для перегляду:
//   WALK_SHOTS=/тека UAUTONOMY_RUST_LIB=$PWD/rust/target/release/librust_lib_uautonomy.so \
//     flutter test test/walkthrough_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/downloads/download_manager.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/legal/terms.dart';
import 'package:uautonomy/main.dart';
import 'package:uautonomy/screens/library_screen.dart';
import 'package:uautonomy/screens/settings_screen.dart';
import 'package:uautonomy/screens/step_reader.dart';
import 'package:uautonomy/screens/welcome_screen.dart';
import 'package:uautonomy/src/rust/api/library.dart';
import 'package:uautonomy/src/rust/frb_generated.dart';
import 'package:uautonomy/theme.dart';
import 'package:uautonomy/widgets/cpr_metronome.dart';
import 'package:uautonomy/widgets/family_plan.dart';
import 'package:uautonomy/widgets/go_bag.dart';
import 'package:uautonomy/widgets/med_card.dart';

final _outDir = Platform.environment['WALK_SHOTS'];
final _rustLib = Platform.environment['UAUTONOMY_RUST_LIB'];

Future<void> _loadFonts() async {
  Future<void> family(String name, List<String> files) async {
    final loader = FontLoader(name);
    for (final f in files) {
      loader.addFont(
        File(f).readAsBytes().then((b) => ByteData.sublistView(b)),
      );
    }
    await loader.load();
  }

  await family(displayFont, [
    'assets/fonts/WixMadeforDisplay-700.ttf',
    'assets/fonts/WixMadeforDisplay-800.ttf',
  ]);
  await family(textFont, [
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold'])
      'assets/fonts/WixMadeforText-$w.ttf',
  ]);
  await family(monoFont, ['assets/fonts/IBMPlexMono-Medium.ttf']);
  final root = Platform.environment['FLUTTER_ROOT'];
  final icons = File(
    '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  if (root != null && icons.existsSync()) {
    await family('MaterialIcons', [icons.path]);
  }
}

final _key = GlobalKey();

Future<void> _settle(WidgetTester tester, [int ms = 1200]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  final skip = _outDir == null || _rustLib == null ? 'env' : null;
  late String dataDir;

  setUpAll(() async {
    if (skip != null) return;
    await _loadFonts();
    await RustLib.init(externalLibrary: ExternalLibrary.open(_rustLib!));
    final dir = await Directory.systemTemp.createTemp('uautonomy-walk');
    dataDir = dir.path;
    await openLibrary(dataDir: dir.path);
  });

  for (final lang in [AppLang.uk, AppLang.en]) {
    for (final desk in [false, true]) {
      for (final b in [Brightness.light, Brightness.dark]) {
        final tag = '${lang.name}-${desk ? 'pc' : 'ph'}-${b.name}';
        testWidgets(tag, skip: skip != null, (tester) async {
          appLang.value = lang;
          final size = desk ? const Size(1280, 800) : const Size(390, 800);
          final ratio = desk ? 1.0 : 2.0;
          tester.view.physicalSize = size * ratio;
          tester.view.devicePixelRatio = ratio;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          Future<void> save(String name) async {
            await tester.runAsync(() async {
              final boundary =
                  _key.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary;
              final image = await boundary.toImage(pixelRatio: ratio);
              final png = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File('$_outDir/$tag-$name.png')
                  .writeAsBytes(png!.buffer.asUint8List());
            });
          }

          Future<void> show(
            Widget home,
            String name, [
            Future<void> Function()? act,
          ]) async {
            await tester.pumpWidget(
              RepaintBoundary(
                key: _key,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: buildTheme(b),
                  home: home,
                ),
              ),
            );
            await _settle(tester);
            if (act != null) {
              await act();
              await _settle(tester);
            }
            await save(name);
          }

          Future<void> tab(String uk, String en, String name) =>
              show(const HomeScreen(), name, () async {
                await tester.tap(
                  find.descendant(
                    of: find.byWidgetPredicate(
                      (w) => w is NavigationBar || w is NavigationRail,
                    ),
                    matching: find.text(tr(uk, en)),
                  ),
                );
                await _settle(tester, 2500);
              });

          await show(const HomeScreen(), '01-library');
          await show(const HomeScreen(), '02-search', () async {
            await tester.enterText(
              find.byType(TextField).first,
              tr('кровотеча', 'bleeding'),
            );
          });
          await show(const HomeScreen(), '03-search-empty', () async {
            await tester.enterText(find.byType(TextField).first, 'qqqzzz');
          });
          final cats = categories();
          for (var i = 0; i < cats.length; i++) {
            await show(
              CategoryScreen(category: cats[i]),
              '04-cat-${cats[i].slug}',
            );
          }
          for (final id in ['fa-bleeding', 'cp-air-raid-home', 'fa-cpr']) {
            final c = card(id: id);
            if (c == null) continue;
            await show(Scaffold(body: CardScreen(card: c)), '05-card-$id');
            await show(StepReader(card: c), '06-steps-$id');
          }
          await tab('Помічник', 'Assistant', '07-chat');
          await tab('Карти', 'Maps', '08-maps');
          await tab('Пакети', 'Downloads', '09-packs');
          await tab('Обмін', 'Share', '10-share');
          await show(const SettingsScreen(), '11-settings');
          await show(
            WelcomeScreen(
              manager: DownloadManager.instance,
              prefs: DownloadPrefs(dataDir),
              onDone: (_) {},
            ),
            '12-welcome',
          );
          await show(const GoBagScreen(), '13-gobag');
          await show(const FamilyPlanScreen(), '14-family');
          await show(const MedCardScreen(), '15-medcard');
          await show(const TermsScreen(), '16-terms');
          await show(const CprMetronome(perCycle: 30), '17-cpr');
        });
      }
    }
  }
}
