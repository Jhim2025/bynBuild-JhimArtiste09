import 'dart:async';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import '../music/composer.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _textCtrl = TextEditingController();
  final AudioPlayer _player = AudioPlayer();
  final List<StreamSubscription<dynamic>> _subs = [];

  String _mood = moods.first.key;
  bool _composing = false;
  bool _saving = false;
  ComposedSong? _song;
  PlayerState _playerState = PlayerState.stopped;
  double _position = 0;
  int _currentWord = -1;

  @override
  void initState() {
    super.initState();
    _subs.add(_player.onPlayerStateChanged.listen((s) {
      if (mounted) setState(() => _playerState = s);
    }));
    _subs.add(_player.onPositionChanged.listen((p) {
      if (!mounted) return;
      final secs = p.inMilliseconds / 1000;
      var index = -1;
      final song = _song;
      if (song != null) {
        for (var i = 0; i < song.starts.length; i++) {
          if (song.starts[i] <= secs) {
            index = i;
          } else {
            break;
          }
        }
      }
      setState(() {
        _position = secs;
        _currentWord = index;
      });
    }));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    _textCtrl.dispose();
    super.dispose();
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _generate() async {
    final text = _textCtrl.text.trim();
    setState(() => _composing = true);
    try {
      await _player.stop();
      final song = await compute(composeInIsolate, (text, _mood));
      if (!mounted) return;
      setState(() {
        _song = song;
        _position = 0;
        _currentWord = -1;
      });
    } on ComposeError catch (e) {
      _snack(e.message);
    } catch (_) {
      _snack('تعذّر تحويل الكلمات إلى لحن. جرّب كلمات أقل.');
    } finally {
      if (mounted) setState(() => _composing = false);
    }
  }

  Future<void> _togglePlay() async {
    final song = _song;
    if (song == null) return;
    try {
      if (_playerState == PlayerState.playing) {
        await _player.pause();
      } else if (_playerState == PlayerState.paused) {
        await _player.resume();
      } else {
        await _player.play(BytesSource(song.wav));
      }
    } catch (_) {
      _snack('تعذّر تشغيل الأغنية على هذا الجهاز.');
    }
  }

  Future<void> _seekTo(double seconds) async {
    await _player.seek(Duration(milliseconds: (seconds * 1000).round()));
  }

  Future<void> _save() async {
    final song = _song;
    if (song == null) return;
    setState(() => _saving = true);
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/jhim_song_${DateTime.now().millisecondsSinceEpoch}.wav');
      await file.writeAsBytes(song.wav, flush: true);
      _snack('تم الحفظ: ${file.path}');
    } catch (_) {
      _snack('تعذّر حفظ الأغنية على الهاتف.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _formatTime(double seconds) {
    final minutes = seconds ~/ 60;
    final secs = (seconds % 60).floor();
    return '$minutes:${secs.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final song = _song;
    return Scaffold(
      appBar: AppBar(title: const Text('الفنان Jhim')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _composerCard(),
          if (song != null) ...[
            const SizedBox(height: 16),
            _playerCard(song),
          ],
        ],
      ),
    );
  }

  Widget _composerCard() {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('اكتب كلماتك', style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            const Text('كل سطر يمثل بيتًا أو مقطعًا، وسيُبنى اللحن على ترتيب الكلمات.'),
            const SizedBox(height: 12),
            TextField(
              controller: _textCtrl,
              minLines: 4,
              maxLines: 10,
              maxLength: 2000,
              decoration: const InputDecoration(
                hintText: 'مثال: يا قمر السما يا نور الليل\nخلّي الحلم يضوي في قلبي دليل',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Text('المزاج', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: [
                for (final m in moods) ButtonSegment(value: m.key, label: Text(m.label)),
              ],
              selected: {_mood},
              onSelectionChanged: (s) => setState(() => _mood = s.first),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _composing ? null : _generate,
              icon: _composing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.music_note),
              label: Text(_composing ? 'جارٍ التلحين…' : 'حوّل الكلمات إلى أغنية'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _playerCard(ComposedSong song) {
    final theme = Theme.of(context);
    final playing = _playerState == PlayerState.playing;
    var index = 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final line in song.lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final word in line) _wordChip(song, word, index++, theme),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            Row(
              children: [
                IconButton.filled(
                  tooltip: playing ? 'إيقاف مؤقت' : 'تشغيل',
                  onPressed: _togglePlay,
                  icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Slider(
                    value: _position > song.seconds ? song.seconds : _position,
                    max: song.seconds,
                    onChanged: (v) => setState(() => _position = v),
                    onChangeEnd: _seekTo,
                  ),
                ),
                Text('${_formatTime(_position)} / ${_formatTime(song.seconds)}'),
              ],
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.save_alt),
              label: Text(_saving ? 'جارٍ الحفظ…' : 'حفظ الأغنية (WAV)'),
            ),
            const SizedBox(height: 8),
            Text(
              'هذا لحن وإيقاع مولّدان من كلماتك على الهاتف، وليس صوت مغنٍّ يقرأ الكلمات.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _wordChip(ComposedSong song, String word, int i, ThemeData theme) {
    final active = i == _currentWord;
    return GestureDetector(
      onTap: () => _seekTo(song.starts[i]),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? theme.colorScheme.primary : theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          word,
          style: TextStyle(
            fontSize: 18,
            color: active ? theme.colorScheme.onPrimary : theme.colorScheme.onSurface,
          ),
        ),
      ),
    );
  }
}
