package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"time"
)

var localAutomation = regexp.MustCompile(`^http://127[.]0[.]0[.]1:[0-9]{1,5}$`)
var agentMessage = regexp.MustCompile(`^/v1/agents/[a-zA-Z0-9_-]+/messages$`)
var agentDelivery = regexp.MustCompile(`^/v1/agents/[a-zA-Z0-9_-]+/deliveries/[a-zA-Z0-9_-]+$`)

const maxMessage = 32 << 10

func httpClient(transport *http.Transport) *http.Client {
	return &http.Client{
		Transport: transport,
		Timeout:   10 * time.Second,
		CheckRedirect: func(*http.Request, []*http.Request) error {
			return http.ErrUseLastResponse
		},
	}
}

func serveAutomation(ctx context.Context, dir, socket string) error {
	listener, err := listenUnix(socket)
	if err != nil {
		return err
	}
	defer listener.Close()
	client := httpClient(&http.Transport{})
	defer client.CloseIdleConnections()
	server := &http.Server{
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       10 * time.Second,
		WriteTimeout:      15 * time.Second,
		IdleTimeout:       30 * time.Second,
		MaxHeaderBytes:    8 << 10,
		Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			path := r.URL.EscapedPath()
			allowed := r.Method == http.MethodGet && (path == "/v1/agents" || agentDelivery.MatchString(path)) ||
				r.Method == http.MethodPost && agentMessage.MatchString(path)
			if !allowed || r.URL.RawQuery != "" {
				http.Error(w, "route not allowed", http.StatusForbidden)
				return
			}
			base, err := os.ReadFile(filepath.Join(dir, "url"))
			if err != nil || !localAutomation.MatchString(strings.TrimSpace(string(base))) {
				http.Error(w, "Enable Permissions > Local scripts for an OpenBot agent", http.StatusServiceUnavailable)
				return
			}
			token, err := os.ReadFile(filepath.Join(dir, "token"))
			if err != nil || len(bytes.TrimSpace(token)) == 0 {
				http.Error(w, "OpenBot automation token unavailable", http.StatusServiceUnavailable)
				return
			}
			var body io.Reader
			if r.Method == http.MethodPost {
				data, err := io.ReadAll(http.MaxBytesReader(w, r.Body, maxMessage))
				if err != nil {
					http.Error(w, "message could not be read or exceeds 32 KiB", http.StatusRequestEntityTooLarge)
					return
				}
				body = bytes.NewReader(data)
			}
			upstream, err := http.NewRequestWithContext(r.Context(), r.Method, strings.TrimSpace(string(base))+path, body)
			if err != nil {
				http.Error(w, "invalid automation URL", http.StatusBadGateway)
				return
			}
			upstream.Header.Set("Authorization", "Bearer "+strings.TrimSpace(string(token)))
			upstream.Header.Set("Content-Type", "application/json")
			response, err := client.Do(upstream)
			if err != nil {
				http.Error(w, "OpenBot automation is not responding", http.StatusBadGateway)
				return
			}
			defer response.Body.Close()
			w.Header().Set("Content-Type", response.Header.Get("Content-Type"))
			w.WriteHeader(response.StatusCode)
			io.Copy(w, response.Body)
		}),
	}
	stop := context.AfterFunc(ctx, func() { server.Close() })
	defer stop()
	if err := server.Serve(listener); !errors.Is(err, http.ErrServerClosed) {
		return err
	}
	return nil
}

func automation(ctx context.Context, args []string) error {
	if args[0] == "relay" {
		if len(args) != 3 {
			return errors.New("usage: openbot-link relay AUTOMATION_DIR SOCKET")
		}
		return serveAutomation(ctx, args[1], args[2])
	}
	socket := os.Getenv("OPENBOT_LINK_SOCKET")
	if socket == "" {
		socket = "/persist/openbot-link/transport/api.sock"
	}
	client := httpClient(&http.Transport{DialContext: func(ctx context.Context, _, _ string) (net.Conn, error) {
		return (&net.Dialer{}).DialContext(ctx, "unix", socket)
	}})
	defer client.CloseIdleConnections()
	request := func(method, path string, data []byte) (json.RawMessage, error) {
		req, err := http.NewRequestWithContext(ctx, method, "http://openbot"+path, bytes.NewReader(data))
		if err != nil {
			return nil, err
		}
		response, err := client.Do(req)
		if err != nil {
			return nil, err
		}
		defer response.Body.Close()
		if response.StatusCode < 200 || response.StatusCode >= 300 {
			message, _ := io.ReadAll(io.LimitReader(response.Body, 2048))
			return nil, fmt.Errorf("OpenBot HTTP %d: %s", response.StatusCode, bytes.TrimSpace(message))
		}
		var result json.RawMessage
		if err := json.NewDecoder(response.Body).Decode(&result); err != nil {
			return nil, err
		}
		return result, nil
	}
	printJSON := func(result json.RawMessage) error {
		return json.NewEncoder(os.Stdout).Encode(result)
	}
	status := func(agent, delivery string) (json.RawMessage, error) {
		path := "/v1/agents/" + agent + "/deliveries/" + delivery
		if !agentDelivery.MatchString(path) {
			return nil, errors.New("invalid agent or delivery ID")
		}
		return request(http.MethodGet, path, nil)
	}
	switch args[0] {
	case "list":
		if len(args) == 1 {
			data, err := request(http.MethodGet, "/v1/agents", nil)
			if err != nil {
				return err
			}
			return printJSON(data)
		}
	case "status":
		if len(args) == 3 {
			data, err := status(args[1], args[2])
			if err != nil {
				return err
			}
			return printJSON(data)
		}
	case "run":
		if len(args) != 3 || strings.TrimSpace(args[2]) == "" {
			break
		}
		data, err := request(http.MethodGet, "/v1/agents", nil)
		if err != nil {
			return err
		}
		var agents []struct{ ID, Name string }
		if err := json.Unmarshal(data, &agents); err != nil {
			return err
		}
		var id string
		for _, agent := range agents {
			if agent.ID == args[1] {
				id = agent.ID
				break
			}
		}
		if id == "" {
			for _, agent := range agents {
				if strings.EqualFold(agent.Name, args[1]) {
					if id != "" {
						return errors.New("agent name is ambiguous; use its ID from openbot-link list")
					}
					id = agent.ID
				}
			}
		}
		if id == "" {
			return errors.New("agent not found; use openbot-link list")
		}
		path := "/v1/agents/" + id + "/messages"
		if !agentMessage.MatchString(path) {
			return errors.New("invalid agent ID")
		}
		var nonce [16]byte
		if _, err := rand.Read(nonce[:]); err != nil {
			return err
		}
		message, _ := json.Marshal(map[string]string{"text": args[2], "clientMessageId": hex.EncodeToString(nonce[:])})
		if len(message) > maxMessage {
			return errors.New("message exceeds 32 KiB")
		}
		data, err = request(http.MethodPost, path, message)
		if err != nil {
			return err
		}
		var receipt struct{ Deliveries []struct{ ID string } }
		if err := json.Unmarshal(data, &receipt); err != nil {
			return err
		}
		if len(receipt.Deliveries) != 1 || receipt.Deliveries[0].ID == "" {
			return errors.New("OpenBot did not return one delivery ID")
		}
		delivery := receipt.Deliveries[0].ID
		fmt.Fprintf(os.Stderr, "OpenBot queued: openbot-link status %s %s\n", id, delivery)
		deadline := time.NewTimer(60 * time.Second)
		defer deadline.Stop()
		tick := time.NewTicker(time.Second)
		defer tick.Stop()
		for {
			data, err = status(id, delivery)
			if err != nil {
				return err
			}
			var current struct{ Status string }
			if err := json.Unmarshal(data, &current); err != nil {
				return err
			}
			switch current.Status {
			case "completed", "failed", "cancelled", "interrupted":
				return printJSON(data)
			}
			select {
			case <-ctx.Done():
				return ctx.Err()
			case <-deadline.C:
				return printJSON(data)
			case <-tick.C:
			}
		}
	}
	return errors.New("usage: openbot-link list | run AGENT MESSAGE | status AGENT_ID DELIVERY_ID")
}
