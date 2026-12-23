#+build freestanding
package game

import "core:c"

// Written in web/main.c
foreign import env "env.o"
@(default_calling_convention = "c")
foreign env {
	web_seed :: proc() -> u32 ---
	web_calm :: proc() -> bool ---
	web_words :: proc(buffer: [^]u8, size: c.int) -> c.int ---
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
platform_load :: proc(buffer: []u8) -> string {
	return string(buffer[:web_load(raw_data(buffer), c.int(len(buffer)))])
}
platform_store :: proc(text: string) {
	web_store(raw_data(text), c.int(len(text)))
}
