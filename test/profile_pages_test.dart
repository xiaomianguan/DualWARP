import 'dart:convert';
import 'dart:io';

import 'package:dualwarp/main.dart';
import 'package:dualwarp/settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

const _longRelay =
    'Example Stockholm relay with a longer name to check truncation';

void main() {
  testWidgets('iOS relay search can cancel with no text and clears a filter', (
    tester,
  ) async {
    final directory = _fixture();
    await _openHome(tester, directory);
    await tester.tap(find.text('Relay A'));
    await tester.pumpAndSettle();

    final search = find.byType(EditableText);
    await tester.tap(search);
    await tester.pumpAndSettle();
    expect(find.text('Cancel'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(search).focusNode.hasFocus, isFalse);

    await tester.enterText(search, 'Relay B');
    await tester.pumpAndSettle();
    expect(find.text('Relay A'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Relay A'), findsOneWidget);
    expect(tester.widget<EditableText>(search).controller.text, isEmpty);
    expect(tester.widget<EditableText>(search).focusNode.hasFocus, isFalse);

    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('long relay names fit on the home screen and in the picker', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _openHome(tester, _fixture());

    await tester.tap(find.text('Relay A'));
    await tester.pumpAndSettle();
    final label = find.text(_longRelay);
    expect(tester.getRect(label).right, lessThan(320));
    expect(tester.takeException(), isNull);

    await tester.tap(label);
    await tester.pumpAndSettle();
    await _waitForLabel(tester, _longRelay);
    expect(tester.getRect(label).right, lessThan(320));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'profile rows keep the same height throughout the edit animation',
    (tester) async {
      final directory = _fixture();
      await _openHome(tester, directory);
      await tester.tap(find.text('Clash configuration'));
      await tester.pumpAndSettle();
      final row = find.ancestor(
        of: find.text('Test profile'),
        matching: find.byType(FTile),
      );
      final height = tester.getSize(row).height;
      await tester.tap(find.bySemanticsLabel('Edit'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getSize(row).height, height);
      await tester.pumpAndSettle();
      expect(tester.getSize(row).height, height);
      expect(find.bySemanticsLabel('Remove Test profile'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    },
  );
}

Directory _fixture() {
  final directory = Directory.systemTemp.createTempSync(
    'dualwarp-profile-test',
  );
  addTearDown(() => directory.deleteSync(recursive: true));
  File('${directory.path}/clash.json').writeAsStringSync(
    jsonEncode({
      'name': 'Test profile',
      'relay': 'Relay A',
      'source':
          'proxies: [{name: Relay A}, {name: Relay B}, {name: $_longRelay}]',
    }),
  );
  return directory;
}

Future<void> _openHome(WidgetTester tester, Directory directory) async {
  FlutterSecureStorage.setMockInitialValues({});
  const vpn = MethodChannel('cc.wuersan008.dualwarp/vpn');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    vpn,
    (call) async => switch (call.method) {
      'profileDirectory' => directory.path,
      'status' => {'status': 'disconnected'},
      _ => null,
    },
  );
  addTearDown(() => messenger.setMockMethodCallHandler(vpn, null));
  await tester.pumpWidget(
    const DualWarp(initialSettings: AppSettings(language: AppLanguage.english)),
  );
  await _waitForLabel(tester, 'Relay A');
}

Future<void> _waitForLabel(WidgetTester tester, String label) async {
  final finder = find.text(label);
  // ProfileStore uses the real filesystem, whose futures run outside fake time.
  for (var attempt = 0; attempt < 10 && finder.evaluate().isEmpty; attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  expect(finder, findsOneWidget);
}
