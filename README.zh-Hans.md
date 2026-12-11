<img src="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" alt="DualWARP" width="96" height="96">

# DualWARP

[English](README.md) · [简体中文](README.zh-Hans.md) · [繁體中文](README.zh-Hant.md) · [Polski](README.pl.md) · [Русский](README.ru.md) · [Svenska](README.sv.md)

DualWARP 通过同一个移动端 VPN 接口将应用流量转发至 Cloudflare WARP。Mihomo 通过所选的 Clash 中继节点建立 WARP 连接。连接验证通过后，Cloudflare 会报告出口 IP 和国家。中继节点的位置会影响 Cloudflare 分配的出口。

## 连接

1. 打开 **Clash 配置**，导入 Clash YAML 文件、订阅链接或二维码。应用会保存每份导入的配置及其所选的中继节点。
2. 选择中继节点。如需更换配置或节点，请先断开连接，完成选择后再重新连接。
3. 打开 **Cloudflare WARP**，注册配置，或导入 WireGuard `.conf` 文件或 usque MASQUE JSON 配置。**全部注册**只需确认一次即可注册两种类型，并保留已保存的配置。**自动**会使用可用的配置，依次尝试 HTTP/3、HTTP/2 和 WireGuard。你也可以手动选择传输协议。WireGuard 和 HTTP/3 要求中继节点支持 UDP。
4. 点击 **连接**，并在系统弹窗中允许建立 VPN 连接。

填写 **HTTP/2 端点**或 **HTTP/3 端点**可覆盖对应的 IP 地址和端口。清空该字段即可使用配置文件中的端点。

点阵地图使用 [Natural Earth](https://www.naturalearthdata.com/) 的数据。应用通过 [IPWhois](https://ipwhois.io/) 查询已验证的 WARP 出口 IP。查不到匹配的位置时，地图会使用 Cloudflare 报告的国家。

DualWARP 将 Clash 节点、代理组和代理提供者用作中继定义，并为设备设置自己的路由和 DNS。WARP 注册使用 [wgcf](https://github.com/ViRb3/wgcf) 和 [usque](https://github.com/Diniboy1123/usque) 也在使用的非官方 API。应用分别存储 WireGuard 和 MASQUE 凭据，两种 MASQUE 模式共用同一套凭据。导入配置无需调用注册 API。

## 测试中继连通性

断开连接后，打开中继节点选择器并点击刷新图标。如需仅测试列表中显示的节点，请先搜索筛选。每一行会显示经该中继节点发出的 HTTPS 请求的往返时间，或显示 **无响应**。此操作检查中继连通性，无需启动 WARP，也不测试 UDP。

## 设置

可选择跟随系统、浅色或深色主题。应用支持英语、简体中文、繁体中文、波兰语、俄语和瑞典语。关闭 **IPv6** 后，VPN 会在下次连接时仅使用 IPv4。

Android 可以显示静默的 VPN 状态通知，其中包含已验证的国家和出口 IP、上传和下载速率，以及展开后可见的本次连接流量总计。在设置中关闭 **VPN 状态通知**即可隐藏这些详情。VPN 运行时，Android 仍要求显示前台服务通知。

## 数据和外部服务

订阅链接和 WARP 配置可能包含凭据。请妥善保管配置文件和密钥。DualWARP 将 Clash 配置和 VPN 凭据存储在设备上。导入配置或加载中继数据时，应用会访问订阅链接或 Clash 配置中的代理提供者链接。应用内注册会连接 Cloudflare。地图会将已验证的公网出口 IP 发送给 IPWhois，以查询大致位置。WARP 显示的端点和国家取决于 Cloudflare 的路由，可能与中继节点的位置不同。

## 构建

使用包含 Dart 3.13.7 或更高版本的 Flutter SDK，以及 Go 1.26 或更高版本。

### Android

将 `ANDROID_HOME`、`ANDROID_NDK_HOME` 和 `JAVA_HOME` 分别设为已安装的 SDK、NDK 和 JDK 的路径。可以使用 Android Studio 自带的 JDK。

```sh
flutter pub get
./scripts/build-core.sh android
flutter build apk --release --split-per-abi
```

发布版 APK 位于 `build/app/outputs/flutter-apk/`。大多数手机使用 `arm64-v8a`，32 位 ARM 设备使用 `armeabi-v7a`，x86-64 设备使用 `x86_64`。每个 APK 仅包含对应的设备架构。如需生成包含三种架构的单个 APK，请运行 `flutter build apk --release`。

### iOS

安装完整版 Xcode，包括 iOS SDK。为真机构建签名时，请使用具备 Packet Tunnel Network Extension 权限的签名团队，并为两个目标都配置 App Group `group.cc.wuersan008.dualwarp`。应用 ID 为 `cc.wuersan008.dualwarp`，扩展 ID 为 `cc.wuersan008.dualwarp.PacketTunnel`。

```sh
flutter pub get
./scripts/build-core.sh ios
flutter build ios --simulator --debug
```

模拟器支持 Flutter 界面和配置导入。系统 VPN 需要在 iOS 真机上运行已签名的构建。

原生构建脚本锁定绑定生成工具的版本，并使用 `core/go.sum` 中的模块校验和。

## 许可证

DualWARP 的原创源代码采用 [MIT 许可证](LICENSE)。链接了指定版本 GPL-3.0 Mihomo 的应用二进制文件须遵守 GPL-3.0 的分发条款。适用的许可证和署名信息见[第三方声明](THIRD_PARTY_NOTICES.md)。

Cloudflare、WARP 和 1.1.1.1 是 Cloudflare, Inc. 的商标。DualWARP 是独立项目，与 Cloudflare 无关联，也未获其背书。
