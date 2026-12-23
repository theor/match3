package game

// What the game remembers on this device. A port of src/progress.ts, but saved as two lines of text:
// a digit for each level's stars, then the replay code of an unfinished board.

import "rules"

Save :: struct {
	stars: [200]u8, // the best result of each level, from 1 to 3. 0 means not finished yet.
	board: rules.Code, // empty if there is none
}

// Anything broken or missing starts afresh, and levels can be added or removed.
read_save :: proc(text: string) -> (s: Save) {
	rest := text
	stars := rules.trim(rules.cut(&rest, '\n'))
	for i in 0 ..< min(len(stars), len(rules.levels)) do if stars[i] >= '1' && stars[i] <= '3' do s.stars[i] = stars[i] - '0'
	code := rules.trim(rest)
	if len(code) < cap(s.board) do append(&s.board, code)
	return
}

write_save :: proc(s: ^Save) -> (text: [dynamic; 700]u8) {
	for i in 0 ..< len(rules.levels) do append(&text, '0' + s.stars[i])
	append(&text, '\n')
	append(&text, string(s.board[:]))
	return
}

// The furthest level that can be played: the first one not finished yet.
furthest :: proc(s: ^Save) -> int {
	for i in 0 ..< len(rules.levels) do if s.stars[i] == 0 do return i + 1
	return len(rules.levels)
}

// Stars for a win, by the share of the moves that was left over: 3 from a quarter, 2 from a tenth.
stars_for :: proc(moves_left, moves_used: int) -> u8 {
	total := moves_left + moves_used
	return 3 if moves_left * 4 >= total else 2 if moves_left * 10 >= total else 1
}
