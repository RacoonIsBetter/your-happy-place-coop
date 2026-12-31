package main

import (
	"io"
	"net"
	"os"

	"github.com/Microsoft/go-winio"
)

type gamePipes struct{ up, down net.Listener }

// openPipes makes one pipe per direction: C file streams, which Lua uses,
// cannot switch between reading and writing on a pipe.
//
// YHPCOOP_PIPE renames them, so two games can be tested on one computer.
func openPipes() (*gamePipes, error) {
	base := os.Getenv("YHPCOOP_PIPE")
	if base == "" {
		base = "yhpcoop"
	}
	up, err := winio.ListenPipe(`\\.\pipe\`+base+"-up", nil)
	if err != nil {
		return nil, err
	}
	down, err := winio.ListenPipe(`\\.\pipe\`+base+"-down", nil)
	if err != nil {
		up.Close()
		return nil, err
	}
	return &gamePipes{up, down}, nil
}

func (p *gamePipes) accept() (io.ReadCloser, io.WriteCloser, error) {
	r, err := p.up.Accept()
	if err != nil {
		return nil, nil, err
	}
	w, err := p.down.Accept()
	if err != nil {
		r.Close()
		return nil, nil, err
	}
	return r, w, nil
}
