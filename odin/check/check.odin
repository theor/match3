// Plays thousands of random games and compares each with a recording, so that no rule changes by accident.
// The first recording was made with the web game's engine, written in Zig.
//
// `node odin/build.mjs test` runs this both as a program and as WebAssembly, where int has 32 bits.
// When a rule was changed on purpose: raise VERSION in rules/replay.odin, then `node odin/build.mjs record`.
package check

import "../rules"
import "base:runtime"

// Never changes along with the real levels, or the recording would be worthless.
LEVELS :: #load("levels.txt", string)
// A hash of everything that happened in each game, as 8 hex digits.
RECORDED :: #load("games.txt", string)

ROUNDS :: 100
// Each level is played twice in a round, once with boosters, crates and ice on random cells.
game_count :: proc() -> int {
	return ROUNDS * len(rules.levels) * 2
}

@(private = "file")
luck: u32
@(private = "file")
events: rules.Log

@(private = "file")
random :: proc(n: u64) -> u32 {
	luck = luck * 1103515245 + 12345
	return u32(u64(luck) * n >> 32)
}

play_game :: proc(number: int) -> (hash: u32) {
	luck = u32(number + 1) * 2654435761
	hash = 0x811c9dc5
	r := rules.Replay {
		level = number / 2 % len(rules.levels) + 1,
	}
	r.seed = random(1 << 32)
	s := rules.create(&rules.levels[r.level - 1], r.seed)
	mixed := number % 2 == 1
	if mixed do for i in 0 ..< rules.count(&s) {
		tile := &s.cells[i]
		if tile.kind != .Animal || random(4) != 0 do continue
		tile.kind = rules.Kind(1 + random(6))
		tile.color = 0 if tile.kind == .Crate else random(u64(s.colors))
		tile.frozen = tile.kind == .Animal
	}

	rules.fold(&hash, rules.hash(&s))
	for s.status == .Playing {
		cell := int(random(u64(rules.count(&s))))
		group := rules.group_at(&s, cell)
		for i in group.cells do rules.fold(&hash, u32(i))
		clear(&events)
		can := rules.can_tap(&s, cell)
		if rules.play(&s, cell, &events) != can do return 0
		rules.fold(&hash, u32(can))
		if !can do continue
		for e in events {
			rules.fold(&hash, u32(e.kind))
			rules.fold(&hash, e.a)
			rules.fold(&hash, e.b)
			rules.fold(&hash, e.c)
		}
		rules.fold(&hash, rules.hash(&s))
		append(&r.moves, u8(cell))
	}

	if !mixed { 	// the replay code has to bring back the same board
		code := rules.encode(&r)
		for ch in code do rules.fold(&hash, u32(ch))
		back, ok := rules.decode(string(code[:]))
		if !ok do return 0
		again, possible := rules.run(&back)
		if !possible || rules.hash(&again) != rules.hash(&s) do return 0
	}
	return
}

// The number of the first game that went differently, or -1.
@(export)
first_difference :: proc "c" () -> i32 {
	context = runtime.default_context()
	rules.load_levels(LEVELS)
	rest := RECORDED
	for number in 0 ..< game_count() {
		for len(rest) > 0 && rest[0] <= ' ' do rest = rest[1:]
		if len(rest) < 8 do return i32(number)
		recorded, ok := rules.parse_number(rest[:8], 16)
		if !ok || play_game(number) != recorded do return i32(number)
		rest = rest[8:]
	}
	return -1 if len(rules.trim(rest)) == 0 else i32(game_count())
}
