// The Odin rules behind the same functions and memory layout as engine/wasm.zig, so that
// check.mjs can play both side by side.
package check

import "../rules"
import "base:runtime"

HEADER :: 9
CELLS :: HEADER + 2 * rules.MAX_GOALS
HOLE :: 7

board: [CELLS + rules.MAX_CELLS]u32
out: [4 * 1024]u32
events: rules.Log

load :: proc() -> (s: rules.State) {
	s.rng, s.next_id = board[0], board[1]
	s.width, s.height = int(board[2]), int(board[3])
	s.colors, s.moves_left = board[4], board[5]
	s.status = rules.Status(board[6])
	for i in 0 ..< int(board[7]) do append(&s.goals, rules.Goal{board[HEADER + 2 * i], board[HEADER + 2 * i + 1]})
	for i in 0 ..< rules.count(&s) {
		cell := board[CELLS + i]
		if cell & 7 == HOLE do s.holes[i] = true
		else do s.cells[i] = transmute(rules.Tile)cell
	}
	return
}

save :: proc(s: ^rules.State) {
	header := [HEADER]u32{s.rng, s.next_id, u32(s.width), u32(s.height), s.colors, s.moves_left, u32(s.status), u32(len(s.goals)), 0}
	copy(board[:], header[:])
	for g, i in s.goals do board[HEADER + 2 * i], board[HEADER + 2 * i + 1] = g.target, g.left
	for i in 0 ..< rules.count(s) do board[CELLS + i] = HOLE if s.holes[i] else transmute(u32)s.cells[i]
}

@(export)
start :: proc "c" () {
	context = runtime.default_context()
	rules.load_levels()
}
@(export)
boardAddress :: proc "c" () -> rawptr {return &board}
@(export)
outAddress :: proc "c" () -> rawptr {return &out}
@(export)
levelCount :: proc "c" () -> u32 {return u32(len(rules.levels))}
@(export)
boosterFor :: proc "c" (size: u32) -> u32 {
	context = runtime.default_context()
	return u32(rules.booster_for(int(size)))
}
@(export)
create :: proc "c" (level, seed: u32) {
	context = runtime.default_context()
	s := rules.create(&rules.levels[level - 1], seed)
	save(&s)
}
@(export)
group :: proc "c" (index: u32) -> u32 {
	context = runtime.default_context()
	s := load()
	found := rules.group_at(&s, int(index))
	for cell, i in found.cells do out[i] = u32(cell)
	return u32(len(found.cells))
}
@(export)
canTap :: proc "c" (index: u32) -> bool {
	context = runtime.default_context()
	s := load()
	return rules.can_tap(&s, int(index))
}
@(export)
play :: proc "c" (index: u32) -> u32 {
	context = runtime.default_context()
	s := load()
	clear(&events)
	if !rules.play(&s, int(index), &events) do return 0
	save(&s)
	for e, i in events do copy(out[4 * i:], []u32{u32(e.kind), e.a, e.b, e.c})
	return u32(4 * len(events))
}

// Takes `length` characters from `out`, one per number. Runs the replay onto the board, then writes the code
// again from what was read. Returns its length, or 0 for a bad code or an impossible move.
@(export)
replay :: proc "c" (length: u32) -> u32 {
	context = runtime.default_context()
	text: [1024]u8
	for i in 0 ..< length do text[i] = u8(out[i])
	r, ok := rules.decode(string(text[:length]))
	if !ok do return 0
	s := rules.run(&r) or_else {}
	if s.width == 0 do return 0
	save(&s)
	code := rules.encode(&r)
	for ch, i in code do out[i] = u32(ch)
	return u32(len(code))
}
