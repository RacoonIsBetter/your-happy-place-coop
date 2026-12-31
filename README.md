# Your Happy Place co-op

An unofficial co-op mod for [Your Happy Place](https://dark-knife15.itch.io/your-happy-place) by Dark_Knife15.
Get the game from its itch.io page. This repository contains no game files, and the mod is not made or endorsed by the game's developer.

**Status: early version.** Two copies of the game on one PC have played it from the first section to the credits, and shared death works. It has not been tried between two PCs yet, or with 3 or 4 players.

## What it does

- 2 players. Up to 4 is allowed but risky.
- You see each other, using the game's own shopper model (or a cylinder, see `config.lua`).
- Pool valves and elevator levers are shared: when one player uses one, it is used for everyone.
- A section only ends when everyone alive is at its exit. At elevators, everyone presses the button. While you wait, the button makes its error sound.
- If you die you spectate, and come back in the next section. Press N to watch someone else.
- If everyone is dead, the section starts over.
- With shared death on, one death restarts the whole game for everyone.

The only thing in the game that kills you is the shopper in the last playable section, so spectating and shared death only matter there. Each player's shopper is their own and chases only them.

## Install (every player)

1. Go to the game's `Windows\VHSLiminal\Binaries\Win64` folder. It contains `VHSLiminal.exe`.
2. Download UE4SS v4.0.0 from its [releases page](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0) and unzip it there, so that `dwmapi.dll` is next to `VHSLiminal.exe`.
3. Download `YHPCoop.zip` from this project's [latest release](https://github.com/RacoonIsBetter/your-happy-place-coop/releases/latest) and unzip it into the same folder. If Windows puts it in a `YHPCoop` subfolder, that is fine: the `.bat` files copy the mod into place when you run them.

To uninstall, delete `dwmapi.dll`, the `ue4ss` folder, the `YHPCoop` folder if there is one, the two `YHPCoop-` text files, `yhpcoop.exe` and the two `.bat` files.

## Play

1. One player runs `Host co-op.bat`, the others run `Join co-op.bat`. Leave that window open.
2. Everyone starts the game and presses Play.

Friends outside your home network need to reach TCP port 27777 on the host's computer. Forward that port on your router, or use a private network tool such as Tailscale. Use a join code. The connection is not encrypted.

If it does not work, look for lines with `YHPCoop` in `ue4ss\UE4SS.log`.

## How it works

Each player runs their own copy of the game. `mod/YHPCoop` is a Lua mod for UE4SS. `helper` is a small Go program that connects the players and decides when to advance, respawn or restart. The two talk over local named pipes.

## Build and test

    package/build.sh          # makes dist/YHPCoop.zip, needs Go and zip
    cd helper && go test ./...
    tests/run_net_test.sh     # Linux, needs Go and Lua 5.4
