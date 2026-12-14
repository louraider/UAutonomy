import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/src/rust/api/library.dart';
import 'package:uautonomy/widgets/video.dart';

VideoView _video({String path = '/nema/takoho.mp4'}) => VideoView(
  id: 'vid-tourniquet-soft',
  title: 'Турнікет SOFT-T на стегно: накласти собі',
  titleEn: 'SOF Tactical Tourniquet on the thigh: self-application',
  description: 'Без звуку, 34 секунди.',
  path: path,
  subtitles: const [
    SubtitleView(lang: 'uk', path: '/p/x.uk.vtt'),
    SubtitleView(lang: 'en', path: '/p/x.en.vtt'),
  ],
  durationS: 34,
  cardIds: const ['fa-bleeding'],
  author: 'Dctrzl',
  license: 'CC-BY-2.0',
  sourceUrl: 'https://commons.wikimedia.org/wiki/File:SOF_Tactical_Tourniquet_application_ukr.webm',
);

void main() {
  test('ліцензія показується звично', () {
    expect(licenseLabel('CC-BY-2.0'), 'CC BY 2.0');
    expect(licenseLabel('CC-BY-SA-4.0'), 'CC BY-SA 4.0');
    expect(licenseLabel('Public domain'), 'Public domain');
  });

  test('субтитри українською за замовчуванням', () {
    expect(subtitlePath(_video()), '/p/x.uk.vtt');
  });

  testWidgets('картка без пакета відео нічого не показує', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CardVideos(
            cardId: 'fa-bleeding',
            load: ({required cardId}) => [],
          ),
        ),
      ),
    );
    expect(find.text('Відео'), findsNothing);
  });

  testWidgets('картка з роликом: назва, тривалість, автор у програвачі', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CardVideos(
            cardId: 'fa-bleeding',
            load: ({required cardId}) => [_video()],
          ),
        ),
      ),
    );
    expect(find.text('Відео'), findsOneWidget);
    expect(
      find.text('Турнікет SOFT-T на стегно: накласти собі'),
      findsOneWidget,
    );
    expect(find.text('0:34, без звуку, з субтитрами'), findsOneWidget);
    await tester.tap(find.byType(VideoTile));
    await tester.pumpAndSettle();
    // Файла немає: замість програвача пояснення, що робити.
    expect(find.textContaining('Перевстановіть пакет відео'), findsOneWidget);
    expect(find.text('Автор: Dctrzl. Ліцензія CC BY 2.0.'), findsOneWidget);
  });
}
