//go:build !windows

package main

import (
	"io"
	"os"
	"path/filepath"
	"syscall"
)

// FIFOs stand in for Windows named pipes so the Lua side can be tested on Linux.
type gamePipes struct{ up, down string }

func openPipes() (*gamePipes, error) {
	dir := os.Getenv("YHPCOOP_PIPE_DIR")
	if dir == "" {
		dir = os.TempDir()
	}
	p := &gamePipes{filepath.Join(dir, "yhpcoop-up"), filepath.Join(dir, "yhpcoop-down")}
	for _, f := range []string{p.up, p.down} {
		if err := syscall.Mkfifo(f, 0o600); err != nil && !os.IsExist(err) {
			return nil, err
		}
	}
	return p, nil
}

func (p *gamePipes) accept() (io.ReadCloser, io.WriteCloser, error) {
	r, err := os.OpenFile(p.up, os.O_RDONLY, 0)
	if err != nil {
		return nil, nil, err
	}
	w, err := os.OpenFile(p.down, os.O_WRONLY, 0)
	if err != nil {
		r.Close()
		return nil, nil, err
	}
	return r, w, nil
}
