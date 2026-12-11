<img src="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" alt="DualWARP" width="96" height="96">

# DualWARP

[English](README.md) · [简体中文](README.zh-Hans.md) · [繁體中文](README.zh-Hant.md) · [Polski](README.pl.md) · [Русский](README.ru.md) · [Svenska](README.sv.md)

DualWARP kieruje ruch aplikacji przez Cloudflare WARP przy użyciu jednego interfejsu VPN na urządzeniu mobilnym. Mihomo zestawia połączenie WARP za pośrednictwem wybranego serwera Clash. Po zweryfikowaniu połączenia Cloudflare podaje wyjściowy adres IP i kraj. Lokalizacja serwera pośredniczącego wpływa na punkt wyjścia przydzielany przez Cloudflare.

## Łączenie

1. Otwórz **Konfiguracja Clash** i zaimportuj plik YAML Clash, adres URL subskrypcji lub kod QR. Aplikacja zachowuje każdą zaimportowaną konfigurację wraz z wybranym dla niej serwerem pośredniczącym.
2. Wybierz serwer pośredniczący. Aby zmienić konfigurację lub serwer, rozłącz się, dokonaj wyboru i połącz się ponownie.
3. Otwórz **Cloudflare WARP**, aby zarejestrować profil lub zaimportować plik WireGuard `.conf` albo profil usque MASQUE w formacie JSON. Opcja **Zarejestruj wszystkie** konfiguruje oba typy profili za jednym potwierdzeniem i zachowuje zapisane profile. Tryb **Automatyczny** korzysta z dostępnych profili i próbuje kolejno HTTP/3, HTTP/2 i WireGuard. Możesz też wybrać konkretny protokół transportowy. WireGuard i HTTP/3 wymagają obsługi UDP przez serwer pośredniczący.
4. Naciśnij **Połącz** i zaakceptuj systemową prośbę o zezwolenie na połączenie VPN.

W polu **Punkt końcowy HTTP/2** lub **Punkt końcowy HTTP/3** możesz ustawić inny adres IP i port. Wyczyść pole, aby użyć punktu końcowego z profilu.

Mapa punktowa korzysta z danych [Natural Earth](https://www.naturalearthdata.com/). Aplikacja wysyła zapytanie o zweryfikowany wyjściowy adres IP WARP do usługi [IPWhois](https://ipwhois.io/). Gdy nie uda się dopasować lokalizacji, mapa korzysta z kraju podanego przez Cloudflare.

DualWARP korzysta z węzłów, grup i dostawców proxy Clash jako definicji serwerów pośredniczących. Aplikacja ustawia własne trasy na urządzeniu i własną konfigurację DNS. Do rejestracji WARP używa nieoficjalnego API, z którego korzystają również [wgcf](https://github.com/ViRb3/wgcf) i [usque](https://github.com/Diniboy1123/usque). Aplikacja przechowuje dane uwierzytelniające WireGuard i MASQUE osobno. Oba tryby MASQUE używają tych samych danych. Import profili działa niezależnie od API rejestracji.

## Sprawdzanie połączenia przez serwery pośredniczące

Po rozłączeniu otwórz listę wyboru serwera pośredniczącego i naciśnij ikonę odświeżania. Aby sprawdzić tylko widoczne serwery, najpierw użyj wyszukiwarki. Każdy wiersz pokazuje czas odpowiedzi na żądanie HTTPS wysłane przez dany serwer lub komunikat **Brak odpowiedzi**. Test sprawdza łączność przez serwer bez uruchamiania WARP i bez sprawdzania UDP.

## Ustawienia

Wybierz motyw systemowy, jasny lub ciemny. Aplikacja jest dostępna po angielsku, chińsku uproszczonym i tradycyjnym, polsku, rosyjsku i szwedzku. Po wyłączeniu **IPv6** VPN będzie używać wyłącznie IPv4 od następnego połączenia.

Android może wyświetlać ciche powiadomienie o stanie VPN ze zweryfikowanym krajem i wyjściowym adresem IP, prędkością wysyłania i pobierania oraz łączną ilością danych w sesji po rozwinięciu powiadomienia. Aby ukryć te szczegóły, wyłącz **Powiadomienie o stanie VPN** w ustawieniach. Gdy VPN jest aktywny, Android nadal wymaga powiadomienia usługi pierwszoplanowej.

## Dane i usługi zewnętrzne

Adresy URL subskrypcji i profile WARP mogą zawierać dane uwierzytelniające. Przechowuj pliki konfiguracyjne i klucze w bezpiecznym miejscu. DualWARP zapisuje profile Clash i dane uwierzytelniające VPN na urządzeniu. Podczas importowania konfiguracji lub wczytywania danych serwerów aplikacja łączy się z adresem URL subskrypcji lub adresami URL dostawców z profilu Clash. Rejestracja w aplikacji łączy się z Cloudflare. Mapa przesyła zweryfikowany publiczny wyjściowy adres IP do IPWhois, aby ustalić przybliżoną lokalizację. Punkt końcowy i kraj wyświetlane przez WARP zależą od routingu Cloudflare i mogą różnić się od lokalizacji serwera pośredniczącego.

## Budowanie

Użyj Flutter SDK z Dartem w wersji 3.13.7 lub nowszej oraz Go w wersji 1.26 lub nowszej.

### Android

Ustaw zmienne `ANDROID_HOME`, `ANDROID_NDK_HOME` i `JAVA_HOME` tak, aby wskazywały odpowiednio zainstalowane SDK, NDK i JDK. Możesz użyć JDK dołączonego do Android Studio.

```sh
flutter pub get
./scripts/build-core.sh android
flutter build apk --release --split-per-abi
```

Pliki APK wersji wydania znajdziesz w `build/app/outputs/flutter-apk/`. Wersja `arm64-v8a` jest przeznaczona dla większości telefonów, `armeabi-v7a` dla 32-bitowych urządzeń ARM, a `x86_64` dla urządzeń x86-64. Każdy pakiet zawiera kod dla jednej architektury. Aby zbudować jeden plik APK dla wszystkich trzech architektur, uruchom `flutter build apk --release`.

### iOS

Użyj pełnej instalacji Xcode z iOS SDK. Aby podpisać kompilację przeznaczoną na urządzenie, użyj zespołu podpisującego z uprawnieniem Packet Tunnel Network Extension i skonfiguruj grupę aplikacji `group.cc.wuersan008.dualwarp` dla obu targetów. Identyfikator aplikacji to `cc.wuersan008.dualwarp`, a identyfikator rozszerzenia to `cc.wuersan008.dualwarp.PacketTunnel`.

```sh
flutter pub get
./scripts/build-core.sh ios
flutter build ios --simulator --debug
```

Symulator obsługuje interfejs Flutter i import profili. Systemowy VPN wymaga podpisanej kompilacji uruchomionej na fizycznym urządzeniu z iOS.

Skrypt budowania kodu natywnego używa określonych wersji narzędzi do generowania powiązań oraz sum kontrolnych modułów z `core/go.sum`.

## Licencja

Oryginalny kod źródłowy DualWARP jest objęty [licencją MIT](LICENSE). Pliki binarne aplikacji powiązane z określoną wersją Mihomo na licencji GPL-3.0 podlegają warunkom dystrybucji GPL-3.0. Informacje o obowiązujących licencjach i autorstwie znajdziesz w [informacjach o komponentach zewnętrznych](THIRD_PARTY_NOTICES.md).

Cloudflare, WARP i 1.1.1.1 to znaki towarowe Cloudflare, Inc. DualWARP jest niezależnym projektem bez powiązań z Cloudflare i bez jego poparcia.
