import DualWarpCore
import Flutter
import NetworkExtension
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
    private var vpnChannel: FlutterMethodChannel?
    private let vpn = VPNController()

    func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
        GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
        let channel = FlutterMethodChannel(
            name: "cc.wuersan008.dualwarp/vpn",
            binaryMessenger: engineBridge.applicationRegistrar.messenger()
        )
        channel.setMethodCallHandler { [vpn] call, result in
            Task { @MainActor in await vpn.handle(call, result: result) }
        }
        vpnChannel = channel
    }
}

@MainActor
private final class VPNController {
    private let providerID = "cc.wuersan008.dualwarp.PacketTunnel"
    private let group = "group.cc.wuersan008.dualwarp"
    private var manager: NETunnelProviderManager?
    private var starting = false
    private var exit: String?
    private var probing = false
    private var relayTest: EngineRelayTest?
    private var relayTestRequest = 0

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) async {
        if call.method == "appVersion" {
            result(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
            return
        }
        if call.method == "profileDirectory" {
            do {
                let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                var directory = support.appendingPathComponent("DualWARP", isDirectory: true)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try directory.setResourceValues(values)
                result(directory.path)
            } catch {
                result(FlutterError(code: "storage", message: "Could not open private profile storage.", details: nil))
            }
            return
        }
        switch call.method {
        case "registerMasque":
            do {
                let profile: String = try await withCheckedThrowingContinuation { continuation in
                    DispatchQueue.global(qos: .userInitiated).async {
                        var error: NSError?
                        let profile = EngineRegisterMasque(&error)
                        if let error {
                            continuation.resume(throwing: error)
                        } else {
                            continuation.resume(returning: profile)
                        }
                    }
                }
                result(profile)
            } catch {
                result(FlutterError(code: "masque", message: error.localizedDescription, details: nil))
            }
            return
        case "normalizeMasque":
            let profile = (call.arguments as? [String: String])?["profile"] ?? ""
            var error: NSError?
            let normalized = EngineNormalizeMasqueProfile(profile, &error)
            if let error {
                result(FlutterError(code: "masque", message: error.localizedDescription, details: nil))
            } else {
                result(normalized)
            }
            return
        case "relayTestStart":
            guard let arguments = call.arguments as? [String: String],
                  let clash = arguments["clash"], !clash.isEmpty,
                  let names = arguments["names"], !names.isEmpty else {
                result(FlutterError(code: "profile", message: "Select relays to test first.", details: nil))
                return
            }
            relayTestRequest += 1
            relayTest?.cancel()
            relayTest = nil
            let request = relayTestRequest
            do {
                #if !targetEnvironment(simulator)
                let selected = try await loadManager()
                let status = selected?.connection.status ?? .disconnected
                if starting || ![.invalid, .disconnected].contains(status) {
                    throw appError("Disconnect the VPN before testing relays.")
                }
                #endif
                guard request == relayTestRequest else {
                    result(nil)
                    return
                }
                let home = try FileManager.default.url(
                    for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true
                ).appendingPathComponent("relay-tests", isDirectory: true)
                relayTest = EngineStartRelayTest(clash, names, home.path)
                result(nil)
            } catch {
                result(FlutterError(code: "relayTest", message: error.localizedDescription, details: nil))
            }
            return
        case "relayTestSnapshot":
            result(relayTest?.snapshot())
            return
        case "relayTestCancel":
            relayTestRequest += 1
            relayTest?.cancel()
            result(nil)
            return
        default:
            break
        }
        #if targetEnvironment(simulator)
        switch call.method {
        case "status": result(["status": "disconnected"])
        case "start": result(FlutterError(code: "simulator", message: "iOS VPN connections require a signed physical device.", details: nil))
        case "stop": result(nil)
        default: result(FlutterMethodNotImplemented)
        }
        #else
        do {
            switch call.method {
            case "status": result(try await status())
            case "start":
                guard let arguments = call.arguments as? [String: Any],
                      let clash = arguments["clash"] as? String, !clash.isEmpty,
                      let relay = arguments["relay"] as? String, !relay.isEmpty,
                      let warp = arguments["warp"] as? String, !warp.isEmpty else {
                    throw appError("Select a Clash relay and configure WARP first.")
                }
                relayTestRequest += 1
                relayTest?.cancel()
                try await start([
                    "clash": clash,
                    "relay": relay,
                    "warp": warp,
                    "ipv6Enabled": String(arguments["ipv6Enabled"] as? Bool ?? true),
                ])
                result(nil)
            case "stop":
                let selected = try await loadManager()
                selected?.connection.stopVPNTunnel()
                result(nil)
            default: result(FlutterMethodNotImplemented)
            }
        } catch {
            result(FlutterError(code: "vpn", message: error.localizedDescription, details: nil))
        }
        #endif
    }

    private func loadManager() async throws -> NETunnelProviderManager? {
        if let manager { return manager }
        let managers = try await NETunnelProviderManager.loadAllFromPreferences()
        manager = managers.first {
            ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == providerID
        }
        return manager
    }

    private func start(_ payload: [String: String]) async throws {
        guard !starting else { throw appError("A VPN connection is already in progress.") }
        starting = true
        defer { starting = false }
        let selected = try await loadManager() ?? NETunnelProviderManager()
        guard [.invalid, .disconnected].contains(selected.connection.status) else {
            throw appError("Disconnect the current tunnel before changing relays.")
        }
        let proto = NETunnelProviderProtocol()
        proto.providerBundleIdentifier = providerID
        proto.serverAddress = "Cloudflare WARP"
        // The IPv6 route must win over local routes when the extension drops IPv6.
        proto.enforceRoutes = payload["ipv6Enabled"] == "false"
        selected.protocolConfiguration = proto
        selected.localizedDescription = "DualWARP"
        selected.isEnabled = true
        selected.isOnDemandEnabled = false
        try await selected.saveToPreferences()
        try await selected.loadFromPreferences()
        manager = selected
        guard let session = selected.connection as? NETunnelProviderSession,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            throw appError("The signed app and tunnel extension need the DualWARP App Group.")
        }
        var payloadURL = container.appendingPathComponent("pending-profile.json")
        do {
            try JSONEncoder().encode(payload).write(to: payloadURL, options: [.atomic, .completeFileProtection])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try payloadURL.setResourceValues(values)
            exit = nil
            try session.startTunnel(options: [:])
        } catch {
            try? FileManager.default.removeItem(at: payloadURL)
            throw error
        }
    }

    private func status() async throws -> [String: String] {
        if starting { return ["status": "connecting"] }
        guard let session = try await loadManager()?.connection as? NETunnelProviderSession else {
            return ["status": "disconnected"]
        }
        switch session.status {
        case .connected:
            if let exit { return ["status": "connected", "exit": exit] }
            if !probing {
                probing = true
                do {
                    try session.sendProviderMessage(Data("status".utf8)) { [weak self] data in
                        Task { @MainActor in
                            self?.probing = false
                            self?.exit = data.flatMap { String(data: $0, encoding: .utf8) }
                        }
                    }
                } catch { probing = false }
            }
            return ["status": "connected"]
        case .connecting, .reasserting: return ["status": "connecting"]
        case .disconnecting: return ["status": "disconnecting"]
        default:
            exit = nil
            if #available(iOS 16.0, *) {
                if let data = await withCheckedContinuation({ continuation in
                    session.fetchLastDisconnectError { continuation.resume(returning: $0) }
                }) {
                    return ["status": "disconnected", "error": data.localizedDescription]
                }
            }
            return ["status": "disconnected"]
        }
    }

    private func appError(_ message: String) -> NSError {
        NSError(domain: "DualWARP", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
