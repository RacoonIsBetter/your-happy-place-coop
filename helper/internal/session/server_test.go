package session

import (
	"bufio"
	"fmt"
	"net"
	"strings"
	"testing"
	"time"
)

type peer struct {
	t  *testing.T
	c  net.Conn
	sc *bufio.Scanner
}

func dial(t *testing.T, addr, hello string) *peer {
	c, err := net.Dial("tcp", addr)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { c.Close() })
	c.SetDeadline(time.Now().Add(5 * time.Second))
	fmt.Fprintln(c, hello)
	return &peer{t, c, bufio.NewScanner(c)}
}

// until reads lines up to one with the given prefix.
func (p *peer) until(prefix string) string {
	p.t.Helper()
	for p.sc.Scan() {
		if strings.HasPrefix(p.sc.Text(), prefix) {
			return p.sc.Text()
		}
	}
	p.t.Fatalf("connection ended before %q", prefix)
	return ""
}

func serve(t *testing.T, mode Mode, max int, code string) string {
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { l.Close() })
	go NewServer(mode, max, code).Serve(l)
	return l.Addr().String()
}

func TestTwoPlayers(t *testing.T) {
	addr := serve(t, Normal, 2, "abc")
	a := dial(t, addr, "HELLO 1 abc Ann")
	a.until("WELCOME 1 2 normal")
	fmt.Fprintln(a.c, "EVENT 1 valve")
	a.until("EVENT 1 valve")
	b := dial(t, addr, "HELLO 1 abc Bo+B")
	b.until("EVENT 0 valve")
	b.until("PLAYER 1 1 Ann")
	a.until("PLAYER 2 1 Bo+B")
	fmt.Fprintln(b.c, "POS 1 2 3 0 90 0 4")
	a.until("POS 2 1 2 3 0 90 0 4")
	fmt.Fprintln(b.c, "POS NaN 2 3 0 90 0 4")
	fmt.Fprintln(b.c, "GATE 1 pool")
	a.until("WAIT 1 2")
	b.c.Close()
	a.until("LEFT 2")
}

func TestRejects(t *testing.T) {
	addr := serve(t, Normal, 2, "abc")
	dial(t, addr, "HELLO 1 nope Ann").until("REJECT code")
	dial(t, addr, "HELLO 9 abc Ann").until("REJECT version")
	dial(t, addr, "GET / HTTP/1.1").until("REJECT bad-hello")
	dial(t, addr, "HELLO 1 abc A").until("WELCOME")
	dial(t, addr, "HELLO 1 abc B").until("WELCOME")
	dial(t, addr, "HELLO 1 abc C").until("REJECT full")
}
