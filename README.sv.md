<img src="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" alt="DualWARP" width="96" height="96">

# DualWARP

[English](README.md) · [简体中文](README.zh-Hans.md) · [繁體中文](README.zh-Hant.md) · [Polski](README.pl.md) · [Русский](README.ru.md) · [Svenska](README.sv.md)

DualWARP leder apptrafik genom Cloudflare WARP via ett enda VPN-gränssnitt på den mobila enheten. Mihomo upprättar WARP-anslutningen via det valda Clash-reläet. När anslutningen har verifierats rapporterar Cloudflare utgående IP-adress och land. Reläets plats påverkar vilken utgångspunkt Cloudflare tilldelar.

## Anslut

1. Öppna **Clash-konfiguration** och importera en Clash YAML-fil, en prenumerationsadress eller en QR-kod. Appen sparar varje importerad konfiguration tillsammans med det valda reläet.
2. Välj ett relä. För att byta konfiguration eller relä kopplar du från, gör ditt val och ansluter igen.
3. Öppna **Cloudflare WARP** för att registrera en profil eller importera en WireGuard-fil (`.conf`) eller en usque MASQUE-profil i JSON-format. **Registrera alla** konfigurerar båda profiltyperna med en enda bekräftelse och behåller sparade profiler. **Automatiskt** använder de tillgängliga profilerna och provar HTTP/3, HTTP/2 och WireGuard i den ordningen. Du kan också välja ett visst transportprotokoll. WireGuard och HTTP/3 kräver att reläet stöder UDP.
4. Tryck på **Anslut** och godkänn systemets begäran om VPN-anslutning.

Fyll i **HTTP/2-slutpunkt** eller **HTTP/3-slutpunkt** för att ange en annan IP-adress och port. Töm fältet för att använda slutpunkten från profilen.

Punktkartan använder data från [Natural Earth](https://www.naturalearthdata.com/). Appen använder [IPWhois](https://ipwhois.io/) för att slå upp den verifierade utgående IP-adressen för WARP. Om uppslaget inte ger någon matchande plats visar kartan landet som Cloudflare rapporterade.

DualWARP använder Clash-noder, proxygrupper och proxyleverantörer för att definiera vilka reläer som kan användas. Appen ställer in egna nätverksrutter på enheten och använder en egen DNS-konfiguration. WARP-registreringen använder samma inofficiella API som [wgcf](https://github.com/ViRb3/wgcf) och [usque](https://github.com/Diniboy1123/usque). Appen lagrar autentiseringsuppgifterna för WireGuard och MASQUE separat. Båda MASQUE-lägena använder samma uppgifter. Importen fungerar oberoende av registrerings-API:et.

## Testa reläernas anslutning

Öppna listan där du väljer relä medan VPN är frånkopplat och tryck på uppdateringsikonen. Sök först om du bara vill testa de reläer som visas. Varje rad visar tur- och returtiden för en HTTPS-begäran via reläet eller **Inget svar**. Testet kontrollerar anslutningen via reläet utan att starta WARP eller testa UDP.

## Inställningar

Välj systemets tema, ljust tema eller mörkt tema. Appen finns på engelska, förenklad kinesiska, traditionell kinesiska, polska, ryska och svenska. Om du stänger av **IPv6** använder VPN-anslutningen enbart IPv4 nästa gång du ansluter.

Android kan visa en tyst VPN-statusavisering med verifierat land och utgående IP-adress, upp- och nedladdningshastighet samt total datamängd för sessionen när du expanderar aviseringen. Stäng av **VPN-statusavisering** i Inställningar för att dölja detaljerna. Android kräver fortfarande en avisering från förgrundstjänsten medan VPN är aktivt.

## Data och externa tjänster

Prenumerationsadresser och WARP-profiler kan innehålla autentiseringsuppgifter. Håll konfigurationsfiler och nycklar privata. DualWARP lagrar Clash-profiler och autentiseringsuppgifter för VPN på enheten. Vid import av en konfiguration eller inläsning av relädata ansluter appen till prenumerationsadressen eller leverantörernas adresser i Clash-profilen. Registrering i appen kontaktar Cloudflare. Kartan skickar den verifierade publika utgående IP-adressen till IPWhois för att få en ungefärlig plats. Slutpunkten och landet som visas för WARP beror på Cloudflares routning och kan skilja sig från reläets plats.

## Bygg appen

Använd ett Flutter SDK med Dart 3.13.7 eller senare samt Go 1.26 eller senare.

### Android

Ange sökvägarna till installerade SDK, NDK och JDK i `ANDROID_HOME`, `ANDROID_NDK_HOME` respektive `JAVA_HOME`. Du kan använda det JDK som följer med Android Studio.

```sh
flutter pub get
./scripts/build-core.sh android
flutter build apk --release --split-per-abi
```

APK-filerna för utgåvan finns under `build/app/outputs/flutter-apk/`. Använd `arm64-v8a` för de flesta telefoner, `armeabi-v7a` för 32-bitars ARM-enheter och `x86_64` för x86-64-enheter. Varje paket innehåller kod för en enda arkitektur. Kör `flutter build apk --release` om du vill ha en enda APK med alla tre arkitekturerna.

### iOS

Installera den fullständiga versionen av Xcode, inklusive iOS SDK. För att signera ett bygge för en fysisk enhet behöver du ett signeringsteam med behörigheten Packet Tunnel Network Extension och appgruppen `group.cc.wuersan008.dualwarp` konfigurerad för båda byggmålen. Appens ID är `cc.wuersan008.dualwarp` och tilläggets ID är `cc.wuersan008.dualwarp.PacketTunnel`.

```sh
flutter pub get
./scripts/build-core.sh ios
flutter build ios --simulator --debug
```

Simulatorn stöder Flutter-gränssnittet och import av profiler. Systemets VPN kräver ett signerat bygge på en fysisk iOS-enhet.

Byggskriptet för den plattformsspecifika koden låser versionerna av verktygen som genererar bindningarna och använder modulkontrollsummorna i `core/go.sum`.

## Licens

DualWARP:s ursprungliga källkod omfattas av [MIT-licensen](LICENSE). Appens binärfiler som länkar mot den fasta versionen av Mihomo med GPL-3.0-licens omfattas av distributionsvillkoren i GPL-3.0. Se [licensinformation för tredjepartskomponenter](THIRD_PARTY_NOTICES.md) för tillämpliga licenser och upphovsinformation.

Cloudflare, WARP och 1.1.1.1 är varumärken som tillhör Cloudflare, Inc. DualWARP är ett oberoende projekt utan koppling till eller godkännande från Cloudflare.
