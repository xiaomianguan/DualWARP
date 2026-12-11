package engine

import (
	"context"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/metacubex/mihomo/adapter"
	"github.com/metacubex/mihomo/adapter/outbound"
	C "github.com/metacubex/mihomo/constant"
)

// Talk to a local fixture through Mihomo's standard URL test without depending
// on an external relay or service in the test suite.
type fixtureRelay struct{ *outbound.Direct }

func (fixtureRelay) Type() C.AdapterType { return C.Socks5 }

func TestCheckRelayRequiresExpectedHTTPResponse(t *testing.T) {
	fixture := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/generate_204" {
			w.WriteHeader(http.StatusNoContent)
		} else {
			w.WriteHeader(http.StatusServiceUnavailable)
		}
	}))
	defer fixture.Close()

	ctx := context.Background()
	proxy := adapter.NewProxy(fixtureRelay{outbound.NewDirect()})
	if got := checkRelay(ctx, proxy, fixture.URL+"/generate_204"); got <= 0 {
		t.Fatalf("healthy relay returned %d ms", got)
	}
	if got := checkRelay(ctx, proxy, fixture.URL+"/unavailable"); got != 0 {
		t.Fatalf("unexpected HTTP status was counted as %d ms", got)
	}
	if got := checkRelay(ctx, adapter.NewProxy(outbound.NewDirect()), fixture.URL+"/generate_204"); got != 0 {
		t.Fatalf("direct routing was counted as a relay result of %d ms", got)
	}
}

func TestCancelKeepsInterruptedRelayUntested(t *testing.T) {
	listener, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	connections := make(chan net.Conn, 1)
	go func() {
		if conn, err := listener.Accept(); err == nil {
			connections <- conn
		}
	}()

	profile := fmt.Sprintf(`proxies:
  - {name: Pending, type: socks5, server: 127.0.0.1, port: %d}
`, listener.Addr().(*net.TCPAddr).Port)
	batch := StartRelayTest(profile, `["Pending"]`, t.TempDir())
	defer batch.Cancel()
	select {
	case conn := <-connections:
		batch.Cancel()
		_ = conn.Close()
	case <-time.After(5 * time.Second):
		t.Fatal("relay test did not reach the SOCKS listener")
	}

	deadline := time.After(5 * time.Second)
	ticker := time.NewTicker(10 * time.Millisecond)
	defer ticker.Stop()
	for {
		select {
		case <-deadline:
			t.Fatal("cancelled relay test did not finish")
		case <-ticker.C:
			var state relayTestState
			if err := json.Unmarshal([]byte(batch.Snapshot()), &state); err != nil {
				t.Fatal(err)
			}
			if !state.Finished {
				continue
			}
			if len(state.Results) != 0 || state.Error != "" {
				t.Fatalf("cancelled probe was recorded: %+v", state)
			}
			return
		}
	}
}
