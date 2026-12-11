import 'dart:convert';

import 'package:dualwarp/profiles.dart';
import 'package:dualwarp/tunnel.dart';
import 'package:dualwarp/warp.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final profile = ClashProfile.parse('First', '''
proxies:
  - name: Example
    type: socks5
    server: 192.0.2.1
    port: 1080
''');

  test(
    'legacy profile migrates and relay selections stay with each profile',
    () {
      final library = ProfileLibrary.fromJson({
        ...profile.toJson(),
        'relay': 'Example',
      });
      final second = ClashProfile.parse('Second', profile.source);
      final edited = library.add(second);
      expect(edited.profiles, hasLength(2));
      expect(edited.selected?.profile.name, 'Second');
      final reloaded = ProfileLibrary.fromJson(
        jsonDecode(jsonEncode(edited.toJson())) as Map<String, dynamic>,
      ).select('original');
      expect(reloaded.selected?.profile.name, 'First');
      expect(reloaded.selected?.relay, 'Example');
    },
  );

  test(
    'automatic connection tries distinct transports until verified',
    () async {
      const preferences = WarpPreferences(
        profiles: {'warp-masque': '{}', 'warp-wireguard': '[Interface]'},
      );
      final messages = <String>[];
      var state = 'disconnected';
      var starts = 0;
      final binary =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      binary.setMockMethodCallHandler(vpnChannel, (call) async {
        switch (call.method) {
          case 'start':
            starts++;
            final warp = (call.arguments as Map)['warp'] as String;
            messages.add(
              warp.startsWith('{')
                  ? jsonDecode(warp)['network'] as String
                  : 'wireguard',
            );
            state = 'connecting';
          case 'status':
            if (state == 'connecting') {
              state = starts == 3 ? 'connected' : 'failed';
              return {'status': 'connecting'};
            }
            if (state == 'failed') {
              return {
                'status': 'disconnected',
                'error': 'Relay did not connect.',
              };
            }
            if (state == 'connected') {
              return {'status': state, 'exit': 'CN · 192.0.2.10'};
            }
            return {'status': state};
          case 'stop':
            messages.add('stop');
            state = 'disconnected';
        }
        return null;
      });
      addTearDown(() => binary.setMockMethodCallHandler(vpnChannel, null));

      final tunnel = TunnelController(
        interval: const Duration(milliseconds: 1),
      );
      addTearDown(tunnel.dispose);
      await tunnel.connect(
        selection: SavedClashProfile('first', profile, 'Example'),
        attempts: preferences.attempts,
        ipv6Enabled: true,
        languageTag: 'en',
      );
      expect(messages, ['quic', 'stop', 'h2', 'stop', 'wireguard']);
      expect(tunnel.phase, TunnelPhase.connected);
      expect(tunnel.activeTransport, WarpTransport.wireGuard);
      expect(tunnel.exit, 'CN · 192.0.2.10');
    },
  );
}
