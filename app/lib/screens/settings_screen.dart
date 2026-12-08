import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/widgets/brand.dart';
import 'package:uautonomy/theme_mode.dart';
import 'package:uautonomy/distribution.dart';
import 'package:uautonomy/legal/terms.dart';
import 'package:uautonomy/stats/stats.dart';
import 'package:url_launcher/url_launcher.dart';

const privacyUrl = 'https://uautonomy.app/privacy';
const playStoreUrl =
    'https://play.google.com/store/apps/details?id=org.uautonomy.app';

String get _device => Platform.isAndroid || Platform.isIOS
    ? tr('телефоні', 'your phone')
    : tr('комп\'ютері', 'your computer');

/// Що саме надсилає статистика. Той самий перелік є на uautonomy.app/privacy:
/// міняючи одне, міняйте й друге.
List<String> get statsWhatIsSent => isEn
    ? const [
        'which tabs, sections and cards are opened;',
        'whether a search found anything (without the search text);',
        'how a question to the assistant ended: answered, no sources found, error (without the question or answer text);',
        'which packs were installed and whether it worked;',
        'the system (Android, Windows, iOS), version number and where the app was installed from.',
      ]
    : const [
        'які вкладки, розділи й картки відкривають;',
        'чи знайшов пошук щось (без тексту пошуку);',
        'як закінчилось запитання до помічника: була відповідь, не знайшлося джерел, помилка (без тексту запитання й відповіді);',
        'які пакети встановили і чи вдалося;',
        'система (Android, Windows, iOS), номер версії й звідки встановлено застосунок.',
      ];

/// Запит згоди на статистику. Показується раз, при першому запуску збірки,
/// де статистика є. «Так» основна кнопка, але людина завжди обирає сама.
Future<void> askStatsConsent(BuildContext context, {Stats? stats}) async {
  final s = stats ?? Stats.instance;
  if (!s.needsConsent || !context.mounted) return;
  final yes = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Text(
        tr(
          'Допоможете зробити «Автономію» кращою?',
          'Help make Autonomy better?',
        ),
      ),
      content: SingleChildScrollView(
        child: Text(
          tr(
            'Застосунок може надсилати нам анонімну статистику: які розділи '
                'й які картки відкривають, на які запитання помічник не знайшов відповіді, чи '
                'встановились пакети. Так ми бачимо, що дописати й виправити.\n\n'
                'Тексту ваших запитань, імені, контактів і номера пристрою ми не '
                'отримуємо. Без інтернету статистика чекає на $_device і '
                'надсилається пізніше.\n\n'
                'Передумаєте — вимкніть у налаштуваннях: значок шестерні у вкладці «Довідка».',
            'The app can send us anonymous statistics: which sections and '
                'cards are opened, which questions the assistant could not answer, '
                'whether packs were installed. This shows us what to add and fix.\n\n'
                'We do not receive the text of your questions, your name, contacts '
                'or device number. Without the internet the statistics wait on '
                '$_device and are sent later.\n\n'
                'If you change your mind, turn it off in the settings: the gear icon on the “Guide” tab.',
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(tr('Ні', 'No')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(tr('Так', 'Yes')),
        ),
      ],
    ),
  );
  // Системна «Назад» закриває діалог без відповіді. Це не «Ні»: нічого не
  // записуємо й не надсилаємо, а спитаємо ще раз на наступному запуску.
  if (yes == null) return;
  await s.setConsent(yes);
  if (yes) track('app_open', {'dist': distChannel});
}

/// Налаштування: статистика, відгук, умови й приватність.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.stats});

  final Stats? stats;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Stats get _stats => widget.stats ?? Stats.instance;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final available = _stats.available;
    return Scaffold(
      appBar: pageBar(context, title: Text(tr('Налаштування', 'Settings'))),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text('Мова · Language', style: t.titleMedium),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: ValueListenableBuilder(
                valueListenable: appLangChoice,
                builder: (context, choice, _) => SegmentedButton<AppLang?>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: null,
                      label: Text(tr('Як у системі', 'System')),
                    ),
                    const ButtonSegment(
                      value: AppLang.uk,
                      label: Text('Українська'),
                    ),
                    const ButtonSegment(
                      value: AppLang.en,
                      label: Text('English'),
                    ),
                  ],
                  selected: {choice},
                  onSelectionChanged: (s) => appLangChoice.value = s.first,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text(tr('Тема', 'Theme'), style: t.titleMedium),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: ValueListenableBuilder(
                valueListenable: appThemeMode,
                builder: (context, mode, _) => SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: ThemeMode.system,
                      label: Text(tr('Як у системі', 'System')),
                    ),
                    ButtonSegment(
                      value: ThemeMode.light,
                      label: Text(tr('Світла', 'Light')),
                    ),
                    ButtonSegment(
                      value: ThemeMode.dark,
                      label: Text(tr('Темна', 'Dark')),
                    ),
                  ],
                  selected: {mode},
                  onSelectionChanged: (s) => appThemeMode.value = s.first,
                ),
              ),
            ),
            const Divider(),
            SwitchListTile(
              title: Text(tr('Анонімна статистика', 'Anonymous statistics')),
              subtitle: Text(
                available
                    ? tr(
                        'Показує нам, що дописати й виправити. Тексту запитань не надсилає.',
                        'Shows us what to add and fix. Never sends the text of questions.',
                      )
                    : tr(
                        'У цій збірці статистики немає.',
                        'This build has no statistics.',
                      ),
              ),
              value: _stats.enabled,
              onChanged: available
                  ? (v) {
                      // Рішення діє одразу, файл допишеться слідом.
                      _stats.setConsent(v);
                      setState(() {});
                    }
                  : null,
            ),
            if (available)
              ExpansionTile(
                title: Text(tr('Що саме надсилається', 'What exactly is sent')),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final line in statsWhatIsSent)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text('• $line'),
                    ),
                  const SizedBox(height: 8),
                  Text(
                    tr(
                      'Статистику приймає Aptabase на серверах у ЄС. Він визначає '
                          'за IP-адресою лише країну, а саму адресу не зберігає. '
                          'Номер сеансу випадковий і новий на кожному запуску, тож '
                          'різні дні однієї людини між собою не пов\'язати. Коли ви '
                          'вимикаєте статистику, ще не надіслані події стираються.',
                      'Statistics are received by Aptabase on servers in the EU. It '
                          'derives only the country from the IP address and does not '
                          'store the address. The session number is random and new on '
                          'every launch, so different days of one person cannot be '
                          'linked. When you turn statistics off, events not yet sent are deleted.',
                    ),
                    style: t.bodySmall,
                  ),
                ],
              ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.rate_review_outlined),
              title: Text(tr('Надіслати відгук', 'Send feedback')),
              subtitle: Text(
                tr(
                  'Що подобається, чого бракує, що не працює',
                  'What you like, what is missing, what does not work',
                ),
              ),
              onTap: () => showFeedbackSheet(context),
            ),
            if (distChannel == 'play')
              ListTile(
                leading: const Icon(Icons.star_outline),
                title: Text(tr('Оцінити в Google Play', 'Rate on Google Play')),
                onTap: () => _openUrl(context, playStoreUrl),
              ),
            ListTile(
              leading: const Icon(Icons.gavel_outlined),
              title: Text(tr('Умови використання', 'Terms of use')),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const TermsScreen()),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.privacy_tip_outlined),
              title: Text(tr('Політика приватності', 'Privacy policy')),
              subtitle: const Text('uautonomy.app/privacy'),
              onTap: () => _openUrl(context, privacyUrl),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Text(_versionLine(), style: t.bodySmall),
            ),
          ],
        ),
      ),
    );
  }
}

String _versionLine() {
  const build = String.fromEnvironment('UAUTONOMY_BUILD');
  final from = switch (distChannel) {
    'play' => 'Google Play',
    'msstore' => 'Microsoft Store',
    _ => 'uautonomy.app',
  };
  return build.isEmpty
      ? tr('Збірка для розробки · $from', 'Development build · $from')
      : tr('Збірка $build · $from', 'Build $build · $from');
}

Future<void> _openUrl(BuildContext context, String url) async {
  var ok = false;
  try {
    ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr('Відкрийте в браузері: $url', 'Open in a browser: $url'),
        ),
      ),
    );
  }
}

/// Відгук іде листом чи на GitHub: людина бачить увесь текст і сама його
/// надсилає. Без інтернету поштовий застосунок тримає лист у вихідних.
Future<void> showFeedbackSheet(BuildContext context) {
  track('feedback_open');
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const FeedbackSheet(),
  );
}

class FeedbackSheet extends StatefulWidget {
  const FeedbackSheet({super.key});

  @override
  State<FeedbackSheet> createState() => _FeedbackSheetState();
}

class _FeedbackSheetState extends State<FeedbackSheet> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  String get _body =>
      '${_text.text.trim()}\n\n---\n${_versionLine()} · ${Platform.operatingSystem}';

  Future<void> _send(Uri uri) async {
    var ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!mounted) return;
    if (!ok) {
      await Clipboard.setData(ClipboardData(text: _body));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Не вдалося відкрити. Текст скопійовано: надішліть його на $supportEmail.',
              'Could not open. The text was copied: send it to $supportEmail.',
            ),
          ),
        ),
      );
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final empty = _text.text.trim().isEmpty;
    final mail = Uri(
      scheme: 'mailto',
      path: supportEmail,
      query: _query({
        'subject': tr('Автономія: відгук', 'Autonomy: feedback'),
        'body': _body,
      }),
    );
    final github = Uri.parse(issuesUrl).replace(
      query: _query({
        'title': tr('Відгук', 'Feedback'),
        'body': _body,
        'labels': 'feedback',
      }),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('Надіслати відгук', 'Send feedback'),
                style: t.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                tr(
                  'Що подобається, чого бракує, що не працює? Лист піде з вашої '
                      'пошти, і ви побачите його перед надсиланням. Без інтернету він почекає у вихідних.',
                  'What do you like, what is missing, what does not work? The email '
                      'goes from your own mail app and you will see it before sending. '
                      'Without the internet it waits in the outbox. English is fine.',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _text,
                minLines: 4,
                maxLines: 10,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: tr('Ваш відгук', 'Your feedback'),
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 4),
              Text(
                tr(
                  'До тексту додамо номер версії і систему, щоб легше знайти помилку.',
                  'The version number and system are added to the text to help find bugs.',
                ),
                style: t.bodySmall,
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: empty ? null : () => _send(mail),
                icon: const Icon(Icons.mail_outline),
                label: Text(tr('Написати листом', 'Send by email')),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: empty ? null : () => _send(github),
                icon: const Icon(Icons.open_in_new),
                label: Text(
                  tr(
                    'Написати на GitHub (публічно)',
                    'Write on GitHub (public)',
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: empty
                    ? null
                    : () async {
                        await Clipboard.setData(ClipboardData(text: _body));
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              tr('Текст скопійовано', 'Text copied'),
                            ),
                          ),
                        );
                        Navigator.of(context).pop();
                      },
                icon: const Icon(Icons.copy),
                label: Text(tr('Скопіювати текст', 'Copy text')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Пробіли як %20, а не «+»: поштові клієнти показують «+» буквально.
String _query(Map<String, String> params) => params.entries
    .map((e) => '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}')
    .join('&');
