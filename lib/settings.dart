import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_solar_icons/linear/alt_arrow_right.dart';
import 'package:flutter_solar_icons/linear/code.dart';
import 'package:flutter_solar_icons/linear/info_circle.dart';
import 'package:flutter_solar_icons/linear/monitor.dart';
import 'package:flutter_solar_icons/linear/moon.dart';
import 'package:flutter_solar_icons/linear/sun.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'l10n/app_localizations.dart';
import 'tunnel.dart' show vpnChannel;
import 'ui.dart';
import 'warp.dart' show warpStorage;

enum AppLanguage {
  system,
  english,
  polish,
  russian,
  swedish,
  simplifiedChinese,
  traditionalChinese;

  Locale? get locale => switch (this) {
    system => null,
    english => const Locale('en'),
    polish => const Locale('pl'),
    russian => const Locale('ru'),
    swedish => const Locale('sv'),
    simplifiedChinese => const Locale.fromSubtags(
      languageCode: 'zh',
      scriptCode: 'Hans',
    ),
    traditionalChinese => const Locale.fromSubtags(
      languageCode: 'zh',
      scriptCode: 'Hant',
      countryCode: 'TW',
    ),
  };

  String label(AppLocalizations strings) => switch (this) {
    system => strings.themeSystem,
    english => 'English',
    polish => 'Polski',
    russian => 'Русский',
    swedish => 'Svenska',
    simplifiedChinese => '简体中文',
    traditionalChinese => '繁體中文',
  };

  static Locale resolve(List<Locale>? preferred, Iterable<Locale> supported) {
    for (final locale in preferred ?? const <Locale>[]) {
      switch (locale.languageCode) {
        case 'en':
          return english.locale!;
        case 'pl':
          return polish.locale!;
        case 'ru':
          return russian.locale!;
        case 'sv':
          return swedish.locale!;
        case 'zh':
          final traditional =
              locale.scriptCode == 'Hant' ||
              (locale.scriptCode == null &&
                  const {'TW', 'HK', 'MO'}.contains(locale.countryCode));
          if (!traditional) return simplifiedChinese.locale!;
          return Locale.fromSubtags(
            languageCode: 'zh',
            scriptCode: 'Hant',
            countryCode: locale.countryCode == 'HK' ? 'HK' : 'TW',
          );
      }
    }
    return english.locale!;
  }
}

class AppSettings {
  const AppSettings({
    this.theme = ThemeMode.system,
    this.language = AppLanguage.system,
    this.ipv6Enabled = true,
    this.showVpnNotification = true,
  });

  static const _key = 'app-settings';

  final ThemeMode theme;
  final AppLanguage language;
  final bool ipv6Enabled;
  final bool showVpnNotification;

  static Future<AppSettings> load() async {
    final raw = await warpStorage.read(key: _key);
    if (raw == null) return const AppSettings();
    final data = jsonDecode(raw);
    if (data is! Map<String, dynamic>) return const AppSettings();
    return AppSettings(
      theme:
          ThemeMode.values
              .where((value) => value.name == data['theme'])
              .firstOrNull ??
          ThemeMode.system,
      language:
          AppLanguage.values
              .where((value) => value.name == data['language'])
              .firstOrNull ??
          AppLanguage.system,
      ipv6Enabled: data['ipv6Enabled'] != false,
      showVpnNotification: data['showVpnNotification'] != false,
    );
  }

  Future<void> save() => warpStorage.write(
    key: _key,
    value: jsonEncode({
      'theme': theme.name,
      'language': language.name,
      'ipv6Enabled': ipv6Enabled,
      'showVpnNotification': showVpnNotification,
    }),
  );

  AppSettings copyWith({
    ThemeMode? theme,
    AppLanguage? language,
    bool? ipv6Enabled,
    bool? showVpnNotification,
  }) => AppSettings(
    theme: theme ?? this.theme,
    language: language ?? this.language,
    ipv6Enabled: ipv6Enabled ?? this.ipv6Enabled,
    showVpnNotification: showVpnNotification ?? this.showVpnNotification,
  );
}

class SettingsPage extends StatefulWidget {
  const SettingsPage(this.settings, {super.key});

  final ValueNotifier<AppSettings> settings;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _saving = false;
  bool _saveFailed = false;

  Future<void> _update(AppSettings settings) async {
    if (_saving) return;
    final notifier = widget.settings;
    final previous = notifier.value;
    final languageTag =
        (settings.language.locale ??
                AppLanguage.resolve(
                  WidgetsBinding.instance.platformDispatcher.locales,
                  AppLocalizations.supportedLocales,
                ))
            .toLanguageTag();
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      await settings.save();
      notifier.value = settings;
      final notificationChanged =
          previous.showVpnNotification != settings.showVpnNotification;
      if (defaultTargetPlatform == TargetPlatform.android &&
          (notificationChanged || previous.language != settings.language)) {
        await vpnChannel.invokeMethod<void>('setVpnNotification', {
          'enabled': settings.showVpnNotification,
          'languageTag': languageTag,
          'requestPermission': notificationChanged,
        });
      }
    } catch (_) {
      if (mounted) setState(() => _saveFailed = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = AppLocalizations.of(context);
    return FScaffold(
      header: FHeader.nested(
        title: Text(text.settings),
        prefixes: [
          FHeaderAction.back(
            onPress: withFeedback(() => Navigator.pop(context)),
          ),
        ],
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ValueListenableBuilder(
            valueListenable: widget.settings,
            builder: (context, settings, _) => ListView(
              padding: const EdgeInsets.only(top: 12, bottom: 24),
              children: [
                _Options(
                  title: text.theme,
                  choices: {
                    ThemeMode.system: (
                      text.themeSystem,
                      const MonitorLinearIcon(),
                    ),
                    ThemeMode.light: (text.themeLight, const SunLinearIcon()),
                    ThemeMode.dark: (text.themeDark, const MoonLinearIcon()),
                  },
                  selected: settings.theme,
                  enabled: !_saving,
                  onSelect: (theme) => _update(settings.copyWith(theme: theme)),
                ),
                const SizedBox(height: 24),
                Semantics(
                  label: text.language,
                  container: true,
                  child: FSelect<AppLanguage>(
                    label: Text(text.language),
                    popoverControl: FPopoverControl.managed(
                      onChange: (open) {
                        if (open) tapFeedback();
                      },
                    ),
                    items: {
                      for (final language in AppLanguage.values)
                        language.label(text): language,
                    },
                    enabled: !_saving,
                    control: FSelectControl.lifted(
                      value: settings.language,
                      onChange: (language) {
                        if (language == null || language == settings.language) {
                          return;
                        }
                        tapFeedback();
                        _update(settings.copyWith(language: language));
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                FSwitch(
                  leadingLabel: true,
                  label: Text(text.ipv6),
                  enabled: !_saving,
                  value: settings.ipv6Enabled,
                  onChange: (enabled) {
                    tapFeedback();
                    _update(settings.copyWith(ipv6Enabled: enabled));
                  },
                ),
                if (defaultTargetPlatform == TargetPlatform.android) ...[
                  const SizedBox(height: 16),
                  FSwitch(
                    leadingLabel: true,
                    label: Text(text.vpnStatusNotification),
                    enabled: !_saving,
                    value: settings.showVpnNotification,
                    onChange: (enabled) {
                      tapFeedback();
                      _update(settings.copyWith(showVpnNotification: enabled));
                    },
                  ),
                ],
                if (_saveFailed)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        text.saveSettingsError,
                        style: TextStyle(color: context.theme.colors.error),
                      ),
                    ),
                  ),
                const SizedBox(height: 24),
                FTileGroup(
                  children: [
                    FTile(
                      prefix: const InfoCircleLinearIcon(),
                      title: Text(text.about),
                      suffix: const AltArrowRightLinearIcon(),
                      onPress: withFeedback(
                        () => openPage<void>(context, const _AboutPage()),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Options<T> extends StatelessWidget {
  const _Options({
    required this.title,
    required this.choices,
    required this.selected,
    required this.enabled,
    required this.onSelect,
  });

  final String title;
  final Map<T, (String, Widget)> choices;
  final T selected;
  final bool enabled;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) => Column(
    spacing: 10,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: context.theme.typography.display.sm.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final choice in choices.entries)
            FButton(
              mainAxisSize: MainAxisSize.min,
              prefix: choice.value.$2,
              selected: choice.key == selected,
              variant: choice.key == selected
                  ? FButtonVariant.primary
                  : FButtonVariant.outline,
              onPress: !enabled
                  ? null
                  : choice.key == selected
                  ? () {}
                  : withFeedback(() => onSelect(choice.key)),
              child: Text(choice.value.$1),
            ),
        ],
      ),
    ],
  );
}

class _AboutPage extends StatefulWidget {
  const _AboutPage();

  @override
  State<_AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<_AboutPage> {
  late final _version = _readVersion();
  bool _sourceFailed = false;

  Future<void> _openSource() async {
    bool opened;
    try {
      opened = await launchUrl(
        Uri.https('github.com', '/xiaomianguan/DualWARP'),
        mode: LaunchMode.externalApplication,
      );
    } on PlatformException {
      opened = false;
    } on MissingPluginException {
      opened = false;
    }
    if (mounted) setState(() => _sourceFailed = !opened);
  }

  Future<String?> _readVersion() async {
    try {
      return await vpnChannel.invokeMethod<String>('appVersion');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = AppLocalizations.of(context);
    final theme = context.theme;
    return DetailPage(
      title: text.about,
      children: [
        Column(
          spacing: 8,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Image.asset(
                'assets/dualwarp-icon.png',
                width: 88,
                height: 88,
              ),
            ),
            Text(
              'DualWARP',
              style: theme.typography.display.lg.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            FutureBuilder<String?>(
              future: _version,
              builder: (context, snapshot) => switch (snapshot.data) {
                final version? => FBadge(child: Text(text.appVersion(version))),
                null => const SizedBox.shrink(),
              },
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(text.aboutSummary, textAlign: TextAlign.center),
        const SizedBox(height: 24),
        FTileGroup(
          children: [
            FTile(
              prefix: const CodeLinearIcon(),
              title: Text(text.sourceCode),
              suffix: const AltArrowRightLinearIcon(),
              onPress: withFeedback(_openSource),
            ),
          ],
        ),
        if (_sourceFailed)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                text.sourceCodeError,
                style: TextStyle(color: theme.colors.error),
              ),
            ),
          ),
        const SizedBox(height: 24),
        DefaultTextStyle.merge(
          style: theme.typography.body.sm.copyWith(
            color: theme.colors.mutedForeground,
          ),
          child: Column(
            spacing: 8,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(text.trademarkNotice),
              Text(text.mapCredit),
              Text(text.mapLookup),
            ],
          ),
        ),
      ],
    );
  }
}
