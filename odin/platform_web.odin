#+build freestanding
package game

import "core:c"

// Written in web/main.c
foreign import env "env.o"
@(default_calling_convention = "c")
foreign env {
	web_seed :: proc() -> u32 ---
	web_now :: proc() -> f64 ---
	web_profile :: proc(trace: [^]u8, length: c.int, summary: [^]u8, summary_length: c.int) ---
	web_calm :: proc() -> bool ---
	web_words :: proc(buffer: [^]u8, size: c.int) -> c.int ---
	web_buzz :: proc(milliseconds: c.int) ---
	web_ask :: proc(buffer: [^]u8, size: c.int) -> c.int ---
	web_address :: proc(buffer: [^]u8, size: c.int) -> c.int ---
	web_load :: proc(buffer: [^]u8, size: c.int) -> c.int ---
	web_store :: proc(text: [^]u8, length: c.int) ---
}

platform_seed :: proc() -> u32 {
	return web_seed()
}
platform_calm :: proc() -> bool {
	return web_calm()
}
platform_words :: proc(buffer: []u8) -> string {
	return string(buffer[:web_words(raw_data(buffer), c.int(len(buffer)))])
}
platform_buzz :: proc(milliseconds: int) {
	web_buzz(c.int(milliseconds))
}
platform_ask :: proc(buffer: []u8) -> (text: string, ok: bool) {
	n := web_ask(raw_data(buffer), c.int(len(buffer)))
	if n < 0 do return
	return string(buffer[:n]), true
}
platform_address :: proc(buffer: []u8) -> string {
	return string(buffer[:web_address(raw_data(buffer), c.int(len(buffer)))])
}
platform_load :: proc(buffer: []u8) -> string {
	return string(buffer[:web_load(raw_data(buffer), c.int(len(buffer)))])
}
platform_store :: proc(text: string) {
	web_store(raw_data(text), c.int(len(text)))
}
platform_features :: proc(buffer: []u8) -> string {
	return "" // The web version does not read feature flags yet.
}

// The browser has no environment of its own to read; see platform_desktop.odin.
platform_env_words :: proc(buffer: []u8) -> string {
	return ""
}

// The browser has no keyboard shortcuts of its own; see platform_desktop.odin.
platform_keys :: proc() -> bool {
	return false
}

// For profiling, see prof.odin.
platform_now_ns :: proc() -> u64 {
	return u64(web_now() * 1e6)
}
platform_profile_write :: proc(trace: []u8, summary: string) {
	web_profile(raw_data(trace), c.int(len(trace)), raw_data(summary), c.int(len(summary)))
}
