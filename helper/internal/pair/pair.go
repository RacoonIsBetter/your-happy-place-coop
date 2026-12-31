// Package pair joins the two one-way connections the game opens.
package pair

import (
	"net"
	"time"
)

// Pair accepts from two listeners at once. Windows refuses a client unless an
// accept is already waiting, so both must wait before the game opens either.
type Pair struct {
	wantUp, wantDown chan struct{}
	ups, downs       chan net.Conn
	errs             chan error
	up, down         net.Conn
}

func New(up, down net.Listener) *Pair {
	p := &Pair{
		wantUp: make(chan struct{}, 1), wantDown: make(chan struct{}, 1),
		ups: make(chan net.Conn), downs: make(chan net.Conn), errs: make(chan error, 2),
	}
	accept := func(l net.Listener, want chan struct{}, got chan net.Conn) {
		for range want {
			c, err := l.Accept()
			if err != nil {
				p.errs <- err
				return
			}
			got <- c
		}
	}
	go accept(up, p.wantUp, p.ups)
	go accept(down, p.wantDown, p.downs)
	p.wantUp <- struct{}{}
	p.wantDown <- struct{}{}
	return p
}

// Next returns the next complete connection. The game opens "up" first, so a
// newer "up" replaces one whose game gave up before opening "down". While a
// connection is in use no accept waits on "down", which keeps a second game out.
func (p *Pair) Next() (up, down net.Conn, err error) {
	if p.up != nil { // the previous connection is finished
		p.up, p.down = nil, nil
		p.wantDown <- struct{}{}
	}
	for {
		// With both in hand, look briefly for a newer "up" that is still queued.
		var settled <-chan time.Time
		if p.up != nil && p.down != nil {
			settled = time.After(100 * time.Millisecond)
		}
		select {
		case c := <-p.ups:
			if p.up != nil {
				p.up.Close()
			}
			p.up = c
			p.wantUp <- struct{}{}
		case p.down = <-p.downs:
		case err := <-p.errs:
			return nil, nil, err
		case <-settled:
			return p.up, p.down, nil
		}
	}
}
