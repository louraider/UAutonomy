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
  });

  final int selected;
  final ValueChanged<int> onSelect;
  final VoidCallback onSettings;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < railFrom) {
      return Scaffold(
        body: body,
        bottomNavigationBar: NavigationBar(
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
                    child: IconButton(
                      tooltip: tr(
                        'Налаштування і відгук',
                        'Settings and feedback',
                      ),
                      icon: const Icon(Icons.settings_outlined),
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
          Expanded(child: body),
        ],
      ),
    );
  }
}
