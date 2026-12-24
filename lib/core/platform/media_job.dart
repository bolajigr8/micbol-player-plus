import 'dart:async';

import 'package:flutter/services.dart';

/// Channel names shared with MainActivity.kt.
abstract final class NativeChannels {
  static const String prefix = 'com.micbol.player';
  static const MethodChannel picker = MethodChannel('$prefix/picker');
  static const MethodChannel export = MethodChannel('$prefix/export');
  static const MethodChannel waveform = MethodChannel('$prefix/waveform');
  static const MethodChannel saver = MethodChannel('$prefix/saver');
  static const EventChannel jobs = EventChannel('$prefix/jobs');
  static const MethodChannel library = MethodChannel('$prefix/library');
  static const EventChannel libraryChanges = EventChannel('$prefix/library_changes');
  static const MethodChannel videoWindow = MethodChannel('$prefix/video_window');
  static const MethodChannel share = MethodChannel('$prefix/share');
  static const MethodChannel ringtone = MethodChannel('$prefix/ringtone');
  static const EventChannel incoming = EventChannel('$prefix/incoming');
  static const MethodChannel app = MethodChannel('$prefix/app');
  static const MethodChannel deleter = MethodChannel('$prefix/deleter');
  static const MethodChannel saveWork = MethodChannel('$prefix/save_work');
  static const EventChannel videoWindowEvents = EventChannel('$prefix/video_window_events');
}

enum JobEventType { progress, done, error, cancelled }

/// One message about a long native job (export, waveform).
class JobEvent {
  const JobEvent({required this.jobId, required this.type, this.progress, this.data = const {}});

  /// Reads the map sent by JobEvents.kt. Unknown types become errors so a job never hangs.
  factory JobEvent.fromMap(Map<Object?, Object?> map) {
    final typeName = map['type'] as String?;
    final type = JobEventType.values.asNameMap()[typeName] ?? JobEventType.error;
    final progress = map['progress'];
    return JobEvent(
      jobId: map['jobId'] as String? ?? '',
      type: type,
      progress: progress is num ? progress.toDouble() : null,
      data: {for (final e in map.entries) '${e.key}': e.value},
    );
  }

  final String jobId;
  final JobEventType type;

  /// 0..1 for [JobEventType.progress].
  final double? progress;
  final Map<String, Object?> data;

  bool get isFinal => type != JobEventType.progress;

  String get errorCode => data['code'] as String? ?? 'unknown';
}

/// Turns the shared native event stream into one stream per job that ends with done / error / cancelled.
class JobStreams {
  JobStreams(this._events);

  /// Uses the real native stream.
  JobStreams.native()
    : _events = NativeChannels.jobs.receiveBroadcastStream().map((e) => JobEvent.fromMap(e as Map<Object?, Object?>));

  final Stream<JobEvent> _events;
  late final Stream<JobEvent> _shared = _events.asBroadcastStream();
  int _counter = 0;

  /// Every event of one job as it comes (none is final for the caller; the job's own call returns the result).
  Stream<JobEvent> eventsOf(String jobId) => _shared.where((e) => e.jobId == jobId);

  /// A fresh, unique job id.
  String newJobId(String kind) => '$kind-${DateTime.now().microsecondsSinceEpoch}-${_counter++}';

  /// Listens first, then calls [start], so no early event is missed.
  Stream<JobEvent> run(String jobId, Future<void> Function() start) {
    late final StreamController<JobEvent> controller;
    StreamSubscription<JobEvent>? sub;
    controller = StreamController<JobEvent>(
      onListen: () {
        sub = _shared.where((e) => e.jobId == jobId).listen((e) {
          controller.add(e);
          if (e.isFinal) {
            unawaited(sub?.cancel());
            unawaited(controller.close());
          }
        }, onError: controller.addError);
        start().catchError((Object error) {
          final code = error is PlatformException ? error.code : 'start_failed';
          final message = error is PlatformException ? error.message : '$error';
          controller.add(JobEvent(jobId: jobId, type: JobEventType.error, data: {'code': code, 'message': message}));
          unawaited(sub?.cancel());
          unawaited(controller.close());
        });
      },
      onCancel: () => sub?.cancel(),
    );
    return controller.stream;
  }
}
