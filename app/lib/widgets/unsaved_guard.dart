import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/l10n.dart';

/// Не дає мовчки втратити введене: якщо людина виходить кнопкою «Назад», а у
/// формі є незбережені зміни, спершу питаємо, що з ними робити.
class UnsavedGuard extends StatelessWidget {
  const UnsavedGuard({
    super.key,
    required this.fields,
    required this.changed,
    required this.onSave,
    required this.child,
  });

  /// Поля форми: на кожну зміну тексту [changed] перевіряється знову.
  final List<Listenable> fields;
  final bool Function() changed;

  /// `false`: не збереглося, форма лишається відкритою.
  final bool Function() onSave;
  final Widget child;

  Future<void> _ask(BuildContext context) async {
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Зберегти зміни?', 'Save changes?')),
        content: SingleChildScrollView(
          child: Text(
            tr(
              'Якщо вийти без збереження, введене зникне.',
              'If you leave without saving, what you typed will be lost.',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('Не зберігати', 'Do not save')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('Зберегти', 'Save')),
          ),
        ],
      ),
    );
    // Закрили діалог, нічого не вибравши: людина лишається у формі.
    if (save == null || !context.mounted) return;
    if (save && !onSave()) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge(fields),
    builder: (context, child) => PopScope<Object?>(
      canPop: !changed(),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _ask(context);
      },
      child: child!,
    ),
    child: child,
  );
}
