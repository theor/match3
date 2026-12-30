package game

// Animal Blast in Odin, for the desktop and the browser. See README.md.
//
//   node odin/build.mjs run

import "base:runtime"
import "core:c"
import "rules"
import sapp "sokol-odin/sokol/app"
import sg "sokol-odin/sokol/gfx"
import sglue "sokol-odin/sokol/glue"
import slog "sokol-odin/sokol/log"

Screen :: enum u8 {
	Playing,
	Paused,
	Ended,
	Map,
}

screen: Screen
@(private = "file")
ending: f32 // seconds since the last thing on the board came to rest
progress: Save
// The board on screen, from its first move. It is also what gets saved, copied and replayed.
current: rules.Replay
counts: bool // whether this board is saved and can earn stars
copied: bool // whether the replay code was just copied
calm: bool // the player asked their system for less motion
now: f64 // seconds since the start

// A replay being watched.
watching: bool
@(private = "file")
watched: rules.Replay
@(private = "file")
watch_wait: f32

// A scenario from scenarios.txt, played the way a replay is watched. -1 when there is none.
scenario: int = -1
// A scenario played freely, for the feel of its boosters. -1 when there is none.
practice: int = -1
// The name of the scenario being played, for the header; empty when there is none.
scenario_name: string
scenario_ok: bool
scenario_verdict: string

// Opened at a chosen level, to try things out: R, S and the arrow keys work.
@(private = "file")
trying: bool

// The tile touched while the board was still moving. It is played as soon as the board is ready, unless that takes too long.
@(private = "file")
early: struct {
	tile: u32,
	age:  f32,
}

main :: proc() {
	start_game()
}

// In the browser web/main.c calls this, and main is left out.
@(export)
start_game :: proc "c" () {
	context = runtime.default_context()
	sapp.run(
		{
			init_cb = game_init,
			frame_cb = game_frame,
			event_cb = game_event,
			cleanup_cb = game_cleanup,
			width = 520,
			height = 840,
			sample_count = 4,
			depth_format = .DEPTH_STENCIL, // the stencil hides tiles that wait above the board
			high_dpi = true,
			enable_clipboard = true,
			window_title = "Animal Blast",
			logger = {func = slog.func},
		},
	)
}

// The host in host/ loads the game as a library and calls these by name.
// init sets sokol up and starts the game; farewell frees what the outgoing
// library made in sokol, before the host unloads it, so the library coming in
// can set sokol up again from nothing.
@(export)
game_init :: proc "c" () {
	context = runtime.default_context()
	sg.setup({environment = sglue.environment(), logger = {func = slog.func}})
	game_setup()
}

@(export)
game_farewell :: proc "c" () {
	sg.shutdown()
}

@(private = "file")
game_setup :: proc() {
	context = runtime.default_context()
	prof("setup")
	rules.load_levels()
	draw_setup()
	clay_setup()
	calm = platform_calm()
	seed_chance(platform_seed())
	buffer: [1024]u8
	// Feature flags to try, for boosters that are not in the game yet, see rules/flags.odin.
	rest := platform_features(buffer[:])
	for len(rest) > 0 {
		name := rules.trim(rules.cut(&rest, ','))
		if len(name) > 0 do rules.enable(name)
	}
	progress = read_save(platform_load(buffer[:]))

	// A replay code, or a level and maybe a seed, opens that board. Anything else opens the map.
	// The words can also arrive in the environment, for the hot-reload host, whose
	// library has no args of its own.
	words := rules.trim(platform_env_words(buffer[:]))
	if len(words) == 0 do words = rules.trim(platform_words(buffer[:]))
	if len(words) >= 5 && words[:5] == "debug" {
		debugging = true
		words = words[5:]
	}
	words = rules.trim(words)
	if r, ok := rules.decode(words); ok && watch(r) do return
	if level, ok := rules.parse_number(rules.cut(&words, ' '), 10); ok && level >= 1 && int(level) <= len(rules.levels) {
		seed, chosen := rules.parse_number(rules.trim(words), 10)
		trying = true
		play(int(level), seed if chosen else platform_seed(), chosen)
		return
	}
	play(furthest(&progress), platform_seed())
	show_map()
}

@(export)
game_cleanup :: proc "c" () {
	context = runtime.default_context()
	sg.shutdown()
}

// ---------- Playing ----------

@(private = "file")
open :: proc(level: int, seed: u32, state: rules.State) {
	current = {
		level = level,
		seed  = seed,
	}
	screen = .Playing
	watching = false
	scenario = -1
	practice = -1
	scenario_name = ""
	scenario_ok = false
	scenario_verdict = ""
	copied = false
	early, ending = {}, 0
	board_reset(state)
}

// Starts a level. A chosen seed or a locked level is only for trying things out, so it leaves the progress alone.
play :: proc(level: int, seed: u32, chosen := false) {
	open(level, seed, rules.create(&rules.levels[level - 1], seed))
	counts = !chosen && level <= furthest(&progress)
}

// Starts over what is on screen. A scenario is a board and taps, not a level with
// a seed, so it runs again when there is one; a practice session runs again with
// its boosters; its placeholder level would only give a random board that looks
// like the scenario and is not.
restart :: proc(seed: u32, chosen := false) {
	if scenario >= 1 do watch_scenario(scenario)
	else if practice >= 1 do practice_scenario(practice, current.level, current.seed)
	else do play(current.level, seed, chosen)
}

// Rebuilds a saved game from its moves at once, to play on from there.
resume :: proc(r: rules.Replay, counting := true) {
	r := r
	state, ok := rules.run(&r)
	if !ok do return
	open(r.level, r.seed, state)
	current = r
	counts = counting
}

// The board in flight and the menu's state, as bytes, so a hot reload can carry
// them across: a header of lengths, flags, feature masks, session ids, level,
// seed and screen, then the replay code. The host holds the bytes while the old
// library goes and the new one comes.
@(export)
game_export_state :: proc "c" (buf: [^]u8, size: c.int) -> c.int {
	context = runtime.default_context()
	code := rules.encode(&current)
	flags := u32(0)
	if counts do flags |= 1
	if debugging do flags |= 2
	if debug_open do flags |= 4
	if debug_scenarios do flags |= 8
	mask := rules.flag_mask()
	scen := u32(scenario + 1) // stored one up, so none is zero
	prac := u32(practice + 1)
	lvl := u32(current.level)
	sed := current.seed
	if 26 + len(code) > int(size) do return -1
	buf[0] = u8(len(code))
	buf[1] = u8(len(code) >> 8)
	buf[2] = u8(len(code) >> 16)
	buf[3] = u8(len(code) >> 24)
	buf[4] = u8(flags)
	buf[5] = u8(mask)
	buf[6] = u8(mask >> 8)
	buf[7] = u8(mask >> 16)
	buf[8] = u8(mask >> 24)
	buf[9] = u8(scen)
	buf[10] = u8(scen >> 8)
	buf[11] = u8(scen >> 16)
	buf[12] = u8(scen >> 24)
	buf[13] = u8(prac)
	buf[14] = u8(prac >> 8)
	buf[15] = u8(prac >> 16)
	buf[16] = u8(prac >> 24)
	buf[17] = u8(screen)
	buf[18] = u8(lvl)
	buf[19] = u8(lvl >> 8)
	buf[20] = u8(lvl >> 16)
	buf[21] = u8(lvl >> 24)
	buf[22] = u8(sed)
	buf[23] = u8(sed >> 8)
	buf[24] = u8(sed >> 16)
	buf[25] = u8(sed >> 24)
	for i in 0 ..< len(code) do buf[26 + i] = code[i]
	return c.int(26 + len(code))
}

@(export)
game_import_state :: proc "c" (buf: [^]u8, size: c.int) -> bool {
	context = runtime.default_context()
	if size < 26 do return false
	n := int(buf[0]) | int(buf[1]) << 8 | int(buf[2]) << 16 | int(buf[3]) << 24
	flags := buf[4]
	mask := u32(buf[5]) | u32(buf[6]) << 8 | u32(buf[7]) << 16 | u32(buf[8]) << 24
	scen := int(u32(buf[9]) | u32(buf[10]) << 8 | u32(buf[11]) << 16 | u32(buf[12]) << 24) - 1
	prac := int(u32(buf[13]) | u32(buf[14]) << 8 | u32(buf[15]) << 16 | u32(buf[16]) << 24) - 1
	scr := Screen(buf[17])
	lvl := int(u32(buf[18]) | u32(buf[19]) << 8 | u32(buf[20]) << 16 | u32(buf[21]) << 24)
	sed := u32(buf[22]) | u32(buf[23]) << 8 | u32(buf[24]) << 16 | u32(buf[25]) << 24
	if 26 + n > int(size) do return false
	counts = flags & 1 != 0
	debugging = flags & 2 != 0
	debug_open = flags & 4 != 0
	debug_scenarios = flags & 8 != 0
	if debug_scenarios do fill_scenario_labels()
	rules.set_flag_mask(mask)
	scenario = scen
	practice = prac
	if scr == .Map do show_map()
	else if scenario >= 1 do watch_scenario(scenario) // runs again from its start
	else if practice >= 1 do practice_scenario(prac, lvl, sed)
	else {
		code: [1024]u8 // fixed, so len is the room there is; an open array reports 0
		if n > len(code) do return true // too long to carry; the rest still stands
		for i in 0 ..< n do code[i] = buf[26 + i]
		r, ok := rules.decode(string(code[:n]))
		if ok {
			_, ok = rules.run(&r)
			if ok do resume(r, counts)
		}
	}
	if scr == .Paused do screen = .Paused
	if scr == .Ended do screen = .Ended
	return true
}

@(private = "file")
tap :: proc(cell: int) {
	if !board_tap(cell) do return
	append(&current.moves, u8(cell))
	if !counts do return
	// Before the animation, in case the game is closed during it.
	if state.status == .Won {
		best := &progress.stars[current.level - 1]
		best^ = max(best^, stars_for(int(state.moves_left), len(current.moves)))
	}
	if state.status == .Playing do progress.board = rules.encode(&current)
	else do clear(&progress.board)
	store()
}

store :: proc() {
	text := write_save(&progress)
	platform_store(string(text[:]))
}

forget_board :: proc() {
	if !counts do return
	clear(&progress.board)
	store()
}

// Shows a replay from its start. Returns false if its moves aren't possible.
watch :: proc(r: rules.Replay) -> bool {
	r := r
	_ = rules.run(&r) or_return
	open(r.level, r.seed, rules.create(&rules.levels[r.level - 1], r.seed))
	watched = r
	watching = true
	watch_wait = 0
	counts = false
	return true
}

// Plays a scenario from scenarios.txt: its board, then its taps one at a time,
// the way a replay is watched. Returns whether it could start, and why not.
// The scenarios are written with every feature flag on, so they turn on.
watch_scenario :: proc(n: int) -> (ok: bool, detail: string) {
	prof("watch_scenario")
	scenarios, count := parse_scenarios(SCENARIOS)
	if n < 1 || n > count do return false, scenario_range(count)
	rules.enable_all()
	sc := &scenarios[n - 1]
	ok, detail = scenario_check(sc)
	if !ok do return false, detail
	// Level 1 is only a placeholder: a scenario keeps no progress and no code.
	open(1, sc.seed, setup(sc))
	watched = rules.Replay{level = 1, seed = sc.seed}
	for j in 0 ..< sc.n_taps do append(&watched.moves, u8(sc.taps[j]))
	watching = true
	watch_wait = 0
	scenario = n
	counts = false
	scenario_name = sc.name // a part of SCENARIOS, which stays
	return true, ""
}

// Says whether the board that was just played ended the way the scenario says.
finish_scenario :: proc() {
	prof("finish_scenario")
	scenarios, count := parse_scenarios(SCENARIOS)
	if scenario < 1 || scenario > count do return
	sc := &scenarios[scenario - 1]
	ok, detail := ends_like(sc, &state)
	out: [dynamic; 192]u8
	rules.put_number(&out, u32(scenario), 10)
	append(&out, ", ")
	append(&out, sc.name)
	append(&out, ": ")
	append(&out, detail)
	@(static) verdict: [192]u8
	scenario_ok, scenario_verdict = ok, keep(verdict[:], string(out[:]))
}

// Starts a free-play session with a scenario's pieces, to get a feel for them:
// the current level, every flag on, the scenario's boosters and obstacles placed
// on the board where the level can hold them, four times the moves, and no
// progress kept.
practice_scenario :: proc(n: int, level: int, seed: u32) -> (ok: bool, detail: string) {
	scenarios, count := parse_scenarios(SCENARIOS)
	if n < 1 || n > count do return false, scenario_range(count)
	rules.enable_all()
	sc := &scenarios[n - 1]
	s := rules.create(&rules.levels[level - 1], seed)
	s.moves_left *= 4 // room to experiment
	place_pieces(&s, sc)
	open(level, seed, s)
	counts = false
	practice = n
	scenario_name = sc.name // a part of SCENARIOS, which stays
	return true, ""
}

// Copies a scenario's pieces over a level's animals, column and row for column
// and row: the two boards need not be as wide as each other. The scenario sits
// on the level's bottom row, in the middle. Obstacles become goals too.
@(private = "file")
place_pieces :: proc(s: ^rules.State, sc: ^Scenario) {
	board := setup(sc)
	left := (s.width - board.width) / 2
	for from in 0 ..< rules.count(&board) {
		x, y := from % board.width + left, from / board.width
		if x < 0 || x >= s.width || y >= s.height do continue
		to := y * s.width + x
		if s.cells[to].kind != .Animal do continue
		piece := board.cells[from]
		if sc.placed[from] != .None {
			s.cells[to].kind = sc.placed[from]
			s.cells[to].frozen = false
		} else if piece.frozen {
			if !s.cells[to].frozen do add_goal(s, rules.ICE_GOAL)
			s.cells[to].frozen = true
		} else if piece.kind == .Crate || piece.kind == .Chick || piece.kind == .Gift || piece.kind == .Egg {
			s.cells[to].kind = piece.kind
			s.cells[to].frozen = false
			if piece.kind == .Crate do add_goal(s, rules.CRATE_GOAL)
			if piece.kind == .Chick do add_goal(s, rules.RESCUE_GOAL)
		}
	}
}

@(private = "file")
add_goal :: proc(s: ^rules.State, target: u32) {
	for &g in s.goals do if g.target == target {
		g.left += 1
		return
	}
	append(&s.goals, rules.Goal{target, 1})
}

copy_code :: proc() {
	code := rules.encode(&current)
	append(&code, 0)
	sapp.set_clipboard_string(cstring(&code[0]))
	copied = true
}

// The board to go on with, if there is one. One that no longer fits the levels is dropped.
saved_game :: proc() -> (r: rules.Replay, ok: bool) {
	if len(progress.board) == 0 do return
	r, ok = rules.decode(string(progress.board[:]))
	if ok {
		state, possible := rules.run(&r)
		if possible && state.status == .Playing && r.level <= furthest(&progress) do return r, true
	}
	clear(&progress.board)
	store()
	return {}, false
}

// ---------- Each frame ----------

@(export)
game_frame :: proc "c" () {
	context = runtime.default_context()
	prof_drive()
	prof("frame")
	dt := min(f32(sapp.frame_duration()), 0.05) // no jump after the window was hidden
	when PROFILE do dt = 1.0 / 60
	now += f64(dt)
	debug_measure(sapp.frame_duration_unfiltered())
	measure()
	advance(dt)
	{
		prof("put_screen")
		put_screen(dt)
	}

	{
		prof("begin_pass")
		sg.begin_pass({swapchain = sglue.swapchain()})
	}
	draw_all(window.across, window.up)
	{
		prof("present")
		sg.end_pass()
		sg.commit()
	}
}

advance :: proc(dt: f32) {
	prof("advance")
	if screen == .Map do return
	board_update(now, dt)
	early.age += dt
	if board_busy() || screen != .Playing do return
	if watching {
		watch_wait += dt * speed
		// A scenario holds its board a while before the first tap, to be looked at.
		if watch_wait < (1.5 if scenario > 0 && len(current.moves) == 0 else 0.35) do return
		next := len(current.moves)
		if next < len(watched.moves) {
			watch_wait = 0
			tap(int(watched.moves[next]))
			return
		}
		if scenario > 0 && scenario_verdict == "" do finish_scenario()
	} else if state.status == .Playing {
		cell, ok := board_cell_of(early.tile)
		in_time := early.age < 0.8
		early = {}
		if ok && in_time do tap(cell)
		return
	}
	if board_celebrate() do return
	// A moment to see how it ended.
	ending += dt
	if ending < 0.35 do return
	watching = false
	screen = .Ended
}

// ---------- Input ----------

@(export)
game_event :: proc "c" (e: ^sapp.Event) {
	context = runtime.default_context()
	#partial switch e.type {
	case .MOUSE_DOWN:
		if e.mouse_button == .LEFT {
			if debug_open do clay_down_at(e.mouse_x, e.mouse_y)
			press(e.mouse_x, e.mouse_y)
		}
	case .MOUSE_MOVE:
		if debug_open do clay_move_at(e.mouse_x, e.mouse_y)
		drag(e.mouse_y)
	case .MOUSE_UP:
		if e.mouse_button == .LEFT {
			if debug_open {
				// A tap over one of the list's rows plays it; a drag scrolls instead.
				if clay_up(e.mouse_x, e.mouse_y) && debug_scenarios do scenarios_release(e.mouse_x, e.mouse_y)
			}
			release(e.mouse_x, e.mouse_y)
		}
	case .MOUSE_SCROLL:
		if debug_open do clay_scroll(e.scroll_y, e.mouse_x, e.mouse_y)
		else if screen == .Map do scroll -= e.scroll_y * 40
	case .TOUCHES_BEGAN:
		if e.num_touches == 1 {
			if debug_open do clay_down_at(e.touches[0].pos_x, e.touches[0].pos_y)
			press(e.touches[0].pos_x, e.touches[0].pos_y)
		}
	case .TOUCHES_MOVED:
		if debug_open do clay_move_at(e.touches[0].pos_x, e.touches[0].pos_y)
		drag(e.touches[0].pos_y)
	case .TOUCHES_ENDED:
		if debug_open {
			if clay_up(e.touches[0].pos_x, e.touches[0].pos_y) && debug_scenarios do scenarios_release(e.touches[0].pos_x, e.touches[0].pos_y)
		}
		release(e.touches[0].pos_x, e.touches[0].pos_y)
	case .TOUCHES_CANCELLED:
		if debug_open do clay_cancel()
		else do pointer.down = false
	case .KEY_DOWN:
		if debug_open do debug_key(e.key_code)
		else if !e.key_repeat do key(e.key_code)
	case .CHAR:
		if debug_open do debug_type(e.char_code)
	case .CLIPBOARD_PASTED:
		if debug_open do debug_paste(string(sapp.get_clipboard_string()))
	}
}

// What a key does outside the board's buttons; the tests reach it too.
key :: proc(code: sapp.Keycode) {
	if code == .ESCAPE {
		#partial switch screen {
		case .Playing:
			screen = .Paused
		case .Paused:
			screen = .Playing
		}
	}
	if screen == .Map {
		// The map has no board to restart or step through, but the scenario list
		// is a key away from anywhere on the desktop.
		if code == .S && platform_keys() do open_scenarios()
		return
	}
	// On the desktop the shortcuts are always there; the browser keeps them for a
	// chosen level, as before.
	if !platform_keys() && !trying do return
	last := len(rules.levels)
	#partial switch code {
	case .R:
		restart(current.seed, true)
	case .LEFT:
		play((current.level + last - 2) % last + 1, platform_seed(), true)
	case .RIGHT:
		play(current.level % last + 1, platform_seed(), true)
	case .S:
		open_scenarios()
	}
}

// What a press on the board does, if it isn't on a button.
press_board :: proc(x, y: f32) {
	if debug_open || screen != .Playing do return
	if party_age > 0.5 do screen = .Ended // seen enough of the rockets
	if watching || state.status != .Playing do return
	if board_busy() do early = {board_tile_at(board_point(x, y)), 0}
	else if cell, ok := cell_at(x, y); ok do tap(cell)
}
