// Scores levels on what might make them fun, by letting bots play them. See LEVEL-DESIGN.md.
//
// node odin/build.mjs score [options]
//   --file PATH     score the levels in another file, compared with the real ones for novelty
//   --games N       games per level for the strong bot. The simple bot plays ten times as many
//   --mcts N        try-outs per move for the strong bot
//   --seed N        other games than usual, to see how much the scores depend on luck
package design

import "../bots"
import "../rules"
import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:thread"
import "core:time"

// Games run on past the level's own limit, to see how many moves they would have needed.
MOST_MOVES :: 90
NEVER :: MOST_MOVES + 1
// The fair limit is the smallest one with which the strong bot wins this percentage.
FAIR :: 85

// What is remembered of one game.
Game :: struct {
	needed: u32, // moves to win, or NEVER
	merges: u32, // taps on touching boosters
	drag:   f32, // the share of the game in which only the last goal was left
}

// What the bots found out about a level.
Measured :: struct {
	wins:        f64, // percentage won within the limit by the strong bot
	simple_wins: f64, // and by the simple one
	skill:       f64, // how many times as many moves the simple bot needs
	fair:        u32, // the fair limit, or NEVER
	close:       f64, // percentage of games that need within two moves of the fair limit, whatever the level's own limit is
	drag:        f64, // percentage of the moves with only the last goal left
	merges:      f64, // per game
}

// From 0 to 1 each.
Scores :: struct {
	skill, tension, balance, boosters, novelty: f64,
	total:                                      f64,
}

Work :: struct {
	bot:           bots.Bot,
	level:         ^rules.Level,
	games:         []Game,
	first, stride: int,
	luck:          u32,
}

@(private = "file")
play_all :: proc(bot: bots.Bot, level: ^rules.Level, games: []Game, luck: u32) {
	work :: proc(w: Work) {
		for i := w.first; i < len(w.games); i += w.stride do w.games[i] = play_one(w.bot, w.level, (u32(i) + 1 + w.luck * 1_000_003) * 99991)
	}
	// Two cores stay free, so the computer remains usable.
	threads: [dynamic; 256]^thread.Thread
	count := clamp(os.get_processor_core_count() - 2, 1, cap(threads))
	for first in 0 ..< count do append(&threads, thread.create_and_start_with_poly_data(Work{bot, level, games, first, count, luck}, work))
	for t in threads {
		thread.join(t)
		thread.destroy(t)
	}
}

play_one :: proc(bot: bots.Bot, level: ^rules.Level, seed: u32) -> (game: Game) {
	s := rules.create(level, seed)
	s.moves_left = MOST_MOVES
	reached: [rules.MAX_GOALS]u32 // the move that finished each goal
	moves: u32
	for s.status == .Playing {
		move, ok := bots.choose(bot, &s)
		if !ok do break
		if rules.is_booster(s.cells[move]) {
			group := rules.group_at(&s, move)
			if len(group.cells) > 1 do game.merges += 1
		}
		rules.play(&s, move, nil)
		moves += 1
		for g, i in s.goals do if g.left == 0 && reached[i] == 0 do reached[i] = moves
	}
	if s.status != .Won {
		game.needed = NEVER
		return
	}
	game.needed = moves
	if len(s.goals) > 1 {
		order := reached[:len(s.goals)]
		slice.sort(order)
		game.drag = f32(moves - order[len(order) - 2]) / f32(moves)
	}
	return
}

measure :: proc(level: ^rules.Level, games: int, try_outs: int, luck: u32) -> (m: Measured) {
	strong := make([]Game, games)
	simple := make([]Game, games * 10)
	defer {
		delete(strong)
		delete(simple)
	}
	play_all(bots.Mcts{try_outs}, level, strong, luck)
	play_all(bots.Greedy{}, level, simple, luck)

	won := 0
	for g in strong {
		if g.needed <= level.moves do m.wins += 1
		if g.needed == NEVER do continue
		won += 1
		m.drag += f64(g.drag)
		m.merges += f64(g.merges)
	}
	for g in simple do if g.needed <= level.moves do m.simple_wins += 1
	m.skill = middle(simple) / middle(strong) // this also sorts them
	m.fair = strong[(len(strong) * FAIR + 99) / 100 - 1].needed
	if m.fair != NEVER do for g in strong do if abs(int(g.needed) - int(m.fair)) <= 2 do m.close += 1
	m.wins *= 100 / f64(len(strong))
	m.close *= 100 / f64(len(strong))
	m.simple_wins *= 100 / f64(len(simple))
	m.drag *= 100 / f64(max(1, won))
	m.merges /= f64(max(1, won))
	return
}

// The average of the middle half, which is steadier than the median and ignores the odd endless game.
@(private = "file")
middle :: proc(games: []Game) -> (sum: f64) {
	slice.sort_by(games, proc(a, b: Game) -> bool {return a.needed < b.needed})
	half := games[len(games) / 4:max(len(games) / 4 + 1, len(games) * 3 / 4)]
	for g in half do sum += f64(g.needed)
	return sum / f64(len(half))
}

// ---------- Novelty ----------

// From 0 for the same level to 1. Compares the drawings, laid on top of each other, the goals and the animals.
difference :: proc(a, b: ^rules.Level) -> f64 {
	Cell :: enum {
		Outside,
		Animal,
		Crate,
		Ice,
		Chick,
	}
	// Both are centred, and stand on the same floor. In half cells, because one may be odd and the other even.
	at :: proc(l: ^rules.Level, x2, y: int) -> Cell {
		x := (x2 + l.width) / 2
		if x2 + l.width < 0 || x >= l.width || y >= l.height do return .Outside
		i := y * l.width + x
		if i in l.holes do return .Outside
		if i in l.crates do return .Crate
		if i in l.frozen do return .Ice
		if i in l.chicks do return .Chick
		return .Animal
	}
	used, different := 0, 0
	wide := max(a.width, b.width)
	for y in 0 ..< max(a.height, b.height) do for x2 in -wide ..< wide {
		p, q := at(a, x2, y), at(b, x2, y)
		if p == .Outside && q == .Outside do continue
		used += 1
		if p != q do different += 1
	}
	in_both, in_any := 0, 0
	for target in u32(0) ..= rules.RESCUE_GOAL {
		has_a, has_b := false, false
		for g in a.goals do if g.target == target do has_a = true
		for g in b.goals do if g.target == target do has_b = true
		if has_a && has_b do in_both += 1
		if has_a || has_b do in_any += 1
	}
	animals := min(1, abs(f64(a.colors) - f64(b.colors)) / 2)
	return 0.6 * f64(different) / f64(max(1, used)) + 0.3 * (1 - f64(in_both) / f64(max(1, in_any))) + 0.1 * animals
}

// ---------- Scores ----------

score :: proc(m: Measured, novelty: f64) -> (s: Scores) {
	part :: proc(value, worst, best: f64) -> f64 {return clamp((value - worst) / (best - worst), 0, 1)}
	s.skill = part(m.skill, 1, 2.5)
	s.tension = part(m.close, 0, 50)
	s.balance = part(m.drag, 60, 10)
	s.boosters = part(m.merges, 0, 4)
	s.novelty = part(novelty, 0, 0.5)
	s.total = (s.skill + s.tension + s.balance + s.boosters + s.novelty) / 5
	return
}

// What makes a level useless however good the rest of it is, or "". An average would hide it.
flaw :: proc(m: Measured, novelty: f64) -> string {
	switch {
	case m.fair == NEVER:
		return "often can't be won at all"
	case m.fair < 6:
		return "over too soon"
	case m.wins < 50:
		return "its limit is too low"
	case m.simple_wins > 95:
		return "wins itself"
	case m.drag > 60:
		return "one goal drags on"
	case novelty < 0.1:
		return "a copy"
	}
	return ""
}

// ---------- The command ----------

main :: proc() {
	games, try_outs, luck := 200, 300, 0
	text := rules.LEVELS_TEXT
	other_file := false
	args := os.args[1:]
	for a := 0; a < len(args); a += 2 {
		value := args[a + 1] if a + 1 < len(args) else ""
		number, is_number := strconv.parse_int(value, 10)
		switch args[a] {
		case "--file":
			data, problem := os.read_entire_file(value, context.allocator)
			if problem != nil do stop("That file could not be read:", value)
			text = string(data)
			other_file = true
		case "--games":
			if !is_number || number < 4 do stop("--games needs a number from 4 up, not", value)
			games = number
		case "--mcts":
			if !is_number || number < 1 || number > bots.MOST_TRY_OUTS do stop("--mcts needs a number from 1 to 20000, not", value)
			try_outs = number
		case "--seed":
			if !is_number || number < 0 || number > 1000 do stop("--seed needs a number from 0 to 1000, not", value)
			luck = number
		case:
			stop("Not an option:", args[a])
		}
	}

	rules.load_levels()
	real := rules.levels
	rules.load_levels(text)

	start := time.tick_now()
	fmt.printf("Strong bot: %d games per level with %d try-outs per move. Simple bot: %d games.\n\n", games, try_outs, games * 10)
	fmt.print("                       ---------- measured ----------------------------   ------------ scores, 0 to 100 -------------\n")
	fmt.print("    level              wins  simple  skill  fair  close   drag  merges  nearest   skill tension balance boosters novel  TOTAL\n")
	Row :: struct {
		number: int,
		total:  f64,
		flaw:   string,
	}
	rows := make([]Row, len(rules.levels))
	for &level, i in rules.levels {
		m := measure(&level, games, try_outs, u32(luck))
		novelty, nearest := 1.0, 0
		for &other, k in real {
			if !other_file && k == i do continue
			if d := difference(&level, &other); d < novelty do novelty, nearest = d, k + 1
		}
		s := score(m, novelty)
		rows[i] = {i + 1, s.total, flaw(m, novelty)}
		fmt.printf(
			"%3d %-16s %5.1f%%  %5.1f%%  %4.2fx  %4d  %4.1f%%  %4.1f%%   %5.2f  %3d %4.2f   %5.0f   %5.0f   %5.0f    %5.0f %5.0f  %5.0f  %s\n",
			i + 1, level.name, m.wins, m.simple_wins, m.skill, m.fair, m.close, m.drag, m.merges, nearest, novelty,
			s.skill * 100, s.tension * 100, s.balance * 100, s.boosters * 100, s.novelty * 100, s.total * 100, rows[i].flaw,
		)
	}
	slice.stable_sort_by(rows, proc(a, b: Row) -> bool {return a.total > b.total})
	fmt.print("\nFrom best to worst: ")
	listed := 0
	for r in rows do if r.flaw == "" {
		fmt.print(", " if listed > 0 else "", r.number, sep = "")
		listed += 1
	}
	if listed < len(rows) do fmt.printf("\nRejected: %d", len(rows) - listed)
	fmt.printf("\n%.0f s\n", time.duration_seconds(time.tick_since(start)))
}

stop :: proc(problem, value: string) -> ! {
	fmt.eprintln(problem, value)
	os.exit(1)
}
