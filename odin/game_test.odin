#+build !freestanding
#+private
package game

// Plays whole games without a window, and checks that the animated board ends every move as the rules do.
//
//   node odin/build.mjs test

import "base:runtime"
import "core:os"
import "core:testing"
import "rules"
import sapp "sokol-odin/sokol/app"
import clay "clay/bindings/odin/clay-odin"

// For tests that need one certain level, so that changing the real levels can't break them.
FIXED_LEVELS :: #load("check/levels.txt", string)

settle_board :: proc(t: ^testing.T) {
	frames := 0
	for board_busy() {
		board_update(now, 1.0 / 60)
		now += 1.0 / 60
		frames += 1
		if !testing.expect(t, frames < 60 * 20, "a move never ended") do return
	}
	testing.expect(t, board_settled(), "the board doesn't look like its rules")
}

@(test)
every_level_looks_like_its_rules :: proc(t: ^testing.T) {
	rules.load_levels()
	tapped: [rules.Kind]int
	for &level in rules.levels do for seed in 0 ..< u32(12) {
		board_reset(rules.create(&level, seed))
		for state.status == .Playing {
			cell := below(rules.count(&state))
			kind := state.cells[cell].kind
			if board_tap(cell) do tapped[kind] += 1
			settle_board(t)
			if testing.failed(t) do return
		}
	}
	for kind in ([4]rules.Kind{.Animal, .Rocket_H, .Rocket_V, .Bomb}) do testing.expect(t, tapped[kind] > 0)
}

@(test)
merging_boosters_look_like_their_rules :: proc(t: ^testing.T) {
	rules.load_levels(FIXED_LEVELS)
	boosters := [4]rules.Kind{.Rocket_H, .Rocket_V, .Bomb, .Disco}
	for a in boosters do for b in boosters {
		s := rules.create(&rules.levels[16], 3) // crates, ice and missing corners
		s.cells[4].kind = a
		s.cells[5].kind = b
		board_reset(s)
		testing.expect(t, board_tap(4))
		settle_board(t)
	}
}

// Three kinds of merging boosters, and a win with one move left.
@(test)
watching_a_replay_twice :: proc(t: ^testing.T) {
	rules.load_levels(FIXED_LEVELS)
	r, ok := rules.decode("1-1-f-0a030w1k0x0w16111f1e160w0q0x0w")
	testing.expect(t, ok)
	expected, _ := rules.run(&r)
	for _ in 0 ..< 2 {
		testing.expect(t, watch(r if len(current.moves) == 0 else current))
		testing.expect(t, watching && !counts)
		for frames := 0; screen == .Playing && frames < 60 * 60; frames += 1 {
			advance(1.0 / 60)
			now += 1.0 / 60
		}
		testing.expect_value(t, screen, Screen.Ended)
		testing.expect(t, board_settled() && state.cells == expected.cells)
		testing.expect_value(t, state.status, rules.Status.Won)
	}
	clear(&current.moves)
}

@(test)
progress_survives_saving :: proc(t: ^testing.T) {
	rules.load_levels()
	s: Save
	s.stars[0], s.stars[1] = 3, 1
	append(&s.board, "1-3-abc-0g18")
	text := write_save(&s)
	back := read_save(string(text[:]))
	testing.expect_value(t, back.stars, s.stars)
	testing.expect_value(t, string(back.board[:]), "1-3-abc-0g18")
	testing.expect_value(t, furthest(&back), 3)

	for broken in ([4]string{"", "hello", "9x", "\n\n\n"}) {
		b := read_save(broken)
		testing.expect_value(t, furthest(&b), 1)
	}
	for &star in s.stars do star = 2
	testing.expect_value(t, furthest(&s), len(rules.levels))
}

@(test)
stars_for_leftover_moves :: proc(t: ^testing.T) {
	testing.expect_value(t, stars_for(5, 15), 3)
	testing.expect_value(t, stars_for(4, 16), 2)
	testing.expect_value(t, stars_for(2, 18), 2)
	testing.expect_value(t, stars_for(1, 19), 1)
	testing.expect_value(t, stars_for(0, 20), 1)
}

@(test)
every_shape_fits :: proc(t: ^testing.T) {
	if len(meshes) == 0 do build_shapes()
	testing.expect(t, len(meshes) < MAX_MESHES)
	for m in meshes do testing.expect(t, m.count > 0)
	for v in vertices[:vertex_count] do for n in v.pos do if n != n do testing.fail_now(t, "a shape has a broken corner")
}

@(test)
the_save_file_is_replaced :: proc(t: ^testing.T) {
	save_beside_the_tests()
	buffer: [1024]u8
	for text in ([2]string{"first, and longer", "second"}) {
		platform_store(text)
		testing.expect_value(t, platform_load(buffer[:]), text)
	}
}

// So that no test touches the player's own progress. Tests run in the odin folder.
save_beside_the_tests :: proc() {
	os.set_env("ANIMAL_BLAST_FOLDER", "out/test-save")
}

@(test)
replay_codes_with_mistakes_are_refused :: proc(t: ^testing.T) {
	rules.load_levels()
	for bad in ([]string{"hello", "", "999-1-1-00", "1-0-1-", "1-9999-1-", "1-1-1-0", "1-1-1-zz", "1-1-zzzzzzz-", "1-1-1-0G"}) {
		r, ok := rules.decode(bad)
		if ok do _, ok = rules.run(&r)
		testing.expectf(t, !ok, "%q was accepted", bad)
	}
}

@(test)
debug_menu :: proc(t: ^testing.T) {
	save_beside_the_tests()
	rules.load_levels(FIXED_LEVELS)
	debug_open = true
	debug_paste("42")
	debug_do(.Level, 3)
	testing.expect(t, current.level == 3 && !debug_open && screen == .Playing)
	debug_do(.Load_Seed, 0)
	testing.expect(t, current.level == 3 && current.seed == 42 && !counts)

	debug_open = true
	debug_paste(" 1-1-F-0a030w1k0x0w16111f1e160w0q0x0w\n") // as pasted by someone in a hurry
	debug_do(.Jump, 0)
	testing.expect_value(t, len(current.moves), 15)
	testing.expect_value(t, state.status, rules.Status.Won)
	testing.expect(t, debug_check() && !counts && !debug_open)
	debug_do(.Undo, 0)
	testing.expect_value(t, len(current.moves), 14)
	testing.expect(t, state.status == .Playing && debug_check())
	debug_do(.Watch, 0)
	testing.expect(t, watching && len(current.moves) == 0)

	debug_open = true
	debug_do(.Load_Seed, 0) // a replay code is not a seed
	testing.expect(t, debug_open)
	debug_paste("1-1-f-zz")
	debug_do(.Watch, 0)
	testing.expect(t, debug_open)

	debug_do(.Unlock, 0)
	testing.expect_value(t, furthest(&progress), len(rules.levels))
	debug_do(.Erase, 0)
	testing.expect_value(t, furthest(&progress), 1)
	debug_do(.Previous, 0)
	testing.expect_value(t, screen, Screen.Playing)
	clear(&current.moves)
}

@(private = "file")
run_until :: proc(t: ^testing.T, done: proc() -> bool) {
	for frames := 0; !done(); frames += 1 {
		if !testing.expect(t, frames < 60 * 30, "it never got there") do return
		advance(1.0 / 60)
		now += 1.0 / 60
	}
}

@(test)
a_quick_tap_waits_for_the_board :: proc(t: ^testing.T) {
	save_beside_the_tests()
	rules.load_levels(FIXED_LEVELS)
	debug_open = false
	// A window where one cell is one pixel, and the middle of the first cell is at (0.5, 8.5).
	play(1, 42, true)
	window.cell, window.across, window.up = 1, 8, 9
	window.left, window.bottom = -3.5, -4
	press_cell :: proc(i: int) {
		press_board(f32(i % state.width) + 0.5, f32(state.height - 1 - i / state.width) + 0.5)
	}
	first := 0
	for !rules.can_tap(&state, first) do first += 1
	press_cell(first)
	testing.expect_value(t, len(current.moves), 1)
	testing.expect(t, board_busy())

	// A tile that lies still while the others fall, so it is also where it is seen.
	second := 0
	for !rules.can_tap(&state, second) || board_tile_at(f32(second % state.width), f32(second / state.width)) != state.cells[second].id do second += 1
	press_cell(second)
	testing.expect_value(t, len(current.moves), 1)
	run_until(t, proc() -> bool {return len(current.moves) == 2 || !board_busy()})
	advance(1.0 / 60)
	testing.expect_value(t, len(current.moves), 2)
	testing.expect_value(t, int(current.moves[1]), second)

	// One that waits too long is forgotten.
	speed = 0.1
	defer speed = 1
	press_cell(second if board_tile_at(f32(second % state.width), f32(second / state.width)) != 0 else 0)
	run_until(t, proc() -> bool {return !board_busy()})
	for _ in 0 ..< 30 do advance(1.0 / 60)
	testing.expect_value(t, len(current.moves), 2)
}

@(test)
moves_left_over_become_rockets :: proc(t: ^testing.T) {
	save_beside_the_tests()
	rules.load_levels(FIXED_LEVELS)
	debug_open = false
	r, _ := rules.decode("1-1-f-0a030w1k0x0w16111f1e160w0q0x0w")
	for left in ([4]u32{1, 7, 30, 0}) {
		resume(r, false)
		state.moves_left = left
		won := rules.hash(&state)
		testing.expect_value(t, screen, Screen.Playing)
		run_until(t, proc() -> bool {return screen == .Ended})
		testing.expect_value(t, party_age > 0, left > 0)
		testing.expect_value(t, board_moves_left(), 0)
		testing.expect(t, board_settled())
		testing.expect(t, rules.hash(&state) == won, "the party changed the real board")
	}

	// A press skips it, but not right after the winning move.
	resume(r, false)
	advance(1.0 / 60)
	press_board(0, 0)
	testing.expect_value(t, screen, Screen.Playing)
	for party_age < 0.55 do advance(1.0 / 60)
	press_board(0, 0)
	testing.expect_value(t, screen, Screen.Ended)

	calm = true
	defer calm = false
	resume(r, false)
	run_until(t, proc() -> bool {return screen == .Ended})
	testing.expect_value(t, party_age, 0)
}

// Two chicks above each other, which land one after the other in the same move.
@(test)
chicks_are_rescued_on_the_ground :: proc(t: ^testing.T) {
	rules.load_levels("level Test: 2 animals, 9 moves\n...\n.@.\n.@.\n...\n")
	defer rules.load_levels()
	s := rules.create(&rules.levels[0], 1)
	for &tile in s.cells[:3] do tile.color = 0
	s.cells[2].color = 1
	log: rules.Log
	won := s
	testing.expect(t, rules.play(&won, 0, &log))
	falls, rescued := 0, 0
	for e in log {
		if e.kind == .Fall_Begin do falls += 1
		if e.kind == .Rescued do rescued += 1
	}
	testing.expect_value(t, falls, 3)
	testing.expect_value(t, rescued, 2)
	testing.expect_value(t, won.status, rules.Status.Won)
	for tile in won.cells do testing.expect(t, tile.kind != .Chick)

	board_reset(s)
	board_tap(0)
	settle_board(t)
	testing.expect(t, state.cells == won.cells)
}

@(test)
nothing_clears_a_chick :: proc(t: ^testing.T) {
	rules.load_levels("level Test: 2 animals, 9 moves\n.....\n.....\n..@..\n.....\n#####\n")
	defer rules.load_levels()
	CHICK :: 12
	boosters := [4]rules.Kind{.Rocket_H, .Rocket_V, .Bomb, .Disco}
	for a in boosters do for b in boosters {
		s := rules.create(&rules.levels[0], 1)
		testing.expect(t, s.cells[CHICK].kind == .Chick && !rules.can_tap(&s, CHICK) && len(rules.group_at(&s, CHICK).cells) == 0)
		id := s.cells[CHICK].id
		s.cells[CHICK - 1].kind = a
		s.cells[CHICK - 2].kind = b
		rules.blast(&s, CHICK - 1, nil)
		testing.expectf(t, s.cells[CHICK].id == id, "%v and %v cleared the chick", a, b)
	}
}

// Animals that no shuffle can bring together: a rocket is the way out.
@(test)
a_hopeless_board_gets_a_rocket :: proc(t: ^testing.T) {
	defer rules.load_levels()
	// From the start, also when everything is in ice. The ice still counts as broken.
	for text in ([2]string{"level Test: 2 animals, 9 moves\n.#.\n", "level Test: 2 animals, 9 moves\n*#*\n"}) {
		rules.load_levels(text)
		s := rules.create(&rules.levels[0], 1)
		rockets, frozen: u32
		for i in 0 ..< 3 {
			if rules.is_booster(s.cells[i]) && rules.can_tap(&s, i) do rockets += 1
			if s.cells[i].frozen do frozen += 1
		}
		testing.expect_value(t, rockets, 1)
		for g in s.goals do if g.target == rules.ICE_GOAL do testing.expect_value(t, g.left, frozen)
	}

	// After a move, and the board shows it.
	rules.load_levels("level Test: 5 animals, 9 moves, cat 50\n.._.\n")
	given := 0
	for seed in 0 ..< u32(40) {
		s := rules.create(&rules.levels[0], seed)
		for i in ([3]int{0, 1, 3}) do s.cells[i].kind = .Animal
		s.cells[0].color, s.cells[1].color = 0, 0
		board_reset(s)
		log: rules.Log
		rules.play(&s, 0, &log)
		for e in log do if e.kind == .Rocket_Given do given += 1
		testing.expect(t, board_tap(0))
		settle_board(t)
		testing.expect(t, state.cells == s.cells)
		can := false
		for i in 0 ..< rules.count(&s) do can ||= rules.can_tap(&s, i)
		testing.expect(t, can, "a stuck board")
	}
	testing.expect(t, given > 0)
}

@(test)
a_replay_ends_soon_after_its_last_move :: proc(t: ^testing.T) {
	rules.load_levels(FIXED_LEVELS)
	debug_open = false
	r, ok := rules.decode("1-1-f-0a03")
	testing.expect(t, ok && watch(r))
	run_until(t, proc() -> bool {return len(current.moves) == 2 && !board_busy()})
	frames := 0
	for ; screen == .Playing && frames < 600; frames += 1 do advance(1.0 / 60)
	testing.expectf(t, frames < 60, "it took %d frames", frames)
}

// Every feature flag on: the same taps on the same level give the same board
// twice. The rules only, no board. See rules/flags.odin.
@(test)
feature_flags_are_deterministic :: proc(t: ^testing.T) {
	defer rules.no_flags()
	rules.enable_all()
	rules.load_levels(FIXED_LEVELS)
	luck: u32 = 987654321
	for li in 0 ..< len(rules.levels) {
		first := rules.create(&rules.levels[li], 424242)
		second := rules.create(&rules.levels[li], 424242)
		for _ in 0 ..< 300 {
			if first.status != .Playing do break
			luck = luck * 1103515245 + 12345
			cell := int(u32(u64(luck) * u64(rules.count(&first)) >> 32))
			rules.play(&first, cell, nil)
			rules.play(&second, cell, nil)
		}
		testing.expectf(t, rules.hash(&first) == rules.hash(&second), "level %d played differently twice", li)
	}
}

// A gift pops a booster when tapped, and an egg hatches into a chick when a
// group clearing beside it is done.
@(test)
gifts_and_eggs_work :: proc(t: ^testing.T) {
	defer rules.no_flags()
	rules.enable("gift")
	rules.enable("egg")
	rules.load_levels("level Gifts: 2 animals, 30 moves, cat 10\n&....+\n......\n..@...\n......\n")
	s := rules.create(&rules.levels[0], 9)
	testing.expect(t, s.cells[18].kind == .Gift, "the gift is not where the drawing puts it")
	testing.expect(t, s.cells[23].kind == .Egg, "the egg is not where the drawing puts it")
	testing.expect(t, rules.play(&s, 18, nil), "the gift cannot be tapped")
	testing.expect(t, s.cells[18].kind == .Rocket_H, "the gift popped something else")
	// A group of three beside the egg, with its neighbours kept a different
	// colour, so the group is exactly these three and the chick stays put.
	for i in ([3]int{16, 21, 22}) {
		s.cells[i].kind = .Animal
		s.cells[i].color = 0
		s.cells[i].frozen = false
	}
	for i in ([4]int{10, 15, 17, 20}) {
		s.cells[i].kind = .Animal
		s.cells[i].color = 1
		s.cells[i].frozen = false
	}
	testing.expect(t, rules.play(&s, 22, nil), "the group beside the egg cannot be tapped")
	testing.expect(t, s.cells[23].kind == .Chick, "the egg did not hatch")
}

// The scenario list is laid out by clay: lay it out headless, scroll it with the
// wheel, and say the rows came back as commands.
@(test)
the_scenario_list_lays_out :: proc(t: ^testing.T) {
	save_beside_the_tests()
	rules.load_levels()
	if len(meshes) == 0 do build_shapes()
	clay_setup()
	window.pixels = 1
	window.w, window.h = 520, 400 // short, so the rows do not fit and the list can scroll
	window.cell = 40
	window.point = 1 / 40
	window.across, window.up = 40, 60
	window.left, window.bottom = -3, -4
	play(1, 7)
	debugging, debug_open = true, true
	debug_do(.Scenarios, 0)
	put_debug()
	testing.expect(t, clay_commands > 0, "the list made no commands")

	top := clay.GetElementData(clay.ID("row", 1)).boundingBox.y

	clay_move_at(20, 20) // the pointer parked away from the list
	clay_scroll(-1, 200, 200) // the wheel, downwards, over the list
	for _ in 0 ..< 2 do put_debug()
	data := clay.GetScrollContainerData(clay.ID("scenario-list"))
	testing.expect(t, data.found, "the list is not a scroll container")
	testing.expectf(t, data.scrollPosition^[1] < 0, "the list did not scroll: %f", data.scrollPosition^[1])
	wheeled := data.scrollPosition^[1]
	// The position is only clay's bookkeeping: the rows themselves have to move.
	moved_to := clay.GetElementData(clay.ID("row", 1)).boundingBox.y
	testing.expectf(t, moved_to < top, "the first row stayed at %f", moved_to)

	// A drag over the list scrolls it too, the way a touch screen would. Clay
	// takes its origin on the first frame the pressed pointer is over the
	// container, so the drag needs a frame of its own before it moves.
	clay_down_at(200, 300)
	put_debug()
	clay_move_at(200, 280)
	put_debug()
	clay_move_at(200, 240)
	put_debug()
	clay_up(200, 240)
	testing.expectf(t, clay.GetScrollContainerData(clay.ID("scenario-list")).scrollPosition^[1] != wheeled, "a drag did not move the list")

	debugging, debug_open = false, false
	debug_do(.Scenario_Back, 0)
	screen = .Playing
}

// Sokol's coordinates and clay's layout share one space even on a scaled window:
// the backing pixels, window.w * window.pixels across. A notch near the list's
// bottom edge must scroll it; scaling the coordinates again would park the
// pointer below the container, and the wheel would spin freely — the bug that
// made the list look unscrollable on a Retina window while a headless test at
// one pixel per point stayed green.
@(test)
the_wheel_and_the_list_share_one_space :: proc(t: ^testing.T) {
	save_beside_the_tests()
	rules.load_levels()
	if len(meshes) == 0 do build_shapes()
	clay_setup()
	window.pixels = 2 // a scaled window, the kind that hid the bug
	window.w, window.h = 520, 400
	window.cell = 40
	window.point = 1 / 40
	window.across, window.up = 40, 60
	window.left, window.bottom = -3, -4
	play(1, 7)
	debugging, debug_open = true, true
	debug_do(.Scenarios, 0)
	put_debug() // one frame of layout, so the pointer's hit test has a tree

	list := clay.GetElementData(clay.ID("scenario-list"))
	testing.expect(t, list.found, "the list is not there")
	b := list.boundingBox
	// Over the list as it is, and far below it once multiplied by the scale.
	x, y := b.x + b.width / 2, b.y + b.height - 8
	clay_move_at(10, 10) // the pointer parked away, so only the wheel's counts
	clay_scroll(-1, x, y)
	for _ in 0 ..< 2 do put_debug()
	data := clay.GetScrollContainerData(clay.ID("scenario-list"))
	testing.expect(t, data.found, "the list is not a scroll container")
	testing.expectf(t, data.scrollPosition^[1] < 0, "the wheel at (%f, %f) left the list at %f", x, y, data.scrollPosition^[1])

	debugging, debug_open = false, false
	debug_do(.Scenario_Back, 0)
	screen = .Playing
}

// The desktop keyboard: S opens the scenario list and S inside it walks back to
// the menu; the arrows change the level and R starts it over.
@(test)
the_keyboard_shortcuts_work :: proc(t: ^testing.T) {
	rules.load_levels()
	play(1, 7)
	key(sapp.Keycode.RIGHT)
	testing.expect_value(t, current.level, 2)
	key(sapp.Keycode.LEFT)
	testing.expect_value(t, current.level, 1)
	key(sapp.Keycode.R)
	testing.expect_value(t, current.level, 1)
	seed := current.seed
	key(sapp.Keycode.R)
	testing.expect(t, current.seed == seed, "R did not keep the seed")

	key(sapp.Keycode.S)
	testing.expect(t, debug_open && debug_scenarios, "S did not open the scenario list")
	debug_key(sapp.Keycode.S)
	testing.expect(t, !debug_scenarios, "S inside the list did not walk back")
	debug_do(.Toggle, 0)
	testing.expect(t, !debug_open)

	key(sapp.Keycode.ESCAPE)
	testing.expect_value(t, screen, Screen.Paused)
	key(sapp.Keycode.ESCAPE)
	testing.expect_value(t, screen, Screen.Playing)

	// The map has no board, but the list is a key away from there too.
	screen = .Map
	key(sapp.Keycode.S)
	testing.expect(t, debug_open && debug_scenarios, "S did not open the list from the map")
	debug_do(.Toggle, 0)
	testing.expect(t, !debug_open)
	screen = .Playing
}

// Restarting runs the scenario again, not the placeholder level behind it.
@(test)
restarting_a_scenario_runs_the_scenario :: proc(t: ^testing.T) {
	rules.load_levels()
	ok, _ := watch_scenario(1)
	testing.expect(t, ok)
	testing.expect(t, scenario >= 1 && watching)
	scenarios, _ := parse_scenarios(SCENARIOS)
	testing.expect(t, board_label() == scenarios[0].name, "the header does not name the scenario")
	restart(platform_seed(), true)
	testing.expect(t, scenario >= 1, "restart left the scenario")
	testing.expect(t, watching, "the scenario did not run again")

	scenario = -1
	watching = false
	restart(platform_seed(), true)
	testing.expect(t, !watching, "a level restart should not be a scenario")

	// A practice session restarts with its boosters, not as a plain level, and
	// keeps its seed; the hand-off keeps it too.
	practice_scenario(1, current.level, platform_seed())
	testing.expect(t, practice >= 1)
	testing.expect(t, board_label() == scenarios[0].name, "the header does not name the practice")
	pseed := current.seed
	restart(platform_seed(), true)
	testing.expect(t, practice >= 1, "restart left the practice session")
	testing.expect(t, current.seed == pseed, "restart did not keep the practice seed")
	practice = -1
}

// The hand-off carries the board, the flags and the screen across a reload, and
// brings a scenario back as the scenario.
@(test)
the_hand_off_carries_the_board :: proc(t: ^testing.T) {
	rules.load_levels()
	rules.enable_all() // the board is tapped and replayed under the same flags
	play(1, 7)
	for i in 0 ..< rules.count(&state) {
		if rules.can_tap(&state, i) {
			testing.expect(t, board_tap(i))
			append(&current.moves, u8(i)) // what the tap proc would have done
			break
		}
	}
	settle_board(t)
	testing.expect(t, len(current.moves) == 1)
	buf := make([^]u8, 8192, context.temp_allocator)
	written := game_export_state(buf, 8192)
	testing.expect(t, written > 22)

	rules.no_flags()
	screen = .Map
	testing.expect(t, game_import_state(buf, written))
	testing.expect_value(t, screen, Screen.Playing)
	testing.expect(t, len(current.moves) == 1, "the hand-off lost the board")
	testing.expect(t, rules.on(.Blowtorch), "the hand-off lost the flags")

	// A scenario in play comes back as the scenario, not as its level.
	watch_scenario(1)
	written = game_export_state(buf, 8192)
	scenario = -1
	watching = false
	testing.expect(t, game_import_state(buf, written))
	testing.expect(t, scenario == 1 && watching, "the hand-off lost the scenario")

	// A practice session comes back with its seed.
	practice_scenario(1, current.level, 11)
	esed := current.seed
	written = game_export_state(buf, 8192)
	practice = -1
	testing.expect(t, game_import_state(buf, written))
	testing.expect(t, practice == 1 && current.seed == esed, "the hand-off lost the practice")
	rules.no_flags()
}

// The web build has no heap: whatever is allocated there comes back empty.
@(test)
scenario_texts_need_no_heap :: proc(t: ^testing.T) {
	context.allocator = runtime.nil_allocator()
	defer {
		rules.no_flags()
		watching, scenario, counts = false, -1, false
		scenario_name, scenario_verdict, scenario_ok = "", "", false
		current = {}
		board_reset(state)
	}
	fill_scenario_labels()
	testing.expect(t, len(scenario_labels[0]) > 0, "a row has no name")
	ok, detail := watch_scenario(1)
	testing.expectf(t, ok, "%s", detail)
	testing.expect(t, len(scenario_name) > 0, "the scenario has no name")
	finish_scenario()
	testing.expect(t, len(scenario_verdict) > 0, "there is no verdict")
}
