package session

import (
	"bufio"
	"crypto/subtle"
	"fmt"
	"math"
	"net"
	"net/url"
	"strconv"
	"strings"
	"sync"
	"time"
)

const (
	Proto       = 1
	MaxLine     = 512
	maxEvents   = 4096
	idleTimeout = 20 * time.Second
	sendQueue   = 8192
)

type client struct {
	id   int
	conn net.Conn
	out  chan string
	pos  string
}

type Server struct {
	max  int
	code string
	Logf func(string, ...any)

	mu      sync.Mutex
	state   *State
	clients map[int]*client
}

func NewServer(mode Mode, max int, code string) *Server {
	return &Server{max: max, code: code, Logf: func(string, ...any) {},
		state: NewState(mode), clients: map[int]*client{}}
}

func (s *Server) Serve(l net.Listener) error {
	for {
		c, err := l.Accept()
		if err != nil {
			return err
		}
		go s.handle(c)
	}
}

func (s *Server) handle(conn net.Conn) {
	defer conn.Close()
	sc := bufio.NewScanner(conn)
	sc.Buffer(make([]byte, MaxLine), MaxLine)
	conn.SetReadDeadline(time.Now().Add(5 * time.Second))
	if !sc.Scan() {
		return
	}
	c, reason := s.join(conn, strings.Fields(sc.Text()))
	if c == nil {
		conn.SetWriteDeadline(time.Now().Add(2 * time.Second))
		fmt.Fprintf(conn, "REJECT %s\n", reason)
		return
	}
	go c.writeLoop()
	defer s.leave(c)
	for {
		conn.SetReadDeadline(time.Now().Add(idleTimeout))
		if !sc.Scan() {
			return
		}
		s.dispatch(c, strings.Fields(sc.Text()))
	}
}

func (c *client) writeLoop() {
	w := bufio.NewWriter(c.conn)
	for line := range c.out {
		c.conn.SetWriteDeadline(time.Now().Add(10 * time.Second))
		w.WriteString(line)
		w.WriteByte('\n')
		if len(c.out) == 0 && w.Flush() != nil {
			c.conn.Close()
			for range c.out { // drain until leave closes the channel
			}
			return
		}
	}
}

func (s *Server) join(conn net.Conn, f []string) (*client, string) {
	if len(f) != 4 || f[0] != "HELLO" {
		return nil, "bad-hello"
	}
	if f[1] != strconv.Itoa(Proto) {
		return nil, "version"
	}
	if subtle.ConstantTimeCompare([]byte(f[2]), []byte(token(s.code))) != 1 {
		return nil, "code"
	}
	name := cleanName(f[3])

	s.mu.Lock()
	defer s.mu.Unlock()
	id := 0
	for i := 1; i <= s.max; i++ {
		if s.clients[i] == nil {
			id = i
			break
		}
	}
	if id == 0 {
		return nil, "full"
	}
	c := &client{id: id, conn: conn, out: make(chan string, sendQueue)}
	p := s.state.Join(id, name)
	c.send(fmt.Sprintf("WELCOME %d %d %s", id, s.max, s.state.Mode))
	for _, line := range s.state.Snapshot() {
		c.send(line)
	}
	for oid, o := range s.clients {
		c.send(playerLine(s.state.Players[oid]))
		if o.pos != "" {
			c.send(o.pos)
		}
	}
	s.broadcast(playerLine(p), 0)
	s.clients[id] = c
	s.Logf("%s joined as player %d", name, id)
	return c, ""
}

func (s *Server) leave(c *client) {
	s.mu.Lock()
	defer s.mu.Unlock()
	delete(s.clients, c.id)
	close(c.out)
	for _, l := range s.state.Leave(c.id) {
		s.broadcast(l, 0)
	}
	s.Logf("player %d left", c.id)
}

func (s *Server) dispatch(c *client, f []string) {
	if len(f) == 0 {
		return
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	var out []string
	switch {
	case f[0] == "POS" && len(f) == 8:
		for _, v := range f[1:] {
			n, err := strconv.ParseFloat(v, 64)
			if err != nil || math.IsNaN(n) || math.IsInf(n, 0) {
				return
			}
		}
		c.pos = fmt.Sprintf("POS %d %s", c.id, strings.Join(f[1:], " "))
		s.broadcast(c.pos, c.id)
		return
	case f[0] == "EVENT" && len(f) == 3 && len(s.state.Events) < maxEvents:
		out = s.state.Event(c.id, atoi(f[1]), f[2])
	case f[0] == "GATE" && len(f) == 3 && f[2] != "-":
		out = s.state.Gate(c.id, atoi(f[1]), f[2])
	case f[0] == "UNGATE" && len(f) == 2:
		out = s.state.Ungate(c.id, atoi(f[1]))
	case f[0] == "DIED" && len(f) == 2:
		out = s.state.Died(c.id, atoi(f[1]))
	}
	for _, l := range out {
		s.Logf("%s", l)
		s.broadcast(l, 0)
	}
}

// broadcast sends to everyone but skip. Callers hold mu.
func (s *Server) broadcast(line string, skip int) {
	for id, c := range s.clients {
		if id != skip {
			c.send(line)
		}
	}
}

// send never blocks. Positions are dropped for a slow player; a player so far
// behind that real events no longer fit is disconnected, and rejoins cleanly.
func (c *client) send(line string) {
	if strings.HasPrefix(line, "POS ") && len(c.out) > 64 {
		return
	}
	select {
	case c.out <- line:
	default:
		c.conn.Close()
	}
}

func playerLine(p *Player) string {
	alive := 0
	if p.Alive {
		alive = 1
	}
	return fmt.Sprintf("PLAYER %d %d %s", p.ID, alive, p.Name)
}

func cleanName(s string) string {
	n, err := url.QueryUnescape(s)
	if err != nil || strings.TrimSpace(n) == "" {
		n = "Player"
	}
	r := []rune(strings.TrimSpace(n))
	if len(r) > 24 {
		r = r[:24]
	}
	return url.QueryEscape(string(r))
}

func atoi(s string) int { n, _ := strconv.Atoi(s); return n }
