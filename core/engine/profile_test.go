package engine

import (
	"encoding/base64"
	"fmt"
	"testing"

	"github.com/metacubex/mihomo/config"
	"go.yaml.in/yaml/v3"
)

func TestComposeKeepsDeviceTrafficOnWARP(t *testing.T) {
	clash := `mixed-port: 7890
external-controller: 0.0.0.0:9090
rules: ["MATCH,DIRECT"]
proxies:
  - {name: Remote, type: socks5, server: 192.0.2.10, port: 1080, udp: true}
proxy-groups:
  - {name: Region, type: select, proxies: [DIRECT, Remote]}
`
	key := base64.StdEncoding.EncodeToString(make([]byte, 32))
	warp := fmt.Sprintf(`[Interface]
PrivateKey = %s
Address = 172.16.0.2/32, 2606:4700:110:1::2/128
[Peer]
PublicKey = %s
Endpoint = engage.cloudflareclient.com:2408
Reserved = 1, 2, 3
`, key, key)
	body, needsRelayUDP, err := compose(clash, warp, "Region", true)
	if err != nil {
		t.Fatal(err)
	}
	cfg, err := config.Parse(body)
	if err != nil {
		t.Fatal(err)
	}
	if !needsRelayUDP || len(cfg.Rules) != 1 || cfg.Rules[0].Adapter() != warpName {
		t.Fatal("device traffic must go to WARP, independent of imported rules")
	}
	if cfg.General.MixedPort != 0 || !cfg.DNS.Enable {
		t.Fatal("the app must own the listeners and DNS settings")
	}
	servers := cfg.DNS.NameServer
	if len(servers) != 2 || servers[0].Net != "" || servers[1].Net != "https" ||
		servers[0].ProxyName != warpName || servers[1].ProxyName != warpName {
		t.Fatalf("expected UDP and HTTPS resolvers inside WARP, got %+v", servers)
	}
	chain := cfg.Proxies[warpName].ProxyInfo().DialerProxy
	if chain != "Region" || !cfg.Proxies["Region"].SupportUDP() {
		t.Fatalf("expected the selected UDP-capable relay, got %q", chain)
	}
	checkIPv4Only(t, clash, warp, "Region")
}

func checkIPv4Only(t *testing.T, clash, warp, relay string) {
	t.Helper()
	body, _, err := compose(clash, warp, relay, false)
	if err != nil {
		t.Fatal(err)
	}
	var raw struct {
		IPv6    *bool            `yaml:"ipv6"`
		Proxies []map[string]any `yaml:"proxies"`
	}
	if err := yaml.Unmarshal(body, &raw); err != nil {
		t.Fatal(err)
	}
	outbound := raw.Proxies[len(raw.Proxies)-1]
	if raw.IPv6 == nil || *raw.IPv6 || outbound["ipv6"] != nil || outbound["ip"] == nil {
		t.Fatal("expected IPv4-only WARP and the global IPv6 setting disabled")
	}
	cfg, err := config.Parse(body)
	if err != nil {
		t.Fatal(err)
	}
	if cfg.DNS.IPv6 || !cfg.DNS.Enable {
		t.Fatal("expected the tunnel DNS resolver on with AAAA resolution disabled")
	}
}
