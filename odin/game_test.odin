#+build !freestanding
#+private
package game

// Plays whole games without a window, and checks that the animated board ends every move as the rules do.
//
//   node odin/build.mjs test

import "core:os"
import "core:testing"
import "rules"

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
	rules.load_levels()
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
	rules.load_levels()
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
	os.set_env("ANIMAL_BLAST_FOLDER", "out/test-save") // tests run in this folder
	buffer: [1024]u8
	for text in ([2]string{"first, and longer", "second"}) {
		platform_store(text)
		testing.expect_value(t, platform_load(buffer[:]), text)
	}
}
