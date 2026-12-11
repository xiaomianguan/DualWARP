package engine

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"errors"
	"net/netip"
	"strings"
)

// usque profile format. Keep the tunnel credentials only, excluding account
// tokens and license keys that may be present in an imported file.
type masqueProfile struct {
	PrivateKey string `json:"private_key"`
	PublicKey  string `json:"endpoint_pub_key"`
	Endpoint4  string `json:"endpoint_h2_v4,omitempty"`
	Endpoint6  string `json:"endpoint_h2_v6,omitempty"`
	QUIC4      string `json:"endpoint_v4,omitempty"`
	QUIC6      string `json:"endpoint_v6,omitempty"`
	Network    string `json:"network,omitempty"`
	Port       int    `json:"port,omitempty"`
	IPv4       string `json:"ipv4"`
	IPv6       string `json:"ipv6,omitempty"`
}

const (
	masqueH2Endpoint = "162.159.198.2"
	masqueH3Endpoint = "162.159.198.1"
)

func NormalizeMasqueProfile(source string) (string, error) {
	profile, err := parseMasqueProfile(source)
	if err != nil {
		return "", err
	}
	data, err := json.Marshal(profile)
	return string(data), err
}

func parseMasqueProfile(source string) (masqueProfile, error) {
	var profile masqueProfile
	invalid := errors.New("choose a MASQUE JSON profile with tunnel addresses and valid P-256 keys")
	if json.Unmarshal([]byte(source), &profile) != nil {
		return profile, invalid
	}
	privateDER, err := base64.StdEncoding.DecodeString(profile.PrivateKey)
	if err != nil {
		return profile, invalid
	}
	privateKey, err := x509.ParseECPrivateKey(privateDER)
	if err != nil || privateKey.Curve != elliptic.P256() {
		return profile, invalid
	}
	publicDER, err := masquePublicKey(profile.PublicKey)
	if err != nil {
		return profile, invalid
	}
	profile.PublicKey = base64.StdEncoding.EncodeToString(publicDER)

	ipv4, err := tunnelAddress(profile.IPv4)
	if err != nil || !ipv4.Is4() {
		return profile, invalid
	}
	profile.IPv4 = ipv4.String()
	if profile.IPv6 != "" {
		ipv6, err := tunnelAddress(profile.IPv6)
		if err != nil || !ipv6.Is6() || ipv6.Is4In6() {
			return profile, invalid
		}
		profile.IPv6 = ipv6.String()
	}
	if profile.Endpoint4 == "" && profile.Endpoint6 == "" {
		profile.Endpoint4 = masqueH2Endpoint
	}
	if profile.QUIC4 == "" && profile.QUIC6 == "" {
		profile.QUIC4 = masqueH3Endpoint
	}
	for _, endpoint := range []struct {
		address string
		isIPv4  bool
	}{
		{profile.Endpoint4, true}, {profile.QUIC4, true},
		{profile.Endpoint6, false}, {profile.QUIC6, false},
	} {
		if endpoint.address == "" {
			continue
		}
		address, err := netip.ParseAddr(endpoint.address)
		if err != nil || address.Is4() != endpoint.isIPv4 || address.Is4In6() || address.Zone() != "" {
			return profile, errors.New("the MASQUE endpoint has an invalid IP address")
		}
	}
	if profile.Network == "" {
		profile.Network = "h2"
	}
	if profile.Network != "h2" && profile.Network != "quic" {
		return profile, errors.New("the MASQUE transport must be HTTP/2 or HTTP/3")
	}
	if profile.Port < 0 || profile.Port > 65535 {
		return profile, errors.New("the MASQUE endpoint has an invalid port")
	}
	if profile.Port == 0 {
		profile.Port = 443
	}
	return profile, nil
}

func masquePublicKey(source string) ([]byte, error) {
	var data []byte
	if block, _ := pem.Decode([]byte(source)); block != nil {
		data = block.Bytes
	} else {
		decoded, err := base64.StdEncoding.DecodeString(source)
		if err != nil {
			return nil, err
		}
		data = decoded
	}
	key, err := x509.ParsePKIXPublicKey(data)
	if err != nil {
		return nil, err
	}
	if ec, ok := key.(*ecdsa.PublicKey); !ok || ec.Curve != elliptic.P256() {
		return nil, errors.New("the MASQUE peer key must be P-256")
	}
	return data, nil
}

func tunnelAddress(source string) (netip.Addr, error) {
	if strings.Contains(source, "/") {
		prefix, err := netip.ParsePrefix(source)
		return prefix.Addr(), err
	}
	addr, err := netip.ParseAddr(source)
	if err == nil && addr.Zone() != "" {
		return netip.Addr{}, errors.New("unexpected zone in tunnel address")
	}
	return addr, err
}

func masqueOutbound(source string) (map[string]any, error) {
	profile, err := parseMasqueProfile(source)
	if err != nil {
		return nil, err
	}
	v4, v6 := profile.Endpoint4, profile.Endpoint6
	if profile.Network == "quic" {
		v4, v6 = profile.QUIC4, profile.QUIC6
	}
	endpoint := v4
	if endpoint == "" {
		endpoint = v6
	}
	outbound := map[string]any{
		"name": warpName, "type": "masque", "network": profile.Network, "udp": true,
		"server": endpoint, "port": profile.Port, "mtu": 1280,
		"ip": profile.IPv4, "private-key": profile.PrivateKey, "public-key": profile.PublicKey,
	}
	if profile.IPv6 != "" {
		outbound["ipv6"] = profile.IPv6
	}
	return outbound, nil
}
