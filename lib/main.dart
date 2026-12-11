import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_solar_icons/linear/alt_arrow_right.dart';
import 'package:flutter_solar_icons/linear/check.dart';
import 'package:flutter_solar_icons/linear/cloud_plus.dart';
import 'package:flutter_solar_icons/linear/file_lock.dart';
import 'package:flutter_solar_icons/linear/file_text.dart';
import 'package:flutter_solar_icons/linear/link.dart';
import 'package:flutter_solar_icons/linear/minus_circle.dart';
import 'package:flutter_solar_icons/linear/pen.dart';
import 'package:flutter_solar_icons/linear/power.dart';
import 'package:flutter_solar_icons/linear/refresh.dart';
import 'package:flutter_solar_icons/linear/stop_circle.dart';
import 'package:flutter_solar_icons/linear/qr_code.dart';
import 'package:flutter_solar_icons/linear/layers_minimalistic.dart';
import 'package:flutter_solar_icons/linear/settings_minimalistic.dart';
import 'package:flutter_solar_icons/linear/shield_check.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'l10n/app_localizations.dart';
import 'l10n/errors.dart';
import 'profiles.dart';
import 'settings.dart';
import 'theme/theme.dart';
import 'tunnel.dart';
import 'ui.dart';
import 'warp.dart';
import 'world_map.dart';

part 'connection_pages.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppSettings settings;
  try {
    settings = await AppSettings.load();
  } on PlatformException {
    settings = const AppSettings();
  } on FormatException {
    settings = const AppSettings();
  } on MissingPluginException {
    settings = const AppSettings();
  }
  runApp(DualWarp(initialSettings: settings));
}

class DualWarp extends StatefulWidget {
  const DualWarp({this.initialSettings = const AppSettings(), super.key});

  final AppSettings initialSettings;

  @override
  State<DualWarp> createState() => _DualWarpState();
}

class _DualWarpState extends State<DualWarp> {
  static final _light = lightTheme;
  static final _dark = darkTheme;
  late final _settings = ValueNotifier(widget.initialSettings);

  @override
  void dispose() {
    _settings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _settings,
    builder: (context, settings, _) => MaterialApp(
      title: 'DualWARP',
      debugShowCheckedModeBanner: false,
      locale: settings.language.locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localeListResolutionCallback: AppLanguage.resolve,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...FLocalizations.localizationsDelegates,
      ],
      theme: _light.toApproximateMaterialTheme(),
      darkTheme: _dark.toApproximateMaterialTheme(),
      themeMode: settings.theme,
      builder: (context, child) => FTheme(
        data: Theme.brightnessOf(context) == Brightness.light ? _light : _dark,
        child: child!,
      ),
      home: _Home(_settings),
    ),
  );
}

class _Home extends StatefulWidget {
  const _Home(this.settings);

  final ValueNotifier<AppSettings> settings;

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  final _profileStore = ProfileStore();
  final _profiles = ValueNotifier(const ProfileLibrary());
  final _profileSaving = ValueNotifier(false);
  final _warp = ValueNotifier(const WarpPreferences());
  final _tunnel = TunnelController();
  final _latencies = <String, Map<String, int>>{};
  bool _loading = true;
  String? _error;
  late final Timer _poll;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    unawaited(_tunnel.refresh());
    _poll = Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(_tunnel.refresh()),
    );
  }

  Future<void> _load() async {
    try {
      final profile = await _profileStore.load();
      if (mounted) _profiles.value = profile;
    } catch (problem) {
      _error = _message(problem);
    }
    try {
      final warp = await WarpPreferences.load();
      if (mounted) _warp.value = warp;
    } catch (problem) {
      _error = _message(problem);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _saveProfiles(ProfileLibrary library) async {
    if (_profileSaving.value) return;
    _profileSaving.value = true;
    try {
      await _profileStore.save(library);
      if (!mounted) return;
      _profiles.value = library;
      _latencies.removeWhere(
        (key, _) => !library.profiles.any((entry) => entry.id == key),
      );
    } finally {
      if (mounted) _profileSaving.value = false;
    }
  }

  @override
  void dispose() {
    _poll.cancel();
    _profiles.dispose();
    _profileSaving.dispose();
    _warp.dispose();
    _tunnel.dispose();
    super.dispose();
  }

  void _clash() => openPage<void>(context, _ClashPage(this));

  Future<void> _relay() async {
    final selection = _profiles.value.selected;
    if (selection == null || !_tunnel.idle || _profileSaving.value) return;
    final relay = await openPage<String>(
      context,
      _RelayPicker(
        selection.profile,
        selection.relay,
        _latencies.putIfAbsent(selection.id, () => {}),
      ),
    );
    if (relay == null || !mounted || !_tunnel.idle) return;
    try {
      await _saveProfiles(_profiles.value.selectRelay(relay));
    } catch (problem) {
      if (mounted) setState(() => _error = _message(problem));
    }
  }

  void _toggle() {
    if (!_tunnel.idle) {
      unawaited(_tunnel.disconnect());
      return;
    }
    final selection = _profiles.value.selected;
    if (selection == null) return;
    if (_error != null) setState(() => _error = null);
    unawaited(
      _tunnel.connect(
        selection: selection,
        attempts: _warp.value.attempts,
        ipv6Enabled: widget.settings.value.ipv6Enabled,
        showVpnNotification: widget.settings.value.showVpnNotification,
        languageTag: Localizations.localeOf(context).toLanguageTag(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = AppLocalizations.of(context);
    return FScaffold(
      childPad: false,
      child: ListenableBuilder(
        listenable: Listenable.merge([
          _profiles,
          _profileSaving,
          _warp,
          _tunnel,
        ]),
        builder: (context, _) => LayoutBuilder(
          builder: (context, constraints) {
            final wide =
                constraints.maxWidth >= 620 &&
                constraints.maxHeight < constraints.maxWidth;
            return Stack(
              fit: StackFit.expand,
              children: [
                ExitMap(
                  exit: _tunnel.phase == TunnelPhase.connected
                      ? _tunnel.exit
                      : null,
                ),
                Column(
                  children: [
                    RepaintBoundary(
                      child: FHeader(
                        title: const Text('DualWARP'),
                        suffixes: [
                          FHeaderAction(
                            icon: const SettingsMinimalisticLinearIcon(),
                            semanticsLabel: text.settings,
                            onPress: withFeedback(
                              () => openPage<void>(
                                context,
                                SettingsPage(widget.settings),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: SafeArea(
                        top: false,
                        child: Padding(
                          padding: context.theme.scaffoldStyle.childPadding,
                          child: Align(
                            alignment: wide
                                ? Alignment.bottomRight
                                : Alignment.bottomCenter,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: wide
                                    ? (constraints.maxWidth * 0.43).clamp(
                                        0.0,
                                        475.0,
                                      )
                                    : 520,
                              ),
                              child: SingleChildScrollView(
                                reverse: true,
                                padding: const EdgeInsets.only(bottom: 12),
                                child: AnimatedSize(
                                  alignment: Alignment.bottomCenter,
                                  duration:
                                      MediaQuery.disableAnimationsOf(context)
                                      ? Duration.zero
                                      : const Duration(milliseconds: 220),
                                  curve: Curves.easeOutCubic,
                                  child: _controls(context, text),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _controls(BuildContext context, AppLocalizations text) {
    final theme = context.theme;
    final phase = _tunnel.phase;
    final selection = _profiles.value.selected;
    final warp = _warp.value;
    final status = switch (phase) {
      TunnelPhase.connected => text.connected,
      TunnelPhase.connecting => text.connecting,
      TunnelPhase.disconnecting => text.disconnecting,
      TunnelPhase.disconnected => text.disconnected,
    };
    final button = switch (phase) {
      TunnelPhase.connected || TunnelPhase.disconnecting => text.disconnect,
      TunnelPhase.connecting => text.cancelConnection,
      TunnelPhase.disconnected => text.connect,
    };
    final canConnect =
        !_profileSaving.value &&
        selection?.relay != null &&
        warp.attempts.isNotEmpty;
    final error = _tunnel.error ?? _error;
    final target = warp.transport?.label ?? text.automatic;
    final active = _tunnel.activeTransport?.label;
    return Column(
      spacing: 12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FCard(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              spacing: 12,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  liveRegion: true,
                  child: Row(
                    spacing: 10,
                    children: [
                      if (phase == TunnelPhase.connected)
                        const ShieldCheckLinearIcon()
                      else
                        const PowerLinearIcon(),
                      Expanded(
                        child: Text(
                          status,
                          style: theme.typography.display.sm.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_tunnel.exit case final exit?) Text(exit),
                if (selection != null)
                  FButton(
                    variant: FButtonVariant.outline,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    suffix: const AltArrowRightLinearIcon(),
                    onPress: withFeedback(
                      _tunnel.idle && !_profileSaving.value ? _relay : null,
                    ),
                    child: Flexible(
                      child: Text(
                        selection.relay ?? text.selectRelay,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                FButton(
                  onPress: withFeedback(
                    _loading ||
                            phase == TunnelPhase.disconnecting ||
                            (phase == TunnelPhase.disconnected && !canConnect)
                        ? null
                        : _toggle,
                  ),
                  child: Text(button),
                ),
                if (error != null) _InlineError(error),
              ],
            ),
          ),
        ),
        FTileGroup(
          children: [
            FTile(
              prefix: const LayersMinimalisticLinearIcon(),
              title: Text(text.clashConfiguration),
              subtitle: Text(
                selection == null
                    ? text.noClashProfile
                    : _profileName(text, selection.profile),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              suffix: const AltArrowRightLinearIcon(),
              onPress: withFeedback(_loading ? null : _clash),
            ),
            FTile(
              prefix: const CloudPlusLinearIcon(),
              title: const Text('Cloudflare WARP'),
              subtitle: Text(
                warp.attempts.isEmpty
                    ? text.noWarpProfile
                    : active == null
                    ? target
                    : '$target · $active',
              ),
              suffix: const AltArrowRightLinearIcon(),
              onPress: withFeedback(
                _loading
                    ? null
                    : () => openPage<void>(context, _WarpPage(this)),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
