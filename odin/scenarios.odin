package game

// The scenarios in scenarios.txt, for the tests in scenarios_test.odin and for
// the debug menu, which plays one on the real board. A scenario is a board, a
// few taps, and what must come of them; scenarios.txt explains its own drawing.
// This file only reads and plays scenarios through the rules, so it works on
// the web too.

import "rules"

SCENARIOS :: #load("scenarios.txt", string)

Scenario :: struct {
	name:     string,
	level:    rules.Level,
	seed:     u32,
	taps:     [64]int,                     // cell indexes, from the taps
	n_taps:   int,
	status:   Maybe(rules.Status),          // what the scenario expects after its taps
	hash:     u32,                          // the board hash it expects, when it says
	has_hash: bool,
	placed:   [rules.MAX_CELLS]rules.Kind,  // boosters the drawing puts on the board
	lines:    [128]string,                  // everything under the scenario line, raw
	n_lines:  int,
}

// ---------- Parsing ----------

parse_scenarios :: proc(text: string) -> (out: [64]Scenario, n: int) {
	prof("parse_scenarios")
	rest := text
	sc: Scenario
	started := false
	for len(rest) > 0 {
		line := rules.trim(rules.cut(&rest, '\n'))
		if len(line) == 0 do continue
		// A comment is "#" and a space; a row of the drawing can start with crates.
		if line[0] == '#' && (len(line) == 1 || line[1] == ' ') do continue
		if len(line) >= 9 && line[:9] == "scenario " {
			if started {
				finish(&sc, &out, &n)
			}
			sc = Scenario{}
			sc.seed = 1
			started = true
			read_header(&sc, line[9:])
			continue
		}
		assert(started, "scenarios.txt has a line before the first scenario")
		sc.lines[sc.n_lines] = line
		sc.n_lines += 1
	}
	if started do finish(&sc, &out, &n)
	return
}

// Builds the level from the drawing, then reads the directives, then adds the
// scenario to the list.
finish :: proc(sc: ^Scenario, out: ^[64]Scenario, n: ^int) {
	// The drawing: every line that is not a directive, first line on top.
	drawing: [128]string
	lines := 0
	for i in 0 ..< sc.n_lines do if !is_directive(sc.lines[i]) {
		drawing[lines] = sc.lines[i]
		lines += 1
	}
	assert(lines > 0, in_scenario(sc, "has no drawing"))
	sc.level.height = lines
	crates, frozen, chicks: u32
	for yi in 0 ..< lines {
		line := drawing[yi]
		if sc.level.width == 0 do sc.level.width = len(line)
		assert(len(line) == sc.level.width, in_scenario(sc, "has uneven drawing lines"))
		y := lines - 1 - yi
		for x in 0 ..< len(line) {
			i := y * sc.level.width + x
			ch := line[x]
			switch ch {
			case '.':
			case '*':
				sc.level.frozen += {i}
				frozen += 1
			case '#':
				sc.level.crates += {i}
				crates += 1
			case '_':
				sc.level.holes += {i}
			case '@':
				sc.level.chicks += {i}
				chicks += 1
			case '&':
				sc.level.gifts += {i}
			case '+':
				sc.level.eggs += {i}
			case 'H':
				sc.placed[i] = .Rocket_H
			case 'V':
				sc.placed[i] = .Rocket_V
			case 'B':
				sc.placed[i] = .Bomb
			case 'D':
				sc.placed[i] = .Disco
			case 'F':
				sc.placed[i] = .Blowtorch
			case 'T':
				sc.placed[i] = .Dynamite
			case '8':
				sc.placed[i] = .Hourglass
			case 'G':
				sc.placed[i] = .Genie
			case 'O':
				sc.placed[i] = .Boomerang
			case 'W':
				sc.placed[i] = .Tornado
			case 'S':
				sc.placed[i] = .BeeSwarm
			case 'M':
				sc.placed[i] = .MeteorShower
			case 'P':
				sc.placed[i] = .Paintbrush
			case 'C':
				sc.placed[i] = .RainCloud
			case 'A':
				sc.placed[i] = .Parade
			case 'U':
				sc.placed[i] = .Rewind
			case:
				panic("scenarios.txt has an unknown cell")
			}
		}
	}
	// Obstacle goals, as in levels.txt: before the written ones.
	goals := sc.level.goals
	clear(&sc.level.goals)
	if crates > 0 do append(&sc.level.goals, rules.Goal{rules.CRATE_GOAL, crates})
	if frozen > 0 do append(&sc.level.goals, rules.Goal{rules.ICE_GOAL, frozen})
	if chicks > 0 do append(&sc.level.goals, rules.Goal{rules.RESCUE_GOAL, chicks})
	for g in goals do append(&sc.level.goals, g)
	assert(len(sc.level.goals) > 0, in_scenario(sc, "has no goals"))

	// The directives, now that the width is known.
	for i in 0 ..< sc.n_lines {
		line := sc.lines[i]
		if len(line) >= 5 && line[:5] == "seed " {
			sc.seed = number(line[5:])
		} else if len(line) >= 4 && line[:4] == "tap " {
			sc.taps[sc.n_taps] = read_tap(sc, line[4:])
			sc.n_taps += 1
		} else if len(line) >= 7 && line[:7] == "expect " {
			read_expect(sc, line[7:])
		}
	}
	out[n^] = sc^
	n^ += 1
}

is_directive :: proc(line: string) -> bool {
	for prefix in ([3]string{"seed ", "tap ", "expect "}) do if len(line) >= len(prefix) && line[:len(prefix)] == prefix do return true
	return false
}

// "NAME: 3 animals, 20 moves, cat 5", the way levels.txt writes a level.
read_header :: proc(sc: ^Scenario, line: string) {
	rest := line
	sc.name = rules.cut(&rest, ':')
	for len(rest) > 0 {
		words := rules.trim(rules.cut(&rest, ','))
		space := len(words) - 1
		for space > 0 && words[space] != ' ' do space -= 1
		before, after := words[:space], words[space + 1:]
		switch after {
		case "animals":
			sc.level.colors = number(before)
		case "moves":
			sc.level.moves = number(before)
		case:
			target := -1
			for name, i in rules.ANIMALS do if name == before do target = i
			assert(target >= 0, in_scenario(sc, "has an unknown goal"))
			append(&sc.level.goals, rules.Goal{u32(target), number(after)})
		}
	}
}

// "X,Y", X from the left and Y from the bottom, as the rules count them.
read_tap :: proc(sc: ^Scenario, text: string) -> int {
	rest := text
	xs := rules.cut(&rest, ',')
	x := number(xs)
	y := number(rest)
	assert(x < u32(sc.level.width) && y < u32(sc.level.height), in_scenario(sc, "taps off the board"))
	return int(y) * sc.level.width + int(x)
}

read_expect :: proc(sc: ^Scenario, text: string) {
	line := rules.trim(text)
	if len(line) >= 5 && line[:5] == "hash " {
		n, ok := rules.parse_number(line[5:], 16)
		assert(ok, in_scenario(sc, "has a bad hash"))
		sc.has_hash = true
		sc.hash = n
		return
	}
	switch line {
	case "won":
		sc.status = .Won
	case "lost":
		sc.status = .Lost
	case "playing":
		sc.status = .Playing
	case:
		panic("scenarios.txt has a bad expect line")
	}
}

number :: proc(text: string) -> u32 {
	n, ok := rules.parse_number(rules.trim(text), 10)
	assert(ok, "scenarios.txt has a bad number")
	return n
}

// ---------- Playing a scenario ----------

// Sets the board up: the level from the drawing, then the boosters on it.
setup :: proc(sc: ^Scenario) -> rules.State {
	s := rules.create(&sc.level, sc.seed)
	for kind, i in sc.placed do if kind != .None {
		s.cells[i].kind = kind
		s.cells[i].frozen = false
	}
	return s
}

// ---------- Text, without core:fmt ----------

// The fmt machinery is too heavy for the web build, so the texts here are built
// by hand. keep makes them outlast the frame, unlike join's ring of buffers,
// which is only good for drawing.

// Copies a text into `slot`. The web build has no heap, so strings.clone would
// give back nothing there.
keep :: proc(slot: []u8, chars: string) -> string {
	return string(slot[:copy(slot, chars)])
}

// The last few messages about scenarios, each good until four more are made.
@(private = "file")
message_of :: proc(chars: string) -> string {
	@(static) slots: [4][192]u8
	@(static) last: int
	last = (last + 1) % len(slots)
	return keep(slots[last][:], chars)
}

status_name :: proc(s: rules.Status) -> string {
	if s == .Won do return "won"
	if s == .Lost do return "lost"
	return "still going"
}

// "scenario NAME: WHAT", for the asserts above.
@(private)
in_scenario :: proc(sc: ^Scenario, what: string) -> string {
	out: [dynamic; 128]u8
	append(&out, "scenario ")
	append(&out, sc.name)
	append(&out, ": ")
	append(&out, what)
	return message_of(string(out[:]))
}

// "scenarios go from 1 to N", for a number that is not one.
scenario_range :: proc(count: int) -> string {
	out: [dynamic; 64]u8
	append(&out, "scenarios go from 1 to ")
	rules.put_number(&out, u32(count), 10)
	return message_of(string(out[:]))
}

// ---------- The check ----------

// Whether a board ended the way the scenario says, and what to tell about it.
// The tests use it on a fresh board; the debug menu uses it on the board that
// was just played.
ends_like :: proc(sc: ^Scenario, s: ^rules.State) -> (ok: bool, detail: string) {
	if status, wanted := sc.status.?; wanted && s.status != status {
		out: [dynamic; 96]u8
		append(&out, "the board ended ")
		append(&out, status_name(s.status))
		append(&out, ", the scenario says ")
		append(&out, status_name(status))
		return false, message_of(string(out[:]))
	}
	if sc.has_hash {
		h := rules.hash(s)
		if h != sc.hash {
			out: [dynamic; 96]u8
			append(&out, "the board hash is ")
			rules.put_number(&out, h, 16, 8)
			append(&out, ", the scenario says ")
			rules.put_number(&out, sc.hash, 16, 8)
			return false, message_of(string(out[:]))
		}
	}
	return true, "passed"
}

// Plays one scenario through the rules alone, and says whether it ends the way
// the scenario says. The tests use this, and so does the debug menu, before it
// starts a scenario on the real board.
scenario_check :: proc(sc: ^Scenario) -> (ok: bool, detail: string) {
	prof("scenario_check")
	s := setup(sc)
	for j in 0 ..< sc.n_taps {
		if !rules.play(&s, sc.taps[j], nil) {
			out: [dynamic; 64]u8
			append(&out, "tap ")
			rules.put_number(&out, u32(j + 1), 10)
			append(&out, " did not play")
			return false, message_of(string(out[:]))
		}
	}
	return ends_like(sc, &s)
}
