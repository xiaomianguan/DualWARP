import Darwin
import Foundation
import NetworkExtension

// sing-tun's Darwin transport uses a four-byte network-order address family
// prefix. A datagram pair preserves packet boundaries without private utun APIs.
final class PacketFlowBridge {
    private static let socketBufferSize: Int32 = 256 * 1024
    let coreFD: Int32
    private let flow: NEPacketTunnelFlow
    private let ipv6Enabled: Bool
    private let bridgeFD: Int32
    private let queue = DispatchQueue(label: "cc.wuersan008.dualwarp.packet-flow")
    private let reader: DispatchSourceRead
    private var running = true
    private var receiveBuffer = [UInt8](repeating: 0, count: 65539)

    init(flow: NEPacketTunnelFlow, ipv6Enabled: Bool) throws {
        var fds: [Int32] = [-1, -1]
        guard socketpair(AF_UNIX, SOCK_DGRAM, 0, &fds) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        coreFD = fds[0]
        bridgeFD = fds[1]
        self.flow = flow
        self.ipv6Enabled = ipv6Enabled
        reader = DispatchSource.makeReadSource(fileDescriptor: bridgeFD, queue: queue)
        // PacketFlow delivers batches. The default Unix datagram receive queue
        // can fill after just a few packets while the other endpoint is busy.
        var bufferSize = Self.socketBufferSize
        for fd in fds {
            _ = setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &bufferSize, socklen_t(MemoryLayout<Int32>.size))
            _ = setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &bufferSize, socklen_t(MemoryLayout<Int32>.size))
        }
        _ = fcntl(bridgeFD, F_SETFL, O_NONBLOCK)
        var enabled: Int32 = 1
        _ = setsockopt(bridgeFD, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size))
        reader.setEventHandler { [weak self] in self?.deliverToSystem() }
        reader.resume()
    }

    func start() {
        queue.async { self.readFromSystem() }
    }

    func close() {
        queue.sync {
            guard running else { return }
            running = false
            reader.cancel()
            Darwin.close(bridgeFD)
            Darwin.close(coreFD)
        }
    }

    private func readFromSystem() {
        guard running else { return }
        flow.readPackets { [weak self] packets, protocols in
            guard let self else { return }
            self.queue.async {
                guard self.running else { return }
                for (packet, number) in zip(packets, protocols) {
                    guard self.accepts(number.int32Value) else { continue }
                    var family = number.uint32Value.bigEndian
                    var framed = withUnsafeBytes(of: &family) { Data($0) }
                    framed.append(packet)
                    framed.withUnsafeBytes { bytes in
                        _ = send(self.bridgeFD, bytes.baseAddress, bytes.count, 0)
                    }
                }
                self.readFromSystem()
            }
        }
    }

    private func deliverToSystem() {
        guard running else { return }
        var packets: [Data] = []
        var protocols: [NSNumber] = []
        for _ in 0..<32 {
            let count = receiveBuffer.withUnsafeMutableBytes { recv(bridgeFD, $0.baseAddress, $0.count, 0) }
            if count <= 0 { break }
            guard count > 4 else { continue }
            let family = receiveBuffer.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
            guard accepts(Int32(bitPattern: family)) else { continue }
            packets.append(Data(receiveBuffer[4..<count]))
            protocols.append(NSNumber(value: family))
        }
        if !packets.isEmpty { _ = flow.writePackets(packets, withProtocols: protocols) }
    }

    private func accepts(_ family: Int32) -> Bool {
        family == AF_INET || (ipv6Enabled && family == AF_INET6)
    }
}
