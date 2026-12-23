package rules

// Replay codes are the same as in the web game: version-level-seed-moves, with two characters per move.

// Goes up when a change to the rules or to a level would alter old replays.
VERSION :: 1

Replay :: struct {
	level: int, // from 1
	seed:  u32,
	moves: [dynamic; 200]u8,
}

// Enough for the longest code.
Code :: [dynamic; 440]u8

encode :: proc(r: ^Replay) -> (code: Code) {
	put_number(&code, VERSION, 10)
	append(&code, '-')
	put_number(&code, u32(r.level), 10)
	append(&code, '-')
	put_number(&code, r.seed, 36)
	append(&code, '-')
	for move in r.moves do put_number(&code, u32(move), 36, 2)
	return
}

// Only checks the code itself. `run` tells whether its moves are possible.
decode :: proc(text: string) -> (r: Replay, ok: bool) {
	rest := trim(text)
	version := parse_number(cut(&rest, '-'), 10) or_return
	level := parse_number(cut(&rest, '-'), 10) or_return
	if version != VERSION || level < 1 || int(level) > len(levels) do return
	r.level = int(level)
	r.seed = parse_number(cut(&rest, '-'), 36) or_return
	if len(rest) % 2 != 0 || len(rest) / 2 > cap(r.moves) do return
	for i := 0; i < len(rest); i += 2 {
		move := parse_number(rest[i:i + 2], 36) or_return
		if move >= MAX_CELLS do return
		append(&r.moves, u8(move))
	}
	return r, true
}

run :: proc(r: ^Replay) -> (s: State, ok: bool) {
	s = create(&levels[r.level - 1], r.seed)
	for move in r.moves do if !play(&s, int(move), nil) do return
	return s, true
}

put_number :: proc(out: ^$T/[dynamic; $N]u8, n: u32, base: u32, width := 1) {
	digits: [32]u8
	used := 0
	for n := n; n > 0 || used < width; n /= base {
		d := u8(n % base)
		digits[used] = '0' + d if d < 10 else 'a' + d - 10
		used += 1
	}
	#reverse for d in digits[:used] do append(out, d)
}
