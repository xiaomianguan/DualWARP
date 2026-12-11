package engine

import (
	"bytes"
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"io"
	"net"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/metacubex/mihomo/config"
	C "github.com/metacubex/mihomo/constant"
	"go.yaml.in/yaml/v3"
)

type masqueTunnelTestProxy struct {
	C.Proxy
	dial func(context.Context) error
}

func (proxy masqueTunnelTestProxy) DialContext(ctx context.Context, _ *C.Metadata) (C.Conn, error) {
	return nil, proxy.dial(ctx)
}

func TestMasqueTunnelDialUsesVPNLifetime(t *testing.T) {
	lifetime, stop := context.WithCancel(context.Background())
	defer stop()
	shortDial, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	shortDeadline, _ := shortDial.Deadline()
	proxy := masqueTunnelProxy{lifetime: lifetime, Proxy: masqueTunnelTestProxy{dial: func(ctx context.Context) error {
		deadline, ok := ctx.Deadline()
		if !ok || !deadline.After(shortDeadline) {
			t.Fatalf("expected more time for the relayed dial, got %v", deadline)
		}
		stop()
		return ctx.Err()
	}}}
	if _, err := proxy.DialContext(shortDial, &C.Metadata{Type: C.TUN}); err != context.Canceled {
		t.Fatalf("expected the iOS VPN shutdown to cancel the dial, got %v", err)
	}
}

type masqueRelayTestConn struct {
	C.PacketConn
	read func() ([]byte, func(), net.Addr, error)
}

func (conn masqueRelayTestConn) WaitReadFrom() ([]byte, func(), net.Addr, error) {
	return conn.read()
}

func TestMasqueRelayReadsWholeDatagramBeforeTruncating(t *testing.T) {
	addr := &net.UDPAddr{IP: net.IPv4(192, 0, 2, 1), Port: 443}
	packets := [][]byte{bytes.Repeat([]byte{0xa5}, 1472), []byte("next packet")}
	reads := 0
	releases := 0
	conn := masqueRelayPacketConn{PacketConn: masqueRelayTestConn{read: func() ([]byte, func(), net.Addr, error) {
		if reads == len(packets) {
			return nil, nil, nil, io.EOF
		}
		packet := packets[reads]
		reads++
		return packet, func() { releases++ }, addr, nil
	}}}
	buffer := make([]byte, 1452)
	for i, packet := range packets {
		n, gotAddr, err := conn.ReadFrom(buffer)
		if err != nil || gotAddr != addr || !bytes.Equal(buffer[:n], packet[:min(len(packet), len(buffer))]) {
			t.Fatalf("read %d: got %d bytes from %v, error %v", i, n, gotAddr, err)
		}
		if releases != i+1 {
			t.Fatalf("read %d: packet buffer was not released", i)
		}
	}
	if n, _, err := conn.ReadFrom(buffer); n != 0 || err != io.EOF {
		t.Fatalf("got %d bytes, error %v, want EOF", n, err)
	}
}

type masqueTestTransport func(*http.Request) (*http.Response, error)

func (transport masqueTestTransport) RoundTrip(request *http.Request) (*http.Response, error) {
	return transport(request)
}

func TestMasqueRegistrationAndTCPRelay(t *testing.T) {
	peer, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	publicDER, err := x509.MarshalPKIXPublicKey(&peer.PublicKey)
	if err != nil {
		t.Fatal(err)
	}
	peerPEM := pem.EncodeToMemory(&pem.Block{Type: "PUBLIC KEY", Bytes: publicDER})
	registrationURL := "https://warp.example.test/reg"
	var calls []string
	client := &http.Client{Transport: masqueTestTransport(func(request *http.Request) (*http.Response, error) {
		calls = append(calls, request.Method)
		var payload map[string]string
		if err := json.NewDecoder(request.Body).Decode(&payload); err != nil {
			t.Fatal(err)
		}
		response := "{}"
		switch request.Method {
		case http.MethodPost:
			if request.URL.String() != registrationURL || payload["tunnel_type"] != "wireguard" {
				t.Fatal("expected consumer device registration")
			}
			response = `{"id":"fixture","token":"temporary"}`
		case http.MethodPatch:
			if request.URL.String() != registrationURL+"/fixture" ||
				request.Header.Get("Authorization") != "Bearer temporary" ||
				payload["key_type"] != "secp256r1" || payload["tunnel_type"] != "masque" {
				t.Fatal("expected authenticated MASQUE key enrollment")
			}
			der, err := base64.StdEncoding.DecodeString(payload["key"])
			if err != nil {
				t.Fatal(err)
			}
			if _, err := masquePublicKey(base64.StdEncoding.EncodeToString(der)); err != nil {
				t.Fatal(err)
			}
			body, err := json.Marshal(map[string]any{
				"config": map[string]any{
					"interface": map[string]any{"addresses": map[string]string{"v4": "172.16.0.2"}},
					"peers":     []map[string]string{{"public_key": string(peerPEM)}},
				},
			})
			if err != nil {
				t.Fatal(err)
			}
			response = string(body)
		default:
			t.Fatal("unexpected request")
		}
		return &http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(response)), Header: make(http.Header)}, nil
	})}

	profile, err := registerMasque(client, registrationURL)
	if err != nil {
		t.Fatal(err)
	}
	if strings.Join(calls, ",") != "POST,PATCH" || strings.Contains(profile, "temporary") {
		t.Fatal("expected one registration and enrollment without persisting the temporary token")
	}

	clash := `proxies:
  - {name: TCP relay, type: http, server: 192.0.2.10, port: 8080}
`
	body, needsRelayUDP, err := compose(clash, profile, "TCP relay", true)
	if err != nil {
		t.Fatal(err)
	}
	var raw struct {
		Proxies []map[string]any `yaml:"proxies"`
	}
	if err := yaml.Unmarshal(body, &raw); err != nil {
		t.Fatal(err)
	}
	warp := raw.Proxies[1]
	if warp["network"] != "h2" || warp["port"] != 443 || warp["dialer-proxy"] != "TCP relay" || warp["udp"] != true {
		t.Fatal("expected WARP over TCP/443 through the relay, with inner UDP enabled")
	}
	cfg, err := config.Parse(body)
	if err != nil {
		t.Fatal(err)
	}
	if needsRelayUDP || cfg.Proxies["TCP relay"].SupportUDP() || cfg.Proxies[warpName].Type() != C.Masque ||
		len(cfg.Rules) != 1 || cfg.Rules[0].Adapter() != warpName {
		t.Fatal("expected a TCP-only relay with device traffic routed through MASQUE")
	}

	quicProfile, err := parseMasqueProfile(profile)
	if err != nil {
		t.Fatal(err)
	}
	quicProfile.Network = "quic"
	quicProfile.IPv6 = "2606:4700:110:1::2"
	quicJSON, err := json.Marshal(quicProfile)
	if err != nil {
		t.Fatal(err)
	}
	body, needsRelayUDP, err = compose(clash, string(quicJSON), "TCP relay", true)
	if err != nil {
		t.Fatal(err)
	}
	if err := yaml.Unmarshal(body, &raw); err != nil {
		t.Fatal(err)
	}
	warp = raw.Proxies[1]
	if !needsRelayUDP || warp["network"] != "quic" || warp["server"] != masqueH3Endpoint ||
		warp["dialer-proxy"] != "TCP relay" || warp["ipv6"] != quicProfile.IPv6 {
		t.Fatal("expected WARP over HTTP/3 to use the QUIC endpoint and require relay UDP")
	}

	checkIPv4Only(t, clash, string(quicJSON), "TCP relay")
}
