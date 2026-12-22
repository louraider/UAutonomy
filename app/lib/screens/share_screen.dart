import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:uautonomy/app_tabs.dart';
import 'package:uautonomy/distribution.dart';
import 'package:uautonomy/downloads/download_manager.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/screens/common.dart';
import 'package:uautonomy/screens/receive_panel.dart';
import 'package:uautonomy/share/windows_firewall.dart';
import 'package:uautonomy/src/rust/api/share.dart';
import 'package:uautonomy/stats/stats.dart';
import 'package:uautonomy/theme.dart';
import 'package:uautonomy/widgets/brand.dart';

const _channel = MethodChannel('org.uautonomy/app');

/// Обмін без інтернету: цей пристрій роздає бібліотеку, пакети й сам
/// застосунок іншим пристроям у тій самій Wi-Fi-мережі чи точці доступу.
class ShareScreen extends StatefulWidget {
  const ShareScreen({super.key});

  @override
  State<ShareScreen> createState() => _ShareScreenState();
}

class _ShareScreenState extends State<ShareScreen> {
  ShareInfo _info = sharingStatus();
  bool _busy = false;
  FirewallStatus? _firewall;
  bool _fixing = false;

  /// Вкладка «Отримати з іншого» замість «Поділитися».
  bool _receive = shareReceiveRequest.value;

  void _onReceiveRequest() {
    if (shareReceiveRequest.value) {
      setState(() => _receive = true);
      shareReceiveRequest.value = false;
    }
  }

  @override
  void initState() {
    super.initState();
    shareReceiveRequest.value = false;
    shareReceiveRequest.addListener(_onReceiveRequest);
    if (_info.running) _checkFirewall();
  }

  @override
  void dispose() {
    shareReceiveRequest.removeListener(_onReceiveRequest);
    super.dispose();
  }

  Future<void> _checkFirewall() async {
    if (!Platform.isWindows) return;
    // Запит Windows про дозвіл з'являється, коли сервер починає слухати:
    // даємо людині мить відповісти, а тоді читаємо правила.
    final s = await checkWindowsFirewall();
    if (mounted && _info.running) setState(() => _firewall = s);
  }

  Future<void> _checkFirewallSoon() async {
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted && _info.running) await _checkFirewall();
  }

  Future<void> _fixFirewall() async {
    setState(() => _fixing = true);
    final ok = await allowInWindowsFirewall();
    await _checkFirewall();
    if (!mounted) return;
    setState(() => _fixing = false);
    if (!ok) {
      showError(
        context,
        tr(
          'Брандмауер не змінено. Потрібна згода у вікні Windows '
              '(обліковий запис адміністратора).',
          'The firewall was not changed. You need to confirm in the Windows '
              'prompt (administrator account).',
        ),
      );
    }
  }

  static String get _blockedText => tr(
    'Брандмауер Windows не пускає інші пристрої до обміну: телефон не '
        'відкриє сторінку.',
    'Windows Firewall blocks other devices from sharing: the phone will '
        'not open the page.',
  );

  Widget _firewallNote(BuildContext context) {
    final f = _firewall;
    if (f == null || f.verdict == FirewallVerdict.ok) {
      return const SizedBox.shrink();
    }
    final blocked = f.verdict == FirewallVerdict.blocked;
    final where = f.publicNetwork
        ? tr(
            'Ця мережа позначена у Windows як загальнодоступна. ',
            'Windows marks this network as public. ',
          )
        : '';
    return Card(
      color: Theme.of(context).colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              blocked
                  ? '$where$_blockedText'
                  : tr(
                      'Брандмауер Windows ще не має дозволу для обміну. Якщо '
                          "з'явилося вікно із запитом, позначте обидві галочки "
                          '(приватні й загальнодоступні мережі).',
                      'Windows Firewall does not allow sharing yet. If a prompt '
                          'appeared, tick both boxes (private and public networks).',
                    ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: _fixing ? null : _fixFirewall,
                  child: Text(
                    _fixing
                        ? tr('Чекаю на згоду…', 'Waiting for confirmation…')
                        : tr(
                            'Дозволити в локальній мережі',
                            'Allow on the local network',
                          ),
                  ),
                ),
                OutlinedButton(
                  onPressed: _fixing ? null : _checkFirewall,
                  child: Text(tr('Перевірити ще раз', 'Check again')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<List<String>> _appFiles() async {
    // Із Google Play застосунок ставиться частинами (AAB), і один APK з
    // телефона на іншому не запрацює. До того ж Play забороняє роздавати
    // застосунок повз нього, тому в магазинній збірці APK не роздаємо.
    if (!Platform.isAndroid || isStoreBuild) return const [];
    try {
      final apk = await _channel.invokeMethod<String>('apkPath');
      if (apk == null) return const [];
      // Віддаємо під зрозумілою назвою з архітектурою: APK збирається
      // окремо для arm64-v8a, armeabi-v7a і x86_64, а сторінка обміну
      // підказує за назвою, яким телефонам він підійде.
      final abi = await _channel.invokeMethod<String>('apkAbi') ?? 'android';
      final dest = File('${Directory.systemTemp.path}/avtonomiia-$abi.apk');
      final src = File(apk);
      // Копіюємо лише раз: APK важить десятки мегабайтів.
      if (!dest.existsSync() || dest.lengthSync() != src.lengthSync()) {
        await src.copy(dest.path);
      }
      return [dest.path];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _toggle() async {
    setState(() => _busy = true);
    try {
      if (_info.running) {
        await stopSharing();
      } else {
        track('share_start');
        await startSharing(
          deviceName: Platform.localHostname,
          appFiles: await _appFiles(),
        );
      }
      setState(() {
        _info = sharingStatus();
        _firewall = null;
      });
      // iPhone призупиняє застосунок, коли гасне екран, і сервер обміну
      // перестає відповідати. Поки роздаємо, не даємо екрану згаснути.
      if (Platform.isIOS) {
        unawaited(
          _channel
              .invokeMethod<void>('keepAwake', {'on': _info.running})
              .catchError((_) {}),
        );
      }
      if (_info.running) {
        // Не тримаємо кнопку вимкненою, поки PowerShell читає правила.
        unawaited(_checkFirewallSoon());
      }
    } catch (e) {
      if (mounted) {
        showError(
          context,
          tr(
            'Не вдалося увімкнути обмін. ${errorText(e)}',
            'Could not turn on sharing. ${errorText(e)}',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _howTo => isEn ? _howToEn : _howToUk;

  String get _howToEn => Platform.isIOS
      ? '1. Turn on Personal Hotspot on this iPhone or join a shared Wi-Fi.\n'
            '2. Tap “Turn on sharing” and keep the app open: iPhone stops '
            'sharing as soon as the app goes to the background. While sharing is on, the screen stays on.\n'
            '3. The other phone scans the QR code with its camera, opens the library in the browser '
            'and can download packs. Search, cards and offline maps of downloaded regions work '
            'in the browser. The Android app itself can only be shared from an Android phone or a computer.'
      : Platform.isAndroid
      ? '1. Turn on the hotspot on this phone or join a shared Wi-Fi.\n'
            '2. Tap “Turn on sharing”.\n'
            '3. The other phone scans the QR code with its camera, opens the library in the browser '
            '${isStoreBuild ? 'and can download packs' : 'and can download the app and packs'}. On iPhones and laptops '
            'search, cards and offline maps of downloaded regions work in the browser.'
      : '1. Connect this computer and the phone to the same Wi-Fi or router '
            '(or connect the computer to the phone’s hotspot).\n'
            '2. Tap “Turn on sharing”. If Windows asks for firewall permission, '
            'tick both boxes (private and public networks), otherwise the phone '
            'may not open the page.\n'
            '3. The phone scans the QR code with its camera, opens the library in the browser '
            'and can download the app and packs. On an iPhone, search, cards and offline '
            'maps of downloaded regions work in the browser.';

  String get _howToUk => Platform.isIOS
      ? '1. Увімкніть на цьому iPhone «Режим модема» або підключіться до спільного Wi-Fi.\n'
            '2. Натисніть «Увімкнути обмін» і не закривайте застосунок: iPhone зупиняє '
            'обмін, щойно застосунок іде у фон. Поки обмін увімкнено, екран не гасне.\n'
            '3. Інший телефон сканує QR-код камерою, відкриває бібліотеку в браузері '
            'і може завантажити пакети. У браузері працюють пошук, картки й офлайн-карти '
            'завантажених областей. Сам застосунок для Android можна отримати лише з Android-телефона чи комп\'ютера.'
      : Platform.isAndroid
      ? '1. Увімкніть точку доступу на цьому телефоні або підключіться до спільного Wi-Fi.\n'
            '2. Натисніть «Увімкнути обмін».\n'
            '3. Інший телефон сканує QR-код камерою, відкриває бібліотеку в браузері '
            '${isStoreBuild ? 'і може завантажити пакети' : 'і може завантажити застосунок і пакети'}. На iPhone і ноутбуках у браузері '
            'працюють пошук, картки й офлайн-карти завантажених областей.'
      : '1. Підключіть цей комп\'ютер і телефон до одного Wi-Fi чи роутера '
            '(або підключіть комп\'ютер до точки доступу телефона).\n'
            '2. Натисніть «Увімкнути обмін». Якщо Windows запитає дозвіл для '
            'брандмауера, позначте обидві галочки (приватні й загальнодоступні '
            'мережі), інакше телефон може не відкрити сторінку.\n'
            '3. Телефон сканує QR-код камерою, відкриває бібліотеку в браузері '
            'і може завантажити застосунок і пакети. На iPhone у браузері працюють '
            'пошук, картки й офлайн-карти завантажених областей.';

  Widget _toggleButton() => FilledButton.icon(
    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
    onPressed: _busy ? null : _toggle,
    icon: Icon(_info.running ? Icons.stop : Icons.wifi_tethering),
    label: Text(
      _info.running
          ? tr('Вимкнути обмін', 'Turn off sharing')
          : tr('Увімкнути обмін', 'Turn on sharing'),
    ),
  );

  /// Коли обмін увімкнено, першим іде QR-код: екран можна просто
  /// повернути до іншої людини. Інструкція згортається нижче.
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final url = _info.urls.isEmpty ? null : _info.urls.first;
    final running = _info.running;
    final intro = <Widget>[
      Text(
        running
            ? tr('Обмін увімкнено', 'Sharing is on')
            : tr('Поділитися без інтернету', 'Share without the internet'),
        style: t.titleMedium,
      ),
      const SizedBox(height: 12),
      if (running && _firewall != null) ...[
        _firewallNote(context),
        const SizedBox(height: 12),
      ],
      if (running && url == null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            tr(
              'Обмін увімкнено, але пристрій не підключений до жодної мережі. '
                  'Увімкніть точку доступу, Wi-Fi чи кабель.',
              'Sharing is on, but the device is not connected to any network. '
                  'Turn on a hotspot, Wi-Fi or a cable.',
            ),
          ),
        ),
    ];
    final code = <Widget>[
      if (url != null) ...[
        Center(
          child: Container(
            color: Colors.white,
            padding: const EdgeInsets.all(12),
            child: QrImageView(data: url, size: 240),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(child: SelectableText(url, style: t.titleMedium)),
            IconButton(
              tooltip: tr('Копіювати адресу', 'Copy address'),
              icon: const Icon(Icons.copy),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: url));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(tr('Адресу скопійовано', 'Address copied')),
                    ),
                  );
                }
              },
            ),
          ],
        ),
        for (final other in _info.urls.skip(1))
          Center(child: SelectableText(other, style: t.bodySmall)),
        const SizedBox(height: 16),
      ],
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 960;
        return ContentWidth(
          maxWidth: wide && !_receive ? 1080 : 760,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(tr('Обмін', 'Share'), style: t.headlineMedium),
              const SizedBox(height: 12),
              // Два зрозумілі входи замість інструкції внизу іншої вкладки.
              // Wrap, а не SegmentedButton: на вузькому телефоні два довгі
              // підписи стають один під одним, а не обрізаються.
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    avatar: const Icon(Icons.wifi_tethering),
                    label: ChipText(
                      tr(
                        'Поділитися з цього пристрою',
                        'Share from this device',
                      ),
                    ),
                    selected: !_receive,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _receive = false),
                  ),
                  ChoiceChip(
                    avatar: const Icon(Icons.download_for_offline_outlined),
                    label: ChipText(
                      tr('Отримати з іншого', 'Get from another'),
                    ),
                    selected: _receive,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _receive = true),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_receive)
                ReceivePanel(
                  manager: DownloadManager.instance,
                  onOpenPacks: () => appTabRequest.value = AppTab.packs,
                )
              else if (wide)
                // На ПК інструкція ліворуч, код праворуч: телефоном сканують з
                // екрана, і код видно весь час, поки читають кроки.
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ...intro,
                          if (!running) NumberedSteps(_howTo.split('\n')),
                          if (running) ...[
                            const SizedBox(height: 8),
                            ExpansionTile(
                              tilePadding: EdgeInsets.zero,
                              shape: const Border(),
                              title: Text(
                                tr(
                                  'Телефон не відкриває сторінку?',
                                  'The phone does not open the page?',
                                ),
                              ),
                              childrenPadding: const EdgeInsets.only(bottom: 8),
                              expandedCrossAxisAlignment:
                                  CrossAxisAlignment.start,
                              children: [
                                NumberedSteps(_howTo.split('\n')),
                                const SizedBox(height: 8),
                                Text(
                                  tr(
                                    'Якщо QR-код не відкривається, спробуйте іншу адресу зі списку. Найімовірніше '
                                        'спрацює перша, віртуальні адаптери (WSL, VPN) стоять у кінці.\n'
                                        'На іншому пристрої з «Автономією» відкрийте «Обмін» → «Отримати з іншого», '
                                        'введіть цю адресу і виберіть потрібне.',
                                    'If the QR code does not open, try another address from the list. The first '
                                        'one most likely works; virtual adapters (WSL, VPN) are at the end.\n'
                                        'On another device with Autonomy open “Share” → “Get from another”, '
                                        'enter this address and choose what you need.',
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 32),
                    SizedBox(
                      width: 340,
                      child: Card(
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (url != null)
                                ...code
                              else ...[
                                Icon(
                                  Icons.qr_code_2,
                                  size: 120,
                                  color: BrandColors.of(context).line,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  tr(
                                    'Тут з’явиться QR-код для телефона.',
                                    'The QR code for the phone will appear here.',
                                  ),
                                  textAlign: TextAlign.center,
                                  style: t.bodyMedium,
                                ),
                                const SizedBox(height: 16),
                              ],
                              _toggleButton(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              else ...[
                ...intro,
                ...code,
                if (!running) ...[
                  NumberedSteps(_howTo.split('\n')),
                  const SizedBox(height: 16),
                ],
                _toggleButton(),
                if (running) ...[
                  const SizedBox(height: 8),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    shape: const Border(),
                    title: Text(
                      tr(
                        'Телефон не відкриває сторінку?',
                        'The phone does not open the page?',
                      ),
                    ),
                    childrenPadding: const EdgeInsets.only(bottom: 8),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      NumberedSteps(_howTo.split('\n')),
                      const SizedBox(height: 8),
                      Text(
                        tr(
                          'Якщо QR-код не відкривається, спробуйте іншу адресу зі списку. Найімовірніше '
                              'спрацює перша, віртуальні адаптери (WSL, VPN) стоять у кінці.\n'
                              'На іншому пристрої з «Автономією» відкрийте «Обмін» → «Отримати з іншого», '
                              'введіть цю адресу і виберіть потрібне.',
                          'If the QR code does not open, try another address from the list. The first '
                              'one most likely works; virtual adapters (WSL, VPN) are at the end.\n'
                              'On another device with Autonomy open “Share” → “Get from another”, '
                              'enter this address and choose what you need.',
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        );
      },
    );
  }
}
