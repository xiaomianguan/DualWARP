package engine

import (
	"context"
	"net"
	"time"

	C "github.com/metacubex/mihomo/constant"
)

const masqueTunnelDialTimeout = 12 * time.Second

type masqueTunnelProxy struct {
	C.Proxy
	lifetime context.Context
}

func (proxy masqueTunnelProxy) DialContext(ctx context.Context, metadata *C.Metadata) (C.Conn, error) {
	if metadata.Type != C.TUN {
		return proxy.Proxy.DialContext(ctx, metadata)
	}
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	// Mihomo gives TUN dials five seconds, which can expire while the
	// relayed MASQUE connection recovers. Keep the dial tied to this VPN.
	dialContext, cancel := context.WithTimeout(proxy.lifetime, masqueTunnelDialTimeout)
	defer cancel()
	return proxy.Proxy.DialContext(dialContext, metadata)
}

type masqueRelay struct {
	C.Proxy
}

func (relay masqueRelay) ListenPacketContext(ctx context.Context, metadata *C.Metadata) (C.PacketConn, error) {
	conn, err := relay.Proxy.ListenPacketContext(ctx, metadata)
	if err != nil {
		return nil, err
	}
	return masqueRelayPacketConn{PacketConn: conn}, nil
}

type masqueRelayPacketConn struct {
	C.PacketConn
}

func (conn masqueRelayPacketConn) ReadFrom(dst []byte) (int, net.Addr, error) {
	// QUIC reads with a fixed-sized buffer. Stream-based relays need room to
	// decode the complete datagram. Read it first, then apply UDP truncation.
	packet, release, addr, err := conn.WaitReadFrom()
	if release != nil {
		defer release()
	}
	if err != nil {
		return 0, addr, err
	}
	return copy(dst, packet), addr, nil
}
