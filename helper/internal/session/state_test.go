package session

import (
	"strings"
	"testing"
)

func start(mode Mode, n int) *State {
	s := NewState(mode)
	for i := 1; i <= n; i++ {
		s.Join(i, "P")
	}
	return s
}

func want(t *testing.T, got []string, exp ...string) {
	t.Helper()
	if strings.Join(got, "|") != strings.Join(exp, "|") {
		t.Fatalf("got %q, want %q", got, exp)
	}
}

func TestGateNeedsEveryone(t *testing.T) {
	s := start(Normal, 2)
	want(t, s.Gate(1, 1, "pool"), "WAIT 1 2")
	want(t, s.Ungate(1, 1), "WAIT 0 2")
	want(t, s.Gate(2, 1, "pool"), "WAIT 1 2")
	want(t, s.Gate(1, 1, "pool"), "ADVANCE 2 pool")
	want(t, s.Gate(1, 1, "pool")) // stale epoch
}

func TestDifferentGatesDoNotAdvance(t *testing.T) {
	s := start(Normal, 2)
	s.Gate(1, 1, "a")
	want(t, s.Gate(2, 1, "b"), "WAIT 2 2")
}

func TestSurvivorAdvancesAndRevives(t *testing.T) {
	s := start(Normal, 2)
	want(t, s.Died(1, 1), "DEAD 1", "WAIT 0 1")
	want(t, s.Gate(1, 1, "pool")) // dead players cannot hold a gate
	want(t, s.Gate(2, 1, "pool"), "ADVANCE 2 pool")
	if !s.Players[1].Alive {
		t.Fatal("player 1 should respawn in the next section")
	}
}

func TestDeathOfLastMissingPlayerOpensGate(t *testing.T) {
	s := start(Normal, 2)
	s.Gate(1, 1, "pool")
	want(t, s.Died(2, 1), "DEAD 2", "ADVANCE 2 pool")
}

func TestEveryoneDeadRetriesSection(t *testing.T) {
	s := start(Normal, 2)
	s.Gate(1, 1, "11")
	s.Gate(2, 1, "11")
	s.Event(1, 2, "k")
	s.Died(1, 2)
	want(t, s.Died(2, 2), "DEAD 2", "RELOAD 3 11 2")
	if len(s.Events) != 0 {
		t.Fatal("section progress should be cleared")
	}
	want(t, s.Event(1, 2, "late")) // from before the retry
	want(t, s.Event(1, 3, "k"), "EVENT 1 k")
}

func TestSharedDeathRestartsGame(t *testing.T) {
	s := start(SharedDeath, 4)
	for i := 1; i <= 4; i++ {
		s.Gate(i, 1, "11")
	}
	want(t, s.Died(3, 2), "DEAD 3", "RELOAD 3 - 3")
}

func TestFinish(t *testing.T) {
	s := start(Normal, 2)
	want(t, s.Gate(1, 1, GateEnd), "WAIT 1 2")
	want(t, s.Gate(2, 1, GateEnd), "RELOAD 2 - 0")
}

func TestLeaving(t *testing.T) {
	s := start(Normal, 3)
	s.Gate(1, 1, "pool")
	s.Gate(2, 1, "pool")
	want(t, s.Leave(3), "LEFT 3", "ADVANCE 2 pool")
	s.Died(1, 2)
	want(t, s.Leave(2), "LEFT 2", "RELOAD 3 pool 2")
}

func TestEventOnce(t *testing.T) {
	s := start(Normal, 2)
	want(t, s.Event(1, 1, "valve"), "EVENT 1 valve")
	want(t, s.Event(2, 1, "valve"))
	want(t, s.Snapshot(), "STATE 1 -", "EVENT 0 valve")
}
