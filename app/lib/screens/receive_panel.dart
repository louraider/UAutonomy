import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/downloads/download_manager.dart';

/// «Отримати з іншого»: адреса іншого телефона чи ПК з «Автономією» або
/// файл з флешки. Після відкриття каталогу пакети вибирають у «Пакетах».
class ReceivePanel extends StatefulWidget {
  const ReceivePanel({
    super.key,
    required this.manager,
    required this.onOpenPacks,
  });

  final DownloadManager manager;

  /// Перейти на «Пакети» (там каталог іншого пристрою й імпорт файла).
  final VoidCallback onOpenPacks;

  @override
  State<ReceivePanel> createState() => _ReceivePanelState();
}

class _ReceivePanelState extends State<ReceivePanel> {
  final _url = TextEditingController();

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    var u = _url.text.trim();
    if (u.isEmpty) return;
    // Адресу часто переписують з екрана без «http://».
    if (!u.contains('://')) u = 'http://$u';
    final m = widget.manager;
    await m.loadCatalog(u);
    if (!mounted) return;
    if (m.catalogStatus == CatalogStatus.ready) widget.onOpenPacks();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: widget.manager,
      builder: (context, _) {
        final m = widget.manager;
        final loading = m.catalogStatus == CatalogStatus.loading;
        final failed = m.catalogStatus == CatalogStatus.failed && !m.isOfficial;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('З іншого телефона чи ПК', style: t.titleMedium),
            const SizedBox(height: 4),
            const Text(
              'На тому пристрої відкрийте «Обмін» → «Поділитися з цього '
              'пристрою». Під QR-кодом буде адреса: введіть її тут. Обидва '
              'пристрої мають бути в одній мережі Wi‑Fi або на точці доступу.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _url,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.go,
              onSubmitted: (_) => _open(),
              decoration: const InputDecoration(
                labelText: 'Адреса пристрою',
                hintText: '192.168.43.1:8642',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: loading ? null : _open,
              icon: loading
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.arrow_forward),
              label: const Text('Відкрити каталог пристрою'),
            ),
            if (failed) ...[
              const SizedBox(height: 8),
              Text(
                'Не вдалося відкрити: ${m.catalogError}',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 24),
            Text('З флешки чи файлу', style: t.titleMedium),
            const SizedBox(height: 4),
            const Text(
              'Файли .uapack можна зберегти з іншого пристрою («Пакети» → '
              'меню пакета → «Зберегти у файл») і відкрити тут.',
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: widget.onOpenPacks,
              icon: const Icon(Icons.usb),
              label: const Text('Відкрити «Пакети», щоб вибрати файл'),
            ),
          ],
        );
      },
    );
  }
}
