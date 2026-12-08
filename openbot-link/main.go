package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"regexp"
	"strings"
	"syscall"
	"time"
)

const openbotState = "/data/.config/devbox-link"

var projectName = regexp.MustCompile(`^[a-zA-Z0-9][a-zA-Z0-9._-]{0,127}$`)

func main() {
	syscall.Umask(0077)
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	if err := run(ctx, os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, "openbot-link:", err)
		os.Exit(1)
	}
}

func run(ctx context.Context, args []string) error {
	if len(args) == 0 {
		return errors.New("usage: openbot-link list | run AGENT MESSAGE | status AGENT_ID DELIVERY_ID")
	}
	if len(args) == 1 {
		// Some OpenBot clients save the command arguments as one field.
		if verb, project, ok := strings.Cut(args[0], " "); ok && (verb == "acp" || verb == "map-acp") {
			args = []string{verb, project}
		}
	}
	switch args[0] {
	case "acp", "map-acp":
		if len(args) != 2 || !projectName.MatchString(args[1]) {
			return errors.New("expected a project name directly under /workspace")
		}
		cwd := filepath.Join("/workspace", args[1])
		if args[0] == "map-acp" {
			return mapACP(os.Stdin, os.Stdout, cwd)
		}
		return remoteACP(ctx, cwd)
	case "listen-ssh":
		if len(args) != 2 {
			return errors.New("usage: openbot-link listen-ssh SOCKET")
		}
		return listenSSH(ctx, args[1])
	default:
		return automation(ctx, args)
	}
}

func mapACP(r io.Reader, w io.Writer, cwd string) error {
	lines := bufio.NewScanner(r)
	lines.Buffer(make([]byte, 64<<10), 32<<20)
	for lines.Scan() {
		line := lines.Bytes()
		if len(bytes.TrimSpace(line)) == 0 {
			continue
		}
		var method struct{ Method string }
		if err := json.Unmarshal(line, &method); err != nil {
			return fmt.Errorf("invalid ACP input: %w", err)
		}
		switch method.Method {
		case "session/new", "session/load", "session/resume", "session/fork", "session/list":
			var frame map[string]json.RawMessage
			if err := json.Unmarshal(line, &frame); err != nil {
				return err
			}
			params := make(map[string]json.RawMessage)
			if raw := frame["params"]; len(raw) != 0 && !bytes.Equal(raw, []byte("null")) {
				if err := json.Unmarshal(raw, &params); err != nil {
					return err
				}
			}
			params["cwd"], _ = json.Marshal(cwd)
			if method.Method != "session/list" {
				// OpenBot's loopback MCP endpoints belong to its container, not Devbox.
				params["mcpServers"] = json.RawMessage(`[]`)
			}
			frame["params"], _ = json.Marshal(params)
			line, _ = json.Marshal(frame)
		}
		if _, err := w.Write(append(line, '\n')); err != nil {
			return err
		}
	}
	return lines.Err()
}

func remoteACP(ctx context.Context, cwd string) error {
	in, out, err := os.Pipe()
	if err != nil {
		return err
	}
	defer in.Close()
	defer out.Close()
	cmd := exec.CommandContext(ctx, "/usr/bin/ssh", "-T", "-F", "/dev/null",
		"-oBatchMode=yes", "-oIdentitiesOnly=yes", "-oIdentityAgent=none",
		"-oStrictHostKeyChecking=yes", "-oGlobalKnownHostsFile=/dev/null",
		"-oUserKnownHostsFile="+openbotState+"/known_hosts", "-oHostKeyAlias=omp-devbox",
		"-oConnectTimeout=8", "-oServerAliveInterval=15", "-oServerAliveCountMax=3",
		"-oProxyCommand=/usr/bin/socat - UNIX-CONNECT:/run/devbox-link/ssh.sock",
		"-i", openbotState+"/id_ed25519", "openbot-omp@omp-devbox")
	cmd.Stdin, cmd.Stdout, cmd.Stderr = in, os.Stdout, os.Stderr
	if err := cmd.Start(); err != nil {
		return err
	}
	in.Close()
	go func() {
		defer out.Close()
		if err := mapACP(os.Stdin, out, cwd); err != nil && !errors.Is(err, syscall.EPIPE) {
			fmt.Fprintln(os.Stderr, "openbot-link:", err)
		}
	}()
	return cmd.Wait()
}

func listenUnix(path string) (*net.UnixListener, error) {
	if info, err := os.Lstat(path); err == nil {
		if info.Mode()&os.ModeSocket == 0 {
			return nil, fmt.Errorf("refusing to replace non-socket %s", path)
		}
		if conn, err := net.DialTimeout("unix", path, time.Second); err == nil {
			conn.Close()
			return nil, fmt.Errorf("socket is already listening: %s", path)
		} else if !errors.Is(err, syscall.ECONNREFUSED) {
			return nil, err
		}
		if err := os.Remove(path); err != nil {
			return nil, err
		}
	} else if !errors.Is(err, os.ErrNotExist) {
		return nil, err
	}
	return net.ListenUnix("unix", &net.UnixAddr{Name: path, Net: "unix"})
}

func listenSSH(ctx context.Context, socket string) error {
	listener, err := listenUnix(socket)
	if err != nil {
		return err
	}
	defer listener.Close()
	stop := context.AfterFunc(ctx, func() { listener.Close() })
	defer stop()
	for {
		client, err := listener.AcceptUnix()
		if err != nil {
			if ctx.Err() != nil {
				return nil
			}
			return err
		}
		go relaySSH(ctx, client)
	}
}

func relaySSH(ctx context.Context, client *net.UnixConn) {
	defer client.Close()
	conn, err := (&net.Dialer{Timeout: 5 * time.Second}).DialContext(ctx, "tcp", "127.0.0.1:2222")
	if err != nil {
		fmt.Fprintln(os.Stderr, "openbot-link ssh:", err)
		return
	}
	server := conn.(*net.TCPConn)
	defer server.Close()
	stop := context.AfterFunc(ctx, func() { client.Close(); server.Close() })
	defer stop()
	done := make(chan struct{})
	go func() {
		io.Copy(server, client)
		server.CloseWrite()
		close(done)
	}()
	io.Copy(client, server)
	client.Close()
	<-done
}
