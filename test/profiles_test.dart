import 'dart:io';

import 'package:dualwarp/profiles.dart';
import 'package:flutter_test/flutter_test.dart';

const _clash = '''
proxies:
  - name: Tokyo
    type: socks5
    server: 192.0.2.10
    port: 1080
    udp: true
rules:
  - MATCH,DIRECT
''';

void main() {
  test(
    'a Clash install QR imports the URL and retains the relay definitions',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.write(_clash);
        await request.response.close();
      });
      final url = 'http://127.0.0.1:${server.port}/profile.yaml?token=test';
      final link = Uri(
        scheme: 'clashmeta',
        host: 'install-config',
        queryParameters: {'url': url},
      );
      final profile = await ClashProfile.fromQr(link.toString());
      expect(profile.relays, ['Tokyo']);
      expect(profile.source, isNot(contains('MATCH,DIRECT')));
      expect(profile.name, '127.0.0.1');
    },
  );

  test('a QR containing Clash YAML can be imported without a URL', () async {
    final profile = await ClashProfile.fromQr(_clash);
    expect(profile.relays, ['Tokyo']);
  });
}
