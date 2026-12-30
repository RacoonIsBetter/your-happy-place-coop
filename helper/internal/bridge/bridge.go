// Package bridge carries lines between the game's Lua mod and the server.
//
// Lua can only do blocking file I/O, so it writes its lines followed by "TICK"
// and the bridge answers at once with everything queued, ending in ".".
package bridge

import (
	"bufio"
	"fmt"
	"io"
	"net"
	"net/url"
	"strings"
	"sync"
	"time"

	"yhpcoop/internal/session"
)

type Config struct{ Addr, Code, Name string }

type queue struct {
	mu    sync.Mutex
	lines []string
	pos   map[string]string // newest position per player
}

func (q *queue) push(line string) {
	q.mu.Lock()
	defer q.mu.Unlock()
	if f := strings.Fields(line); len(f) > 1 && f[0] == "POS" {
		if q.pos == nil {
			q.pos = map[string]string{}
		}
		q.pos[f[1]] = line
		return
	}
	q.lines = append(q.lines, line)
}

func (q *queue) take() []string {
	q.mu.Lock()
	defer q.mu.Unlock()
	out := q.lines
	for _, p := range q.pos {
		out = append(out, p)
	}
	q.lines, q.pos = nil, nil
	return out
}

// Run serves one game process until it closes its end. The server connection
// lives exactly as long, so a restarted game always rejoins from a clean state.
func Run(fromGame io.Reader, toGame io.Writer, cfg Config, logf func(string, ...any)) error {
	q := &queue{}
	up := make(chan string, 256)
	stop := make(chan struct{})
	done := make(chan struct{})
	go func() { defer close(done); link(cfg, q, up, stop, logf) }()
	defer func() { close(stop); <-done }()

	sc := bufio.NewScanner(fromGame)
	sc.Buffer(make([]byte, session.MaxLine), session.MaxLine)
	w := bufio.NewWriter(toGame)
	for sc.Scan() {
		line := strings.TrimSpace(sc.Text())
		if line != "TICK" {
			if line != "" {
				select {
				case up <- line:
				default: // offline: the state is resent on reconnect
				}
			}
			continue
		}
		for _, l := range q.take() {
			w.WriteString(l + "\n")
		}
		w.WriteString(".\n")
		if err := w.Flush(); err != nil {
			return err
		}
	}
	return sc.Err()
}

func link(cfg Config, q *queue, up chan string, stop chan struct{}, logf func(string, ...any)) {
	for {
		reason, retry := connect(cfg, q, up, stop)
		select {
		case <-stop:
			return
		default:
		}
		logf("disconnected: %s", reason)
		q.push("OFFLINE " + url.QueryEscape(reason))
		if !retry {
			<-stop
			return
		}
		select {
		case <-stop:
			return
		case <-time.After(3 * time.Second):
		}
	}
}

func connect(cfg Config, q *queue, up chan string, stop chan struct{}) (reason string, retry bool) {
	conn, err := net.DialTimeout("tcp", cfg.Addr, 5*time.Second)
	if err != nil {
		return "cannot reach host", true
	}
	defer conn.Close()
	for len(up) > 0 { // anything queued belongs to an old connection
		<-up
	}
	code := cfg.Code
	if code == "" {
		code = "-"
	}
	fmt.Fprintf(conn, "HELLO %d %s %s\n", session.Proto, code, url.QueryEscape(cfg.Name))

	lost := make(chan string, 1)
	rejected := false
	go func() {
		sc := bufio.NewScanner(conn)
		for sc.Scan() {
			if r, ok := strings.CutPrefix(sc.Text(), "REJECT "); ok {
				rejected = true
				lost <- "rejected: " + r
				return
			}
			q.push(sc.Text())
		}
		lost <- "connection lost"
	}()
	ping := time.NewTicker(5 * time.Second)
	defer ping.Stop()
	for {
		line := "PING"
		select {
		case <-stop:
			return "game closed", false
		case r := <-lost:
			return r, !rejected
		case <-ping.C:
		case line = <-up:
		}
		conn.SetWriteDeadline(time.Now().Add(5 * time.Second))
		if _, err := io.WriteString(conn, line+"\n"); err != nil {
			return "connection lost", true
		}
	}
}
