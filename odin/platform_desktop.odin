#+build !freestanding
package game

import "core:math/rand"
import "core:fmt"
import "core:os"
import "core:time"

platform_seed :: proc() -> u32 {
	return rand.uint32()
}

// What the player opened the game with: a replay code, or a level and maybe a seed.
platform_words :: proc(buffer: []u8) -> string {
	// A library loaded into another program has no args of its own.
	if len(os.args) < 2 do return ""
	n := 0
	for word in os.args[1:] {
		if n + len(word) + 1 > len(buffer) do break
		n += copy(buffer[n:], word)
		n += copy(buffer[n:], " ")
	}
	return string(buffer[:n])
}

// Shakes a phone, where that is possible.
platform_buzz :: proc(milliseconds: int) {}

// Asks for a line of text. Only the browser can, where phones need it to show their keyboard.
platform_ask :: proc(buffer: []u8) -> (text: string, ok: bool) {
	return
}

// The address of the page, without what follows the question mark. Empty if this is not a page.
platform_address :: proc(buffer: []u8) -> string {
	return ""
}

platform_load :: proc(buffer: []u8) -> string {
	path, _ := save_path()
	data, err := os.read_entire_file(path, context.temp_allocator)
	defer free_all(context.temp_allocator)
	if err != nil do return ""
	return string(buffer[:copy(buffer, data)])
}

// If this fails the game goes on, it just won't be remembered.
platform_store :: proc(text: string) {
	path, folder := save_path()
	defer free_all(context.temp_allocator)
	os.make_directory_all(folder)
	// Written beside it first, so a crash halfway can't lose the old one.
	next := join_path(path, ".new")
	if os.write_entire_file(next, text) == nil do os.rename(next, path)
}

// The feature flags to try, as a comma separated list, read from the environment at start.
platform_features :: proc(buffer: []u8) -> string {
	return os.get_env(buffer[:], "ANIMAL_BLAST_FEATURES")
}

// ANIMAL_BLAST_FOLDER keeps the save somewhere else, for tests or a USB stick.
@(private = "file")
save_path :: proc() -> (path, folder: string) {
	@(static) buffer: [1024]u8
	folder = os.get_env(buffer[:], "ANIMAL_BLAST_FOLDER")
	if folder == "" {
		data, _ := os.user_data_dir(context.temp_allocator)
		folder = join_path(data, "/Animal Blast")
	}
	return join_path(folder, "/save.txt"), folder
}

@(private = "file")
join_path :: proc(a, b: string) -> string {
	out := make([]u8, len(a) + len(b), context.temp_allocator)
	copy(out, a)
	copy(out[len(a):], b)
	return string(out)
}

// The words can also arrive in the environment, for the hot-reload host, whose
// library has no args of its own. The browser has no environment to read.
platform_env_words :: proc(buffer: []u8) -> string {
	return os.get_env(buffer[:], "ANIMAL_BLAST_WORDS")
}

// Whether the keyboard shortcuts are always there, as in the desktop program;
// the browser keeps them for a chosen level.
platform_keys :: proc() -> bool {
	return true
}

// For profiling, see prof.odin.
platform_now_ns :: proc() -> u64 {
	@(static) start: time.Tick
	if start == {} do start = time.tick_now()
	return u64(time.duration_nanoseconds(time.tick_since(start)))
}
platform_profile_write :: proc(trace: []u8, summary: string) {
	err := os.write_entire_file("out/profile-desktop.spall", trace)
	fmt.println(summary, "->", "out/profile-desktop.spall", err)
}
