package pair

import (
	"io"
	"net"
	"testing"
	"time"
)

func listen(t *testing.T) (net.Listener, func() net.Conn) {
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { l.Close() })
	return l, func() net.Conn {
		c, err := net.Dial("tcp", l.Addr().String())
		if err != nil {
			t.Fatal(err)
		}
		return c
	}
}

func TestPairSurvivesHalfOpenGameAndReconnect(t *testing.T) {
	ul, dialUp := listen(t)
	dl, dialDown := listen(t)
	p := New(ul, dl)

	dialUp().Close() // a game that gave up before opening "down"
	time.Sleep(50 * time.Millisecond)
	for round := 0; round < 3; round++ {
		up := dialUp()
		time.Sleep(50 * time.Millisecond)
		down := dialDown()
		u, d, err := p.Next()
		if err != nil {
			t.Fatal(err)
		}
		go up.Write([]byte("x"))
		u.SetReadDeadline(time.Now().Add(2 * time.Second))
		if _, err := io.ReadFull(u, make([]byte, 1)); err != nil {
			t.Fatalf("round %d: paired with the wrong connection: %v", round, err)
		}
		for _, c := range []net.Conn{u, d, up, down} {
			c.Close()
		}
	}
}
