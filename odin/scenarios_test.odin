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