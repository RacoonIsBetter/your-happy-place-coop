// yhpcoop is the network helper for the Your Happy Place co-op mod.
package main

import (
	"flag"
	"fmt"
	"log"
	"net"
	"os"
	"strconv"
	"strings"

	"yhpcoop/internal/bridge"
	"yhpcoop/internal/session"
)

const usage = `Your Happy Place co-op helper. Start this, then start the game.

  yhpcoop host [-name NAME] [-code CODE] [-players 2] [-shared-death] [-port 27777]
  yhpcoop join ADDRESS [-name NAME] [-code CODE]
`

func main() {
	log.SetFlags(log.Ltime)
	if len(os.Args) < 2 {
		fmt.Print(usage)
		os.Exit(2)
	}
	fs := flag.NewFlagSet(os.Args[1], flag.ExitOnError)
	name := fs.String("name", "Player", "name your friends see")
	code := fs.String("code", "", "join code, without spaces")
	players := fs.Int("players", 2, "most players allowed, 2 to 4 (3 and 4 are risky)")
	shared := fs.Bool("shared-death", false, "one death restarts the game for everyone")
	port := fs.Int("port", 27777, "TCP port to host on")
	args := os.Args[2:]

	cfg := bridge.Config{}
	switch os.Args[1] {
	case "host":
		fs.Parse(args)
		if *players < 2 || *players > 4 {
			log.Fatal("-players must be 2, 3 or 4")
		}
		mode := session.Normal
		if *shared {
			mode = session.SharedDeath
		}
		l, err := net.Listen("tcp", ":"+strconv.Itoa(*port))
		if err != nil {
			log.Fatal(err)
		}
		srv := session.NewServer(mode, *players, *code)
		srv.Logf = log.Printf
		go func() { log.Fatal(srv.Serve(l)) }()
		log.Printf("hosting on TCP port %d for up to %d players, mode %s", *port, *players, mode)
		if *players > 2 {
			log.Print("more than 2 players is the risky option: expect rough edges")
		}
		if *code == "" {
			log.Print("no -code set: anyone who can reach this port can join")
		}
		cfg.Addr = net.JoinHostPort("127.0.0.1", strconv.Itoa(*port))
	case "join":
		if len(args) < 1 || strings.HasPrefix(args[0], "-") {
			fmt.Print(usage)
			os.Exit(2)
		}
		fs.Parse(args[1:])
		cfg.Addr = args[0]
		if _, _, err := net.SplitHostPort(cfg.Addr); err != nil {
			cfg.Addr = net.JoinHostPort(cfg.Addr, "27777")
		}
	default:
		fmt.Print(usage)
		os.Exit(2)
	}
	if strings.ContainsAny(*code, " \t\r\n") {
		log.Fatal("-code cannot contain spaces")
	}
	cfg.Name, cfg.Code = *name, *code

	pipes, err := openPipes()
	if err != nil {
		log.Fatalf("cannot open the game connection (is another copy running?): %v", err)
	}
	for {
		log.Print("waiting for the game to start")
		r, w, err := pipes.accept()
		if err != nil {
			log.Fatal(err)
		}
		log.Print("game connected")
		if err := bridge.Run(r, w, cfg, log.Printf); err != nil {
			log.Printf("game connection: %v", err)
		}
		r.Close()
		w.Close()
		log.Print("game closed")
	}
}
