// The same grid of tiles as odin/main.odin, drawn with sokol, for the browser.
//
//   node odin/web/build.mjs

package grid

import "base:runtime"
import "core:math"
import sapp "../sokol-odin/sokol/app"
import sg "../sokol-odin/sokol/gfx"
import sgl "../sokol-odin/sokol/gl"
import sglue "../sokol-odin/sokol/glue"
import slog "../sokol-odin/sokol/log"

WIDTH :: 8
HEIGHT :: 9
MARGIN :: 0.375 // all sizes are in cells
SIZE :: 0.94
RADIUS :: 0.14

// The same as TILE_COLORS in src/animals.ts
COLORS := [5][3]u8{{0xff, 0xc5, 0x31}, {0xff, 0x9f, 0xce}, {0x35, 0xb5, 0x58}, {0x2f, 0x97, 0xf5}, {0x9b, 0x5c, 0xf0}}

tiles: [HEIGHT][WIDTH]u8 // which colour

foreign import env "env.o"
@(default_calling_convention = "c")
foreign env {
	// 0 up to but not including 1, from the browser
	emscripten_random :: proc() -> f32 ---
}

// Called by main.c. Odin's own entry point is left out of the build.
@(export)
grid_start :: proc "c" () {
	sapp.run({
		init_cb = init,
		frame_cb = frame,
		sample_count = 4,
		high_dpi = true,
		window_title = "Animal Blast in Odin",
		logger = {func = slog.func},
	})
}

init :: proc "c" () {
	context = runtime.default_context()
	sg.setup({environment = sglue.environment(), logger = {func = slog.func}})
	sgl.setup({logger = {func = slog.func}})
	for &row in tiles do for &tile in row do tile = u8(emscripten_random() * len(COLORS))
}

frame :: proc "c" () {
	context = runtime.default_context()

	// As large as fits, in the middle, with y going down.
	w, h := sapp.widthf(), sapp.heightf()
	cell := min(w / (WIDTH + 2 * MARGIN), h / (HEIGHT + 2 * MARGIN))
	left, top := (w / cell - WIDTH) / 2, (h / cell - HEIGHT) / 2
	sgl.defaults()
	sgl.matrix_mode_projection()
	sgl.ortho(-left, w / cell - left, h / cell - top, -top, -1, 1)

	sgl.begin_triangles()
	for row, y in tiles do for tile, x in row {
		draw_tile(f32(x) + 0.5, f32(y) + 0.5, COLORS[tile])
	}
	sgl.end()

	action: sg.Pass_Action
	action.colors[0] = {load_action = .CLEAR, clear_value = {f32(0x4b) / 255, f32(0x3a) / 255, f32(0x78) / 255, 1}}
	sg.begin_pass({action = action, swapchain = sglue.swapchain()})
	sgl.draw()
	sg.end_pass()
	sg.commit()
}

// A rounded square around (x, y).
draw_tile :: proc(x, y: f32, color: [3]u8) {
	STEPS :: 6 // in each corner
	corner :: proc(i: int) -> [2]f32 {
		quarter := (i / (STEPS + 1)) % 4
		angle := (f32(quarter) + f32(i % (STEPS + 1)) / STEPS) * math.PI / 2
		inner: f32 = SIZE / 2 - RADIUS
		return {
			(quarter == 0 || quarter == 3 ? inner : -inner) + math.cos(angle) * RADIUS,
			(quarter < 2 ? inner : -inner) + math.sin(angle) * RADIUS,
		}
	}
	sgl.c3b(color.r, color.g, color.b)
	for i in 0 ..< 4 * (STEPS + 1) {
		a, b := corner(i), corner(i + 1)
		sgl.v2f(x, y)
		sgl.v2f(x + a.x, y + a.y)
		sgl.v2f(x + b.x, y + b.y)
	}
}
