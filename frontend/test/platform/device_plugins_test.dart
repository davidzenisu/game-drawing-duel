@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/platform/buzz.dart';
import 'package:frontend/platform/download.dart';

/// What the app asks of the phone, through the plugins' channels.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory temporary;

  setUp(() {
    temporary = Directory.systemTemp.createTempSync('drawing-duel');
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => temporary.path,
    );
  });
  tearDown(() => temporary.deleteSync(recursive: true));

  test('a file goes to the share sheet under its name; closing the sheet is fine', () async {
    final shared = <(String, String, Object?)>[];
    messenger.setMockMethodCallHandler(const MethodChannel('dev.fluttercommunity.plus/share'), (
      call,
    ) async {
      final arguments = call.arguments as Map<Object?, Object?>;
      final path = (arguments['paths']! as List<Object?>).single! as String;
      shared.add((
        path.split('/').last,
        File(path).readAsStringSync(),
        (arguments['mimeTypes']! as List<Object?>).single,
      ));
      return ''; // Closed without having shared.
    });
    await handOverFile(utf8.encode('one'), name: 'Kim - Baron.png', mimeType: 'image/png');
    await handOverFile(utf8.encode('two'), name: 'all.zip', mimeType: 'application/zip');
    expect(shared, [
      ('Kim - Baron.png', 'one', 'image/png'),
      ('all.zip', 'two', 'application/zip'),
    ]);
    final left = temporary.listSync(recursive: true).whereType<File>();
    expect(left.map((f) => f.uri.pathSegments.last), ['all.zip'], reason: 'the last one only');
  });

  test('the phone buzzes for the length', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(const MethodChannel('com.luvdav.drawing/buzz'), (
      call,
    ) async {
      calls.add(call);
      return null;
    });
    buzz(const Duration(milliseconds: 300));
    await pumpEventQueue();
    expect((calls.single.method, calls.single.arguments), ('buzz', 300));
  });
}
