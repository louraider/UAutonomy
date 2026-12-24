import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/theme.dart';

/// Частина форми в окремій картці: значок, заголовок, коротке пояснення і
/// поля. Раніше медкартка й сімейний план були стовпчиком однакових полів,
/// і було незрозуміло, що до чого належить.
class FormSection extends StatelessWidget {
  const FormSection({
    super.key,
    required this.icon,
    required this.title,
    this.note,
    required this.children,
  });

  final IconData icon;
  final String title;
  final String? note;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final b = BrandColors.of(context);
    final t = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: b.tint,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(icon, color: b.blue, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(title, style: t.titleMedium)),
              ],
            ),
            if (note != null) ...[
              const SizedBox(height: 6),
              Text(note!, style: t.bodySmall),
            ],
            const SizedBox(height: 14),
            for (final (i, c) in children.indexed) ...[
              if (i > 0) const SizedBox(height: 12),
              c,
            ],
          ],
        ),
      ),
    );
  }
}

/// Поле форми з прикладом, який видно одразу, а не лише після натискання.
InputDecoration formBox(String label, [String? example]) => InputDecoration(
  labelText: label,
  helperText: example,
  // Зі шрифтом 200% приклад займає більше рядків.
  helperMaxLines: 6,
  border: const OutlineInputBorder(),
);
