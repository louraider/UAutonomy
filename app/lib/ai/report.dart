import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/distribution.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/stats/stats.dart';
import 'package:url_launcher/url_launcher.dart';

/// Скарга на відповідь помічника: людина бачить, що саме буде надіслано,
/// і сама обирає, листом чи через GitHub. Застосунок нічого не надсилає
/// без її дії. Цього вимагає й Google Play для застосунків із генеративним ШІ.
Future<void> showReportSheet(
  BuildContext context, {
  required String question,
  required String answer,
}) {
  track('ai_report_open');
  final report =
      '${tr('Запитання', 'Question')}:\n$question\n\n'
      '${tr('Відповідь помічника', 'Assistant answer')}:\n$answer\n\n'
      '${tr('Що не так', 'What is wrong')}:\n';
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _ReportSheet(report: report),
  );
}

/// Форма скарги на GitHub. Розмови в адресі немає: адреса лишається в історії
/// браузера і в журналах. Текст людина вставляє з буфера сама.
Uri githubReportUri() => Uri.parse(issuesUrl).replace(
  query: _query({
    'title': tr('Погана відповідь помічника', 'Bad assistant answer'),
    'body': tr(
      'Вставте сюди скопійований текст скарги. Його побачать усі.',
      'Paste the copied report text here. Everyone will see it.',
    ),
    'labels': 'ai-report',
  }),
);

class _ReportSheet extends StatelessWidget {
  const _ReportSheet({required this.report});

  final String report;

  Future<void> _open(BuildContext context, Uri uri) async {
    var ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!context.mounted) return;
    if (!ok) {
      await Clipboard.setData(ClipboardData(text: report));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Не вдалося відкрити. Текст скарги скопійовано: надішліть його на $supportEmail.',
              'Could not open. The report text was copied: send it to $supportEmail.',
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
    final mail = Uri(
      scheme: 'mailto',
      path: supportEmail,
      query: _query({
        'subject': tr(
          'Автономія: погана відповідь помічника',
          'Autonomy: bad assistant answer',
        ),
        'body': report,
      }),
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr('Поскаржитися на відповідь', 'Report this answer'),
              style: t.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              tr(
                'Якщо відповідь небезпечна, хибна чи образлива, напишіть нам. '
                    'Ми перевіримо її і виправимо картки чи налаштування помічника. '
                    'Застосунок сам нічого не надсилає: ви побачите лист і вирішите, чи відправляти.',
                'If the answer is dangerous, wrong or offensive, write to us. '
                    'We will check it and fix the cards or the assistant settings. '
                    'The app sends nothing by itself: you will see the message and decide whether to send it.',
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              constraints: const BoxConstraints(maxHeight: 200),
              child: SingleChildScrollView(
                child: Text(report, style: t.bodySmall),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => _open(context, mail),
              icon: const Icon(Icons.mail_outline),
              label: Text(tr('Написати листом', 'Send by email')),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: report));
                if (context.mounted) await _open(context, githubReportUri());
              },
              icon: const Icon(Icons.open_in_new),
              label: Text(tr('Написати на GitHub', 'Write on GitHub')),
            ),
            const SizedBox(height: 4),
            Text(
              tr(
                'На GitHub скаргу побачать усі. Текст буде скопійовано: '
                    'вставте його у форму й приберіть особисте.',
                'Everyone can see reports on GitHub. The text will be copied: '
                    'paste it into the form and remove anything personal.',
              ),
              style: t.bodySmall,
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: report));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      tr('Текст скарги скопійовано', 'Report text copied'),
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
    );
  }
}

/// `Uri(queryParameters:)` кодує пробіли як «+», а поштові клієнти
/// показують їх буквально. Тут пробіли кодуються як %20.
String _query(Map<String, String> params) => params.entries
    .map((e) => '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}')
    .join('&');
