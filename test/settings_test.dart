import 'package:dualwarp/main.dart';
import 'package:dualwarp/settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_solar_icons/linear/settings_minimalistic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a longer connection card grows above the same bottom anchor', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    const vpn = MethodChannel('cc.wuersan008.dualwarp/vpn');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var status = <String, String>{'status': 'disconnected'};
    messenger.setMockMethodCallHandler(vpn, (call) async {
      return call.method == 'status' ? status : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(vpn, null));
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      const DualWarp(
        initialSettings: AppSettings(language: AppLanguage.english),
      ),
    );
    await tester.pumpAndSettle();
    final bottom = tester.getBottomLeft(find.text('Cloudflare WARP')).dy;
    final top = tester.getTopLeft(find.text('Disconnected')).dy;

    status = {'status': 'connected', 'exit': 'Verified test exit'};
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.text('Cloudflare WARP')).dy, bottom);
    expect(tester.getTopLeft(find.text('Connected')).dy, lessThan(top));

    await tester.pumpWidget(const SizedBox());
  });

  test('system language picks the right Chinese script', () {
    const hans = Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans');
    const tw = Locale.fromSubtags(
      languageCode: 'zh',
      scriptCode: 'Hant',
      countryCode: 'TW',
    );
    expect(AppLanguage.resolve([const Locale('zh', 'CN')], []), hans);
    expect(AppLanguage.resolve([const Locale('zh', 'TW')], []), tw);
    expect(
      AppLanguage.resolve([const Locale('de'), const Locale('zh', 'TW')], []),
      tw,
    );
    expect(
      AppLanguage.resolve([const Locale('en'), const Locale('zh', 'TW')], []),
      const Locale('en'),
    );
  });

  test('system language resolves Polish, Russian, and Swedish', () {
    for (final (language, country, selection) in [
      ('pl', 'PL', AppLanguage.polish),
      ('ru', 'RU', AppLanguage.russian),
      ('sv', 'SE', AppLanguage.swedish),
    ]) {
      expect(selection.locale, Locale(language));
      expect(
        AppLanguage.resolve([Locale(language, country)], []),
        Locale(language),
      );
    }
  });

  testWidgets('settings update the UI and persist theme, language, and IPv6', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    const vpn = MethodChannel('cc.wuersan008.dualwarp/vpn');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(vpn, (call) async {
      return switch (call.method) {
        'profileDirectory' => null,
        'status' => {'status': 'disconnected'},
        'appVersion' => '1.0.0',
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(vpn, null));

    final initial = await AppSettings.load();
    expect(initial.ipv6Enabled, isTrue);
    await tester.pumpWidget(DualWarp(initialSettings: initial));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(SettingsMinimalisticLinearIcon));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    Finder settingSwitch(String label) =>
        find.ancestor(of: find.text(label), matching: find.byType(FSwitch));

    final ipv6Switch = settingSwitch('IPv6');
    expect(tester.widget<FSwitch>(ipv6Switch).value, isTrue);

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(
      Theme.brightnessOf(tester.element(find.text('Settings'))),
      Brightness.dark,
    );

    await tester.tap(find.byType(EditableText));
    await tester.pumpAndSettle();
    await tester.tap(find.text('简体中文'));
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsOneWidget);
    await tester.tap(find.byType(EditableText));
    await tester.pumpAndSettle();
    await tester.tap(find.text('繁體中文'));
    await tester.pumpAndSettle();
    expect(find.text('設定'), findsOneWidget);
    expect(find.text('語言'), findsOneWidget);

    await tester.ensureVisible(ipv6Switch);
    await tester.tap(find.text('IPv6'));
    await tester.pumpAndSettle();
    expect(tester.widget<FSwitch>(ipv6Switch).value, isFalse);

    final vpnNotificationSwitch = settingSwitch('VPN 狀態通知');
    expect(tester.widget<FSwitch>(vpnNotificationSwitch).value, isTrue);
    await tester.ensureVisible(vpnNotificationSwitch);
    await tester.tap(find.text('VPN 狀態通知'));
    await tester.pumpAndSettle();
    expect(tester.widget<FSwitch>(vpnNotificationSwitch).value, isFalse);

    final reloaded = await AppSettings.load();
    expect(reloaded.theme, ThemeMode.dark);
    expect(reloaded.language, AppLanguage.traditionalChinese);
    expect(reloaded.ipv6Enabled, isFalse);
    expect(reloaded.showVpnNotification, isFalse);

    await tester.ensureVisible(find.text('關於應用程式'));
    await tester.tap(find.text('關於應用程式'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Cloudflare, Inc. 的商標'), findsOneWidget);
    expect(find.text('v1.0.0'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });
}
