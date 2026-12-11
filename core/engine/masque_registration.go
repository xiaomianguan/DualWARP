package engine

import (
	"bytes"
	"crypto/ecdh"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/x509"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"time"
)

// Consumer registration followed by P-256 enrollment follows usque's
// Cloudflare client flow (Diniboy1123/usque, commit 6aa03fc).
const masqueRegistrationURL = "https://api.cloudflareclient.com/v0a4471/reg"

type masqueAccount struct {
	ID     string `json:"id"`
	Token  string `json:"token"`
	Config struct {
		Interface struct {
			Addresses struct {
				V4 string `json:"v4"`
				V6 string `json:"v6"`
			} `json:"addresses"`
		} `json:"interface"`
		Peers []struct {
			PublicKey string `json:"public_key"`
			Endpoint  struct {
				V4 string `json:"v4"`
				V6 string `json:"v6"`
			} `json:"endpoint"`
		} `json:"peers"`
	} `json:"config"`
}

// RegisterMasque registers a new consumer account after the app obtains consent.
func RegisterMasque() (string, error) {
	client := &http.Client{
		Timeout: 20 * time.Second,
		CheckRedirect: func(*http.Request, []*http.Request) error {
			return http.ErrUseLastResponse
		},
	}
	return registerMasque(client, masqueRegistrationURL)
}

func registerMasque(client *http.Client, registrationURL string) (string, error) {
	initial, err := ecdh.X25519().GenerateKey(rand.Reader)
	if err != nil {
		return "", errors.New("could not generate a WARP registration key")
	}
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return "", errors.New("could not generate a MASQUE key")
	}
	privateDER, err := x509.MarshalECPrivateKey(key)
	if err != nil {
		return "", errors.New("could not encode the MASQUE private key")
	}
	publicDER, err := x509.MarshalPKIXPublicKey(&key.PublicKey)
	if err != nil {
		return "", errors.New("could not encode the MASQUE public key")
	}
	var serial [8]byte
	if _, err := rand.Read(serial[:]); err != nil {
		return "", errors.New("could not generate a WARP device identifier")
	}

	account, err := masqueRequest(client, http.MethodPost, registrationURL, "", map[string]string{
		"key":           base64.StdEncoding.EncodeToString(initial.PublicKey().Bytes()),
		"install_id":    "",
		"fcm_token":     "",
		"tos":           time.Now().UTC().Format("2006-01-02T15:04:05.000-07:00"),
		"model":         "PC",
		"serial_number": hex.EncodeToString(serial[:]),
		"os_version":    "",
		"key_type":      "curve25519",
		"tunnel_type":   "wireguard",
		"locale":        "en_US",
	})
	if err != nil {
		return "", fmt.Errorf("WARP registration: %w", err)
	}
	if account.ID == "" || account.Token == "" {
		return "", errors.New("Cloudflare did not return valid WARP registration credentials")
	}
	enrolled, err := masqueRequest(
		client, http.MethodPatch, registrationURL+"/"+url.PathEscape(account.ID), account.Token,
		map[string]string{
			"key":         base64.StdEncoding.EncodeToString(publicDER),
			"key_type":    "secp256r1",
			"tunnel_type": "masque",
			"name":        "DualWARP",
		},
	)
	if err != nil {
		return "", fmt.Errorf("MASQUE key enrollment: %w", err)
	}
	if len(enrolled.Config.Peers) == 0 {
		return "", errors.New("Cloudflare did not return a MASQUE peer")
	}
	peer := enrolled.Config.Peers[0]
	quic4, _, _ := net.SplitHostPort(peer.Endpoint.V4)
	quic6, _, _ := net.SplitHostPort(peer.Endpoint.V6)
	data, err := json.Marshal(masqueProfile{
		PrivateKey: base64.StdEncoding.EncodeToString(privateDER),
		PublicKey:  peer.PublicKey,
		Endpoint4:  masqueH2Endpoint,
		QUIC4:      quic4,
		QUIC6:      quic6,
		IPv4:       enrolled.Config.Interface.Addresses.V4,
		IPv6:       enrolled.Config.Interface.Addresses.V6,
	})
	if err != nil {
		return "", errors.New("could not encode the MASQUE profile")
	}
	return NormalizeMasqueProfile(string(data))
}

func masqueRequest(client *http.Client, method, endpoint, token string, body map[string]string) (masqueAccount, error) {
	var account masqueAccount
	data, err := json.Marshal(body)
	if err != nil {
		return account, errors.New("could not encode the Cloudflare request")
	}
	request, err := http.NewRequest(method, endpoint, bytes.NewReader(data))
	if err != nil {
		return account, errors.New("could not create the Cloudflare request")
	}
	request.Header.Set("Content-Type", "application/json; charset=UTF-8")
	request.Header.Set("User-Agent", "WARP for Android")
	request.Header.Set("CF-Client-Version", "a-6.35-4471")
	if token != "" {
		request.Header.Set("Authorization", "Bearer "+token)
	}
	response, err := client.Do(request)
	if err != nil {
		return account, errors.New("could not reach Cloudflare")
	}
	defer response.Body.Close()
	if response.StatusCode < 200 || response.StatusCode >= 300 {
		return account, fmt.Errorf("Cloudflare declined the request (HTTP %d)", response.StatusCode)
	}
	if err := json.NewDecoder(io.LimitReader(response.Body, 256*1024)).Decode(&account); err != nil {
		return account, errors.New("Cloudflare returned an invalid response")
	}
	return account, nil
}
