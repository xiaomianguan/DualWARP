// Package engine is the mobile binding for DualWARP's in-process VPN.
package engine

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/netip"
	"os"
	"runtime"
	"runtime/debug"
	"strings"
	"sync"
	"sync/atomic"
	"syscall"
	"time"

	"github.com/metacubex/mihomo/component/dialer"
	"github.com/metacubex/mihomo/config"
	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/hub/executor"
	LC "github.com/metacubex/mihomo/listener/config"
	"github.com/metacubex/mihomo/listener/sing_tun"
	"github.com/metacubex/mihomo/tunnel"
	"github.com/metacubex/mihomo/tunnel/statistic"
	"golang.org/x/sys/unix"
)

const mtu = 1280

var (
	mu            sync.Mutex
	current       *session
	protectOnce   sync.Once
	activeProtect atomic.Pointer[SocketProtector]
	relayTesting  atomic.Bool
)

type SocketProtector interface {
	Protect(fd int) bool
}

type session struct {
	listener                   *sing_tun.Listener
	config                     *config.Config
	ctx                        context.Context
	cancel                     context.CancelFunc
	startUpload, startDownload int64
}

// Start duplicates the descriptor. The caller retains ownership of fd.
func Start(clash, warp, relay, home string, fd int, ipv6Enabled bool, protector SocketProtector) error {
	mu.Lock()
	defer mu.Unlock()
	if current != nil {
		return errors.New("the tunnel is already running")
	}
	if runtime.GOOS == "ios" {
		debug.SetMemoryLimit(36 << 20)
	}
	body, needsRelayUDP, err := compose(clash, warp, relay, ipv6Enabled)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(home, 0700); err != nil {
		return errors.New("could not prepare VPN storage")
	}
	C.SetHomeDir(home)
	cfg, err := config.Parse(body)
	if err != nil {
		return errors.New("Mihomo could not load the Clash or WARP configuration")
	}
	if relayProxy := cfg.Proxies[relay]; needsRelayUDP && relayProxy != nil && cfg.Proxies[warpName].Type() == C.Masque {
		cfg.Proxies[relay] = masqueRelay{Proxy: relayProxy}
	}
	if protector != nil {
		activeProtect.Store(&protector)
		protectOnce.Do(func() { dialer.DefaultSocketHook = protectSocket })
	}
	ctx, cancel := context.WithCancel(context.Background())
	if warpProxy := cfg.Proxies[warpName]; runtime.GOOS == "ios" && warpProxy.Type() == C.Masque {
		cfg.Proxies[warpName] = masqueTunnelProxy{Proxy: warpProxy, lifetime: ctx}
	}
	executor.ApplyConfig(cfg, true)
	up, down := statistic.DefaultManager.Total()
	running := &session{config: cfg, ctx: ctx, cancel: cancel, startUpload: up, startDownload: down}
	relayProxy := cfg.Proxies[relay]
	if relayProxy == nil || (needsRelayUDP && !relayProxy.SupportUDP()) {
		running.close()
		return errors.New("the selected Clash relay does not support UDP")
	}
	if relayProxy.Type() == C.Direct || relayProxy.Type() == C.Compatible {
		running.close()
		return errors.New("select a remote Clash relay for the first hop")
	}
	ownedFD, err := unix.FcntlInt(uintptr(fd), unix.F_DUPFD_CLOEXEC, 3)
	if err != nil {
		running.close()
		return errors.New("could not open the system tunnel descriptor")
	}
	options := LC.Tun{
		Enable:                true,
		FileDescriptor:        ownedFD,
		Stack:                 C.TunMips,
		DNSMode:               "disabled",
		DNSHijack:             []string{"any:53", "tcp://any:53"},
		MTU:                   mtu,
		Inet4Address:          []netip.Prefix{netip.MustParsePrefix("198.18.0.1/30")},
		DisableICMPForwarding: true,
	}
	if ipv6Enabled {
		options.Inet6Address = []netip.Prefix{netip.MustParsePrefix("fd12:2a4d:bee7::1/126")}
	}
	listener, err := sing_tun.New(options, tunnel.Tunnel)
	if err != nil {
		// The listener closes the descriptor if it has already adopted it.
		if _, check := unix.FcntlInt(uintptr(ownedFD), unix.F_GETFD, 0); check == nil {
			_ = unix.Close(ownedFD)
		}
		running.close()
		return fmt.Errorf("could not start the Mihomo packet tunnel: %w", err)
	}
	running.listener = listener
	current = running
	return nil
}

// TrafficStats describes the running tunnel's throughput and session totals.
type TrafficStats struct {
	Upload, Download           int64
	UploadTotal, DownloadTotal int64
}

func Traffic() *TrafficStats {
	mu.Lock()
	defer mu.Unlock()
	if current == nil {
		return nil
	}
	up, down := statistic.DefaultManager.Now()
	totalUp, totalDown := statistic.DefaultManager.Total()
	return &TrafficStats{
		Upload:        up,
		Download:      down,
		UploadTotal:   max(0, totalUp-current.startUpload),
		DownloadTotal: max(0, totalDown-current.startDownload),
	}
}

func protectSocket(_, _ string, socket syscall.RawConn) error {
	protector := activeProtect.Load()
	if protector == nil {
		if relayTesting.Load() {
			return nil
		}
		return errors.New("the Android VPN is inactive")
	}
	var protected bool
	if err := socket.Control(func(fd uintptr) { protected = (*protector).Protect(int(fd)) }); err != nil {
		return err
	}
	if !protected {
		return errors.New("could not protect the outbound VPN socket")
	}
	return nil
}

// Probe verifies the WARP egress over the same outbound used by device flows.
func Probe() (string, error) {
	mu.Lock()
	running := current
	mu.Unlock()
	if running == nil {
		return "", errors.New("the tunnel is inactive")
	}
	ctx, cancel := context.WithTimeout(running.ctx, 20*time.Second)
	defer cancel()
	transport := &http.Transport{
		DialContext: func(ctx context.Context, _, _ string) (net.Conn, error) {
			return running.config.Proxies[warpName].DialContext(ctx, &C.Metadata{
				NetWork: C.TCP,
				DstIP:   netip.MustParseAddr("1.1.1.1"),
				DstPort: 443,
			})
		},
		DisableKeepAlives: true,
	}
	defer transport.CloseIdleConnections()
	client := &http.Client{Transport: transport, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, "https://1.1.1.1/cdn-cgi/trace", nil)
	if err != nil {
		return "", err
	}
	response, err := client.Do(request)
	if err != nil {
		if running.config.Proxies[warpName].Type() == C.Masque {
			return "", fmt.Errorf("WARP over MASQUE: %w", err)
		}
		return "", errors.New("WARP did not respond through this relay. Check the relay's UDP support and try again")
	}
	defer response.Body.Close()
	body, err := io.ReadAll(io.LimitReader(response.Body, 4096))
	if err != nil || response.StatusCode != http.StatusOK {
		return "", errors.New("could not verify the WARP exit")
	}
	values := make(map[string]string)
	for _, line := range strings.Split(string(body), "\n") {
		if key, value, ok := strings.Cut(line, "="); ok {
			values[key] = value
		}
	}
	if values["warp"] != "on" && values["warp"] != "plus" {
		return "", errors.New("Cloudflare could not confirm WARP on this connection")
	}
	ip, err := netip.ParseAddr(values["ip"])
	if err != nil {
		return "", errors.New("Cloudflare did not report a valid exit IP")
	}
	loc := values["loc"]
	if len(loc) != 2 || loc[0] < 'A' || loc[0] > 'Z' || loc[1] < 'A' || loc[1] > 'Z' {
		return ip.String(), nil
	}
	return fmt.Sprintf("%s · %s", loc, ip), nil
}

func Stop() {
	mu.Lock()
	defer mu.Unlock()
	if current != nil {
		current.close()
		current = nil
	}
}

func (s *session) close() {
	s.cancel()
	tunnel.OnSuspend()
	if s.listener != nil {
		_ = s.listener.Close()
	}
	closeConfig(s.config)
	activeProtect.Store(nil)
}

func closeConfig(cfg *config.Config) {
	for _, provider := range cfg.Providers {
		if closer, ok := provider.(io.Closer); ok {
			_ = closer.Close()
		}
	}
	for _, proxy := range cfg.Proxies {
		_ = proxy.Close()
	}
	executor.Shutdown()
}
