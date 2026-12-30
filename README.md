# Your Happy Place co-op

An unofficial co-op mod for [Your Happy Place](https://dark-knife15.itch.io/your-happy-place) by Dark_Knife15.
Get the game from its itch.io page. This repository contains no game files, and the mod is not made or endorsed by the game's developer.

**Status: in development, not playable yet.** The networking and co-op rules work and are tested. The part that hooks into the game's puzzles, sections and deaths is not written yet.

## Rules

- 2 players. `-players 3` or `-players 4` is allowed but risky.
- Puzzle progress is shared.
- Everyone alive must reach the way out before the next section starts.
- Dead players spectate and respawn in the next section.
- If everyone is dead, the run restarts.
- With `-shared-death`, one death restarts the run for everyone.

## How it works

- `mod/YHPCoop` is a Lua mod for [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS). Each player runs their own copy of the game.
- `helper` is a small Go program that connects the players and decides when to advance, respawn or restart. The mod talks to it over local named pipes.

## Tests

    cd helper && go test ./...
    tests/run_net_test.sh     # Linux, needs Go and Lua 5.4
