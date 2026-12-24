import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/core/platform/media_job.dart';
import 'package:micbol_player/core/platform/media_library_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(NativeChannels.library, (call) async {
      calls.add(call);
      return switch (call.method) {
        'sdkInt' => 34,
        'scan' => [
          {'id': 1, 'title': 'a'},
        ],
        'thumbnail' when (call.arguments as Map<Object?, Object?>)['uri'] == 'bad' => throw PlatformException(
          code: 'x',
        ),
        'thumbnail' => Uint8List.fromList([1, 2, 3]),
        _ => null,
      };
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(NativeChannels.library, null));

  test('sdkInt, scan and thumbnail pass the right arguments', () async {
    const channel = MediaLibraryChannel();
    expect(await channel.sdkInt(), 34);
    expect(await channel.scan('video'), [
      {'id': 1, 'title': 'a'},
    ]);
    expect(await channel.thumbnail('content://x', size: 200), [1, 2, 3]);
    expect(calls.map((c) => c.method), ['sdkInt', 'scan', 'thumbnail']);
    expect(calls[1].arguments, {'kind': 'video'});
    expect(calls[2].arguments, {'uri': 'content://x', 'size': 200});
  });

  test('a thumbnail error gives no picture instead of a crash', () async {
    expect(await const MediaLibraryChannel().thumbnail('bad'), isNull);
  });

  test('scan errors reach the caller with their code', () async {
    messenger.setMockMethodCallHandler(NativeChannels.library, (_) async => throw PlatformException(code: 'no_access'));
    expect(
      () => const MediaLibraryChannel().scan('audio'),
      throwsA(isA<PlatformException>().having((e) => e.code, 'code', 'no_access')),
    );
  });
}
