import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../constants/app_spacing.dart';
import '../../../core/platform/audio_export_channel.dart';
import '../../../core/platform/file_picker_channel.dart';
import '../../../core/platform/media_job.dart';
import '../../../core/platform/media_saver_channel.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../core/platform/waveform_channel.dart';
import '../../../utils/formatters.dart';
import '../data/lab_result.dart';
import '../widgets/waveform_view.dart';

/// S1 Test lab (not for users, see lab_config.dart): proves play, cut, join, save and waveform on a real phone,
/// and collects a results table to copy back into docs/HISTORY.md.
class TestLabScreen extends ConsumerStatefulWidget {
  const TestLabScreen({super.key});

  @override
  ConsumerState<TestLabScreen> createState() => _TestLabScreenState();
}

class _TestLabScreenState extends ConsumerState<TestLabScreen> {
  final Player _player = Player();
  late final VideoController _video = VideoController(_player);
  final List<StreamSubscription<Object?>> _subs = [];

  final _start = TextEditingController(text: '0:10');
  final _end = TextEditingController(text: '0:20');

  List<PickedMedia> _files = const [];
  int _selected = 0;
  final List<LabResult> _results = [];

  // Player state
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;
  Stopwatch? _openWatch;

  // The one job that may run at a time
  String? _jobId;
  String _jobLabel = '';
  double? _jobProgress;
  void Function()? _cancelJob;

  Float32List? _peaks;

  PickedMedia? get _current => _files.isEmpty ? null : _files[_selected];

  @override
  void initState() {
    super.initState();
    _subs
      ..add(_player.stream.position.listen((p) => setState(() => _position = p)))
      ..add(_player.stream.playing.listen((p) => setState(() => _playing = p)))
      ..add(
        _player.stream.duration.listen((d) {
          setState(() => _duration = d);
          final watch = _openWatch;
          final file = _current;
          if (watch != null && d > Duration.zero && file != null) {
            _openWatch = null;
            _add(
              LabResult(
                action: 'Play',
                file: file.name,
                ok: true,
                elapsedMs: watch.elapsedMilliseconds,
                expectedMs: file.durationMs,
                actualMs: d.inMilliseconds,
                note: file.hasVideo ? 'video' : 'audio',
              ),
            );
          }
        }),
      )
      ..add(
        _player.stream.error.listen((e) {
          final file = _current;
          _openWatch = null;
          if (file != null) _add(LabResult(action: 'Play', file: file.name, ok: false, note: e));
        }),
      );
  }

  @override
  void dispose() {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _cancelJob?.call();
    unawaited(_player.dispose());
    _start.dispose();
    _end.dispose();
    super.dispose();
  }

  void _add(LabResult r) => setState(() => _results.add(r));

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(duration: const Duration(seconds: 2), content: Text(text)));
  }

  // ── 1. pick ────────────────────────────────────────────────────────────
  Future<void> _pick({required bool multiple}) async {
    try {
      final files = await ref.read(filePickerProvider).pick(multiple: multiple);
      if (files.isEmpty || !mounted) return;
      setState(() {
        _files = files;
        _selected = 0;
        _peaks = null;
      });
      final first = files.first.duration;
      if (first != null && first < const Duration(seconds: 20)) {
        _start.text = formatDuration(Duration.zero);
        _end.text = formatDuration(first);
      }
      await _open(0);
    } on PlatformException catch (e) {
      _toast('Picker: ${e.code}');
    }
  }

  // ── 2. play ────────────────────────────────────────────────────────────
  Future<void> _open(int index) async {
    setState(() {
      _selected = index;
      _peaks = null;
      _duration = Duration.zero;
      _position = Duration.zero;
    });
    _openWatch = Stopwatch()..start();
    await _player.open(Media(_files[index].uri));
  }

  // ── 3/4. cut and join ─────────────────────────────────────────────────
  void _cut() {
    final file = _current;
    if (file == null) return;
    final start = parseTypedTime(_start.text);
    final end = parseTypedTime(_end.text);
    if (start == null || end == null) return _toast('Type times like 0:10 or 1:02:15');
    if (start >= end) return _toast('Start must be before the end');
    final base = file.name.replaceAll(RegExp(r'\.[^.]+$'), '');
    _export(
      label: 'Cut',
      file: file.name,
      parts: [ExportPart(uri: file.uri, start: start, end: end)],
      outName: '$base (part).m4a',
      expected: end - start,
    );
  }

  void _join() {
    if (_files.length < 2) return _toast('Pick 2 or more files first ("Pick several")');
    final unknown = _files.any((f) => f.durationMs == null);
    _export(
      label: 'Join',
      file: _files.map((f) => f.name).join(' + '),
      parts: [for (final f in _files) ExportPart(uri: f.uri)],
      outName: 'Joined ${_files.length} files.m4a',
      expected: unknown ? null : Duration(milliseconds: _files.fold(0, (sum, f) => sum + f.durationMs!)),
    );
  }

  void _export({
    required String label,
    required String file,
    required List<ExportPart> parts,
    required String outName,
    required Duration? expected,
  }) {
    if (_jobId != null) return _toast('Wait for the running job or cancel it');
    final exporter = ref.read(audioExportProvider);
    final job = exporter.export(parts: parts, outName: outName);
    _runJob(
      id: job.jobId,
      label: '$label…',
      events: job.events,
      cancel: () => unawaited(exporter.cancel(job.jobId)),
      onDone: (done) async {
        final path = done.data['path'] as String? ?? '';
        final encoder = done.data['audioEncoder'] as String?;
        var note = '';
        try {
          final saved = await ref.read(mediaSaverProvider).saveAudio(path: path, displayName: outName);
          note = saved.location == SaveLocation.music ? 'saved in Music/MICBOL Player' : 'saved in app folder';
        } on PlatformException catch (e) {
          note = 'save failed: ${e.code}';
        }
        _add(
          LabResult(
            action: label,
            file: file,
            ok: true,
            elapsedMs: (done.data['elapsedMs'] as num?)?.toInt(),
            expectedMs: expected?.inMilliseconds,
            actualMs: (done.data['outputDurationMs'] as num?)?.toInt(),
            method: encoder ?? 'copied',
            sizeBytes: (done.data['fileSizeBytes'] as num?)?.toInt(),
            note: note,
          ),
        );
        _toast('$label done: $note');
      },
      onFail: (e) => _add(LabResult(action: label, file: file, ok: false, note: '${e.errorCode} ${e.data['message']}')),
    );
  }

  // ── 5. waveform ────────────────────────────────────────────────────────
  void _waveform() {
    final file = _current;
    if (file == null) return;
    if (_jobId != null) return _toast('Wait for the running job or cancel it');
    final reader = ref.read(waveformProvider);
    final job = reader.read(uri: file.uri, buckets: 2000);
    setState(() => _peaks = null);
    _runJob(
      id: job.jobId,
      label: 'Waveform…',
      events: job.events,
      cancel: () => unawaited(reader.cancel(job.jobId)),
      onDone: (done) async {
        setState(() => _peaks = WaveformChannel.peaksOf(done));
        _add(
          LabResult(
            action: 'Waveform',
            file: file.name,
            ok: true,
            elapsedMs: (done.data['elapsedMs'] as num?)?.toInt(),
            expectedMs: file.durationMs,
            actualMs: (done.data['durationMs'] as num?)?.toInt(),
            note: '2000 blocks',
          ),
        );
      },
      onFail: (e) => _add(LabResult(action: 'Waveform', file: file.name, ok: false, note: e.errorCode)),
    );
  }

  void _runJob({
    required String id,
    required String label,
    required Stream<JobEvent> events,
    required void Function() cancel,
    required Future<void> Function(JobEvent done) onDone,
    required void Function(JobEvent failed) onFail,
  }) {
    setState(() {
      _jobId = id;
      _jobLabel = label;
      _jobProgress = null;
      _cancelJob = cancel;
    });
    void finish() {
      if (!mounted) return;
      setState(() {
        _jobId = null;
        _cancelJob = null;
      });
    }

    events.listen((e) async {
      if (!mounted) return;
      switch (e.type) {
        case JobEventType.progress:
          setState(() => _jobProgress = e.progress);
        case JobEventType.done:
          finish();
          await onDone(e);
        case JobEventType.error:
          finish();
          onFail(e);
        case JobEventType.cancelled:
          finish();
          _toast('Cancelled');
      }
    });
  }

  // ── UI ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final file = _current;
    return Scaffold(
      appBar: AppBar(title: const Text('Test lab (S1)')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          _Section(
            title: '1. Pick files',
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  FilledButton(onPressed: () => _pick(multiple: false), child: const Text('Pick one')),
                  OutlinedButton(onPressed: () => _pick(multiple: true), child: const Text('Pick several')),
                ],
              ),
              for (var i = 0; i < _files.length; i++)
                ListTile(
                  dense: true,
                  selected: i == _selected,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(_files[i].hasVideo ? Icons.movie_outlined : Icons.audiotrack_outlined),
                  title: Text(_files[i].name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                    '${_files[i].duration == null ? '?' : formatDuration(_files[i].duration!)} · '
                    '${_files[i].mimeType ?? '?'}',
                  ),
                  onTap: () => _open(i),
                ),
            ],
          ),
          if (file != null) ...[
            _Section(
              title: '2. Play',
              children: [
                if (file.hasVideo)
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Video(controller: _video),
                  ),
                Slider(
                  value: _position.inMilliseconds.clamp(0, _duration.inMilliseconds).toDouble(),
                  max: _duration.inMilliseconds <= 0 ? 1 : _duration.inMilliseconds.toDouble(),
                  onChanged: (v) => unawaited(_player.seek(Duration(milliseconds: v.round()))),
                ),
                Row(
                  children: [
                    Text('${formatDuration(_position)} / ${formatDuration(_duration)}'),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Back 10 s',
                      icon: const Icon(Icons.replay_10),
                      onPressed: () => unawaited(_player.seek(_position - const Duration(seconds: 10))),
                    ),
                    IconButton.filled(
                      tooltip: _playing ? 'Pause' : 'Play',
                      icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                      onPressed: () => unawaited(_player.playOrPause()),
                    ),
                    IconButton(
                      tooltip: 'Forward 10 s',
                      icon: const Icon(Icons.forward_10),
                      onPressed: () => unawaited(_player.seek(_position + const Duration(seconds: 10))),
                    ),
                  ],
                ),
              ],
            ),
            _Section(
              title: '3. Cut (keep a part, save as new audio)',
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _start,
                        decoration: const InputDecoration(labelText: 'Start'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: TextField(
                        controller: _end,
                        decoration: const InputDecoration(labelText: 'End'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                FilledButton(onPressed: _cut, child: const Text('Cut and save')),
              ],
            ),
            _Section(
              title: '4. Join all picked files',
              children: [OutlinedButton(onPressed: _join, child: Text('Join ${_files.length} file(s) and save'))],
            ),
            _Section(
              title: '5. Waveform',
              children: [
                OutlinedButton(onPressed: _waveform, child: const Text('Draw waveform')),
                if (_peaks != null) ...[const SizedBox(height: AppSpacing.sm), WaveformView(peaks: _peaks!)],
              ],
            ),
          ],
          if (_jobId != null)
            _Section(
              title: _jobLabel,
              children: [
                LinearProgressIndicator(value: _jobProgress),
                const SizedBox(height: AppSpacing.sm),
                Text(_jobProgress == null ? 'Starting…' : '${(_jobProgress! * 100).round()} %'),
                TextButton(onPressed: _cancelJob, child: const Text('Cancel')),
              ],
            ),
          _Section(
            title: 'Results (${_results.length})',
            children: [
              SelectableText(LabResult.table(_results), style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
              const SizedBox(height: AppSpacing.sm),
              FilledButton.tonal(
                onPressed: _results.isEmpty
                    ? null
                    : () async {
                        await Clipboard.setData(ClipboardData(text: LabResult.table(_results)));
                        _toast('Results copied');
                      },
                child: const Text('Copy results'),
              ),
            ],
          ),
          const SizedBox(height: 120),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: AppSpacing.sm),
            ...children,
          ],
        ),
      ),
    );
  }
}
