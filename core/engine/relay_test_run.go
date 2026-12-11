package engine

import (
	"context"
	"encoding/json"
	"errors"
	"os"
	"sync"
	"time"

	"github.com/metacubex/mihomo/common/utils"
	"github.com/metacubex/mihomo/config"
	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/hub/executor"
	"github.com/metacubex/mihomo/tunnel"
	"go.yaml.in/yaml/v3"
)

const relayCheckURL = "https://cp.cloudflare.com/generate_204"

var relayCheckStatus, _ = utils.NewUnsignedRanges[uint16]("204")

// RelayTest runs an offline batch of Mihomo URL tests and exposes its progress
// to the app independently of the VPN service.
type RelayTest struct {
	mu     sync.Mutex
	state  relayTestState
	cancel context.CancelFunc
}

type relayTestState struct {
	Results  map[string]int `json:"results"`
	Finished bool           `json:"finished"`
	Error    string         `json:"error,omitempty"`
}

func StartRelayTest(clash, namesJSON, home string) *RelayTest {
	ctx, cancel := context.WithCancel(context.Background())
	test := &RelayTest{
		state:  relayTestState{Results: make(map[string]int)},
		cancel: cancel,
	}
	go func() {
		defer cancel()
		err := test.run(ctx, clash, namesJSON, home)
		test.mu.Lock()
		defer test.mu.Unlock()
		if err != nil && ctx.Err() == nil {
			test.state.Error = err.Error()
		}
		test.state.Finished = true
	}()
	return test
}

func (test *RelayTest) Cancel() {
	test.cancel()
}

func (test *RelayTest) Snapshot() string {
	test.mu.Lock()
	defer test.mu.Unlock()
	data, _ := json.Marshal(test.state)
	return string(data)
}

func (test *RelayTest) run(ctx context.Context, clash, namesJSON, home string) error {
	mu.Lock()
	defer mu.Unlock()
	if ctx.Err() != nil {
		return nil
	}
	if current != nil {
		return errors.New("disconnect the VPN before testing relays")
	}
	var names []string
	if err := json.Unmarshal([]byte(namesJSON), &names); err != nil || len(names) == 0 {
		return errors.New("select at least one relay to test")
	}
	input, err := readRelays(clash)
	if err != nil {
		return err
	}
	body, err := yaml.Marshal(input.fields())
	if err != nil {
		return errors.New("could not prepare the relay test")
	}
	if err := os.MkdirAll(home, 0700); err != nil {
		return errors.New("could not prepare relay test storage")
	}
	C.SetHomeDir(home)
	cfg, err := config.Parse(body)
	if err != nil {
		return errors.New("Mihomo could not load the Clash configuration")
	}

	relayTesting.Store(true)
	defer relayTesting.Store(false)
	executor.ApplyConfig(cfg, true)
	defer func() {
		tunnel.OnSuspend()
		closeConfig(cfg)
	}()

	jobs := make(chan string)
	var workers sync.WaitGroup
	for range min(len(names), 8) {
		workers.Go(func() {
			for name := range jobs {
				if ctx.Err() != nil {
					return
				}
				var latency int
				if input.names[name] {
					latency = checkRelay(ctx, cfg.Proxies[name], relayCheckURL)
				}
				test.mu.Lock()
				if ctx.Err() == nil {
					test.state.Results[name] = latency
				}
				test.mu.Unlock()
			}
		})
	}
dispatch:
	for _, name := range names {
		select {
		case jobs <- name:
		case <-ctx.Done():
			break dispatch
		}
	}
	close(jobs)
	workers.Wait()
	return nil
}

func checkRelay(ctx context.Context, proxy C.Proxy, url string) int {
	if proxy == nil || proxy.Type() == C.Direct || proxy.Type() == C.Compatible || proxy.Type() == C.Pass {
		return 0
	}
	check, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	delay, err := proxy.URLTest(check, url, relayCheckStatus)
	if err != nil || !proxy.AliveForTestUrl(url) {
		return 0
	}
	return int(delay)
}
