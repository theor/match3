package game

// The clay bridge for the scenario list: clay lays the list out, scrolls it and
// cuts it to its window, and the commands it makes are drawn with the game's own
// letters and rounded rectangles. The debug menu on the microui-menu branch is
// the other try at the same problem.

import "base:runtime"
import clay "clay/bindings/odin/clay-odin"

clay_ctx: ^clay.Context
// The arena's bytes; they must outlive the layout. The web build has no heap, so
// they are set aside here, as all text that outlives a frame is (see keep).
@(private = "file")
clay_memory: [1 << 20]u8
clay_commands: int // the commands of the last layout, for the tests
clay_wheel: f32 // wheel pixels left over for the next frame

// ---------- Setup ----------

clay_error :: proc "c" (error: clay.ErrorData) {
	context = runtime.default_context()
	out: [dynamic; 160]u8
	append(&out, "clay: ")
	append(&out, string(error.errorText.chars[:error.errorText.length]))
	panic(string(out[:]))
}

// The game's letters, measured in clay's pixels. Font sizes are points, like
// text() takes; lineHeight comes in points too.
clay_measure :: proc "c" (text: clay.StringSlice, config: ^clay.TextElementConfig, _: rawptr) -> clay.Dimensions {
	context = runtime.default_context()
	s := string(text.chars[:text.length])
	size := f32(config.fontSize)
	height := f32(config.lineHeight)
	if height <= 0 do height = size * 1.3
	return {text_width(s, size) * window.pixels, height * window.pixels}
}

clay_setup :: proc() {
	context = runtime.default_context()
	// Enough for the list: a few elements to a row.
	clay.SetMaxElementCount(1024)
	clay.SetMaxMeasureTextCacheWordCount(2048)
	size := clay.MinMemorySize()
	assert(int(size) <= len(clay_memory), "clay needs more than was set aside")
	arena := clay.CreateArenaWithCapacityAndMemory(uint(size), raw_data(clay_memory[:]))
	clay_ctx = clay.Initialize(arena, {1080, 720}, {handler = clay_error})
	clay.SetMeasureTextFunction(clay_measure, nil)
}

// ---------- The pointer ----------

// Sokol's event positions are already in the space clay lays out in: the backing
// pixels, window.w * window.pixels across. The board's own buttons divide them
// by window.pixels to reach board units; clay must not. Scaling them here again
// lands the pointer outside every container, and the wheel then scrolls nothing.

clay_pointer: struct {
	x, y:          f32,
	down:          bool,
	press_x, press_y: f32,
	tap:           bool, // a press that never turned into a drag
}

clay_down_at :: proc(x, y: f32) {
	clay_pointer = {x = x, y = y, down = true, press_x = x, press_y = y, tap = true}
}

clay_move_at :: proc(x, y: f32) {
	clay_pointer.x, clay_pointer.y = x, y
	if clay_pointer.down && clay_pointer.tap {
		// The slack stays at eight of the window's pixels, in clay's pixels: a
		// press that travels further is a drag, not a tap.
		reach := 8 * window.pixels
		if abs(x - clay_pointer.press_x) > reach || abs(y - clay_pointer.press_y) > reach do clay_pointer.tap = false
	}
}

// Returns whether this was a tap: clay scrolls a container on a drag, so only a
// tap is allowed to press a button.
clay_up :: proc(x, y: f32) -> (tap: bool) {
	tap = clay_pointer.down && clay_pointer.tap
	clay_pointer.down = false
	return
}

clay_cancel :: proc() {
	clay_pointer.down, clay_pointer.tap = false, false
}

// ---------- One frame ----------

// The same gesture as the level map's wheel: a notch is forty of clay's pixels.
// clay adds scrollDelta times ten, and its scroll position runs from zero at the
// top into the negative, so the map's direction wants the wheel added, not
// subtracted. The wheel's own position goes with it: clay scrolls the container
// under the pointer, and the pointer should be where the wheel is, not wherever
// it was last left. The position is already in clay's pixels; use it as it is.
clay_scroll :: proc(dy: f32, x: f32, y: f32) {
	clay_move_at(x, y)
	clay_wheel += dy * 4
}

clay_begin :: proc(w, h, dt: f32) {
	clay.SetLayoutDimensions({w, h})
	clay.SetPointerState({clay_pointer.x, clay_pointer.y}, clay_pointer.down)
	clay.UpdateScrollContainers(true, {0, clay_wheel}, dt)
	clay_wheel = 0
	clay.BeginLayout()
}

clay_end :: proc(dt: f32, area: clay.BoundingBox) {
	commands := clay.EndLayout(dt)
	clay_commands = int(commands.length)
	clay_draw(commands, area)
}

clay_color :: proc(hex: u32, alpha := 255) -> clay.Color {
	return {f32((hex >> 16) & 255), f32((hex >> 8) & 255), f32(hex & 255), f32(alpha)}
}

clay_hex :: proc(c: clay.Color) -> (hex: u32, alpha: f32) {
	return (u32(c[0]) << 16) | (u32(c[1]) << 8) | u32(c[2]), c[3] / 255
}

// Draws clay's commands: rectangles as the game's rounded ones, text as its
// letters. The mask cuts everything to `area`, the way the menu window is cut on
// the microui-menu branch, so clay's scissor commands need no work here.
clay_draw :: proc(commands: clay.ClayArray(clay.RenderCommand), area: clay.BoundingBox) {
	across := area.width / window.pixels
	up := area.height / window.pixels
	x := area.x / window.pixels - window.w / 2 + across / 2
	y := area.y / window.pixels + up / 2
	put(.Mask, shape.square, scaled(at_point(x, y, 9.5), across, up, 1))

	cmds := commands // the parameter has no address; a local copy does
	for i in i32(0) ..< cmds.length {
		cmd := clay.RenderCommandArray_Get(&cmds, i)
		b := cmd.boundingBox
		if b.x > area.x + area.width || b.x + b.width < area.x ||
			b.y > area.y + area.height || b.y + b.height < area.y {
			continue
		}
		cx := (b.x + b.width / 2) / window.pixels - window.w / 2
		cy := (b.y + b.height / 2) / window.pixels
		#partial switch cmd.commandType {
		case .Rectangle:
			r := cmd.renderData.rectangle
			hex, _ := clay_hex(r.backgroundColor)
			w, h := b.width / window.pixels, b.height / window.pixels
			if radius := r.cornerRadius.topLeft / window.pixels; radius > 0 {
				rounded(.UI, at_point(cx, cy, 10), w, h, radius, hex)
			} else do put(.UI, shape.square, scaled(at_point(cx, cy, 10), w, h, 1), linear(hex))
		case .Text:
			t := cmd.renderData.text
			s := string(t.stringContents.chars[:t.stringContents.length])
			hex, _ := clay_hex(t.textColor)
			text(.UI, at_point(cx, cy, 10.1), s, f32(t.fontSize), hex)
		}
	}
}