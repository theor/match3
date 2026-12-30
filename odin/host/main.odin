package main

// The hot-reload host: it owns the window and the loop, and loads the game as a
// shared library, so a rebuild can be swapped in while the game keeps running.
// Desktop only, and set up for the Mac for now. Build it with -define:SOKOL_DLL=true,
// like the game library, so the one sokol dylib holds the window state they share.
//
//   node odin/build.mjs watch-hot    builds the host and the game library, then
//                                    rebuilds and swaps on change

import "base:runtime"
import "core:c"
import "core:dynlib"
import "core:fmt"
import "core:os"
import "core:time"
import sapp "../sokol-odin/sokol/app"
import slog "../sokol-odin/sokol/log"

Game :: struct {
	init:         proc "c" (),
	frame:        proc "c" (),
	event:        proc "c" (e: ^sapp.Event),
	cleanup:      proc "c" (),
	farewell:     proc "c" (),
	export_state: proc "c" (buf: [^]u8, size: c.int) -> c.int,
	import_state: proc "c" (buf: [^]u8, size: c.int) -> bool,
	_handle:      dynlib.Library,
}

N_SYMBOLS :: 7

game: Game
build: int = 0 // the dylib number the host loaded; 0 when none is loaded
dir: string = "out/hot"

// Loads game-<n>.dylib and makes it the game. The board in flight crosses over
// first, then the old library goes.
reload :: proc(n: int) -> bool {
	context = runtime.default_context()
	t0 := time.tick_now()
	name: [512]u8
	path := fmt.bprintf(name[:], "%s/game-%d.dylib", dir, n)

	next: Game
	count, ok := dynlib.initialize_symbols(&next, path, "game_", "_handle")
	if !ok || count < N_SYMBOLS {
		fmt.println("host: could not load", path, "(", count, "symbols)", dynlib.last_error())
		return false
	}
	if game.export_state != nil && game._handle != nil {
		buf := make([^]u8, 8192, context.temp_allocator)
		written := game.export_state(buf, 8192)
		game.farewell() // free the outgoing library's sokol objects, before it goes
		dynlib.unload_library(game._handle)
		next.init() // sokol is up again, and the game starts; the state then lands on top
		if written > 0 do next.import_state(buf, written)
	}
	game = next
	build = n
	ms := f64(time.tick_diff(t0, time.tick_now())) / 1e6
	fmt.printf("host: hot reload, build %d in %.0f ms\n", n, ms)
	return true
}

// The build script bumps out/hot/current; between frames, that is the signal.
check :: proc() {
	context = runtime.default_context()
	pathbuf: [512]u8
	path := fmt.bprintf(pathbuf[:], "%s/current", dir)
	data, err := os.read_entire_file(path, context.temp_allocator)
	if err != nil do return
	n := 0
	for ch in string(data) {
		c := u32(ch)
		if c >= '0' && c <= '9' do n = n * 10 + int(c - '0')
	}
	// Remembered before the load, so a build that fails does not retry every frame.
	if n != build && n > 0 {
		build = n
		reload(n)
	}
}

init_cb :: proc "c" () {
	if game.init != nil do game.init()
}

frame_cb :: proc "c" () {
	context = runtime.default_context()
	check()
	if game.frame != nil do game.frame()
}

event_cb :: proc "c" (e: ^sapp.Event) {
	if game.event != nil do game.event(e)
}

cleanup_cb :: proc "c" () {
	if game.cleanup != nil do game.cleanup()
}

main :: proc() {
	context = runtime.default_context()
	args := os.args[1:]
	if len(args) > 0 do dir = args[0]
	check() // the first build, before the window
	sapp.run(
		{
			init_cb      = init_cb,
			frame_cb     = frame_cb,
			event_cb     = event_cb,
			cleanup_cb   = cleanup_cb,
			width        = 520,
			height       = 840,
			sample_count = 4,
			depth_format = .DEPTH_STENCIL, // the stencil hides tiles that wait above the board
			high_dpi     = true,
			enable_clipboard = true,
			window_title = "Animal Blast",
			logger       = {func = slog.func},
		},
	)
}