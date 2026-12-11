import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const warpStorage = FlutterSecureStorage();
const warpTransportKey = 'warp-transport';
const _vpn = MethodChannel('cc.wuersan008.dualwarp/vpn');

enum WarpTransport {
  wireGuard('WireGuard', 'warp-wireguard', null),
  masque('MASQUE (HTTP/2)', 'warp-masque', 'h2'),
  masqueQuic('MASQUE (HTTP/3)', 'warp-masque', 'quic');

  const WarpTransport(this.label, this.storageKey, this.network);

  final String label;
  final String storageKey;
  final String? network;

  String get endpointStorageKey => 'warp-endpoint-$name';

  String applyTo(String profile, {String? endpointOverride}) {
    final network = this.network;
    if (network == null) return profile;
    final data = jsonDecode(profile) as Map<String, dynamic>;
    data['network'] = network;
    if (endpointOverride != null) {
      final (address, port) = parseMasqueEndpoint(endpointOverride);
      final v4 = network == 'h2' ? 'endpoint_h2_v4' : 'endpoint_v4';
      final v6 = network == 'h2' ? 'endpoint_h2_v6' : 'endpoint_v6';
      data.remove(v4);
      data.remove(v6);
      data[address.type == InternetAddressType.IPv4 ? v4 : v6] =
          address.address;
      data['port'] = port;
    }
    return jsonEncode(data);
  }
}

(InternetAddress, int) parseMasqueEndpoint(String input) {
  final uri = Uri.tryParse('masque://$input');
  final address = uri == null ? null : InternetAddress.tryParse(uri.host);
  if (uri == null ||
      address == null ||
      !uri.hasPort ||
      uri.port < 1 ||
      uri.port > 65535 ||
      uri.userInfo.isNotEmpty ||
      uri.path.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    throw const FormatException(
      'Enter an IP address and port, such as 162.159.198.1:443.',
    );
  }
  return (address, uri.port);
}

Future<String?> pickWarpProfile(WarpTransport transport) async {
  final file = await openFile();
  if (file == null) return null;
  if (await file.length() > 64 * 1024) {
    throw const FormatException('Choose a WARP profile smaller than 64 KB.');
  }
  final source = await file.readAsString();
  if (transport.network != null) {
    return _vpn.invokeMethod<String>('normalizeMasque', {'profile': source});
  }
  validateWarpProfile(source);
  return source;
}

void validateWarpProfile(String source) {
  final sections = <String, Map<String, String>>{};
  Map<String, String>? section;
  for (final line in const LineSplitter().convert(source)) {
    final value = line.split('#').first.trim();
    if (value.isEmpty || value.startsWith(';')) continue;
    if (value.startsWith('[') && value.endsWith(']')) {
      final name = value.substring(1, value.length - 1).toLowerCase();
      if (sections.containsKey(name)) {
        throw const FormatException(
          'Use a WireGuard profile with one WARP peer.',
        );
      }
      section = sections[name] = {};
    } else {
      final equals = value.indexOf('=');
      if (section == null || equals < 1) {
        throw const FormatException('Choose a WARP WireGuard .conf file.');
      }
      final key = value.substring(0, equals).trim().toLowerCase();
      section[key] = value.substring(equals + 1).trim();
    }
  }
  bool validKey(String? key) {
    try {
      return key != null && base64Decode(key).length == 32;
    } on FormatException {
      return false;
    }
  }

  final local = sections['interface'];
  final peer = sections['peer'];
  if (sections.length != 2 ||
      local == null ||
      peer == null ||
      !validKey(local['privatekey']) ||
      !validKey(peer['publickey']) ||
      (peer.containsKey('presharedkey') && !validKey(peer['presharedkey'])) ||
      local['address']?.isNotEmpty != true ||
      peer['endpoint']?.isNotEmpty != true) {
    throw const FormatException(
      'The WireGuard profile needs an address, endpoint, and valid keys.',
    );
  }
}

Future<String> registerWarp(WarpTransport transport) async {
  if (transport.network != null) {
    final profile = await _vpn.invokeMethod<String>('registerMasque');
    if (profile == null) {
      throw const FormatException(
        'Cloudflare did not return a MASQUE profile.',
      );
    }
    return profile;
  }

  final key = await X25519().newKeyPair();
  final publicKey = base64Encode((await key.extractPublicKey()).bytes);
  final privateKey = base64Encode(await key.extractPrivateKeyBytes());
  final api = Uri.https('api.cloudflareclient.com', '/v0a5641/reg');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final request = await client.postUrl(api);
    request.followRedirects = false;
    request.headers.contentType = ContentType.json;
    request.headers.set('CF-Client-Version', 'a-6.38.9-5641');
    request.headers.set(
      HttpHeaders.userAgentHeader,
      '1.1.1.1/6.38.9-5641 (Android 16.0.0)',
    );
    request.write(
      jsonEncode({
        'key': publicKey,
        'key_type': 'curve25519',
        'tunnel_type': 'wireguard',
        'fcm_token': '',
        'install_id': '',
        'serial_number': '',
        'locale': 'en_US',
        'model': 'DualWARP',
        'os_version': '16.0.0',
        'tos': DateTime.now().toUtc().toIso8601String(),
      }),
    );
    final response = await request.close().timeout(const Duration(seconds: 20));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw FormatException(
        'Cloudflare declined WARP registration (HTTP ${response.statusCode}).',
      );
    }
    final body = await response
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 20));
    try {
      final data = (jsonDecode(body) as Map<String, dynamic>)['config'] as Map;
      final addresses = (data['interface'] as Map)['addresses'] as Map;
      final peer = (data['peers'] as List).single as Map;
      final endpoint = peer['endpoint'] as Map;
      var server = endpoint['host'] as String?;
      if (server == null || server.isEmpty) {
        final ip = (endpoint['v4'] as String?)?.split(':').first;
        final ports = endpoint['ports'] as List?;
        final port = (ports?.isNotEmpty ?? false) ? ports!.first as int : 2408;
        if (ip == null || ip.isEmpty) throw const FormatException();
        server = '$ip:$port';
      }
      final reserved = data['client_id'] as String?;
      final reservedBytes = reserved == null ? null : base64Decode(reserved);
      final localAddresses = [
        addresses['v4'],
        addresses['v6'],
      ].whereType<String>().where((address) => address.isNotEmpty).join(', ');
      final profile =
          '''[Interface]
PrivateKey = $privateKey
Address = $localAddresses

[Peer]
PublicKey = ${peer['public_key']}
AllowedIPs = 0.0.0.0/0, ::/0
Endpoint = $server
PersistentKeepalive = 25
${reservedBytes?.length == 3 ? 'Reserved = ${reservedBytes!.join(', ')}' : ''}
''';
      validateWarpProfile(profile);
      return profile;
    } catch (_) {
      throw const FormatException(
        'Cloudflare did not return a usable WireGuard profile.',
      );
    }
  } on SocketException {
    throw const FormatException('Could not reach Cloudflare to register WARP.');
  } finally {
    client.close(force: true);
  }
}

typedef WarpAttempt = ({
  WarpTransport transport,
  String profile,
  String? endpoint,
});

Future<Map<WarpTransport, Object>> registerWarpProfiles(
  List<WarpTransport> transports, {
  Future<String> Function(WarpTransport) register = registerWarp,
}) async {
  final failures = <WarpTransport, Object>{};
  for (final transport in transports) {
    try {
      final profile = await register(transport);
      await warpStorage.write(key: transport.storageKey, value: profile);
    } catch (problem) {
      failures[transport] = problem;
    }
  }
  return failures;
}

class WarpPreferences {
  const WarpPreferences({
    this.transport,
    this.profiles = const {},
    this.endpoints = const {},
  });

  /// A null selection means Auto. A saved explicit choice takes precedence.
  final WarpTransport? transport;
  final Map<String, String> profiles;
  final Map<WarpTransport, String> endpoints;

  static const automaticOrder = [
    WarpTransport.masqueQuic,
    WarpTransport.masque,
    WarpTransport.wireGuard,
  ];

  List<WarpTransport> get missingRegistrationProfiles => [
    for (final transport in [WarpTransport.masqueQuic, WarpTransport.wireGuard])
      if (!profiles.containsKey(transport.storageKey)) transport,
  ];

  List<WarpAttempt> get attempts => [
    for (final candidate in transport == null ? automaticOrder : [transport!])
      if (profiles[candidate.storageKey] case final profile?)
        (
          transport: candidate,
          profile: profile,
          endpoint: endpoints[candidate],
        ),
  ];

  static Future<WarpPreferences> load() async {
    final selection = await warpStorage.read(key: warpTransportKey);
    final profiles = <String, String>{};
    final endpoints = <WarpTransport, String>{};
    for (final key in WarpTransport.values.map((t) => t.storageKey).toSet()) {
      if (await warpStorage.read(key: key) case final profile?) {
        profiles[key] = profile;
      }
    }
    for (final transport in WarpTransport.values.where(
      (t) => t.network != null,
    )) {
      if (await warpStorage.read(key: transport.endpointStorageKey)
          case final endpoint?) {
        endpoints[transport] = endpoint;
      }
    }
    return WarpPreferences(
      transport: WarpTransport.values
          .where((t) => t.name == selection)
          .firstOrNull,
      profiles: profiles,
      endpoints: endpoints,
    );
  }
}
