import DualWarpCore
import Foundation
import NetworkExtension

final class PacketTunnelProvider: NEPacketTunnelProvider {
    private let group = "group.cc.wuersan008.dualwarp"
    private let lifecycle = DispatchQueue(label: "cc.wuersan008.dualwarp.lifecycle")
    private var bridge: PacketFlowBridge?
    private var exit: String?
    private var startCompletion: ((Error?) -> Void)?

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        lifecycle.async {
            self.startCompletion = completionHandler
            do {
                guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: self.group) else {
                    throw self.failure("The VPN extension cannot open the DualWARP App Group.")
                }
                let file = container.appendingPathComponent("pending-profile.json")
                let config: [String: String]
                do {
                    defer { try? FileManager.default.removeItem(at: file) }
                    config = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: file))
                }
                guard let clash = config["clash"], let warp = config["warp"], let relay = config["relay"] else {
                    throw self.failure("Open DualWARP and select a Clash relay and WARP profile.")
                }
                let ipv6Enabled = config["ipv6Enabled"] != "false"
                let home = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                    .appendingPathComponent("mihomo", isDirectory: true)
                self.setTunnelNetworkSettings(self.settings()) { error in
                    self.lifecycle.async {
                        guard self.startCompletion != nil else { return }
                        if let error {
                            self.finishStart(error)
                            return
                        }
                        self.startEngine(clash: clash, warp: warp, relay: relay, home: home, ipv6Enabled: ipv6Enabled)
                    }
                }
            } catch {
                self.finishStart(error)
            }
        }
    }

    private func startEngine(clash: String, warp: String, relay: String, home: URL, ipv6Enabled: Bool) {
        do {
            let bridge = try PacketFlowBridge(flow: packetFlow, ipv6Enabled: ipv6Enabled)
            self.bridge = bridge
            var error: NSError?
            guard EngineStart(clash, warp, relay, home.path, Int(bridge.coreFD), ipv6Enabled, nil, &error) else {
                throw error ?? failure("Could not start Mihomo.")
            }
            bridge.start()
        } catch {
            close()
            finishStart(error)
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            var probeError: NSError?
            let report = EngineProbe(&probeError)
            let error = probeError
            self.lifecycle.async {
                guard self.startCompletion != nil else { return }
                if error == nil {
                    self.exit = report
                    self.finishStart(nil)
                } else {
                    self.close()
                    self.finishStart(error ?? self.failure("Could not verify the WARP exit."))
                }
            }
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        lifecycle.async {
            self.close()
            self.finishStart(self.failure("VPN connection cancelled."))
            completionHandler()
        }
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        lifecycle.async {
            completionHandler?(self.exit.map { Data($0.utf8) })
        }
    }

    private func close() {
        EngineStop()
        bridge?.close()
        bridge = nil
        exit = nil
    }

    private func finishStart(_ error: Error?) {
        let completion = startCompletion
        startCompletion = nil
        completion?(error)
    }

    private func settings() -> NEPacketTunnelNetworkSettings {
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "198.18.0.2")
        let ipv4 = NEIPv4Settings(addresses: ["198.18.0.1"], subnetMasks: ["255.255.255.252"])
        ipv4.includedRoutes = [NEIPv4Route.default()]
        settings.ipv4Settings = ipv4
        // Keep IPv6 routed to the extension so the bridge can drop it in IPv4-only mode.
        let ipv6 = NEIPv6Settings(addresses: ["fd12:2a4d:bee7::1"], networkPrefixLengths: [126])
        ipv6.includedRoutes = [NEIPv6Route.default()]
        settings.ipv6Settings = ipv6
        let dns = NEDNSSettings(servers: ["198.18.0.2"])
        dns.matchDomains = [""]
        settings.dnsSettings = dns
        settings.mtu = 1280
        return settings
    }

    private func failure(_ message: String) -> NSError {
        NSError(domain: "DualWARP.PacketTunnel", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
