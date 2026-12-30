// Package session holds the co-op rules and the server that applies them.
// It knows nothing about the game: sections and puzzles are opaque strings.
package session

import (
	"fmt"
	"sort"
)

type Mode string

const (
	Normal      Mode = "normal"      // dead players spectate until the next section
	SharedDeath Mode = "shareddeath" // one death restarts the game for everyone
)

// GateEnd is the gate players reach when the credits return them to the menu.
const GateEnd = "end"

type Player struct {
	ID    int
	Name  string
	Alive bool
	Gate  string // section this player is waiting to enter, "" if none
}

// State is the authoritative run state. Methods return the lines to broadcast.
// It is not safe for concurrent use.
type State struct {
	Mode    Mode
	Epoch   int    // increases on every section change, retry and restart
	Section string // "" is the start of the game
	Events  []string
	seen    map[string]bool
	Players map[int]*Player
}

func NewState(mode Mode) *State {
	return &State{Mode: mode, Epoch: 1, seen: map[string]bool{}, Players: map[int]*Player{}}
}

func (s *State) Join(id int, name string) *Player {
	p := &Player{ID: id, Name: name, Alive: true}
	s.Players[id] = p
	return p
}

// Leave removes a player. The rest may now satisfy a gate, or all be dead.
func (s *State) Leave(id int) []string {
	if s.Players[id] == nil {
		return nil
	}
	delete(s.Players, id)
	out := []string{fmt.Sprintf("LEFT %d", id)}
	if len(s.Players) == 0 {
		// Nobody is left to share this run with, so the next one starts clean.
		s.enter("")
		return out
	}
	if s.living() == 0 {
		return append(out, s.reload(s.Section, id)...)
	}
	return append(out, s.checkGate()...)
}

// Event records shared puzzle progress in the current section.
func (s *State) Event(id, epoch int, key string) []string {
	if epoch != s.Epoch || s.seen[key] {
		return nil
	}
	s.seen[key] = true
	s.Events = append(s.Events, key)
	return []string{fmt.Sprintf("EVENT %d %s", id, key)}
}

// Gate marks a living player as standing at the way into section.
func (s *State) Gate(id, epoch int, section string) []string {
	p := s.Players[id]
	if p == nil || !p.Alive || epoch != s.Epoch || p.Gate == section {
		return nil
	}
	p.Gate = section
	return s.checkGate()
}

func (s *State) Ungate(id, epoch int) []string {
	p := s.Players[id]
	if p == nil || epoch != s.Epoch || p.Gate == "" {
		return nil
	}
	p.Gate = ""
	return []string{s.waitLine()}
}

// Died applies the death rule. If nobody is left alive in normal mode the
// section starts over, as it does in the single-player game.
func (s *State) Died(id, epoch int) []string {
	p := s.Players[id]
	if p == nil || !p.Alive || epoch != s.Epoch {
		return nil
	}
	p.Alive = false
	p.Gate = ""
	out := []string{fmt.Sprintf("DEAD %d", id)}
	if s.Mode == SharedDeath {
		return append(out, s.reload("", id)...)
	}
	if s.living() == 0 {
		return append(out, s.reload(s.Section, id)...)
	}
	return append(out, s.checkGate()...)
}

// Snapshot is what a joining player needs to catch up.
func (s *State) Snapshot() []string {
	out := []string{fmt.Sprintf("STATE %d %s", s.Epoch, token(s.Section))}
	for _, k := range s.Events {
		out = append(out, fmt.Sprintf("EVENT 0 %s", k))
	}
	return out
}

func (s *State) living() (n int) {
	for _, p := range s.Players {
		if p.Alive {
			n++
		}
	}
	return n
}

func (s *State) waitLine() string {
	n := 0
	for _, p := range s.Players {
		if p.Alive && p.Gate != "" {
			n++
		}
	}
	return fmt.Sprintf("WAIT %d %d", n, s.living())
}

// checkGate advances when every living player waits at the same gate.
func (s *State) checkGate() []string {
	target, all := "", true
	ids := make([]int, 0, len(s.Players))
	for id := range s.Players {
		ids = append(ids, id)
	}
	sort.Ints(ids)
	for _, id := range ids {
		p := s.Players[id]
		if !p.Alive {
			continue
		}
		if p.Gate == "" || (target != "" && p.Gate != target) {
			all = false
			break
		}
		target = p.Gate
	}
	if !all || target == "" {
		return []string{s.waitLine()}
	}
	if target == GateEnd {
		return s.reload("", 0)
	}
	s.enter(target)
	return []string{fmt.Sprintf("ADVANCE %d %s", s.Epoch, token(s.Section))}
}

// reload sends everyone to the start of section. by is the player whose death
// or exit caused it, 0 when the game was finished.
func (s *State) reload(section string, by int) []string {
	s.enter(section)
	return []string{fmt.Sprintf("RELOAD %d %s %d", s.Epoch, token(s.Section), by)}
}

func (s *State) enter(section string) {
	s.Epoch++
	s.Section = section
	s.Events = nil
	s.seen = map[string]bool{}
	for _, p := range s.Players {
		p.Alive = true
		p.Gate = ""
	}
}

// token writes an empty section as "-" so that lines always split cleanly.
func token(s string) string {
	if s == "" {
		return "-"
	}
	return s
}
