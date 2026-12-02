import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/downloads/download_manager.dart';
import 'package:uautonomy/l10n.dart';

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
            Text(
              tr('З іншого телефона чи ПК', 'From another phone or PC'),
              style: t.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              tr(
                'На тому пристрої відкрийте «Обмін» → «Поділитися з цього '
                    'пристрою». Під QR-кодом буде адреса: введіть її тут. Обидва '
                    'пристрої мають бути в одній мережі Wi‑Fi або на точці доступу.',
                'On that device open “Share” → “Share from this device”. The '
                    'address is under the QR code: enter it here. Both devices '
                    'must be on the same Wi‑Fi network or hotspot.',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _url,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.go,
              onSubmitted: (_) => _open(),
              decoration: InputDecoration(
                labelText: tr('Адреса пристрою', 'Device address'),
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
              label: Text(
                tr('Відкрити каталог пристрою', 'Open the device catalogue'),
              ),
            ),
            if (failed) ...[
              const SizedBox(height: 8),
              Text(
                tr(
                  'Не вдалося відкрити: ${m.catalogError}',
                  'Could not open: ${m.catalogError}',
                ),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 24),
            Text(
              tr('З флешки чи файлу', 'From a USB stick or file'),
              style: t.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              tr(
                'Файли .uapack можна зберегти з іншого пристрою («Пакети» → '
                    'меню пакета → «Зберегти у файл») і відкрити тут.',
                '.uapack files can be saved on another device (“Downloads” → '
                    'pack menu → “Save to file”) and opened here.',
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: widget.onOpenPacks,
              icon: const Icon(Icons.usb),
              label: Text(
                tr(
                  'Відкрити «Пакети», щоб вибрати файл',
                  'Open “Downloads” to choose a file',
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
