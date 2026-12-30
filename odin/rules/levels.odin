package rules

// Reads levels.txt, which is inside the program, when it starts. The format is explained in that file.

Level :: struct {
	name:                  string,
	width, height:         int,
	colors, moves:         u32,
	goals:                 [dynamic; MAX_GOALS]Goal,
	crates, holes, frozen: Cells,
	chicks:                Cells,
	gifts, eggs:           Cells, // need the gift and egg feature flags, see flags.odin
}

levels: [dynamic; 200]Level

LEVELS_TEXT :: #load("../levels.txt", string)

// The goals in levels.txt and scenarios.txt are written with these names, in
// this order, which is also the order animals are added.
ANIMALS := [5]string{"red panda", "cat", "frog", "penguin", "bunny"}

load_levels :: proc(text := LEVELS_TEXT) {
	clear(&levels)
	rest := text
	drawing: string
	reading := false
	for len(rest) > 0 {
		line := cut(&rest, '\n')
		if len(line) > 6 && line[:6] == "level " {
			append(&levels, Level{})
			read_header(&levels[len(levels) - 1], line[6:])
			reading = true
			drawing = rest
		} else if reading && len(trim(line)) > 0 {
			levels[len(levels) - 1].height += 1
		}
		if reading && (len(rest) == 0 || (len(rest) > 6 && rest[:6] == "level ")) {
			read_drawing(&levels[len(levels) - 1], drawing)
			reading = false
		}
	}
	assert(len(levels) > 0, "levels.txt has no levels")
}

// "NAME: 5 animals, 24 moves, cat 20"
@(private)
read_header :: proc(level: ^Level, line: string) {
	rest := line
	level.name = cut(&rest, ':')
	for len(rest) > 0 {
		words := trim(cut(&rest, ','))
		space := len(words) - 1
		for space > 0 && words[space] != ' ' do space -= 1
		before, after := words[:space], words[space + 1:]
		switch after {
		case "animals":
			level.colors = read_number(before)
		case "moves":
			level.moves = read_number(before)
		case:
			target := -1
			for name, i in ANIMALS do if name == before do target = i
			assert(target >= 0, "levels.txt has an unknown goal")
			append(&level.goals, Goal{u32(target), read_number(after)})
		}
	}
	assert(level.colors >= 2 && level.colors <= len(ANIMALS) && level.moves > 0, "levels.txt has a level without animals or moves")
}

@(private)
read_drawing :: proc(level: ^Level, text: string) {
	rest := text
	crates, frozen, chicks: u32
	for y := level.height - 1; y >= 0; {
		line := trim(cut(&rest, '\n'))
		if len(line) == 0 do continue
		if level.width == 0 do level.width = len(line)
		assert(len(line) == level.width && level.width * level.height <= MAX_CELLS, "levels.txt has a drawing that doesn't fit")
		for x in 0 ..< len(line) {
			i := y * level.width + x
			switch line[x] {
			case '.':
			case '#':
				level.crates += {i}
				crates += 1
			case '*':
				level.frozen += {i}
				frozen += 1
			case '@':
				level.chicks += {i}
				chicks += 1
			case '&':
				level.gifts += {i}
			case '+':
				level.eggs += {i}
			case '_':
				level.holes += {i}
			case:
				panic("levels.txt has an unknown cell")
			}
		}
		y -= 1
	}
	// Crates, ice and chicks come before the goals that are written out.
	goals := level.goals
	clear(&level.goals)
	if crates > 0 do append(&level.goals, Goal{CRATE_GOAL, crates})
	if frozen > 0 do append(&level.goals, Goal{ICE_GOAL, frozen})
	if chicks > 0 do append(&level.goals, Goal{RESCUE_GOAL, chicks})
	for g in goals do append(&level.goals, g)
	assert(len(level.goals) > 0, "levels.txt has a level without goals")
	for g in level.goals do assert(g.target >= len(ANIMALS) || g.target < level.colors, "levels.txt has a goal for an animal that isn't in its level")
}

// ---------- Text, without allocating ----------

// Takes everything up to `end` off the front of `rest`, and `end` itself.
cut :: proc(rest: ^string, end: u8) -> string {
	text := rest^
	for i in 0 ..< len(text) do if text[i] == end {
		rest^ = text[i + 1:]
		return text[:i]
	}
	rest^ = ""
	return text
}

trim :: proc(text: string) -> string {
	from, to := 0, len(text)
	for from < to && text[from] <= ' ' do from += 1
	for to > from && text[to - 1] <= ' ' do to -= 1
	return text[from:to]
}

@(private)
read_number :: proc(text: string) -> u32 {
	n, ok := parse_number(text, 10)
	assert(ok, "levels.txt has a bad number")
	return n
}

// Digits, then lower case letters, as in JavaScript's toString(36). Fails on anything else, or above 32 bits.
parse_number :: proc(text: string, base: u32) -> (n: u32, ok: bool) {
	if len(text) == 0 do return
	total: u64
	for i in 0 ..< len(text) {
		digit: u32
		switch text[i] {
		case '0' ..= '9':
			digit = u32(text[i] - '0')
		case 'a' ..= 'z':
			digit = u32(text[i] - 'a') + 10
		case:
			return
		}
		if digit >= base do return
		total = total * u64(base) + u64(digit)
		if total > u64(max(u32)) do return
	}
	return u32(total), true
}
