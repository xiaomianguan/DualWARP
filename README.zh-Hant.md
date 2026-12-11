<img src="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" alt="DualWARP" width="96" height="96">

# DualWARP

[English](README.md) · [简体中文](README.zh-Hans.md) · [繁體中文](README.zh-Hant.md) · [Polski](README.pl.md) · [Русский](README.ru.md) · [Svenska](README.sv.md)

DualWARP 透過同一個行動裝置 VPN 介面，將應用程式流量轉送至 Cloudflare WARP。Mihomo 透過選取的 Clash 中繼節點建立 WARP 連線。連線驗證成功後，Cloudflare 會回報出口 IP 和國家。中繼節點的位置會影響 Cloudflare 指派的出口。

## 連線

1. 開啟 **Clash 設定**，匯入 Clash YAML 檔案、訂閱網址或 QR 碼。應用程式會保留每份匯入的設定及其選取的中繼節點。
2. 選取中繼節點。如要變更設定或節點，請先中斷連線，完成選擇後再重新連線。
3. 開啟 **Cloudflare WARP**，註冊設定檔，或匯入 WireGuard `.conf` 檔案或 usque MASQUE JSON 設定檔。**全部註冊**只需確認一次即可註冊兩種類型，並保留已儲存的設定檔。**自動**會使用可用的設定檔，依序嘗試 HTTP/3、HTTP/2 和 WireGuard。你也可以手動選擇傳輸協定。WireGuard 和 HTTP/3 需要中繼節點支援 UDP。
4. 點選 **連線**，並在系統提示中允許建立 VPN 連線。

填寫 **HTTP/2 端點**或 **HTTP/3 端點**可覆寫對應的 IP 位址和連接埠。清空該欄位即可使用設定檔中的端點。

點陣地圖使用 [Natural Earth](https://www.naturalearthdata.com/) 的資料。應用程式透過 [IPWhois](https://ipwhois.io/) 查詢已驗證的 WARP 出口 IP。找不到相符的位置時，地圖會使用 Cloudflare 回報的國家。

DualWARP 使用 Clash 節點、代理群組和代理提供者定義中繼節點，並為裝置設定自己的路由與 DNS。WARP 註冊使用 [wgcf](https://github.com/ViRb3/wgcf) 和 [usque](https://github.com/Diniboy1123/usque) 也在使用的非官方 API。應用程式分開儲存 WireGuard 和 MASQUE 的憑證，兩種 MASQUE 模式共用同一組憑證。匯入設定檔無需呼叫註冊 API。

## 測試中繼連線

中斷連線後，開啟中繼節點選擇器並點選重新整理圖示。如要只測試清單上顯示的節點，請先搜尋。每一列會顯示經該中繼節點送出的 HTTPS 請求往返時間，或顯示 **無回應**。這項操作會檢查中繼連線，不會啟動 WARP 或測試 UDP。

## 設定

可選擇跟隨系統、淺色或深色主題。應用程式支援英文、簡體中文、繁體中文、波蘭文、俄文和瑞典文。關閉 **IPv6** 後，VPN 會在下次連線時僅使用 IPv4。

Android 可以顯示靜音的 VPN 狀態通知，包含已驗證的國家和出口 IP、上傳與下載速率，以及展開後可見的當次連線流量總計。在設定中關閉 **VPN 狀態通知**即可隱藏這些詳細資訊。VPN 運作時，Android 仍要求顯示前景服務通知。

## 資料與外部服務

訂閱網址和 WARP 設定檔可能包含憑證。請妥善保管設定檔和金鑰。DualWARP 會將 Clash 設定檔和 VPN 憑證儲存在裝置上。匯入設定或載入中繼節點資料時，應用程式會存取訂閱網址或 Clash 設定檔中的代理提供者網址。在應用程式內註冊時會連線至 Cloudflare。地圖會將已驗證的公開出口 IP 傳給 IPWhois，以查詢大致位置。WARP 所顯示的端點和國家取決於 Cloudflare 的路由，可能與中繼節點的位置不同。

## 建置

使用包含 Dart 3.13.7 以上版本的 Flutter SDK，以及 Go 1.26 以上版本。

### Android

將 `ANDROID_HOME`、`ANDROID_NDK_HOME` 和 `JAVA_HOME` 分別設為已安裝的 SDK、NDK 和 JDK 的路徑。可使用 Android Studio 隨附的 JDK。

```sh
flutter pub get
./scripts/build-core.sh android
flutter build apk --release --split-per-abi
```

發行版 APK 位於 `build/app/outputs/flutter-apk/`。大多數手機使用 `arm64-v8a`，32 位元 ARM 裝置使用 `armeabi-v7a`，x86-64 裝置使用 `x86_64`。每個 APK 僅包含對應的裝置架構。如需產生包含三種架構的單一 APK，請執行 `flutter build apk --release`。

### iOS

安裝完整版 Xcode，包括 iOS SDK。若要為實體裝置簽署組建，請使用具備 Packet Tunnel Network Extension 權限的簽署團隊，並在兩個目標都設定 App Group `group.cc.wuersan008.dualwarp`。應用程式 ID 為 `cc.wuersan008.dualwarp`，延伸功能 ID 為 `cc.wuersan008.dualwarp.PacketTunnel`。

```sh
flutter pub get
./scripts/build-core.sh ios
flutter build ios --simulator --debug
```

模擬器支援 Flutter 介面和設定檔匯入。系統 VPN 需要在實體 iOS 裝置上執行已簽署的組建。

原生建置指令碼固定繫結產生工具的版本，並使用 `core/go.sum` 中的模組總和檢查碼。

## 授權

DualWARP 的原創原始碼採用 [MIT 授權條款](LICENSE)。連結至指定版本 GPL-3.0 Mihomo 的應用程式二進位檔須遵守 GPL-3.0 的散布條款。適用的授權及署名資訊請參閱[第三方聲明](THIRD_PARTY_NOTICES.md)。

Cloudflare、WARP 和 1.1.1.1 是 Cloudflare, Inc. 的商標。DualWARP 是獨立專案，與 Cloudflare 無關聯，也未獲其背書。
