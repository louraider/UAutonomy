import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/widgets/soft_wrap.dart';
import 'package:uautonomy/l10n.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uautonomy/theme.dart';
import 'package:uautonomy/widgets/family_plan.dart';
import 'package:uautonomy/widgets/med_card.dart';

/// Знак «Автономії»: синій квадрат, горизонталі й жовта мітка «ви тут».
/// Чим менший знак, тим менше горизонталей, щоб він не розпливався.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 32});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _MarkPainter(size)),
  );
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.px);

  final double px;

  static Path _ring(List<double> p) {
    // p: start x,y, далі чотири кубічні сегменти по 6 чисел.
    final path = Path()..moveTo(p[0], p[1]);
    for (var i = 2; i < p.length; i += 6) {
      path.cubicTo(p[i], p[i + 1], p[i + 2], p[i + 3], p[i + 4], p[i + 5]);
    }
    return path..close();
  }

  static final _outer = _ring([
    26, 64, 26, 42, 44, 26, 66, 26, 88, 26, 98, 40, 98, 56, //
    98, 72, 84, 92, 62, 92, 40, 92, 26, 84, 26, 64,
  ]);
  static final _middle = _ring([
    40, 62, 40, 49, 51, 39, 66, 39, 81, 39, 87, 48, 87, 58, //
    87, 68, 76, 80, 63, 80, 50, 80, 40, 74, 40, 62,
  ]);
  static final _inner = _ring([
    53, 60, 53, 53, 59, 49, 66, 49, 73, 49, 76, 53, 76, 58, //
    76, 63, 71, 69, 64, 69, 57, 69, 53, 66, 53, 60,
  ]);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 120);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 120, 120),
        const Radius.circular(28),
      ),
      Paint()..color = BrandColors.light.blue,
    );
    final rings = px >= 64
        ? [_outer, _middle, _inner]
        : px >= 40
        ? [_outer, _middle]
        : [_outer];
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = px >= 64 ? 4 : (px >= 40 ? 5 : 8)
      ..color = const Color(0x99FFFFFF);
    for (final r in rings) {
      canvas.drawPath(r, stroke);
    }
    canvas.drawCircle(
      const Offset(65, 59),
      px >= 64 ? 7 : (px >= 40 ? 9 : 14),
      Paint()..color = BrandColors.light.marker,
    );
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.px != px;
}

/// Заголовок вкладки: велика назва і, за потреби, дії праворуч.
class TabHeader extends StatelessWidget {
  const TabHeader({
    super.key,
    required this.title,
    this.trailing = const [],
    this.showMark = false,
  });

  final String title;
  final List<Widget> trailing;
  final bool showMark;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
          ),
          ...trailing,
          if (showMark)
            const Padding(
              padding: EdgeInsets.only(left: 8, right: 8),
              child: BrandMark(size: 32),
            ),
        ],
      ),
    );
  }
}

/// Жовта смуга з номерами екстрених служб. Натискання відкриває панель
/// з трьома службами; на телефоні номер іде в набирач, а дзвонить людина
/// сама. Раніше смуга виглядала як кнопка, але нічого не робила.
class SosBar extends StatelessWidget {
  const SosBar({super.key});

  @override
  Widget build(BuildContext context) {
    final b = BrandColors.of(context);
    // Уночі суцільна жовта смуга сліпить і перебиває саму інструкцію:
    // у темній темі вона темна з жовтою рамкою і теплим текстом.
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fill = dark ? b.warnTint : b.marker;
    final ink = dark ? b.onWarnTint : b.onMarker;
    return Semantics(
      button: true,
      label: tr(
        'У небезпеці: 112, швидка 103, ДСНС 101. Показати номери',
        'Emergency: 112, ambulance 103, rescue 101. Show numbers',
      ),
      excludeSemantics: true,
      child: Material(
        color: fill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: dark
              ? BorderSide(color: b.marker.withValues(alpha: .6))
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showEmergencyNumbers(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(Icons.call, size: 20, color: ink),
                const SizedBox(width: 10),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      style: TextStyle(
                        color: ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                      children: [
                        TextSpan(text: tr('У небезпеці: ', 'Emergency: ')),
                        TextSpan(
                          text: '112',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const TextSpan(text: ' · 103 · 101'),
                      ],
                    ),
                  ),
                ),
                Icon(Icons.chevron_right, size: 20, color: ink),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

List<(String, String)> get emergencyServices => [
  (
    '112',
    tr(
      'Єдиний номер екстрених служб',
      'Single emergency number (any emergency)',
    ),
  ),
  ('103', tr('Швидка допомога', 'Ambulance')),
  (
    '101',
    tr(
      'ДСНС: пожежа, завали, вибухонебезпечні предмети',
      'State Emergency Service: fire, collapsed buildings, explosive objects',
    ),
  ),
  ('102', tr('Поліція', 'Police')),
  (
    '104',
    tr('Аварійна газова служба: запах газу', 'Gas emergency: smell of gas'),
  ),
];

/// Панель з номерами служб. На телефоні рядок відкриває набирач з номером
/// (не дзвонить сам), на ПК лише показує номер великими цифрами.
Future<void> showEmergencyNumbers(BuildContext context) {
  final phone = Platform.isAndroid || Platform.isIOS;
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      final t = Theme.of(ctx).textTheme;
      return SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                    phone
                        ? tr(
                            'Натисніть номер, і він з’явиться в набирачі.',
                            'Tap a number to open it in the dialer.',
                          )
                        : tr(
                            'Наберіть номер з телефона.',
                            'Dial the number from a phone.',
                          ),
                    style: t.bodyMedium,
                  ),
                ),
                for (final (number, name) in emergencyServices)
                  ListTile(
                    minTileHeight: 64,
                    leading: Text(
                      number,
                      style: t.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    title: Text(softWrap(ctx, name)),
                    trailing: phone ? const Icon(Icons.call) : null,
                    onTap: phone
                        ? () => launchUrl(Uri(scheme: 'tel', path: number))
                        : null,
                  ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.medical_information_outlined),
                  title: Text(tr('Моя медкартка', 'My medical card')),
                  subtitle: Text(
                    tr(
                      'Група крові, алергії, ліки: показати медикам',
                      'Blood type, allergies, medicines: show to medics',
                    ),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    openMedCard(context);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.family_restroom),
                  title: Text(tr('Сімейний план', 'Family plan')),
                  subtitle: Text(
                    tr(
                      'Номери близьких і де зустрітися без зв’язку',
                      'Family numbers and where to meet without signal',
                    ),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    openFamilyPlan(context);
                  },
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Кнопка всередині [ButtonFlow]: вужчі відступи, щоб дві стали поруч.
final flowButtonStyle = ButtonStyle(
  padding: const WidgetStatePropertyAll(
    EdgeInsets.symmetric(horizontal: 8, vertical: 12),
  ),
  minimumSize: const WidgetStatePropertyAll(Size.fromHeight(48)),
);

/// Кнопки однакової ширини: дві в ряд на телефоні, до трьох на ПК, а з
/// великим шрифтом одна під одною.
class ButtonFlow extends StatelessWidget {
  const ButtonFlow({super.key, required this.children});

  final List<Widget> children;

  static const _gap = 10.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
      final wide = box.maxWidth >= 600;
      final perRow = (large ? 1 : (wide ? 3 : 2)).clamp(
        1,
        children.isEmpty ? 1 : children.length,
      );
      final share = (box.maxWidth - _gap * (perRow - 1)) / perRow;
      final width = wide && !large ? share.clamp(0.0, 260.0) : share;
      return Wrap(
        spacing: _gap,
        runSpacing: _gap,
        children: [
          for (final c in children)
            // floor: через похибку округлення друга кнопка падала б нижче.
            SizedBox(width: width.floorToDouble(), child: c),
        ],
      );
    },
  );
}

/// Обмежує ширину вмісту на великих екранах (Windows), щоб рядки не
/// розтягувались на весь монітор.
class ContentWidth extends StatelessWidget {
  const ContentWidth({
    super.key,
    required this.child,
    this.maxWidth = 760,
    this.alignment = Alignment.topCenter,
  });

  final Widget child;
  final double maxWidth;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => Align(
    alignment: alignment,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}

/// Верхня панель вкладених екранів. На ПК заголовок і «Назад» стоять над
/// колонкою тексту, а не в лівому краю вікна: раніше заголовок «висів»
/// окремо від сторінки.
AppBar pageBar(
  BuildContext context, {
  required Widget title,
  List<Widget> actions = const [],
  double maxWidth = 760,
}) {
  final canPop = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
  return AppBar(
    automaticallyImplyLeading: false,
    titleSpacing: 0,
    title: Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Row(
          children: [
            if (canPop)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4),
                child: BackButton(),
              )
            else
              const SizedBox(width: 16),
            Expanded(child: title),
            ...actions,
            const SizedBox(width: 4),
          ],
        ),
      ),
    ),
  );
}

/// Нумерований список кроків у тому ж вигляді, що й кроки на картці.
/// Рядки можуть починатися з «1. »: номер малюємо самі.
class NumberedSteps extends StatelessWidget {
  const NumberedSteps(this.steps, {super.key});

  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    final b = BrandColors.of(context);
    final t = Theme.of(context).textTheme;
    final clean = [
      for (final s in steps)
        if (s.trim().isNotEmpty)
          s.trim().replaceFirst(RegExp(r'^\d+\.\s*'), ''),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, s) in clean.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: b.blue,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${i + 1}',
                    // Кружок сталого розміру: більша цифра вилізла б за край.
                    textScaler: MediaQuery.textScalerOf(context)
                        .clamp(maxScaleFactor: 1.3),
                    style: TextStyle(
                      fontFamily: displayFont,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: b.onBlue,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(s, style: t.bodyMedium),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Стрілка «відкрити» в кінці рядка списку: всюди одного, приглушеного
/// кольору. Раніше в «Що робити зараз» вона була сіра, а в «Усіх темах» синя.
class RowChevron extends StatelessWidget {
  const RowChevron({super.key});

  @override
  Widget build(BuildContext context) =>
      Icon(Icons.chevron_right, color: BrandColors.of(context).muted);
}

/// Підпис чипа, який за великого тексту переходить на новий рядок. Сам чип
/// тримає підпис в один рядок і обрізає його край.
class ChipText extends StatelessWidget {
  const ChipText(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: style,
    softWrap: true,
    maxLines: 4,
    overflow: TextOverflow.ellipsis,
  );
}

/// Вибір одного з кількох коротких варіантів. Зі звичайним текстом це
/// суцільна смуга; зі збільшеним підписи в ній обрізались би, тож варіанти
/// стають окремими чипами й переходять на новий рядок.
class ChoiceBar<T> extends StatelessWidget {
  const ChoiceBar({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelect,
  });

  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.textScalerOf(context).scale(16) <= 16 * 1.15) {
      return SegmentedButton<T>(
        showSelectedIcon: false,
        segments: [
          for (final (value, label) in options)
            ButtonSegment(value: value, label: Text(label)),
        ],
        selected: {selected},
        onSelectionChanged: (s) => onSelect(s.first),
      );
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (value, label) in options)
          ChoiceChip(
            label: ChipText(label),
            selected: value == selected,
            onSelected: (_) => onSelect(value),
          ),
      ],
    );
  }
}
