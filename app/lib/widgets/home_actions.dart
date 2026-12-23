import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/app_tabs.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/maps/my_places.dart';
import 'package:uautonomy/theme.dart';
import 'package:uautonomy/widgets/brand.dart';

/// Дві головні дії на «Довідці»: номери служб і найближче укриття.
/// Раніше це були дві смуги на всю ширину, які не відрізнялися від решти
/// списку.
class HomeActions extends StatelessWidget {
  const HomeActions({super.key});

  @override
  Widget build(BuildContext context) {
    final b = BrandColors.of(context);
    // Уночі суцільна жовта плитка сліпить: темна з жовтою рамкою, як SosBar.
    final dark = Theme.of(context).brightness == Brightness.dark;
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final call = _ActionTile(
      icon: Icons.call,
      title: tr('112 і 103', '112 and 103'),
      subtitle: tr('усі екстрені номери', 'all emergency numbers'),
      semantics: tr(
        'У небезпеці: 112, швидка 103, ДСНС 101. Показати номери',
        'Emergency: 112, ambulance 103, rescue 101. Show numbers',
      ),
      fill: dark ? b.warnTint : b.marker,
      ink: dark ? b.onWarnTint : b.onMarker,
      border: dark ? b.marker.withValues(alpha: .6) : null,
      row: large,
      onTap: () => showEmergencyNumbers(context),
    );
    final shelter = _ActionTile(
      icon: Icons.near_me,
      title: tr('Укриття', 'Shelter'),
      subtitle: tr('найближче до вас', 'nearest to you'),
      semantics: tr('Найближче укриття', 'Nearest shelter'),
      fill: BrandColors.light.blue,
      ink: BrandColors.light.onBlue,
      row: large,
      onTap: () => openNearestShelter(context),
    );
    final tiles = large
        ? Column(children: [call, const SizedBox(height: 10), shelter])
        : _pair(call, shelter);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tiles,
        ValueListenableBuilder(
          valueListenable: MyPlacesStore.shelterCount,
          builder: (context, n, _) => n == 0
              ? const SizedBox.shrink()
              : const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: MySheltersButton(),
                ),
        ),
      ],
    );
  }

  Widget _pair(Widget call, Widget shelter) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: call),
          const SizedBox(width: 10),
          Expanded(child: shelter),
        ],
      ),
    );
  }
}

/// Записані укриття відкриваються одразу, без GPS і без карти.
class MySheltersButton extends StatelessWidget {
  const MySheltersButton({super.key});

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    style: OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(48),
      alignment: Alignment.centerLeft,
    ),
    onPressed: () => openMyShelters(context),
    icon: const Icon(Icons.shield_outlined),
    label: Text(tr('Мої укриття: як зайти', 'My shelters: how to get in')),
  );
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.semantics,
    required this.fill,
    required this.ink,
    required this.row,
    required this.onTap,
    this.border,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String semantics;
  final Color fill;
  final Color ink;
  final Color? border;

  /// З великим шрифтом плитка на всю ширину, значок ліворуч від тексту.
  final bool row;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontFamily: displayFont,
            fontWeight: FontWeight.w800,
            fontSize: 19,
            height: 1.15,
            color: ink,
          ),
        ),
        const SizedBox(height: 2),
        Text(subtitle, style: TextStyle(fontSize: 13, height: 1.3, color: ink)),
      ],
    );
    final mark = Icon(icon, color: ink, size: 24);
    return Semantics(
      button: true,
      label: semantics,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: fill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: border == null ? BorderSide.none : BorderSide(color: border!),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: row
                ? Row(
                    children: [
                      mark,
                      const SizedBox(width: 14),
                      Expanded(child: text),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [mark, const SizedBox(height: 10), text],
                  ),
          ),
        ),
      ),
    );
  }
}
