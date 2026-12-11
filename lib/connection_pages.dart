part of 'main.dart';

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 10,
    children: [
      Text(
        title,
        style: context.theme.typography.display.sm.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      ...children,
    ],
  );
}

class _Action extends StatelessWidget {
  const _Action({required this.label, required this.icon, this.onPress});
  final String label;
  final Widget icon;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) => FButton(
    variant: FButtonVariant.outline,
    mainAxisSize: MainAxisSize.min,
    prefix: icon,
    onPress: withFeedback(onPress),
    child: Text(label),
  );
}

class _DialogContent extends StatelessWidget {
  const _DialogContent({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(20),
    child: _Section(title: title, children: children),
  );
}

class _UrlDialog extends StatefulWidget {
  const _UrlDialog(this.animation);
  final Animation<double> animation;
  @override
  State<_UrlDialog> createState() => _UrlDialogState();
}

class _UrlDialogState extends State<_UrlDialog> {
  String _url = '';

  @override
  Widget build(BuildContext context) {
    final text = AppLocalizations.of(context);
    return FDialog(
      animation: widget.animation,
      builder: (context, _) => _DialogContent(
        title: text.importClashUrl,
        children: [
          FTextField(
            control: FTextFieldControl.managed(
              onChange: (value) => setState(() => _url = value.text.trim()),
            ),
            autofocus: true,
            hint: 'https://',
            keyboardType: TextInputType.url,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            onSubmit: (_) {
              if (_url.isNotEmpty) Navigator.pop(context, _url);
            },
          ),
          FButton(
            onPress: withFeedback(
              _url.isEmpty ? null : () => Navigator.pop(context, _url),
            ),
            child: Text(text.importAction),
          ),
          FButton(
            variant: FButtonVariant.outline,
            onPress: withFeedback(() => Navigator.pop(context)),
            child: Text(text.cancel),
          ),
        ],
      ),
    );
  }
}

class _MasqueEndpointDialog extends StatefulWidget {
  const _MasqueEndpointDialog(this.animation, this.initial);
  final Animation<double> animation;
  final String initial;

  @override
  State<_MasqueEndpointDialog> createState() => _MasqueEndpointDialogState();
}

class _MasqueEndpointDialogState extends State<_MasqueEndpointDialog> {
  late String _value = widget.initial;
  String? _error;

  void _save() {
    try {
      if (_value.isNotEmpty) parseMasqueEndpoint(_value);
      Navigator.pop(context, _value);
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = AppLocalizations.of(context);
    return FDialog(
      animation: widget.animation,
      builder: (context, _) => _DialogContent(
        title: text.masqueEndpoint,
        children: [
          Text(text.useProfileEndpoint),
          FTextField(
            control: FTextFieldControl.managed(
              initial: TextEditingValue(text: widget.initial),
              onChange: (value) => setState(() {
                _value = value.text.trim();
                _error = null;
              }),
            ),
            hint: text.ipPortHint,
            autofocus: true,
            error: _error == null ? null : Text(localizeError(text, _error!)),
            keyboardType: TextInputType.url,
            autocorrect: false,
            enableSuggestions: false,
            onSubmit: (_) => _save(),
          ),
          FButton(onPress: withFeedback(_save), child: Text(text.save)),
          FButton(
            variant: FButtonVariant.outline,
            onPress: withFeedback(() => Navigator.pop(context)),
            child: Text(text.cancel),
          ),
        ],
      ),
    );
  }
}

class _RelayPicker extends StatefulWidget {
  const _RelayPicker(this.profile, this.selected, this.latencies);

  final ClashProfile profile;
  final String? selected;
  final Map<String, int> latencies;

  @override
  State<_RelayPicker> createState() => _RelayPickerState();
}

class _RelayPickerState extends State<_RelayPicker> {
  static const _vpn = MethodChannel('cc.wuersan008.dualwarp/vpn');
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  String _query = '';
  String? _testError;
  Set<String> _testing = {};
  Timer? _progressTimer;
  bool _reading = false;
  bool _cancelling = false;

  bool get _running => _testing.isNotEmpty;

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    _progressTimer?.cancel();
    if (_running) unawaited(_cancelNative());
    super.dispose();
  }

  Future<void> _test(List<String> relays) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _testError = null;
      _testing = relays.toSet();
      for (final relay in _testing) {
        widget.latencies.remove(relay);
      }
    });
    try {
      await _vpn.invokeMethod<void>('relayTestStart', {
        'clash': widget.profile.source,
        'names': jsonEncode(relays),
      });
      if (!mounted) return;
      _progressTimer = Timer.periodic(
        const Duration(milliseconds: 350),
        (_) => unawaited(_readProgress()),
      );
      await _readProgress();
    } on PlatformException catch (error) {
      _finish(error.message ?? 'Could not start the connectivity test.');
    } on MissingPluginException {
      _finish('Connectivity testing is unavailable on this device.');
    }
  }

  Future<void> _readProgress() async {
    if (_reading || !_running) return;
    _reading = true;
    try {
      final result = await _vpn.invokeMethod<String>('relayTestSnapshot');
      if (!mounted) return;
      if (result == null) {
        _finish(null);
        return;
      }
      final snapshot = jsonDecode(result) as Map<String, dynamic>;
      final latencies = (snapshot['results'] as Map).cast<String, int>();
      setState(() => widget.latencies.addAll(latencies));
      if (snapshot['finished'] == true) {
        _finish(snapshot['error'] as String?);
      }
    } on PlatformException catch (error) {
      await _cancelNative();
      _finish(error.message ?? 'Could not read the connectivity test results.');
    } finally {
      _reading = false;
    }
  }

  Future<void> _cancel() async {
    setState(() => _cancelling = true);
    await _cancelNative();
  }

  Future<void> _cancelNative() async {
    try {
      await _vpn.invokeMethod<void>('relayTestCancel');
    } on PlatformException catch (error) {
      _finish(error.message ?? 'Could not stop the connectivity test.');
    } on MissingPluginException {
      _finish('Connectivity testing is unavailable on this device.');
    }
  }

  void _finish(String? error) {
    _progressTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _testing = {};
      _cancelling = false;
      _testError = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = AppLocalizations.of(context);
    final theme = context.theme;
    final relays = widget.profile.relays
        .where((name) => name.toLowerCase().contains(_query))
        .toList();
    final checked = _testing.where(widget.latencies.containsKey).length;
    return FScaffold(
      header: FHeader.nested(
        title: Text(text.selectRelay),
        prefixes: [
          FHeaderAction.back(
            onPress: withFeedback(() => Navigator.pop(context)),
          ),
        ],
        suffixes: [
          FHeaderAction(
            icon: _running
                ? const StopCircleLinearIcon()
                : const RefreshLinearIcon(),
            semanticsLabel: _running
                ? text.cancelTest
                : _query.isEmpty
                ? text.testAllRelays
                : text.testShownRelays,
            onPress: withFeedback(
              _running
                  ? (_cancelling ? null : _cancel)
                  : (relays.isEmpty ? null : () => _test(relays)),
            ),
          ),
        ],
      ),
      child: Column(
        spacing: 12,
        children: [
          ListenableBuilder(
            listenable: _searchFocus,
            child: FTextField(
              focusNode: _searchFocus,
              control: FTextFieldControl.managed(
                controller: _search,
                onChange: (value) =>
                    setState(() => _query = value.text.toLowerCase().trim()),
              ),
              hint: text.searchRelays,
              textInputAction: TextInputAction.search,
              onSubmit: (_) => _searchFocus.unfocus(),
              clearable: (value) => value.text.isNotEmpty,
              clearIconBuilder: (context, style, clear) =>
                  FTextField.defaultClearIconBuilder(context, style, () {
                    tapFeedback();
                    clear();
                  }),
            ),
            builder: (context, field) => Row(
              spacing: 8,
              children: [
                Expanded(child: field!),
                if (_searchFocus.hasFocus)
                  FButton(
                    variant: FButtonVariant.ghost,
                    mainAxisSize: MainAxisSize.min,
                    onPress: withFeedback(() {
                      _search.clear();
                      _searchFocus.unfocus();
                    }),
                    child: Text(text.cancel),
                  ),
              ],
            ),
          ),
          if (_running)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(text.checkedRelays(checked, _testing.length)),
            ),
          if (_testError case final error?)
            Semantics(
              liveRegion: true,
              child: Text(
                localizeError(text, error),
                style: TextStyle(color: theme.colors.error),
              ),
            ),
          Expanded(
            child: ListView.separated(
              padding: EdgeInsets.zero,
              itemCount: relays.length,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: (context, index) {
                final relay = relays[index];
                final delay = widget.latencies[relay];
                final label = switch (delay) {
                  0 => text.noResponse,
                  final int ms => text.latency(ms),
                  null when _testing.contains(relay) => text.testing,
                  _ => null,
                };
                final selected = relay == widget.selected;
                return FButton(
                  variant: FButtonVariant.outline,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  suffix: label == null && !selected
                      ? null
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 6,
                          children: [
                            if (label != null)
                              Text(
                                label,
                                style: theme.typography.body.xs.copyWith(
                                  color: delay == 0
                                      ? theme.colors.error
                                      : theme.colors.mutedForeground,
                                ),
                              ),
                            if (selected) const CheckLinearIcon(),
                          ],
                        ),
                  onPress: withFeedback(() => Navigator.pop(context, relay)),
                  child: Flexible(
                    child: Text(
                      relay,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Scanner extends StatefulWidget {
  const _Scanner();

  @override
  State<_Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<_Scanner> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  bool _found = false;

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = AppLocalizations.of(context);
    return FScaffold(
      header: FHeader.nested(
        title: Text(text.scanClashQr),
        prefixes: [
          FHeaderAction.back(
            onPress: withFeedback(() => Navigator.pop(context)),
          ),
        ],
      ),
      child: MobileScanner(
        controller: _controller,
        onDetect: (capture) {
          if (_found || !mounted) return;
          for (final barcode in capture.barcodes) {
            final value = barcode.rawValue;
            if (value == null || value.isEmpty) continue;
            _found = true;
            Navigator.pop(context, value);
            break;
          }
        },
        errorBuilder: (context, error) => Center(child: Text(text.cameraError)),
      ),
    );
  }
}

String _message(Object problem) => switch (problem) {
  FormatException(:final message) => message,
  PlatformException(:final message) =>
    message ?? 'The system could not complete this action.',
  MissingPluginException() => 'VPN services are unavailable on this device.',
  TimeoutException() => 'The request timed out.',
  _ => 'Could not complete the request.',
};

String _profileName(AppLocalizations text, ClashProfile profile) =>
    profile.name == 'QR configuration' ? text.qrConfiguration : profile.name;

class _InlineError extends StatelessWidget {
  const _InlineError(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      localizeError(AppLocalizations.of(context), message),
      style: TextStyle(color: context.theme.colors.error),
    ),
  );
}

class _ClashPage extends StatefulWidget {
  const _ClashPage(this.home);

  final _HomeState home;

  @override
  State<_ClashPage> createState() => _ClashPageState();
}

class _ClashPageState extends State<_ClashPage> {
  bool _busy = false;
  bool _editing = false;
  String? _error;

  _HomeState get _home => widget.home;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy || !_home._tunnel.idle) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (problem) {
      _error = _message(problem);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importFile() => _run(() async {
    final profile = await ClashProfile.pickFile();
    if (profile != null) {
      await _home._saveProfiles(_home._profiles.value.add(profile));
    }
  });

  Future<void> _importUrl() => _run(() async {
    final url = await showFDialog<String>(
      context: context,
      useSafeArea: true,
      builder: (_, _, animation) => _UrlDialog(animation),
    );
    if (url == null || !mounted) return;
    final profile = await ClashProfile.fromUrl(url);
    await _home._saveProfiles(_home._profiles.value.add(profile));
  });

  Future<void> _importQr() => _run(() async {
    final value = await openPage<String>(context, const _Scanner());
    if (value == null || !mounted) return;
    final profile = await ClashProfile.fromQr(value);
    await _home._saveProfiles(_home._profiles.value.add(profile));
  });

  Future<void> _remove(SavedClashProfile selected) => _run(() async {
    final confirmed = await showFDialog<bool>(
      context: context,
      useSafeArea: true,
      builder: (context, _, animation) => FDialog(
        animation: animation,
        builder: (context, _) {
          final text = AppLocalizations.of(context);
          return _DialogContent(
            title: text.removeConfig,
            children: [
              Text(
                text.deleteConfigMessage(_profileName(text, selected.profile)),
              ),
              FButton(
                variant: FButtonVariant.destructive,
                onPress: withFeedback(() => Navigator.pop(context, true)),
                child: Text(text.remove),
              ),
              FButton(
                variant: FButtonVariant.outline,
                onPress: withFeedback(() => Navigator.pop(context)),
                child: Text(text.cancel),
              ),
            ],
          );
        },
      ),
    );
    if (confirmed == true) {
      await _home._saveProfiles(_home._profiles.value.remove(selected.id));
    }
  });

  @override
  Widget build(BuildContext context) {
    final text = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        _home._profiles,
        _home._profileSaving,
        _home._tunnel,
      ]),
      builder: (context, _) {
        final library = _home._profiles.value;
        final editable =
            !_busy && !_home._profileSaving.value && _home._tunnel.idle;
        return DetailPage(
          title: text.clashConfiguration,
          actions: [
            FHeaderAction(
              icon: _editing ? const CheckLinearIcon() : const PenLinearIcon(),
              semanticsLabel: _editing ? text.done : text.edit,
              onPress: withFeedback(
                editable && (library.profiles.isNotEmpty || _editing)
                    ? () => setState(() => _editing = !_editing)
                    : null,
              ),
            ),
          ],
          children: [
            _Section(
              title: text.clashProfiles,
              children: [
                if (library.profiles.isEmpty)
                  Text(text.profileEmpty)
                else
                  FTileGroup(
                    children: [
                      for (final entry in library.profiles)
                        FTile(
                          key: ValueKey(entry.id),
                          prefix: _ProfileRowActions(
                            editing: _editing,
                            removeLabel: text.removeNamedProfile(
                              _profileName(text, entry.profile),
                            ),
                            onRemove: editable ? () => _remove(entry) : null,
                          ),
                          title: Text(_profileName(text, entry.profile)),
                          selected: entry.id == library.selectedId,
                          suffix: entry.id == library.selectedId
                              ? const CheckLinearIcon()
                              : null,
                          onPress: withFeedback(
                            editable && !_editing
                                ? () => _run(
                                    () => _home._saveProfiles(
                                      library.select(entry.id),
                                    ),
                                  )
                                : null,
                          ),
                        ),
                    ],
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _Action(
                      label: text.file,
                      icon: const FileTextLinearIcon(),
                      onPress: editable && !_editing ? _importFile : null,
                    ),
                    _Action(
                      label: text.url,
                      icon: const LinkLinearIcon(),
                      onPress: editable && !_editing ? _importUrl : null,
                    ),
                    _Action(
                      label: text.qrCode,
                      icon: const QrCodeLinearIcon(),
                      onPress: editable && !_editing ? _importQr : null,
                    ),
                  ],
                ),
              ],
            ),
            if (!_home._tunnel.idle) ...[
              const SizedBox(height: 12),
              Text(text.configurationLocked),
            ],
            if (_error case final error?) ...[
              const SizedBox(height: 12),
              _InlineError(error),
            ],
          ],
        );
      },
    );
  }
}

class _ProfileRowActions extends StatelessWidget {
  const _ProfileRowActions({
    required this.editing,
    required this.removeLabel,
    required this.onRemove,
  });

  final bool editing;
  final String removeLabel;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 36,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(end: editing ? 1 : 0),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          builder: (_, fraction, child) => ClipRect(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              widthFactor: fraction,
              child: child,
            ),
          ),
          child: IgnorePointer(
            ignoring: !editing,
            child: ExcludeSemantics(
              excluding: !editing,
              child: SizedBox(
                width: 40,
                height: 36,
                child: FButton.icon(
                  size: FButtonSizeVariant.xs,
                  variant: FButtonVariant.ghost,
                  onPress: withFeedback(onRemove),
                  child: Semantics(
                    label: removeLabel,
                    child: MinusCircleLinearIcon(
                      size: 20,
                      color: context.theme.colors.error,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const FileTextLinearIcon(),
      ],
    ),
  );
}

class _WarpPage extends StatefulWidget {
  const _WarpPage(this.home);

  final _HomeState home;

  @override
  State<_WarpPage> createState() => _WarpPageState();
}

class _WarpPageState extends State<_WarpPage> {
  bool _busy = false;
  String? _error;
  Map<WarpTransport, Object> _registrationFailures = const {};

  _HomeState get _home => widget.home;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy || !_home._tunnel.idle) return;
    setState(() {
      _busy = true;
      _error = null;
      _registrationFailures = const {};
    });
    try {
      await action();
      final preferences = await WarpPreferences.load();
      if (_home.mounted) _home._warp.value = preferences;
    } catch (problem) {
      _error = _message(problem);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _select(WarpTransport? transport) => _run(() async {
    if (transport == null) {
      await warpStorage.delete(key: warpTransportKey);
    } else {
      await warpStorage.write(key: warpTransportKey, value: transport.name);
    }
  });

  Future<void> _endpoint(WarpTransport transport) => _run(() async {
    final endpoint = await showFDialog<String>(
      context: context,
      useSafeArea: true,
      builder: (_, _, animation) => _MasqueEndpointDialog(
        animation,
        _home._warp.value.endpoints[transport] ?? '',
      ),
    );
    if (endpoint == null) return;
    if (endpoint.isEmpty) {
      await warpStorage.delete(key: transport.endpointStorageKey);
    } else {
      await warpStorage.write(
        key: transport.endpointStorageKey,
        value: endpoint,
      );
    }
  });

  Future<void> _import(WarpTransport transport) => _run(() async {
    final profile = await pickWarpProfile(transport);
    if (profile != null) {
      await warpStorage.write(key: transport.storageKey, value: profile);
    }
  });

  String _registrationName(WarpTransport transport) =>
      transport.network == null ? transport.label : 'MASQUE';

  Future<void> _register(List<WarpTransport> transports) => _run(() async {
    final approved = await showFDialog<bool>(
      context: context,
      useSafeArea: true,
      builder: (context, _, animation) => FDialog(
        animation: animation,
        builder: (context, _) {
          final text = AppLocalizations.of(context);
          return _DialogContent(
            title: text.registerCloudflare,
            children: [
              Text(
                text.registrationNotice(
                  transports.map(_registrationName).join(' + '),
                ),
              ),
              FButton(
                onPress: withFeedback(() => Navigator.pop(context, true)),
                child: Text(text.acceptRegister),
              ),
              FButton(
                variant: FButtonVariant.outline,
                onPress: withFeedback(() => Navigator.pop(context)),
                child: Text(text.cancel),
              ),
            ],
          );
        },
      ),
    );
    if (approved == true) {
      _registrationFailures = await registerWarpProfiles(transports);
    }
  });

  @override
  Widget build(BuildContext context) {
    final text = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([_home._warp, _home._tunnel]),
      builder: (context, _) {
        final warp = _home._warp.value;
        final editable = !_busy && _home._tunnel.idle;
        final missing = warp.missingRegistrationProfiles;
        return DetailPage(
          title: 'Cloudflare WARP',
          children: [
            FButton(
              prefix: const CloudPlusLinearIcon(),
              onPress: withFeedback(
                editable && missing.isNotEmpty
                    ? () => _register(missing)
                    : null,
              ),
              child: Text(text.registerAll),
            ),
            for (final MapEntry(key: transport, value: problem)
                in _registrationFailures.entries)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    text.registrationError(
                      _registrationName(transport),
                      localizeError(text, _message(problem)),
                    ),
                    style: TextStyle(color: context.theme.colors.error),
                  ),
                ),
              ),
            const SizedBox(height: 20),
            _Section(
              title: text.warpMode,
              children: [
                FTileGroup(
                  children: [
                    for (final mode in <WarpTransport?>[
                      null,
                      ...WarpPreferences.automaticOrder,
                    ])
                      FTile(
                        title: Text(mode?.label ?? text.automatic),
                        selected: mode == warp.transport,
                        suffix: mode == warp.transport
                            ? const CheckLinearIcon()
                            : null,
                        onPress: withFeedback(
                          editable ? () => _select(mode) : null,
                        ),
                      ),
                  ],
                ),
                if (warp.transport == null)
                  Text(
                    text.autoDescription,
                    style: context.theme.typography.body.sm,
                  ),
              ],
            ),
            const SizedBox(height: 20),
            _profileSection(text, WarpTransport.masqueQuic, warp, editable),
            const SizedBox(height: 16),
            FTileGroup(
              children: [
                for (final mode in [
                  WarpTransport.masqueQuic,
                  WarpTransport.masque,
                ])
                  FTile(
                    title: Text(
                      mode == WarpTransport.masqueQuic
                          ? text.http3Endpoint
                          : text.http2Endpoint,
                    ),
                    subtitle: Text(
                      warp.endpoints[mode] ?? text.profileEndpoint,
                    ),
                    suffix: const AltArrowRightLinearIcon(),
                    onPress: withFeedback(
                      editable ? () => _endpoint(mode) : null,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            _profileSection(text, WarpTransport.wireGuard, warp, editable),
            if (!_home._tunnel.idle) ...[
              const SizedBox(height: 12),
              Text(text.configurationLocked),
            ],
            if (_error case final error?) ...[
              const SizedBox(height: 12),
              _InlineError(error),
            ],
          ],
        );
      },
    );
  }

  Widget _profileSection(
    AppLocalizations text,
    WarpTransport transport,
    WarpPreferences warp,
    bool editable,
  ) => _Section(
    title: transport.network == null
        ? text.wireGuardProfile
        : text.masqueProfile,
    children: [
      Text(
        warp.profiles.containsKey(transport.storageKey)
            ? text.warpProfileReady
            : text.warpProfileMissing,
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _Action(
            label: text.register,
            icon: const CloudPlusLinearIcon(),
            onPress: editable ? () => _register([transport]) : null,
          ),
          _Action(
            label: text.importProfile,
            icon: const FileLockLinearIcon(),
            onPress: editable ? () => _import(transport) : null,
          ),
        ],
      ),
    ],
  );
}
