import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/src/rust/api/library.dart';
import 'package:uautonomy/widgets/brand.dart';
import 'package:video_player/video_player.dart';

/// Назва ролика мовою застосунку.
String videoTitle(VideoView v) => isEn ? (v.titleEn ?? v.title) : v.title;

String videoDescription(VideoView v) =>
    isEn ? (v.descriptionEn ?? v.description) : v.description;

String _duration(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

/// Ліцензія у звичному вигляді: CC-BY-SA-4.0 → CC BY-SA 4.0.
String licenseLabel(String spdx) {
  final m = RegExp(r'^CC-(.+)-(\d\.\d)$').firstMatch(spdx);
  return m == null ? spdx : 'CC ${m[1]} ${m[2]}';
}

/// Ролики до картки. Без встановленого пакета відео нічого не показує.
class CardVideos extends StatelessWidget {
  const CardVideos({super.key, required this.cardId, this.load = cardVideos});

  final String cardId;

  /// Тести підставляють свій список.
  final List<VideoView> Function({required String cardId}) load;

  @override
  Widget build(BuildContext context) {
    List<VideoView> list;
    try {
      list = load(cardId: cardId);
    } catch (_) {
      // Ядро ще не відкрите (тести, перший запуск): відео просто не показуємо.
      list = const [];
    }
    if (list.isEmpty) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('Відео', 'Video'), style: t.titleMedium),
          for (final v in list) VideoTile(video: v),
        ],
      ),
    );
  }
}

class VideoTile extends StatelessWidget {
  const VideoTile({super.key, required this.video});

  final VideoView video;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.play_circle_outline, size: 36),
    title: Text(videoTitle(video)),
    subtitle: Text(
      tr(
        '${_duration(video.durationS)}, без звуку, з субтитрами',
        '${_duration(video.durationS)}, no sound, with subtitles',
      ),
    ),
    onTap: () => Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => VideoScreen(video: video))),
  );
}

/// Субтитри: мовою застосунку, інакше українські.
String? subtitlePath(VideoView v) {
  String? pick(String lang) =>
      v.subtitles.where((s) => s.lang == lang).firstOrNull?.path;
  return (isEn ? pick('en') : null) ?? pick('uk');
}

/// Програвач. Короткі ролики крутяться по колу: людина повторює рух,
/// дивлячись на екран. Можна сповільнити вдвічі.
class VideoScreen extends StatefulWidget {
  const VideoScreen({super.key, required this.video});

  final VideoView video;

  @override
  State<VideoScreen> createState() => _VideoScreenState();
}

class _VideoScreenState extends State<VideoScreen> {
  VideoPlayerController? _c;
  String? _error;
  bool _slow = false;
  bool _captions = true;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    final v = widget.video;
    final file = File(v.path);
    if (!file.existsSync()) {
      setState(
        () => _error = tr(
          'Файла ролика немає. Перевстановіть пакет відео у вкладці «Пакети».',
          'The video file is missing. Reinstall the video pack on the Packs tab.',
        ),
      );
      return;
    }
    final vtt = subtitlePath(v);
    final c = VideoPlayerController.file(
      file,
      closedCaptionFile: vtt == null
          ? null
          : File(vtt).readAsString().then(WebVTTCaptionFile.new),
    );
    _c = c;
    try {
      await c.initialize();
      await c.setLooping(true);
      await c.play();
    } catch (e) {
      _error = tr(
        'Не вдалося відтворити ролик на цьому пристрої.',
        'This device could not play the video.',
      );
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  Future<void> _toggleSlow() async {
    _slow = !_slow;
    await _c?.setPlaybackSpeed(_slow ? 0.5 : 1.0);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.video;
    final t = Theme.of(context).textTheme;
    final c = _c;
    final ready = c != null && c.value.isInitialized && _error == null;
    return Scaffold(
      appBar: pageBar(context, title: const SizedBox()),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          children: [
            Text(videoTitle(v), style: t.headlineSmall),
            const SizedBox(height: 12),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(_error!, style: t.bodyLarge),
              )
            else if (!ready)
              const AspectRatio(
                aspectRatio: 16 / 9,
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AspectRatio(
                  aspectRatio: c.value.aspectRatio,
                  child: GestureDetector(
                    onTap: () => setState(
                      () => c.value.isPlaying ? c.pause() : c.play(),
                    ),
                    child: Stack(
                      alignment: Alignment.bottomCenter,
                      children: [
                        VideoPlayer(c),
                        if (_captions)
                          ValueListenableBuilder(
                            valueListenable: c,
                            builder: (_, value, _) => ClosedCaption(
                              text: value.caption.text,
                              textStyle: const TextStyle(
                                fontSize: 18,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        VideoProgressIndicator(c, allowScrubbing: true),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              ValueListenableBuilder(
                valueListenable: c,
                builder: (_, value, _) => Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () => value.isPlaying ? c.pause() : c.play(),
                      icon: Icon(
                        value.isPlaying ? Icons.pause : Icons.play_arrow,
                      ),
                      label: Text(
                        value.isPlaying
                            ? tr('Пауза', 'Pause')
                            : tr('Дивитися', 'Play'),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => c.seekTo(Duration.zero),
                      icon: const Icon(Icons.replay),
                      label: Text(tr('З початку', 'Restart')),
                    ),
                    OutlinedButton.icon(
                      onPressed: _toggleSlow,
                      icon: const Icon(Icons.slow_motion_video),
                      label: Text(
                        _slow
                            ? tr('Звичайна швидкість', 'Normal speed')
                            : tr('Повільніше', 'Slower'),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _captions = !_captions),
                      icon: Icon(
                        _captions
                            ? Icons.closed_caption
                            : Icons.closed_caption_disabled,
                      ),
                      label: Text(
                        _captions
                            ? tr('Сховати субтитри', 'Hide subtitles')
                            : tr('Показати субтитри', 'Show subtitles'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            if (videoDescription(v).isNotEmpty)
              Text(videoDescription(v), style: t.bodyLarge),
            const SizedBox(height: 20),
            Text(
              tr(
                'Автор: ${v.author}. Ліцензія ${licenseLabel(v.license)}.',
                'Author: ${v.author}. License: ${licenseLabel(v.license)}.',
              ),
              style: t.bodySmall,
            ),
            if (v.changes != null)
              Text(
                tr(
                  'Змінено: ${v.changes}',
                  'Changes (in Ukrainian): ${v.changes}',
                ),
                style: t.bodySmall,
              ),
            SelectableText(
              tr('Оригінал: ${v.sourceUrl}', 'Original: ${v.sourceUrl}'),
              style: t.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
