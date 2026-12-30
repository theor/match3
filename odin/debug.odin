package game

// The debug menu: `node odin/build.mjs run debug`, or ?debug in the browser.
// Nothing here edits a game in progress: every action starts, rebuilds or replays one, so replay codes stay true.

import "core:math"
import "rules"
import sapp "sokol-odin/sokol/app"
import clay "clay/bindings/odin/clay-odin"

debugging: bool // whether the menu is offered
debug_open: bool

Debug :: enum u8 {
	None,
	Toggle,
	Previous,
	Next,
	Level,
	New_Seed,
	Same_Seed,
	Undo,
	Ask,
	Load_Seed,
	Watch,
	Jump,
	Scenarios,
	Watch_Scenario,
	Practice_Scenario,
	Scenario_Back,
	Clear,
	Copy_Board,
	Copy_Code,
	Unlock,
	Erase,
	Speed,
}

@(private = "file")
SPEEDS := [4]struct {
	name:  string,
	speed: f32,
}{{"0.1", 0.1}, {"0.25", 0.25}, {"1", 1}, {"2", 2}}

// A seed or a replay code, typed or pasted.
@(private = "file")
field: [dynamic; 440]u8
@(private = "file")
message: string

// The list of scenarios, when it is open instead of the menu.
debug_scenarios: bool
scenario_labels: [64]string // "N  name", built once; names point into scenarios.txt
@(private = "file")
scenario_count: int

fill_scenario_labels :: proc() {
	if scenario_count > 0 do return
	scenarios, n := parse_scenarios(SCENARIOS)
	scenario_count = n
	for i in 0 ..< n {
		out: [dynamic; 96]u8
		rules.put_number(&out, u32(i + 1), 10)
		append(&out, "  ")
		append(&out, scenarios[i].name)
		@(static) kept: [64][96]u8
		scenario_labels[i] = keep(kept[i][:], string(out[:]))
	}
}

// ---------- What the buttons do ----------

debug_do :: proc(what: Debug, n: int) {
	message = ""
	last := len(rules.levels)
	switch what {
	case .None:
	case .Toggle:
		debug_open = !debug_open
		debug_scenarios = false
	case .Previous:
		debug_play((current.level + last - 2) % last + 1)
	case .Next:
		debug_play(current.level % last + 1)
	case .Level:
		debug_play(n)
	case .New_Seed:
		debug_play(current.level)
	case .Same_Seed:
		restart(current.seed, true)
		debug_open = false
	case .Undo:
		if len(current.moves) == 0 {
			message = "no move to undo"
			return
		}
		r := current
		pop(&r.moves)
		resume(r, false)
		debug_open = false
	case .Ask:
		buffer: [440]u8
		if text, ok := platform_ask(buffer[:]); ok do debug_paste(text)
		else do message = "type it, or paste it with ctrl v"
	case .Load_Seed:
		seed, ok := rules.parse_number(string(field[:]), 10)
		if !ok {
			message = "a seed is a number up to 4294967295"
			return
		}
		play(current.level, seed, true)
		debug_open = false
	case .Watch, .Jump:
		r, ok := rules.decode(string(field[:]))
		if ok do _, ok = rules.run(&r)
		if !ok {
			message = "that is not a replay code"
			return
		}
		if what == .Watch do watch(r)
		else do resume(r, false)
		debug_open = false
	case .Scenarios:
		fill_scenario_labels()
		debug_scenarios = true
	case .Watch_Scenario:
		started, detail := watch_scenario(n)
		if !started {
			message = detail
			return
		}
		debug_open = false
		debug_scenarios = false
	case .Practice_Scenario:
		started, detail := practice_scenario(n, current.level, platform_seed())
		if !started {
			message = detail
			return
		}
		debug_open = false
		debug_scenarios = false
	case .Scenario_Back:
		debug_scenarios = false
	case .Clear:
		clear(&field)
	case .Copy_Board:
		buffer: [440]u8
		text: [dynamic; 440]u8
		append(&text, platform_address(buffer[:]))
		web := len(text) > 0
		if web do append(&text, "?level=")
		rules.put_number(&text, u32(current.level), 10)
		append(&text, "&seed=" if web else " ")
		rules.put_number(&text, current.seed, 10)
		append(&text, 0)
		sapp.set_clipboard_string(cstring(&text[0]))
		message = "copied"
	case .Copy_Code:
		copy_code()
		message = "copied"
	case .Unlock:
		for i in 0 ..< last do progress.stars[i] = max(progress.stars[i], 1)
		store()
		show_map()
		debug_open = false
	case .Erase:
		progress = {}
		store()
		counts = false
		show_map()
		debug_open = false
	case .Speed:
		speed = SPEEDS[n].speed
	}
}

@(private = "file")
debug_play :: proc(level: int) {
	play(level, platform_seed())
	debug_open = false
}

// ---------- The text field ----------

debug_paste :: proc(text: string) {
	clear(&field)
	for i in 0 ..< len(text) do debug_type(u32(text[i]))
}

// Only what a seed or a replay code is made of.
debug_type :: proc(ch: u32) {
	message = ""
	switch ch {
	case '0' ..= '9', 'a' ..= 'z', '-':
		append(&field, u8(ch))
	case 'A' ..= 'Z':
		append(&field, u8(ch) + 32)
	}
}

// S opens the scenario list, the way the menu's scenarios button does; the
// keyboard reaches it on desktop builds, and S inside the panel walks back.
open_scenarios :: proc() {
	debug_open = true
	debug_scenarios = true
	fill_scenario_labels()
}

debug_key :: proc(code: sapp.Keycode) {
	#partial switch code {
	case .BACKSPACE:
		if len(field) > 0 do pop(&field)
	case .ENTER, .KP_ENTER:
		_, is_seed := rules.parse_number(string(field[:]), 10)
		debug_do(.Load_Seed if is_seed else .Watch, 0)
	case .ESCAPE:
		debug_do(.Toggle, 0)
	case .S:
		// The panel has no field of its own, so S is safe here: back to the menu.
		if debug_scenarios do debug_do(.Scenario_Back, 0)
	}
}

// ---------- Numbers to look at ----------

@(private = "file")
stats: struct {
	frames:       int,
	time, worst:  f64, // of the frames being counted
	rate, slow:   int, // frames per second, and milliseconds of the slowest
	drawn:        int, // draw calls
	hash:         u32,
	replay_match: bool,
}

debug_measure :: proc(dt: f64) {
	if !debugging do return
	stats.frames += 1
	stats.time += dt
	stats.worst = max(stats.worst, dt)
	if stats.time < 0.5 do return
	stats.rate = int(math.round(f64(stats.frames) / stats.time))
	stats.slow = int(math.round(stats.worst * 1000))
	stats.frames, stats.time, stats.worst = 0, 0, 0
	if debug_open do debug_check()
}

// Replays the game so far from nothing and compares: this must always say yes.
debug_check :: proc() -> bool {
	stats.hash = rules.hash(&state)
	stats.drawn = draw_calls
	if scenario > 0 do return true // a scenario board has no replay of its own
	again, ok := rules.run(&current)
	stats.replay_match = ok && rules.hash(&again) == stats.hash
	return stats.replay_match
}

// ---------- Drawing ----------

@(private = "file")
LEFT :: -184
@(private = "file")
RIGHT :: 184
@(private = "file")
TALL :: 34

@(private = "file")
cursor: [2]f32

@(private = "file")
new_row :: proc(space: f32 = 8) {
	cursor = {LEFT, cursor.y + TALL + space}
}

@(private = "file")
choice :: proc(name: string, what: Debug, n := 0, on := false, width: f32 = 0) {
	w := width if width > 0 else text_width(name, 9) + 20
	if cursor.x > LEFT && cursor.x + w > RIGHT + 0.5 do new_row()
	x, y := cursor.x + w / 2, cursor.y + TALL / 2
	rounded(.Front, at_point(x, y, 10), w, TALL, 10, PURPLE if on else 0xe9defc)
	text(.Front, at_point(x, y, 10.1), name, 9, WHITE if on else 0x5a2fb0)
	button(x, y, w, TALL, {kind = .Debug, debug = what, level = n})
	cursor.x += w + 6
}

@(private = "file")
line :: proc(name, value: string) {
	text(.Front, at_point(LEFT + text_width(name, 8) / 2, cursor.y, 10), name, 8, 0x7d6f9c)
	text(.Front, at_point(-20 + text_width(value, 8) / 2, cursor.y, 10), value, 8, INK)
	cursor.y += 15
}

// The button that opens the menu, on top of every screen.
put_debug_opener :: proc() {
	if !debugging || debug_open do return
	rounded(.Front, at_point(-160, 8, 10), 54, 16, 8, 0xe9defc)
	text(.Front, at_point(-160, 8, 10.1), "debug", 7, 0x5a2fb0)
	button(-160, 8, 70, 24, {kind = .Debug, debug = .Toggle})
}

// The name, shortened with "..." until it fits the room the play button leaves,
// so a long name never pushes play out of the list.
@(private = "file")
ellipsize :: proc(row: int, name: string, budget: f32) -> string {
	@(static) kept: [64][128]u8 // clay reads them when the layout is drawn
	out: [dynamic; 128]u8
	if text_width(name, 9) * window.pixels <= budget {
		append(&out, name)
		return keep(kept[row][:], string(out[:]))
	}
	n := len(name)
	for n > 0 {
		n -= 1
		if text_width(name[:n], 9)*window.pixels + text_width("...", 9)*window.pixels <= budget do break
	}
	append(&out, name[:n])
	append(&out, "...")
	return keep(kept[row][:], string(out[:]))
}

// The list of scenarios: one clickable row each, in the order of scenarios.txt.
// clay lays the rows out, scrolls the list and cuts it to its window; a tap on a
// row watches the scenario's taps, and play starts the current level with the
// scenario's boosters on it, to get a feel for them. The one played last is
// marked, like the level in use is on the menu.
@(private = "file")
put_scenarios :: proc() {
	cursor = {LEFT, 14}
	choice("back", .Scenario_Back)

	area := clay.BoundingBox{
		x      = (LEFT + window.w / 2) * window.pixels,
		y      = 60 * window.pixels,
		width  = (RIGHT - LEFT) * window.pixels,
		height = (window.h - 66) * window.pixels,
	}
	row := 34 * window.pixels
	round := 10 * window.pixels
	// The play button and the gaps around it, so the name knows its room.
	play_w := text_width("play", 9) * window.pixels + 20
	budget := area.width - 8 - play_w - 6 - 20 * window.pixels
	clay_begin(window.w * window.pixels, window.h * window.pixels, 1.0 / 60)
	if clay.UI(clay.ID("list-root"))({
		layout = {
			// The padding pushes the list into place, so the root must be the
			// whole way there and back: content box = exactly `area`.
			sizing = {width = clay.SizingFixed(area.x + area.width), height = clay.SizingFixed(area.y + area.height)},
			padding = {left = u16(area.x), top = u16(area.y)},
		},
	}) {
		if clay.UI(clay.ID("scenario-list"))({
			layout = {
				sizing = {width = clay.SizingGrow({}), height = clay.SizingGrow({})},
				layoutDirection = .TopToBottom,
				childGap = 2,
				padding = clay.PaddingAll(4),
			},
			clip = {vertical = true, childOffset = clay.GetScrollOffset()},
			backgroundColor = clay_color(0xf6f1ff),
			cornerRadius = clay.CornerRadiusAll(round),
		}) {
			for i in 0 ..< scenario_count {
				on := scenario == i + 1
				if clay.UI(clay.ID("row", u32(i + 1)))({
					layout = {
						sizing = {width = clay.SizingGrow({}), height = clay.SizingFixed(row)},
						layoutDirection = .LeftToRight,
						childGap = 6,
					},
				}) {
					if clay.UI(clay.ID("watch", u32(i + 1)))({
						layout = {
							// As wide as the name, like the old menu's buttons, so a
							// long name never runs into play.
							sizing = {width = clay.SizingFit({}), height = clay.SizingFit({})},
							padding = clay.PaddingAll(u16(10 * window.pixels)),
							childAlignment = {x = .Center, y = .Center},
						},
						backgroundColor = clay_color(PURPLE if on else 0xe9defc),
						cornerRadius = clay.CornerRadiusAll(round),
					}) {
						clay.Text(ellipsize(i, scenario_labels[i], budget), clay.TextElementConfig{
							textColor     = clay_color(WHITE if on else 0x5a2fb0),
							fontSize      = 9,
							lineHeight    = 12,
							wrapMode      = .None, // a row is one line tall, like the old menu's
							textAlignment = .Center,
						})
					}
					if clay.UI(clay.ID("play", u32(i + 1)))({
						layout = {
							sizing = {width = clay.SizingFit({}), height = clay.SizingFit({})},
							padding = clay.PaddingAll(u16(10 * window.pixels)),
							childAlignment = {x = .Center, y = .Center},
						},
						backgroundColor = clay_color(0xe9defc),
						cornerRadius = clay.CornerRadiusAll(round),
					}) {
						clay.Text("play", clay.TextElementConfig{
							textColor     = clay_color(0x5a2fb0),
							fontSize      = 9,
							lineHeight    = 12,
							wrapMode      = .None,
							textAlignment = .Center,
						})
					}
				}
			}
		}
	}
	clay_end(1.0 / 60, area)
}

// The list's buttons are clay elements: a tap over one, without a drag, plays it.
// The tap's coordinates are in clay's pixels already, the space its boxes use.
scenarios_release :: proc(x, y: f32) {
	for i in 0 ..< scenario_count {
		watch := clay.GetElementData(clay.ID("watch", u32(i + 1)))
		if watch.found && in_box(watch.boundingBox, x, y) {
			debug_do(.Watch_Scenario, i + 1)
			return
		}
		play := clay.GetElementData(clay.ID("play", u32(i + 1)))
		if play.found && in_box(play.boundingBox, x, y) {
			debug_do(.Practice_Scenario, i + 1)
			return
		}
	}
}

@(private = "file")
in_box :: proc(b: clay.BoundingBox, x, y: f32) -> bool {
	return x >= b.x && x < b.x + b.width && y >= b.y && y < b.y + b.height
}

put_debug :: proc() {
	put(.Veil, shape.square, scaled(moved(HERE, 0, 0, 9), window.across, window.up, 1), linear(0xfff9ee, 0.92))
	if debug_scenarios {
		put_scenarios()
		return
	}
	cursor = {LEFT, 14}
	choice("previous", .Previous)
	choice("next", .Next)
	choice("close", .Toggle)

	new_row()
	size := f32(RIGHT - LEFT - 8 * 6) / 9
	for level in 1 ..= len(rules.levels) do choice(join("", level), .Level, level, level == current.level, size)

	new_row(16)
	choice("new seed", .New_Seed)
	choice("same board again", .Same_Seed)
	choice("undo a move", .Undo)

	new_row(16)
	y := cursor.y + TALL / 2
	rounded(.Front, at_point(0, y, 10), RIGHT - LEFT, TALL, 10, 0xc9b8ec)
	rounded(.Front, at_point(0, y, 10.1), RIGHT - LEFT - 4, TALL - 4, 8, WHITE)
	typed := string(field[:])
	for text_width(typed, 9) > RIGHT - LEFT - 24 do typed = typed[1:] // its end is what is being typed
	if len(typed) == 0 do text(.Front, at_point(0, y, 10.2), "a seed or a replay code", 8, 0x9a8fb3)
	else do text(.Front, at_point(LEFT + 12 + text_width(typed, 9) / 2, y, 10.2), typed, 9, INK)
	button(0, y, RIGHT - LEFT, TALL, {kind = .Debug, debug = .Ask})
	new_row()
	choice("load seed", .Load_Seed)
	choice("watch", .Watch)
	choice("jump to end", .Jump)
	choice("scenarios", .Scenarios)
	choice("clear", .Clear)

	new_row(16)
	choice("copy this board", .Copy_Board)
	choice("copy replay code", .Copy_Code)

	new_row(16)
	choice("unlock all levels", .Unlock)
	choice("erase progress", .Erase)

	new_row(16)
	for s, i in SPEEDS do choice(s.name, .Speed, i, speed == s.speed, 56)
	text(.Front, at_point(cursor.x + 6 + text_width("speed", 8) / 2, cursor.y + TALL / 2, 10), "speed", 8, 0x7d6f9c)

	new_row(16)
	line("seed", join("", int(current.seed)))
	line("moves made", join(join("", len(current.moves), ", "), int(state.moves_left), " left"))
	line("counts", "yes" if counts else "no, progress stays")
	line("board hash", join("", int(stats.hash), base = 16))
	line("replay match", "scenario" if scenario > 0 else "yes" if stats.replay_match else "no!")
	line("frames", join(join("", stats.rate, " a second, slowest "), stats.slow, " ms"))
	line("draw calls", join("", stats.drawn))
	text(.Front, at_point(0, cursor.y + 8, 10), message, 9, 0xc02468)
}
