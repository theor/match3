#+build !freestanding
#+private
package game

// Runs the scenarios in scenarios.txt two ways: through the rules alone, and
// through the animated board, which checks that the board shows what the rules
// do. A scenario is a board, a few taps, and what must come of them; the file
// explains its own drawing.
//
//   node odin/build.mjs test

import "core:fmt"
import "core:testing"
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
	rest := text
	sc: Scenario
	started := false
	for len(rest) > 0 {
		line := rules.trim(rules.cut(&rest, '\n'))
		if len(line) == 0 || line[0] == '#' do continue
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
	assert(lines > 0, fmt.tprintf("scenario %s has no drawing", sc.name))
	sc.level.height = lines
	crates, frozen, chicks: u32
	for yi in 0 ..< lines {
		line := drawing[yi]
		if sc.level.width == 0 do sc.level.width = len(line)
		assert(len(line) == sc.level.width, fmt.tprintf("scenario %s has uneven drawing lines", sc.name))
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
	assert(len(sc.level.goals) > 0, fmt.tprintf("scenario %s has no goals", sc.name))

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
			assert(target >= 0, fmt.tprintf("scenario %s has an unknown goal", sc.name))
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
	assert(x < u32(sc.level.width) && y < u32(sc.level.height), fmt.tprintf("scenario %s taps off the board", sc.name))
	return int(y) * sc.level.width + int(x)
}

read_expect :: proc(sc: ^Scenario, text: string) {
	line := rules.trim(text)
	if len(line) >= 5 && line[:5] == "hash " {
		n, ok := rules.parse_number(line[5:], 16)
		assert(ok, fmt.tprintf("scenario %s has a bad hash", sc.name))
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

// ---------- The two ways through a scenario ----------

// Sets the board up: the level from the drawing, then the boosters on it.
setup :: proc(sc: ^Scenario) -> rules.State {
	s := rules.create(&sc.level, sc.seed)
	for kind, i in sc.placed do if kind != .None {
		s.cells[i].kind = kind
		s.cells[i].frozen = false
	}
	return s
}

// The rules alone: every tap must play, and the board must end as the scenario says.
@(test)
scenarios_headless :: proc(t: ^testing.T) {
	defer rules.no_flags()
	rules.enable_all()
	scenarios, n := parse_scenarios(SCENARIOS)
	for i in 0 ..< n {
		sc := &scenarios[i]
		s := setup(sc)
		for j in 0 ..< sc.n_taps {
			tap := sc.taps[j]
			testing.expectf(t, rules.play(&s, tap, nil), "scenario %s: tap %d did not play", sc.name, tap)
		}
		if status, wanted := sc.status.?; wanted do testing.expectf(t, s.status == status, "scenario %s: status %v, wanted %v", sc.name, s.status, status)
		if sc.has_hash do testing.expectf(t, rules.hash(&s) == sc.hash, "scenario %s: hash %08x, wanted %08x", sc.name, rules.hash(&s), sc.hash)
	}
}

// The same scenarios through the animated board: every move must end as the rules do.
@(test)
scenarios_look_like_their_rules :: proc(t: ^testing.T) {
	defer rules.no_flags()
	rules.enable_all()
	scenarios, n := parse_scenarios(SCENARIOS)
	for i in 0 ..< n {
		sc := &scenarios[i]
		s := setup(sc)
		board_reset(s)
		for j in 0 ..< sc.n_taps {
			tap := sc.taps[j]
			testing.expectf(t, board_tap(tap), "scenario %s: tap %d did not play", sc.name, tap)
			frames := 0
			for board_busy() {
				board_update(now, 1.0 / 60)
				now += 1.0 / 60
				frames += 1
				if !testing.expectf(t, frames < 60 * 20, "scenario %s: a move never ended", sc.name) do return
			}
			testing.expectf(t, board_settled(), "scenario %s: the board doesn't look like its rules", sc.name)
			if testing.failed(t) do break // this scenario is done; the next one starts fresh
		}
	}
}

