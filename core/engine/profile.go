package engine

import (
	"encoding/base64"
	"errors"
	"net"
	"net/netip"
	"path/filepath"
	"strconv"
	"strings"

	"go.yaml.in/yaml/v3"
)

const warpName = "__dualwarp_cloudflare__"

type relayConfig struct {
	Proxies   []map[string]any          `yaml:"proxies"`
	Groups    []map[string]any          `yaml:"proxy-groups"`
	Providers map[string]map[string]any `yaml:"proxy-providers"`
	names     map[string]bool
}

// The app owns the inbounds and routes for both the VPN and relay checks.
func readRelays(clash string) (*relayConfig, error) {
	var input relayConfig
	if err := yaml.Unmarshal([]byte(clash), &input); err != nil {
		return nil, errors.New("could not parse the Clash relay definitions")
	}
	for _, provider := range input.Providers {
		if path, _ := provider["path"].(string); path != "" && !filepath.IsLocal(path) {
			return nil, errors.New("Clash proxy provider paths must be relative to the VPN profile storage")
		}
	}
	input.names = make(map[string]bool)
	for _, entries := range [][]map[string]any{input.Proxies, input.Groups} {
		for _, entry := range entries {
			name, _ := entry["name"].(string)
			if name == warpName {
				return nil, errors.New("a proxy name is reserved by DualWARP")
			}
			input.names[name] = name != ""
		}
	}
	for _, proxy := range input.Proxies {
		if proxy["type"] == "direct" {
			proxy["type"] = "reject"
		}
	}
	for _, group := range input.Groups {
		group["empty-fallback"] = "REJECT"
		filter, _ := group["exclude-filter"].(string)
		if filter != "" {
			filter += "|"
		}
		group["exclude-filter"] = filter + "^" + warpName + "$"
		if names, ok := group["proxies"].([]any); ok {
			filtered := make([]any, 0, len(names))
			for _, name := range names {
				if label, ok := name.(string); !ok || (label != "DIRECT" && label != "PASS" && label != "COMPATIBLE") {
					filtered = append(filtered, name)
				}
			}
			if len(filtered) == 0 {
				filtered = append(filtered, "REJECT")
			}
			group["proxies"] = filtered
		}
	}
	return &input, nil
}

func (input *relayConfig) fields() map[string]any {
	return map[string]any{
		"mode":              "rule",
		"ipv6":              true,
		"log-level":         "silent",
		"find-process-mode": "off",
		"proxies":           input.Proxies,
		"proxy-groups":      input.Groups,
		"proxy-providers":   input.Providers,
		"rules":             []string{"MATCH,REJECT"},
	}
}

func compose(clash, warp, relay string, ipv6Enabled bool) ([]byte, bool, error) {
	input, err := readRelays(clash)
	if err != nil {
		return nil, false, err
	}
	if !input.names[relay] {
		return nil, false, errors.New("select a relay from the Clash profile")
	}
	parseWARP := wireGuardOutbound
	if strings.HasPrefix(strings.TrimSpace(warp), "{") {
		parseWARP = masqueOutbound
	}
	outbound, err := parseWARP(warp)
	if err != nil {
		return nil, false, err
	}
	outbound["dialer-proxy"] = relay
	fields := input.fields()
	if !ipv6Enabled {
		delete(outbound, "ipv6")
		fields["ipv6"] = false
	}
	fields["proxies"] = append(input.Proxies, outbound)
	fields["rules"] = []string{"MATCH," + warpName}
	fields["dns"] = map[string]any{
		"enable":                  true,
		"ipv6":                    outbound["ipv6"] != nil,
		"use-hosts":               false,
		"use-system-hosts":        false,
		"enhanced-mode":           "redir-host",
		"default-nameserver":      []string{"https://1.1.1.1/dns-query"},
		"proxy-server-nameserver": []string{"https://1.1.1.1/dns-query"},
		// UDP avoids a second TLS handshake inside WARP. Mihomo races it with
		// DoH so DNS still works when UDP is slow or unavailable.
		"nameserver": []string{
			"udp://1.1.1.1#" + warpName,
			"https://1.0.0.1/dns-query#" + warpName,
		},
	}
	body, err := yaml.Marshal(fields)
	return body, outbound["network"] != "h2", err
}

func wireGuardOutbound(source string) (map[string]any, error) {
	bad := errors.New("invalid WARP WireGuard profile")
	sections := map[string]map[string]string{}
	var current map[string]string
	for _, line := range strings.Split(source, "\n") {
		value, _, _ := strings.Cut(line, "#")
		value = strings.TrimSpace(value)
		if value == "" || strings.HasPrefix(value, ";") {
			continue
		}
		if strings.HasPrefix(value, "[") && strings.HasSuffix(value, "]") {
			name := strings.ToLower(value[1 : len(value)-1])
			if sections[name] != nil || (name != "interface" && name != "peer") {
				return nil, bad
			}
			current = make(map[string]string)
			sections[name] = current
			continue
		}
		key, value, ok := strings.Cut(value, "=")
		if !ok || current == nil {
			return nil, bad
		}
		current[strings.ToLower(strings.TrimSpace(key))] = strings.TrimSpace(value)
	}
	local, peer := sections["interface"], sections["peer"]
	if !wireGuardKey(local["privatekey"]) || !wireGuardKey(peer["publickey"]) {
		return nil, bad
	}
	server, portText, err := net.SplitHostPort(peer["endpoint"])
	port, portErr := strconv.ParseUint(portText, 10, 16)
	if err != nil || portErr != nil || port == 0 || server == "" {
		return nil, errors.New("the WARP endpoint must include a host and UDP port")
	}
	outbound := map[string]any{
		"name": warpName, "type": "wireguard", "udp": true,
		"private-key": local["privatekey"], "public-key": peer["publickey"],
		"server": server, "port": int(port), "mtu": 1280,
		"persistent-keepalive": 25,
	}
	for _, item := range strings.Split(local["address"], ",") {
		value := strings.TrimSpace(item)
		addr, _, _ := strings.Cut(value, "/")
		ip, err := netip.ParseAddr(addr)
		if err != nil || ip.Zone() != "" {
			return nil, errors.New("the WARP profile has an invalid tunnel address")
		}
		if ip.Is4() {
			outbound["ip"] = ip.String()
		} else {
			outbound["ipv6"] = ip.String()
		}
	}
	if outbound["ip"] == nil {
		return nil, errors.New("the WARP profile needs an IPv4 tunnel address")
	}
	if psk := peer["presharedkey"]; psk != "" {
		if !wireGuardKey(psk) {
			return nil, bad
		}
		outbound["pre-shared-key"] = psk
	}
	reserved := peer["reserved"]
	if reserved == "" {
		reserved = local["reserved"]
	}
	if reserved != "" {
		values := strings.Split(strings.Trim(reserved, "[]"), ",")
		if len(values) != 3 {
			return nil, bad
		}
		bytes := make([]int, 0, 3)
		for _, value := range values {
			n, err := strconv.ParseUint(strings.TrimSpace(value), 10, 8)
			if err != nil {
				return nil, bad
			}
			bytes = append(bytes, int(n))
		}
		outbound["reserved"] = bytes
	}
	return outbound, nil
}

func wireGuardKey(value string) bool {
	key, err := base64.StdEncoding.DecodeString(value)
	return err == nil && len(key) == 32
}
