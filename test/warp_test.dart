import 'dart:convert';

import 'package:dualwarp/warp.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'batch registration keeps successful profiles and retries missing ones',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final initial = await WarpPreferences.load();
      expect(initial.missingRegistrationProfiles, [
        WarpTransport.masqueQuic,
        WarpTransport.wireGuard,
      ]);

      final attempted = <WarpTransport>[];
      final failures = await registerWarpProfiles(
        initial.missingRegistrationProfiles,
        register: (transport) async {
          attempted.add(transport);
          if (transport == WarpTransport.masqueQuic) {
            throw const FormatException('Test failure');
          }
          return 'wireguard fixture';
        },
      );
      expect(attempted, initial.missingRegistrationProfiles);
      expect(failures.keys, [WarpTransport.masqueQuic]);
      final partial = await WarpPreferences.load();
      expect(partial.profiles['warp-wireguard'], 'wireguard fixture');
      expect(partial.missingRegistrationProfiles, [WarpTransport.masqueQuic]);

      await registerWarpProfiles(
        partial.missingRegistrationProfiles,
        register: (_) async => 'masque fixture',
      );
      final complete = await WarpPreferences.load();
      expect(complete.missingRegistrationProfiles, isEmpty);
      expect(complete.profiles['warp-wireguard'], 'wireguard fixture');
    },
  );

  test('MASQUE endpoint preserves an explicit default HTTPS port', () {
    final (address, port) = parseMasqueEndpoint('162.159.198.1:443');
    expect(address.address, '162.159.198.1');
    expect(port, 443);
  });

  test('overriding HTTP/3 supports IPv6 and keeps HTTP/2 settings', () {
    const profile =
        '{"endpoint_v4":"162.159.198.1","endpoint_h2_v4":"162.159.198.2"}';
    final data = jsonDecode(
      WarpTransport.masqueQuic.applyTo(
        profile,
        endpointOverride: '[2606:4700:103::1]:8443',
      ),
    ) as Map<String, dynamic>;
    expect(data['network'], 'quic');
    expect(data['endpoint_v6'], '2606:4700:103::1');
    expect(data['endpoint_v4'], isNull);
    expect(data['endpoint_h2_v4'], '162.159.198.2');
    expect(data['port'], 8443);
  });
}
