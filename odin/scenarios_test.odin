#+build !freestanding
#+private
package game

// Runs the scenarios in scenarios.txt three ways: through the rules alone,
// through the animated board, which checks that the board shows what the rules
// do, and through the debug menu's watch, which is the way a person sees them.
// The parsing and the rules check live in scenarios.odin.
//
//   node odin/build.mjs test

import "core:testing"
import "rules"

// The rules alone: every tap must play, and the board must end as the scenario says.
@(test)
scenarios_headless :: proc(t: ^testing.T) {
	defer rules.no_flags()
	rules.enable_all()
	scenarios, n := parse_scenarios(SCENARIOS)
	for i in 0 ..< n {
		ok, detail := scenario_check(&scenarios[i])
		testing.expectf(t, ok, "scenario %s: %s", scenarios[i].name, detail)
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

// The debug menu's way through a scenario: the real board plays its taps, and
// the verdict says the board ended as the scenario says.
@(test)
scenarios_watch_and_pass :: proc(t: ^testing.T) {
	defer rules.no_flags()
	defer {
		// Leave the game as the other tests expect to find it: no scenario, no
		// replay in progress, no party, and nothing in current.
		watching = false
		scenario = -1
		scenario_ok, scenario_verdict = false, ""
		counts = false
		current = {}
		board_reset(state) // clears the party, the tweens and the views
	}
	_, n := parse_scenarios(SCENARIOS)
	for number in 1 ..= n {
		ok, detail := watch_scenario(number)
		testing.expectf(t, ok, "scenario %d could not start: %s", number, detail)
		frames := 0
		for screen == .Playing && frames < 60 * 120 {
			advance(1.0 / 60)
			now += 1.0 / 60
			frames += 1
		}
		testing.expectf(t, scenario_ok, "scenario %d did not pass: %s", number, scenario_verdict)
		if testing.failed(t) do return
	}
}

// Every scenario must show the booster its name promises: the taps' log has to
// carry that booster's event. A scenario whose name promises X but whose taps
// never fire X is testing something else.
@(test)
scenarios_show_what_they_name :: proc(t: ^testing.T) {
	defer rules.no_flags()
	rules.enable_all()
	scenarios, n := parse_scenarios(SCENARIOS)
	for i in 0 ..< n {
		sc := &scenarios[i]
		s := setup(sc)
		log: rules.Log
		for j in 0 ..< sc.n_taps do testing.expectf(t, rules.play(&s, sc.taps[j], &log), "scenario %s: tap %d did not play", sc.name, j + 1)
		ok, what := shows_booster(&log, sc.name)
		testing.expectf(t, ok, "scenario %s never showed it: %s", sc.name, what)
	}
}

// What a scenario's name promises, and whether the log carries it. The merge
// scenarios show their numbers: a storm is more than three rockets firing alone,
// and the big ones clear most of a board a bomb could never reach.
contains :: proc(haystack, needle: string) -> bool {
	for i in 0 ..< len(haystack) - len(needle) + 1 {
		if haystack[i:i + len(needle)] == needle do return true
	}
	return false
}

shows_booster :: proc(log: ^rules.Log, name: string) -> (ok: bool, what: string) {
	wanted: rules.Kind = .None
	if contains(name, "blowtorch") do wanted = .Blowtorch
	else if contains(name, "dynamite") do wanted = .Dynamite
	else if contains(name, "boomerang") do wanted = .Boomerang
	else if contains(name, "tornado") do wanted = .Tornado
	else if contains(name, "paintbrush") do wanted = .Paintbrush
	else if contains(name, "rain cloud") do wanted = .RainCloud
	else if contains(name, "bee swarm") do wanted = .BeeSwarm
	else if contains(name, "meteor shower") do wanted = .MeteorShower
	else if contains(name, "genie") do wanted = .Genie
	else if contains(name, "parade") do wanted = .Parade
	saw_blast, moves, rewound, cleared, rockets := false, 0, 0, 0, 0
	booster_touched, chick_hatched := false, false
	for e in log^ {
		#partial switch e.kind {
		case .Cleared: cleared += 1
		case .Blast:
			kind := rules.Kind(e.a)
			if kind == .Rocket_H || kind == .Rocket_V do rockets += 1
			if wanted != .None && kind == wanted do saw_blast = true
		case .Moves_Given: moves += 1
		case .Rewound: rewound += 1
		case .Transformed:
			tile := transmute(rules.Tile)(e.b)
			kind := tile.kind
			if kind > rules.Kind.Chick do booster_touched = true
			if kind == rules.Kind.Chick do chick_hatched = true
		}
	}
	if contains(name, "hourglass") do return moves > 0, "moves given back"
	if contains(name, "gift") do return booster_touched, "a gift turning into a booster"
	if contains(name, "egg") do return chick_hatched, "an egg hatching a chick"
	if contains(name, "rewind") do return rewound > 0, "a board put back"
	if contains(name, "storm") do return rockets >= 4, "at least four rocket blasts"
	if contains(name, "big bang") do return cleared >= 30, "a bomb-sized clear of thirty cells"
	if contains(name, "finale") do return cleared >= 30, "a finale clearing thirty cells"
	if contains(name, "black hole") do return cleared >= 30, "a black hole clearing thirty cells"
	if wanted != .None do return saw_blast, "a blast of the booster the name promises"
	return false, "the name promises no booster this audit knows"
}

// Practice puts a scenario's boosters on the current level, with room to play
// and no progress kept.
@(test)
practice_puts_boosters_on :: proc(t: ^testing.T) {
	defer {
		rules.no_flags()
		current = {}
		counts = false
	}
	rules.load_levels()
	current = rules.Replay{level = 3}
	ok, detail := practice_scenario(7, current.level, platform_seed()) // the tornado
	testing.expectf(t, ok, "%s", detail)
	found := false
	for cell in state.cells do if cell.kind == .Tornado do found = true
	testing.expect(t, found, "no tornado on the board")
	testing.expect(t, state.moves_left == rules.levels[2].moves * 4, "not four times the moves")
	testing.expect(t, !counts, "practice keeps progress")
}

// Practice shows a scenario's obstacles as well as its boosters, and keeps
// pieces side by side on a level of another width.
@(test)
practice_keeps_the_drawing :: proc(t: ^testing.T) {
	defer {
		rules.no_flags()
		current = {}
		counts = false
	}
	rules.load_levels()
	scenarios, n := parse_scenarios(SCENARIOS)
	for i in 0 ..< n {
		sc := &scenarios[i]
		ok, detail := practice_scenario(i + 1, 1, 7)
		testing.expectf(t, ok, "%s", detail)
		drawn := setup(sc)
		left := (state.width - drawn.width) / 2
		for cell in 0 ..< rules.count(&drawn) {
			x, y := cell % drawn.width + left, cell / drawn.width
			if x < 0 || x >= state.width || y >= state.height do continue
			there := state.cells[y * state.width + x]
			if drawn.cells[cell].frozen do testing.expectf(t, there.frozen, "scenario %s: ice missing at %d,%d", sc.name, x, y)
			if sc.placed[cell] != .None do testing.expectf(t, there.kind == sc.placed[cell], "scenario %s: booster missing at %d,%d", sc.name, x, y)
		}
	}
}

// The hint on a group shows what the tap really leaves.
@(test)
hints_match_what_the_group_leaves :: proc(t: ^testing.T) {
	defer rules.no_flags()
	rules.enable_all()
	scenarios, n := parse_scenarios(SCENARIOS)
	for i in 0 ..< n {
		sc := &scenarios[i]
		s := setup(sc)
		for j in 0 ..< sc.n_taps {
			tap := sc.taps[j]
			leaves: rules.Kind
			if s.cells[tap].kind == .Animal {
				group := rules.group_at(&s, tap)
				leaves = rules.group_leaves(&s, &group)
			}
			log: rules.Log
			if !rules.play(&s, tap, &log) do break
			made: rules.Kind
			for e in log do if e.kind == .Created do made = (transmute(rules.Tile)e.b).kind
			if made == .Rocket_V do made = .Rocket_H
			testing.expectf(t, made == leaves, "scenario %s: the hint said %v, the tap made %v", sc.name, leaves, made)
		}
	}
}

// A chick the genie carries home leaps out, and doesn't just pop.
@(test)
genie_chick_leaps :: proc(t: ^testing.T) {
	defer rules.no_flags()
	rules.enable_all()
	scenarios, _ := parse_scenarios("scenario genie: 3 animals, 20 moves\n......\n..@...\n......\n..G...\n......\n......\n")
	board_reset(setup(&scenarios[0]))
	testing.expect(t, board_tap(2 * 6 + 2))
	// Longer than a pop takes, shorter than a leap.
	for _ in 0 ..< 13 do board_update(now, 1.0 / 60)
	testing.expect(t, board_chicks_left() == 1, "the chick popped like an obstacle")
	settle_board(t)
	testing.expect(t, board_chicks_left() == 0)
}

// The tornado's swap is shown once, even when a rescue makes the tiles fall twice.
// The left column starts a row up, so the swap puts the chick straight on its ground.
@(test)
tornado_then_rescue_looks_like_its_rules :: proc(t: ^testing.T) {
	defer rules.no_flags()
	rules.enable_all()
	scenarios, _ := parse_scenarios("scenario tornado: 3 animals, 20 moves\n......\n......\n......\n......\n..@...\n_.W...\n")
	board_reset(setup(&scenarios[0]))
	testing.expect(t, board_tap(2))
	settle_board(t)
	testing.expect(t, state.goals[0].left == 0, "no chick was rescued, so nothing fell twice")
}

// Three discos touching, which no scenario draws.
@(test)
finale_looks_like_its_rules :: proc(t: ^testing.T) {
	defer rules.no_flags()
	rules.enable_all()
	scenarios, _ := parse_scenarios("scenario finale: 3 animals, 20 moves\n......\n..*...\n......\n.DDD..\n#.....\n......\n")
	board_reset(setup(&scenarios[0]))
	testing.expect(t, board_tap(2 * 6 + 2))
	settle_board(t)
}
