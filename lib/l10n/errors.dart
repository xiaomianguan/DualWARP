import 'app_localizations.dart';

final _httpStatusCode = RegExp(r'HTTP (\d{3})');

/// Translate known errors from the import code and mobile VPN bindings while
/// preserving unexpected system diagnostics.
String localizeError(AppLocalizations text, String error) {
  final normalized = error
      .trim()
      .replaceFirst(RegExp(r'\.$'), '')
      .toLowerCase();
  final translated = switch (normalized) {
    'the system could not complete this action' => text.systemActionError,
    'vpn services are unavailable on this device' => text.vpnUnavailable,
    'the request timed out' => text.timeout,
    'could not complete the request' => text.requestError,
    'could not start the connectivity test' => text.relayTestStartError,
    'could not read the connectivity test results' => text.relayTestReadError,
    'could not stop the connectivity test' => text.relayTestStopError,
    'connectivity testing is unavailable on this device' =>
      text.relayTestUnavailable,
    'the file is not valid clash yaml' => text.invalidClash,
    'choose a clash yaml configuration' => text.chooseClash,
    'no proxies or proxy groups were found' => text.noRelays,
    'the clash relay definitions contain unsupported yaml values' =>
      text.unsupportedYaml,
    'choose a configuration smaller than 8 mb' => text.clashTooLarge,
    'enter an http or https clash subscription url' => text.invalidSubscription,
    'could not reach the subscription server' => text.subscriptionUnreachable,
    'could not open private profile storage' ||
    'the profile directory is unavailable' => text.profileStorageError,
    'enter an ip address and port, such as 162.159.198.1:443' =>
      text.invalidEndpoint,
    'choose a warp profile smaller than 64 kb' => text.warpTooLarge,
    'use a wireguard profile with one warp peer' => text.oneWarpPeer,
    'choose a warp wireguard .conf file' => text.chooseWireGuardFile,
    'the wireguard profile needs an address, endpoint, and valid keys' ||
    'invalid warp wireguard profile' => text.invalidWireGuard,
    'choose a masque json profile with tunnel addresses and valid p-256 keys' =>
      text.invalidMasque,
    'cloudflare did not return a masque profile' => text.noMasqueProfile,
    'cloudflare did not return a usable wireguard profile' =>
      text.noWireGuardProfile,
    'could not reach cloudflare to register warp' => text.cloudflareUnreachable,
    'select relays to test first' ||
    'select at least one relay to test' => text.selectRelaysToTest,
    'disconnect the vpn before testing relays' => text.disconnectBeforeTesting,
    'select a clash relay and configure warp first' ||
    'open dualwarp and select a clash relay and warp profile' =>
      text.selectRelayAndWarp,
    'a vpn connection is already in progress' ||
    'the tunnel is already running' => text.vpnInProgress,
    'allow vpn access to connect dualwarp' => text.allowVpn,
    'android could not start the vpn service' => text.vpnStartError,
    'could not establish the android vpn interface' => text.vpnInterfaceError,
    'android revoked the vpn connection' => text.vpnRevoked,
    'ios vpn connections require a signed physical device' =>
      text.iosSimulatorVpn,
    'disconnect the current tunnel before changing relays' =>
      text.disconnectBeforeChanging,
    'the signed app and tunnel extension need the dualwarp app group' ||
    'the vpn extension cannot open the dualwarp app group' =>
      text.vpnSigningError,
    'could not verify the warp exit' ||
    'cloudflare could not confirm warp on this connection' =>
      text.warpVerificationError,
    'the selected clash relay does not support udp' => text.relayNeedsUdp,
    'select a remote clash relay for the first hop' => text.remoteRelayRequired,
    'mihomo could not load the clash or warp configuration' =>
      text.mihomoProfileError,
    "warp did not respond through this relay. check the relay's udp support and try again" =>
      text.warpNoResponse,
    _ => null,
  };
  if (translated != null) return translated;
  final code = _httpStatusCode.firstMatch(error)?.group(1);
  if (code != null) {
    if (error.startsWith('The subscription server returned HTTP')) {
      return text.subscriptionHttpError(int.parse(code));
    }
    if (error.startsWith('Cloudflare declined')) {
      return text.warpRegistrationHttpError(int.parse(code));
    }
  }
  if (error.trim().isEmpty) return text.requestError;
  return text.localeName == 'en' ? error : text.diagnosticError(error);
}
