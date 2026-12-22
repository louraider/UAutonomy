import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/theme.dart';
import 'package:uautonomy/widgets/brand.dart';

/// Вкладки застосунку: значок, значок вибраної і підпис.
List<(IconData, IconData, String)> get appDestinations => [
  (Icons.menu_book_outlined, Icons.menu_book, tr('Довідка', 'Guide')),
  (Icons.forum_outlined, Icons.forum, tr('Помічник', 'Assistant')),
  (Icons.map_outlined, Icons.map, tr('Карти', 'Maps')),
  (Icons.download_outlined, Icons.download, tr('Пакети', 'Downloads')),
  (Icons.wifi_tethering, Icons.wifi_tethering, tr('Обмін', 'Share')),
];

/// До цієї ширини — нижня панель, як на телефоні.
const railFrom = 720.0;

/// Від цієї ширини бічна панель розгорнута, з підписами поруч зі значками.
const extendedRailFrom = 1040.0;

/// Навігація під розмір вікна. На телефоні нижня панель; на ПК бічна, бо
/// нижня розтягувала п'ять пунктів на весь монітор, а екран лишався
/// вузькою колонкою посередині.
class AdaptiveNav extends StatelessWidget {
  const AdaptiveNav({
    super.key,
    required this.selected,
    required this.onSelect,
    required this.onSettings,
    required this.body,
    this.navigatorKey,
  });

  final int selected;
  final ValueChanged<int> onSelect;
  final VoidCallback onSettings;
  final Widget body;

  /// Ключ внутрішнього навігатора. З ним екрани, відкриті поверх вкладок
  /// (налаштування, читання по кроках), на ПК стають праворуч від бічної
  /// панелі, і меню лишається на місці. На телефоні вони, як і раніше,
  /// закривають нижню панель.
  final GlobalKey<NavigatorState>? navigatorKey;

  Widget _pages(Widget home) => navigatorKey == null
      ? home
      : Navigator(
          key: navigatorKey,
          // Щоб клавішею Tab можна було дійти до бічної панелі.
          routeTraversalEdgeBehavior: TraversalEdgeBehavior.parentScope,
          pages: [MaterialPage<void>(child: home)],
          onDidRemovePage: (_) {},
        );

  /// Наскільки можна збільшити підписи, щоб найдовший («Помічник») ще вліз
  /// у свою п'яту частину панелі. Повний розмір видно, якщо затримати палець.
  static double _labelScale(BuildContext context, double width) {
    final style = Theme.of(context).navigationBarTheme.labelTextStyle
        ?.resolve({WidgetState.selected});
    var longest = 1.0;
    for (final (_, _, label) in appDestinations) {
      final p = TextPainter(
        text: TextSpan(
          text: label,
          // Тема не називає шрифт, а без нього ширина вийшла б чужа.
          style: const TextStyle(fontFamily: textFont).merge(style),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      if (p.width > longest) longest = p.width;
      p.dispose();
    }
    final insets = MediaQuery.paddingOf(context).horizontal;
    final cell = (width - insets) / appDestinations.length - 4;
    return (cell / longest).clamp(0.8, 1.3);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < railFrom) {
      return _pages(
        Scaffold(
          body: body,
          bottomNavigationBar: MediaQuery.withClampedTextScaling(
            maxScaleFactor: _labelScale(context, width),
            child: NavigationBar(
              selectedIndex: selected,
              onDestinationSelected: onSelect,
              destinations: [
                for (final (icon, sel, label) in appDestinations)
                  NavigationDestination(
                    icon: Icon(icon),
                    selectedIcon: Icon(sel),
                    label: label,
                  ),
              ],
            ),
          ),
        ),
      );
    }
    final extended = width >= extendedRailFrom;
    final b = BrandColors.of(context);
    return Scaffold(
      body: Row(
        children: [
          SafeArea(
            child: NavigationRail(
              extended: extended,
              minExtendedWidth: 200,
              labelType: extended
                  ? NavigationRailLabelType.none
                  : NavigationRailLabelType.all,
              selectedIndex: selected,
              onDestinationSelected: onSelect,
              leading: Padding(
                padding: const EdgeInsets.fromLTRB(8, 12, 8, 20),
                child: extended
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const BrandMark(size: 36),
                          const SizedBox(width: 10),
                          Text(
                            tr('Автономія', 'Autonomy'),
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ],
                      )
                    : const BrandMark(size: 36),
              ),
              trailing: Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: _SettingsButton(
                      extended: extended,
                      onPressed: onSettings,
                    ),
                  ),
                ),
              ),
              destinations: [
                for (final (icon, sel, label) in appDestinations)
                  NavigationRailDestination(
                    icon: Icon(icon),
                    selectedIcon: Icon(sel),
                    label: Text(label),
                  ),
              ],
            ),
          ),
          VerticalDivider(width: 1, thickness: 1, color: b.line),
          Expanded(
            // Лівий відступ (виріз екрана) уже врахувала бічна панель.
            child: MediaQuery.removePadding(
              context: context,
              removeLeft: true,
              child: _pages(Scaffold(body: body)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Налаштування внизу бічної панелі: на розгорнутій з підписом, як решта
/// пунктів. Сама шестерня губилася.
class _SettingsButton extends StatelessWidget {
  const _SettingsButton({required this.extended, required this.onPressed});

  final bool extended;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tip = tr('Налаштування і відгук', 'Settings and feedback');
    if (!extended) {
      return IconButton(
        tooltip: tip,
        icon: const Icon(Icons.settings_outlined),
        onPressed: onPressed,
      );
    }
    final b = BrandColors.of(context);
    return Tooltip(
      message: tip,
      child: SizedBox(
        width: 196,
        child: TextButton.icon(
          style: TextButton.styleFrom(
            alignment: Alignment.centerLeft,
            foregroundColor: b.muted,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          ),
          onPressed: onPressed,
          icon: const Icon(Icons.settings_outlined, size: 24),
          label: Padding(
            // Врівень з підписами вкладок вище.
            padding: const EdgeInsets.only(left: 20),
            child: Text(tr('Налаштування', 'Settings'), maxLines: 1),
          ),
        ),
      ),
    );
  }
}
