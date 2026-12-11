<img src="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" alt="DualWARP" width="96" height="96">

# DualWARP

[English](README.md) · [简体中文](README.zh-Hans.md) · [繁體中文](README.zh-Hant.md) · [Polski](README.pl.md) · [Русский](README.ru.md) · [Svenska](README.sv.md)

DualWARP uses one mobile VPN interface to send app traffic through Cloudflare WARP. Mihomo sends the WARP connection through the selected Clash relay. Cloudflare reports the exit IP and country after the connection is verified. Relay location influences the exit that Cloudflare assigns.

## Connect

1. Open **Clash configuration** and import a Clash YAML file, subscription URL, or QR code. The app keeps each imported configuration and its selected relay.
2. Select a relay. To change the configuration or relay, disconnect, make your selection, and connect again.
3. Open **Cloudflare WARP** to register or import a WireGuard `.conf` or usque MASQUE JSON profile. **Register all** sets up both profile types with one confirmation and keeps any saved profiles. **Automatic** tries HTTP/3, HTTP/2, then WireGuard using the available profiles. You can also choose a specific transport. WireGuard and HTTP/3 require UDP support from the relay.
4. Tap **Connect** and approve the system VPN prompt.

Set the **HTTP/2 endpoint** or **HTTP/3 endpoint** to override its IP address and port. Clear the field to use the profile endpoint.

The dotted map uses [Natural Earth](https://www.naturalearthdata.com/) data. It looks up the verified WARP exit IP with [IPWhois](https://ipwhois.io/) and falls back to the reported country when a matching location is unavailable.

DualWARP uses the Clash nodes, proxy groups and providers as relay definitions. It supplies its own device routes and DNS configuration. WARP registration uses the unofficial API also used by [wgcf](https://github.com/ViRb3/wgcf) and [usque](https://github.com/Diniboy1123/usque). The app stores WireGuard and MASQUE credentials separately. Both MASQUE modes use the same credentials. Import works independently of the registration API.

## Test relay connectivity

Open the relay picker while disconnected and tap the refresh icon. Search first to test only the shown relays. Each row shows the HTTPS round-trip time through the relay or **No response**. This checks relay connectivity without starting WARP or testing UDP.

## Settings

Choose a system, light, or dark theme. The app is available in English, Simplified Chinese, Traditional Chinese, Polish, Russian and Swedish. Turning off
**IPv6** gives the VPN an IPv4-only configuration on the next connection.

Android can show a silent VPN status notification with the verified country and
exit IP, upload and download speed, and expanded session totals. Turn off
**VPN status notification** in Settings to hide those details. Android still
requires a foreground-service notice for the active VPN.

## Data and external services

Subscription URLs and WARP profiles may contain credentials. Keep your
configuration files and keys private. DualWARP stores Clash profiles and VPN
credentials on the device. It contacts the subscription URL or provider URLs in
your Clash profile when importing the configuration or loading relay data.
In-app registration contacts Cloudflare. The map sends the verified public exit
IP to IPWhois for an approximate location. The endpoint and country shown by
WARP depend on Cloudflare routing and may differ from the relay's location.

## Build

Use a Flutter SDK with Dart 3.13.7 or newer and Go 1.26 or newer.

### Android

Set `ANDROID_HOME`, `ANDROID_NDK_HOME` and `JAVA_HOME` for your installed SDK, NDK and JDK. Android Studio’s bundled JDK can be used.

```sh
flutter pub get
./scripts/build-core.sh android
flutter build apk --release --split-per-abi
```

Release APKs are in `build/app/outputs/flutter-apk/`. Use the `arm64-v8a` build for most phones, `armeabi-v7a` for 32-bit ARM devices, and `x86_64` for x86-64 devices. Each package includes only that device architecture. For a single APK containing
all three architectures, use `flutter build apk --release`.

### iOS

Use the full Xcode installation, including the iOS SDK. For a signed device build, use a signing team with the Packet Tunnel Network Extension capability and the `group.cc.wuersan008.dualwarp` App Group on both targets. The app ID is `cc.wuersan008.dualwarp` and the extension ID is `cc.wuersan008.dualwarp.PacketTunnel`.

```sh
flutter pub get
./scripts/build-core.sh ios
flutter build ios --simulator --debug
```

The simulator supports the Flutter interface and imports. The system VPN requires a signed physical iOS device.

The native build script pins the binding tools and uses the module checksums in
`core/go.sum`.

## License

The original DualWARP source is [MIT-licensed](LICENSE). App binaries that link
the pinned GPL-3.0 version of Mihomo are subject to GPL-3.0 distribution terms.
See [third-party notices](THIRD_PARTY_NOTICES.md) for the applicable licenses and
attribution.

Cloudflare, WARP and 1.1.1.1 are trademarks of Cloudflare, Inc. DualWARP is an
independent project with no affiliation with or endorsement by Cloudflare.
