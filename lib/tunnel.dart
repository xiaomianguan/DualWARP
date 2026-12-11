import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'profiles.dart';
import 'warp.dart';

const vpnChannel = MethodChannel('cc.wuersan008.dualwarp/vpn');

enum TunnelPhase { disconnected, connecting, connected, disconnecting }

class TunnelController extends ChangeNotifier {
  TunnelController({
    this.channel = vpnChannel,
    this.interval = const Duration(milliseconds: 400),
    this.attemptTimeout = const Duration(seconds: 27),
  });

  final MethodChannel channel;
  final Duration interval;
  final Duration attemptTimeout;
  TunnelPhase phase = TunnelPhase.disconnected;
  String? exit;
  String? error;
  WarpTransport? activeTransport;
  bool _working = false;
  bool _cancelled = false;
  bool _disposed = false;
  bool _polling = false;
  String? _lastNativeError;

  bool get idle => phase == TunnelPhase.disconnected && !_working;

  void _report(TunnelPhase next, {String? exit, String? error}) {
    if (_disposed) return;
    if (phase == next && this.exit == exit && this.error == error) return;
    phase = next;
    this.exit = exit;
    this.error = error;
    if (next == TunnelPhase.disconnected) activeTransport = null;
    notifyListeners();
  }

  Future<Map<String, String>> _status() async =>
      await channel.invokeMapMethod<String, String>('status') ?? {};

  Future<void> refresh() async {
    if (_working || _polling || _disposed) return;
    _polling = true;
    try {
      final state = await _status();
      if (_working || _disposed) return;
      final next = TunnelPhase.values
          .where((phase) => phase.name == state['status'])
          .firstOrNull;
      if (next == null) return;
      final nativeError = state['error'];
      final message = nativeError == _lastNativeError ? error : nativeError;
      _lastNativeError = nativeError;
      _report(next, exit: state['exit'], error: message);
    } on PlatformException {
      // The next command can provide a user-visible error.
    } on MissingPluginException {
      // Platform previews can still display the UI and import profiles.
    } finally {
      _polling = false;
    }
  }

  Future<void> connect({
    required SavedClashProfile selection,
    required List<WarpAttempt> attempts,
    required bool ipv6Enabled,
    required String languageTag,
    bool showVpnNotification = true,
  }) async {
    final relay = selection.relay;
    if (!idle || relay == null || attempts.isEmpty) return;
    _working = true;
    _cancelled = false;
    _report(TunnelPhase.connecting);
    String? failure;
    var mayBeRunning = false;
    try {
      for (final attempt in attempts) {
        if (_cancelled || _disposed) break;
        try {
          final profile = attempt.transport.applyTo(
            attempt.profile,
            endpointOverride: attempt.endpoint,
          );
          await channel.invokeMethod<void>('start', {
            'clash': selection.profile.source,
            'relay': relay,
            'warp': profile,
            'ipv6Enabled': ipv6Enabled,
            'languageTag': languageTag,
            'showVpnNotification': showVpnNotification,
          });
          mayBeRunning = true;
          final result = await _waitForExit();
          if (result != null && !_cancelled && !_disposed) {
            activeTransport = attempt.transport;
            _report(TunnelPhase.connected, exit: result);
            return;
          }
        } on PlatformException catch (problem) {
          failure =
              problem.message ?? 'The system could not complete this action.';
          if (problem.code == 'permission' || problem.code == 'simulator') {
            break;
          }
        } on FormatException catch (problem) {
          failure = problem.message;
        } on TimeoutException {
          failure = 'The request timed out.';
        }
        if (mayBeRunning) {
          await _stopAndWait();
          mayBeRunning = false;
        }
      }
    } on MissingPluginException {
      failure = 'VPN services are unavailable on this device.';
    } on PlatformException catch (problem) {
      failure = problem.message ?? 'The system could not complete this action.';
    } on TimeoutException {
      failure = 'The request timed out.';
    } finally {
      _working = false;
      if (phase != TunnelPhase.connected) {
        final message = _cancelled
            ? null
            : failure ?? 'Could not verify the WARP exit.';
        _report(TunnelPhase.disconnected, error: message);
        if (mayBeRunning) unawaited(refresh());
      }
    }
  }

  Future<String?> _waitForExit() async {
    final clock = Stopwatch()..start();
    var started = false;
    while (!_cancelled && !_disposed && clock.elapsed < attemptTimeout) {
      final state = await _status();
      final phase = state['status'];
      if (state['exit'] case final String exit when phase == 'connected') {
        return exit;
      }
      if (phase == 'connecting' ||
          phase == 'connected' ||
          phase == 'disconnecting') {
        started = true;
      }
      if (phase == 'disconnected' &&
          (started || clock.elapsed > const Duration(seconds: 2))) {
        _lastNativeError = state['error'];
        throw PlatformException(
          code: 'connection',
          message: state['error'] ?? 'Could not verify the WARP exit.',
        );
      }
      await Future<void>.delayed(interval);
    }
    if (_cancelled || _disposed) return null;
    throw TimeoutException('WARP verification');
  }

  Future<void> _stopAndWait() async {
    await channel.invokeMethod<void>('stop');
    final clock = Stopwatch()..start();
    while (clock.elapsed < const Duration(seconds: 10)) {
      final state = await _status();
      if (state['status'] == 'disconnected') {
        _lastNativeError = state['error'];
        return;
      }
      await Future<void>.delayed(interval);
    }
    throw TimeoutException('VPN shutdown');
  }

  Future<void> disconnect() async {
    if (phase == TunnelPhase.disconnecting || idle) return;
    if (_working) {
      _cancelled = true;
      _report(TunnelPhase.disconnecting);
      return;
    }
    _working = true;
    _report(TunnelPhase.disconnecting);
    String? failure;
    try {
      await _stopAndWait();
    } on PlatformException catch (problem) {
      failure = problem.message ?? 'The system could not complete this action.';
    } on TimeoutException {
      failure = 'The request timed out.';
    } finally {
      _working = false;
      _report(TunnelPhase.disconnected, error: failure);
      if (failure != null) unawaited(refresh());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
