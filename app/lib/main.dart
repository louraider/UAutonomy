import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uautonomy/app_tabs.dart';
import 'package:uautonomy/distribution.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/maps/my_places.dart';
import 'package:uautonomy/maps/shared_shelters.dart';
import 'package:uautonomy/downloads/download_manager.dart';
import 'package:uautonomy/screens/chat_screen.dart';
import 'package:uautonomy/screens/library_screen.dart';
import 'package:uautonomy/screens/maps_screen.dart';
import 'package:uautonomy/screens/packs_screen.dart';
import 'package:uautonomy/screens/settings_screen.dart';
import 'package:uautonomy/screens/share_screen.dart';
import 'package:uautonomy/screens/welcome_screen.dart';
import 'package:uautonomy/src/rust/api/library.dart';
import 'package:uautonomy/src/rust/api/packs.dart' show installedPacks;
import 'package:uautonomy/src/rust/frb_generated.dart';
import 'package:uautonomy/stats/stats.dart';
import 'package:uautonomy/theme.dart';
import 'package:uautonomy/theme_mode.dart';
import 'package:uautonomy/update/update_check.dart';
import 'package:uautonomy/widgets/adaptive_nav.dart';
import 'package:uautonomy/widgets/family_plan.dart';
import 'package:uautonomy/widgets/med_card.dart';
import 'package:uautonomy/widgets/saved_lists.dart';
import 'package:uautonomy/widgets/tourniquet_timer.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RustLib.init();
  final dir = await getApplicationSupportDirectory();
  if (Platform.isIOS) await _excludeFromBackup(dir.path);
  String? error;
  try {
    await openLibrary(dataDir: dir.path);
  } catch (e) {
    error = '$e';
  }
  LangPrefs(dir.path).bind();
  await Stats.instance.init(dir.path);
  ThemePrefs(dir.path).bind();
  await TourniquetClock.instance.init(dir.path);
  await RecentCards.list.init(dir.path);
  await goBagChecks.init(dir.path);
  await MedCard.init(dir.path);
  await FamilyPlan.init(dir.path);
  MyPlacesStore(dir.path).load();
  SharedShelters.instance.init(dir.path);
  DownloadManager.instance = DownloadManager(
    RustPackBackend(dataDir: dir.path),
  );
  track('app_open', {'dist': distChannel});
  runApp(UAutonomyApp(startupError: error, dataDir: dir.path));
}

/// На iPhone тека застосунку потрапляє в резервну копію iCloud, а там
/// гігабайти карт, енциклопедій і моделей, які можна завантажити знову.
/// Apple вимагає таке виключати з копії (iCloud Data Storage Guidelines),
/// інакше App Store відхиляє застосунок, а користувачеві забивається iCloud.
Future<void> _excludeFromBackup(String path) async {
  try {
    await const MethodChannel('org.uautonomy/app')
        .invokeMethod<void>('excludeFromBackup', {'path': path});
  } catch (_) {}
}

final _navigator = GlobalKey<NavigatorState>();

class UAutonomyApp extends StatefulWidget {
  const UAutonomyApp({super.key, this.startupError, this.dataDir});

  final String? startupError;
  final String? dataDir;

  @override
  State<UAutonomyApp> createState() => _UAutonomyAppState();
}

class _UAutonomyAppState extends State<UAutonomyApp> {
  @override
  void initState() {
    super.initState();
    appLang.addListener(_onLang);
  }

  @override
  void dispose() {
    appLang.removeListener(_onLang);
    super.dispose();
  }

  void _onLang() {
    if (!mounted) return;
    setState(() {});
    rebuildAll(context);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: appThemeMode,
      builder: (context, mode, _) => MaterialApp(
        title: tr('Автономія', 'Autonomy'),
        navigatorKey: _navigator,
        // Esc на ПК: назад (з картки, налаштувань), а з іншої вкладки на
        // «Довідку». Діалоги закриваються Esc самі.
        builder: (context, child) => CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                _navigator.currentState?.maybePop(),
          },
          child: child!,
        ),
        debugShowCheckedModeBanner: false,
        // Без цього системні підписи Flutter англійські: «Back», «Dismiss»,
        // меню «Copy/Paste» у полях, підказки для читалки екрана.
        locale: appLocale,
        supportedLocales: supportedAppLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: mode,
        home: HomeScreen(
          startupError: widget.startupError,
          dataDir: widget.dataDir,
        ),
      ),
    );
  }
}

/// Сповіщення, що вміст бібліотеки змінився (встановили чи видалили пакет).
final libraryVersion = ValueNotifier<int>(0);

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.startupError, this.dataDir});

  final String? startupError;

  /// Тека даних; потрібна, щоб запам'ятати відкладене оновлення.
  final String? dataDir;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;
  UpdateInfo? _update;
  late final DownloadPrefs? _prefs = widget.dataDir == null
      ? null
      : DownloadPrefs(widget.dataDir!);
  final _downloads = DownloadManager.instance;
  bool _welcomePending = false;

  static const _tabNames = ['library', 'assistant', 'maps', 'packs', 'share'];

  /// Екрани, відкриті поверх вкладок.
  final _inner = GlobalKey<NavigatorState>();
  final _pagesKey = GlobalKey();
  bool _innerOpen = false;

  /// Є текст у пошуку «Довідки»: «Назад» спершу очищає його.
  final _libraryBack = ValueNotifier<VoidCallback?>(null);

  void _onLibraryBack() => setState(() {});

  void _goTo(int tab) {
    _inner.currentState?.popUntil((r) => r.isFirst);
    if (tab != _tab) track('tab_open', {'tab': _tabNames[tab]});
    setState(() => _tab = tab);
    if (_tabNames[tab] == 'packs') _downloads.refreshCatalog();
  }

  /// Застосунок на телефоні живе у фоні днями: повернулися до нього на
  /// «Пакетах», то перевіряємо, чи немає нових версій.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _downloads.onInstalled = () => libraryVersion.value++;
    appTabRequest.addListener(_onTabRequest);
    _libraryBack.addListener(_onLibraryBack);
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (_tabNames[_tab] == 'packs') _downloads.refreshCatalog();
      },
    );
    final p = _prefs;
    if (p != null) _downloads.attachPrefs(p);
    // Перший запуск: одразу пропонуємо вибрати область і завантажити карту,
    // енциклопедію й модель. І тим, у кого пакети вже є, але область ще не
    // вибрано (поставили карту вручну до появи цього екрана): уже наявне
    // картка позначить як встановлене. Тести застосунку (без dataDir) цей
    // екран не бачать.
    final prefs = _prefs;
    // Згоду на статистику питаємо не на першому запуску, а на наступному:
    // спершу людина має дістатися до карток без зайвих діалогів.
    final firstLaunch = prefs != null && !prefs.welcomeDone;
    if (prefs != null && !prefs.welcomeDone && widget.startupError == null) {
      bool fresh;
      try {
        fresh = installedPacks().isEmpty || prefs.region == null;
      } catch (_) {
        fresh = false;
      }
      if (fresh) {
        _welcomePending = true;
      } else {
        prefs.markWelcomeDone();
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (_welcomePending) {
        _showWelcome();
      } else if (!firstLaunch) {
        await askStatsConsent(context);
      }
    });
    final dir = widget.dataDir;
    if (dir != null && updateCheckSupported) {
      // Не заважаємо запуску: перевіряємо трохи згодом і лише раз.
      Future.delayed(const Duration(seconds: 5), () async {
        final u = await checkForUpdate(dir);
        if (mounted && u != null) setState(() => _update = u);
      });
    }
  }

  void _onTabRequest() {
    final t = appTabRequest.value;
    if (t == null) return;
    appTabRequest.value = null;
    if (mounted) _goTo(t);
  }

  @override
  void dispose() {
    appTabRequest.removeListener(_onTabRequest);
    _libraryBack.dispose();
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _showWelcome() async {
    final started = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (c) => WelcomeScreen(
          manager: _downloads,
          prefs: _prefs,
          onDone: (s) => Navigator.of(c).pop(s),
        ),
      ),
    );
    _prefs?.markWelcomeDone();
    if (started == true && mounted) _goTo(3);
  }

  void _dismissUpdate() {
    final u = _update;
    final dir = widget.dataDir;
    if (u != null && dir != null) dismissUpdate(dir, u.build);
    setState(() => _update = null);
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      LibraryScreen(version: libraryVersion, backAction: _libraryBack),
      ChatScreen(version: libraryVersion, onOpenPacks: () => _goTo(3)),
      MapsScreen(
        version: libraryVersion,
        onOpenPacks: () => _goTo(3),
        prefs: _prefs,
      ),
      PacksScreen(
        onChanged: () => libraryVersion.value++,
        manager: _downloads,
        prefs: _prefs,
      ),
      const ShareScreen(),
    ];
    // «Назад» з іншої вкладки веде на «Довідку», а не закриває застосунок:
    // на Android закриття стирало розмову з помічником.
    return PopScope(
      canPop: _tab == 0 && !_innerOpen && _libraryBack.value == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        // Відкрита клавіатура: «Назад» лише ховає її, текст лишається.
        if (View.of(context).viewInsets.bottom > 0) {
          FocusManager.instance.primaryFocus?.unfocus();
          return;
        }
        final inner = _inner.currentState;
        if (inner != null && inner.canPop()) {
          inner.maybePop();
        } else if (_tab == 0) {
          _libraryBack.value?.call();
        } else {
          _goTo(0);
        }
      },
      // На ПК: Ctrl+1…5 перемикають вкладки.
      child: CallbackShortcuts(
        bindings: {
          for (var i = 0; i < pages.length; i++)
            SingleActivator(
              LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i),
              control: true,
            ): () =>
                _goTo(i),
        },
        child: Focus(
          autofocus: true,
          child: NotificationListener<NavigationNotification>(
            onNotification: (n) {
              if (n.canHandlePop != _innerOpen) {
                setState(() => _innerOpen = n.canHandlePop);
              }
              return false;
            },
            child: _scaffold(pages),
          ),
        ),
      ),
    );
  }

  Widget _scaffold(List<Widget> pages) {
    return AdaptiveNav(
      selected: _tab,
      onSelect: _goTo,
      navigatorKey: _inner,
      onSettings: () => _inner.currentState?.pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
        (r) => r.isFirst,
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (widget.startupError != null)
              MaterialBanner(
                content: Text(
                  tr(
                    'Не вдалося відкрити бібліотеку: ${widget.startupError}',
                    'Could not open the library: ${widget.startupError}',
                  ),
                ),
                actions: const [SizedBox.shrink()],
              ),
            if (_update case final u?)
              MaterialBanner(
                leading: const Icon(Icons.system_update),
                content: Text(
                  u.date.isEmpty
                      ? tr(
                          'Вийшла нова версія «Автономії».',
                          'A new version of Autonomy is out.',
                        )
                      : tr(
                          'Вийшла нова версія «Автономії» від ${u.date}.',
                          'A new version of Autonomy is out (${u.date}).',
                        ),
                ),
                actions: [
                  TextButton(
                    onPressed: _dismissUpdate,
                    child: Text(tr('Не зараз', 'Not now')),
                  ),
                  FilledButton(
                    onPressed: () async {
                      final ok = await openDownload(u.url);
                      if (!ok && mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              tr(
                                'Завантажте з ${u.url}',
                                'Download from ${u.url}',
                              ),
                            ),
                          ),
                        );
                      }
                    },
                    child: Text(tr('Завантажити', 'Download')),
                  ),
                ],
              ),
            Expanded(
              child: IndexedStack(
                // Ключ зберігає вкладки (розмову, карту), коли вікно
                // звужують і бічна панель стає нижньою.
                key: _pagesKey,
                index: _tab,
                children: pages,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
