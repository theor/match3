package game

// Everything around the board: header, menus and level map. Ported from src/main.ts, src/map.ts and their styles.
// Measured in points: x from the middle of the window, y down from its top.

import "core:math"
import "rules"
import sapp "sokol-odin/sokol/app"

INK :: 0x3b2a63
PURPLE :: 0x7a45d6
@(private = "file")
GOLD_STAR :: 0xf2a100
@(private = "file")
GREY_STAR :: 0xcfc5e2
@(private = "file")
HEADER :: 96 // points above the board
@(private = "file")
MARGIN :: 0.3 // cells around the board

window: struct {
	pixels:       f32, // per point
	w, h:         f32, // in points
	cell:         f32, // pixels per cell
	point:        f32, // cells per point
	across, up:   f32, // in cells
	left, bottom: f32, // the middle of the bottom left cell, in cells
}

measure :: proc() {
	w, h := max(1, sapp.widthf()), max(1, sapp.heightf())
	columns, rows := f32(state.width), f32(state.height)
	window.pixels = min(w / 400, h / 720)
	window.w, window.h = w / window.pixels, h / window.pixels
	top := HEADER * window.pixels
	window.cell = min(w / (columns + MARGIN * 2), (h - top) / (rows + MARGIN * 2))
	window.point = window.pixels / window.cell
	window.across, window.up = w / window.cell, h / window.cell
	window.left = -(columns - 1) / 2
	window.bottom = -(rows - 1) / 2 - top / window.cell / 2
}

// Where a press is on the board, in cells from the middle of the bottom left one.
board_point :: proc(px, py: f32) -> (x, y: f32) {
	return px / window.cell - window.across / 2 - window.left, window.up / 2 - py / window.cell - window.bottom
}

cell_at :: proc(px, py: f32) -> (cell: int, ok: bool) {
	fx, fy := board_point(px, py)
	x, y := int(math.round(fx)), int(math.round(fy))
	return y * state.width + x, x >= 0 && y >= 0 && x < state.width && y < state.height
}

at_point :: proc(x, y, z: f32) -> Place {
	return scaled(moved(HERE, x * window.point, window.up / 2 - y * window.point, z), window.point, window.point, 1)
}

// ---------- Buttons ----------

Action :: struct {
	kind:  enum u8 {
		None,
		Pause,
		Close,
		Restart,
		Play,
		Level,
		Map,
		Watch,
		Copy,
		Debug,
	},
	debug: Debug,
	level: int,
}

// Where a press does something, from the last frame. Later ones lie on top.
@(private = "file")
buttons: [dynamic; 256]struct {
	x, y, w, h: f32,
	action:     Action,
}

pointer: struct {
	down, dragged: bool,
	start, last:   f32, // y in points
	pressed:       Action,
}
scroll: f32 // of the map, in points
@(private = "file")
fling: f32 // points per second

button :: proc(x, y, w, h: f32, action: Action) {
	append(&buttons, type_of(buttons[0]){x, y, w, h, action})
}

@(private = "file")
button_at :: proc(px, py: f32) -> Action {
	x, y := px / window.pixels - window.w / 2, py / window.pixels
	#reverse for b in buttons do if abs(x - b.x) <= b.w / 2 && abs(y - b.y) <= b.h / 2 do return b.action
	return {}
}

press :: proc(px, py: f32) {
	y := py / window.pixels
	pointer = {
		down    = true,
		start   = y,
		last    = y,
		pressed = button_at(px, py),
	}
	fling = 0
	if pointer.pressed.kind == .None do press_board(px, py)
}

drag :: proc(py: f32) {
	if !pointer.down || screen != .Map || debug_open do return
	y := py / window.pixels
	if abs(y - pointer.start) > 8 do pointer.dragged = true
	if pointer.dragged {
		scroll -= y - pointer.last
		fling = clamp((pointer.last - y) * 60, -2000, 2000)
	}
	pointer.last = y
}

release :: proc(px, py: f32) {
	if !pointer.down do return
	pointer.down = false
	if pointer.dragged || button_at(px, py) != pointer.pressed do return
	action := pointer.pressed
	switch action.kind {
	case .None:
	case .Pause:
		screen = .Paused
	case .Close:
		screen = .Playing
	case .Restart:
		forget_board()
		restart(platform_seed())
	case .Play:
		play(action.level, platform_seed())
	case .Level:
		if unfinished.level == action.level do resume(unfinished)
		else do play(action.level, platform_seed())
	case .Map:
		show_map()
	case .Watch:
		watch(current)
	case .Copy:
		copy_code()
	case .Debug:
		debug_do(action.debug, action.level)
	}
}

// ---------- Screens ----------

put_screen :: proc(dt: f32) {
	clear(&buttons)
	defer put_debug_opener()
	before := end_age
	end_age = end_age + dt if screen == .Ended else 0
	if screen != .Ended do clear(&confetti)
	put(.Sky, shape.sky, scaled(moved(HERE, 0, 0, -5), window.across, window.up, 1))
	if debug_open {
		if screen == .Map do put_map(dt)
		else do put_board()
		clear(&buttons) // only the debug menu's work
		put_debug()
		return
	}
	switch screen {
	case .Map:
		put_map(dt)
	case .Playing:
		put_board()
		button(166, 48, 60, 60, {kind = .Pause})
	case .Paused:
		put_board()
		put_pause()
	case .Ended:
		put_board()
		put_end(before)
		update_particles(&confetti, dt)
		put_confetti()
	}
}

// What the header calls the board now: a scenario, a replay, or a level.
board_label :: proc() -> string {
	if (scenario > 0 || practice >= 1) && len(scenario_name) > 0 do return scenario_name
	if scenario > 0 do return join("scenario ", scenario)
	if watching do return "replay"
	return join("level ", current.level)
}

@(private = "file")
put_board :: proc() {
	board_put(moved(HERE, window.left, window.bottom), now)

	rounded(.Free, at_point(-156, 48, 5), 64, 60, 18, WHITE)
	text(.Free, at_point(-156, 40, 5.1), join("", board_moves_left()), 21, INK)
	text(.Free, at_point(-156, 64, 5.1), "moves", 9, INK)

	disc_button(166, 48, 24, PURPLE)
	for s in SIDES do rounded(.Free, at_point(166 + s * 6, 48, 5.1), 6, 18, 3, WHITE)

	text(.Free, at_point(0, 22, 5.1), board_label(), 10, INK)
	many := len(state.goals) > 2
	icon: f32 = 32 if many else 40
	size: f32 = 13 if many else 15
	inner: f32 = 3 if many else 6
	gap: f32 = 10 if many else 16
	total := -gap
	goals := state.goals
	for &g in goals do if g.target == rules.RESCUE_GOAL do g.left = u32(board_chicks_left())
	for g in goals do total += icon + inner + goal_width(g, size) + gap
	x := -total / 2
	for g in goals {
		put_goal(g.target, x + icon / 2, 56, icon)
		x += icon + inner
		width := goal_width(g, size)
		text(.Free, at_point(x + width / 2, 57, 5.1), goal_count(g), size, INK if g.left > 0 else 0x1f8f42)
		x += width + gap
	}
	put_shuffling()
}

@(private = "file")
put_shuffling :: proc() {
	shown := board_shuffling()
	if shown == 0 do return
	message :: "no moves, shuffling!"
	y := 118 - 12 * (1 - shown) // between the header and the board, or over its top row
	size := 14 * shown
	rounded(.Free, at_point(0, y, 6), (text_width(message, 14) + 40) * shown, 40 * shown, 20 * shown, PURPLE)
	text(.Free, at_point(0, y, 6.1), message, size, WHITE)
}

@(private = "file")
goal_count :: proc(g: rules.Goal) -> string {
	return join("", int(g.left)) if g.left > 0 else "+" // a tick
}
@(private = "file")
goal_width :: proc(g: rules.Goal, size: f32) -> f32 {
	return text_width(goal_count(g), size)
}

@(private = "file")
put_goal :: proc(target: u32, x, y, size: f32) {
	s := size * window.point
	at := scaled(moved(HERE, x * window.point, window.up / 2 - y * window.point, 5), s, s, s)
	switch target {
	case rules.CRATE_GOAL:
		put(.Free, shape.crate, at)
	case rules.ICE_GOAL:
		put(.Free, shape.ice_box, at)
		put(.Glow, shape.ice, moved(at, 0, 0, 0.62))
	case rules.RESCUE_GOAL:
		put(.Free, shape.chick, at)
	case:
		put_animal(int(target), at)
	}
}

@(private = "file")
put_animal :: proc(kind: int, at: Place) {
	put(.Free, shape.animal[kind], at)
	put_face(.Free, kind, REST, at)
}

@(private = "file")
disc_button :: proc(x, y, r: f32, hex: u32, z: f32 = 5) {
	put(.Free, shape.disc, scaled(at_point(x, y, z), r, r, 1), linear(hex))
}

@(private = "file")
put_stars :: proc(layer: Layer, x, y, z: f32, count: int, size: f32) {
	for i in 0 ..< 3 {
		at := at_point(x + f32(i - 1) * size * 1.05, y + size * 0.04, z)
		put(layer, shape.star, scaled(at, size / 2, size / 2, 1), linear(GOLD_STAR if i < count else GREY_STAR))
	}
}

// ---------- Menus ----------

// Seconds since the end screen came up.
@(private = "file")
end_age: f32
// When each star lands on it.
@(private = "file")
star_time :: proc(i: int) -> f32 {
	return 0.45 + 0.32 * f32(i)
}

@(private = "file")
Choice :: struct {
	text:   string,
	action: Action,
}

// The first choice is the main one.
@(private = "file")
put_menu :: proc(title, line: string, stars: int, choices: []Choice, shown: f32 = 1) {
	put(.Veil, shape.square, scaled(moved(HERE, 0, 0, 9), window.across, window.up, 1), linear(0xfff9ee, 0.92 * shown))
	height := 24 + 12 + 11 + 20 + f32(len(choices)) * 56 + (68 if stars > 0 else 0)
	y := (window.h - height) / 2 + 40 * (1 - shown) * (1 - shown)
	text(.Front, at_point(0, y + 12, 10), title, 24, INK)
	y += 24 + 12
	if stars > 0 {
		for i in 0 ..< 3 {
			at := at_point(f32(i - 1) * 59, y + 30, 10)
			put(.Front, shape.star, scaled(at, 28, 28, 1), linear(GREY_STAR))
			k := 1 if calm else clamp((end_age - star_time(i)) / 0.3, 0, 1)
			if i >= stars || k <= 0 do continue
			size := 28 * max(0.01, ease_out_back(k))
			put(.Front, shape.star, scaled(turned(moved(at, 0, 0, 0.05), (1 - k) * 1.2), size, size, 1), linear(GOLD_STAR))
		}
		y += 68
	}
	text(.Front, at_point(0, y + 6, 10), line, 11, INK)
	y += 11 + 20
	for choice, i in choices {
		h: f32 = 52 if i == 0 else 44
		y += h / 2
		width := max(220, text_width(choice.text, 12) + 48)
		rounded(.Front, at_point(0, y, 10), width, h, h / 2, PURPLE if i == 0 else 0xe9defc)
		text(.Front, at_point(0, y, 10.1), choice.text, 13 if i == 0 else 12, WHITE if i == 0 else 0x5a2fb0)
		if shown == 1 do button(0, y, width, h, choice.action) // so a last tap on the board can't hit it
		y += h / 2 + 12
	}
}

@(private = "file")
put_pause :: proc() {
	put_menu(
		board_label() if watching else "paused",
		scenario_verdict if scenario > 0 else join("level ", current.level),
		0,
		{
			{"keep watching" if watching else "keep playing", {kind = .Close}},
			{"play this level" if watching else "start over", {kind = .Restart}},
			{"level map", {kind = .Map}},
		},
	)
}

@(private = "file")
put_end :: proc(before: f32) {
	if scenario > 0 {
		// A scenario keeps no progress: the verdict is all there is to say.
		put_menu(
			"scenario passed" if scenario_ok else "scenario failed",
			scenario_verdict,
			0,
			{Choice{"level map", {kind = .Map}}},
			1 if calm else min(1, end_age / 0.3),
		)
		return
	}
	won := state.status == .Won
	left := int(state.moves_left)
	stars := int(stars_for(left, len(current.moves))) if won else 0
	if !calm do for i in 0 ..< stars do if before < star_time(i) && end_age >= star_time(i) {
		// The last star of three brings the most.
		x, y := f32(i - 1) * 59 * window.point, window.up / 2 - (window.h / 2 - 120) * window.point
		spray(&confetti, x, y, TILE_COLORS[:], 60 if i == 2 else 24, speed = 9 if i == 2 else 6, size = 0.26, life = 1.6, gravity = 9, long = 1.6)
		platform_buzz(15)
	}
	choices: [dynamic; 4]Choice
	if !won do append(&choices, Choice{"try again", {kind = .Play, level = current.level}})
	else if current.level < len(rules.levels) do append(&choices, Choice{"next level", {kind = .Play, level = current.level + 1}})
	append(&choices, Choice{"level map", {kind = .Map}})
	append(&choices, Choice{"watch replay", {kind = .Watch}})
	append(&choices, Choice{"copied" if copied else "copy replay code", {kind = .Copy}})
	put_menu(
		"level cleared!" if won else "out of moves" if state.status == .Lost else "end of replay",
		join("", left, " move left over" if left == 1 else " moves left over") if won else "so close. give it another go!",
		stars,
		choices[:],
		1 if calm else min(1, end_age / 0.3),
	)
}

// ---------- Level map: the winding path of levels, from the bottom up ----------

@(private = "file")
GAP :: 108
@(private = "file")
BELOW :: 170 // room for the play button under level 1
@(private = "file")
ABOVE :: 150
@(private = "file")
TOP :: 58 // the header

@(private = "file")
unfinished: rules.Replay // the board to go on with. Its level is 0 if there is none.

@(private = "file")
map_height :: proc() -> f32 {
	return BELOW + f32(len(rules.levels) - 1) * GAP + ABOVE
}

// Where a level sits on the path. Also works between two levels.
@(private = "file")
path_at :: proc(i: f32) -> (x, y: f32) {
	return 400 * 0.29 * math.sin(i * 0.95), TOP + map_height() - BELOW - i * GAP - scroll
}

show_map :: proc() {
	screen = .Map
	watching = false
	unfinished = saved_game() or_else {}
	scroll, fling = 0, 0
	measure()
	_, y := path_at(f32(main_level() - 1))
	scroll = y - window.h / 2
}

@(private = "file")
main_level :: proc() -> int {
	return unfinished.level if unfinished.level > 0 else furthest(&progress)
}

@(private = "file")
put_map :: proc(dt: f32) {
	if !pointer.down do scroll += fling * dt
	fling *= math.exp((-12 if pointer.down else -3) * dt) // a finger that stops before letting go doesn't fling
	scroll = clamp(scroll, 0, max(0, TOP + map_height() - window.h))

	last, main := furthest(&progress), main_level()
	count := len(rules.levels)
	for k in 0 ..= (count - 1) * 8 {
		walked := k <= (last - 1) * 8
		hex: u32 = 0xfff3c4 if walked else 0xdcf3f3
		z: f32 = -3.9 if walked else -4
		x, y := path_at(f32(k) / 8)
		if y < -40 || y > window.h + 40 do continue
		disc_button(x, y, 11, hex, z)
		if k == 0 do continue
		bx, by := path_at(f32(k - 1) / 8)
		dx, dy := bx - x, by - y
		at := turned(at_point((x + bx) / 2, (y + by) / 2, z), math.atan2(-dy, dx))
		put(.Free, shape.square, scaled(at, math.sqrt(dx * dx + dy * dy), 22, 1), linear(hex))
	}

	total := 0
	for i in 0 ..< count {
		stars := int(progress.stars[i])
		total += stars
		level := i + 1
		x, y := path_at(f32(i))
		if y < -80 || y > window.h + 100 do continue
		locked, is_main := level > last, level == main
		r: f32 = 40 if is_main else 32
		disc_button(x, y, r, WHITE, -3)
		disc_button(x, y, r - 4, 0xd92f7c if is_main else 0xd5e4ee if locked else PURPLE, -2.9)
		text(.Free, at_point(x, y, -2.8), join("", level), 21 if is_main else 17, 0x4f6684 if locked else WHITE)
		if stars > 0 {
			rounded(.Free, at_point(x, y + r + 3, -2.7), 70, 22, 11, WHITE)
			put_stars(.Free, x, y + r + 3, -2.6, stars, 17)
		}
		if is_main {
			hop: f32 = 0 if calm else 4 - 4 * math.cos(f32(math.mod(now / 1.4, 1)) * 2 * math.PI)
			s := 60 * window.point
			put_animal(i % 5, scaled(moved(HERE, x * window.point, window.up / 2 - (y - r - 24 - hop) * window.point, -1.5), s, s, s))
		}
		if !locked do button(x, y, 2 * r, 2 * r, {kind = .Level, level = level})
	}

	put(.Free, shape.square, scaled(at_point(0, TOP / 2, 3), window.w, TOP, 1), linear(0x8fd3f4))
	button(0, TOP / 2, window.w, TOP, {}) // nothing can be pressed through the header
	title :: "animal blast"
	text(.Free, at_point(-184 + text_width(title, 18) / 2, 30, 3.1), title, 18, INK)
	score := join(join("", total, " / "), count * 3)
	width := text_width(score, 12) + 46
	rounded(.Free, at_point(184 - width / 2, 30, 3.1), width, 32, 16, WHITE)
	put(.Free, shape.star, scaled(at_point(184 - width + 21, 30, 3.2), 8, 8, 1), linear(GOLD_STAR))
	text(.Free, at_point(184 - width / 2 + 11, 30, 3.2), score, 12, INK)

	y := window.h - 54
	rounded(.Free, at_point(0, y, 3), 240, 60, 30, WHITE)
	rounded(.Free, at_point(0, y, 3.1), 232, 52, 26, PURPLE)
	text(.Free, at_point(0, y, 3.2), join("continue level " if unfinished.level > 0 else "play level ", main), 14, WHITE)
	button(0, y, 240, 60, {kind = .Level, level = main})
}
