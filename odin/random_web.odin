#+build freestanding
package grid

foreign import env "env.o"
@(default_calling_convention = "c")
foreign env {
	// 0 up to but not including 1, from the browser
	emscripten_random :: proc() -> f32 ---
}

random_below :: proc(n: int) -> u8 {
	return u8(emscripten_random() * f32(n))
}
