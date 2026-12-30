// Measures how hard the levels are, by letting a bot play each one many times, and suggests move limits.
// See BALANCING.md.
//
// node odin/build.mjs balance [level numbers] [options]
//   --games N       games per level
//   --smart         play with the bot that plans one tap ahead, instead of the greedy one
//   --mcts N        play with the strongest bot, spending N try-outs on each move: fewer is a weaker player
//   --target P      suggest the move limit that lets the bot win P% of its games; it plays with --mcts 300
//                   unless told otherwise. 87-75 slides from the first level given to the last
//   --feature NAME  turn a feature flag on, to measure the levels with that booster; a comma
//                   separated list, or "all" for every one. The names are in rules/flags.odin
//   --apply         write the suggestions to levels.txt, for the levels given by number
package balance

import "../bots"
import "../rules"
import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:thread"
import "core:time"

// Games run on past the level's own limit, to see how many moves they would have needed.
MOST_MOVES :: 90
NEVER :: MOST_MOVES + 1

// The program runs in the odin folder.
LEVELS_FILE :: "levels.txt"

Options :: struct {
	games:  int,
	player: Maybe(bots.Bot),
	target: Maybe([2]int), // win percentages for the first and the last level
	apply:  bool,
	chosen: [dynamic]int,
}

// One thread's share of the games: every `stride`th from `first` on, so the result never depends on the threads.
Work :: struct {
	player:        bots.Bot,
	level:         ^rules.Level,
	needed:        []u32,
	first, stride: int,
}

main :: proc() {
	rules.load_levels()
	options := read_options(os.args[1:])
	target, has_target := options.target.?
	player, has_player := options.player.?
	if !has_player && has_target do player = bots.Mcts{300}
	_, is_greedy := player.(bots.Greedy)
	if options.games == 0 do options.games = 10_000 if is_greedy else 500

	// Two cores stay free, so the computer remains usable.
	threads := make([]^thread.Thread, max(1, os.get_processor_core_count() - 2))
	needed := make([]u32, options.games)
	start := time.tick_now()

	fmt.printf("%d games per level, played by the ", options.games)
	switch b in player {
	case bots.Greedy:
		fmt.print("greedy bot")
	case bots.Planner:
		fmt.print("planner bot")
	case bots.Mcts:
		fmt.printf("mcts bot with %d try-outs per move", b.try_outs)
	}
	if has_target do fmt.print(".\n\n    level            limit   wins   target   suggested limit   wins\n")
	else do fmt.print(". Moves needed to win a share of them:\n\n    level            limit   wins    50%  60%  70%  75%  80%  85%  90%   never\n")

	text := rules.LEVELS_TEXT
	changes := 0
	for number, position in options.chosen {
		level := &rules.levels[number - 1]
		for &t, first in threads do t = thread.create_and_start_with_poly_data(Work{player, level, needed, first, len(threads)}, work)
		for t in threads {
			thread.join(t)
			thread.destroy(t)
		}

		fmt.printf("%3d %-16s %5d %5.1f%%  ", number, level.name, level.moves, share(needed, level.moves))
		if has_target {
			along := f64(position) / f64(max(1, len(options.chosen) - 1))
			percent := f64(target[0]) + f64(target[1] - target[0]) * along
			// Chosen on one half of the games and judged on the other, so its own luck can't flatter it.
			half := len(needed) / 2
			limit := limit_for(needed[:half], percent)
			fmt.printf(" %5.1f%%  ", percent)
			if limit == NEVER {
				fmt.printf("  none up to %d\n", MOST_MOVES)
			} else {
				fmt.printf("%10d         %5.1f%%\n", limit, share(needed[half:], limit))
				if limit != level.moves {
					text = with_moves(text, number, limit)
					changes += 1
				}
			}
		} else {
			never := 100 - share(needed, MOST_MOVES)
			slice.sort(needed)
			for percent in ([]int{50, 60, 70, 75, 80, 85, 90}) {
				moves := needed[len(needed) * percent / 100]
				if moves == NEVER do fmt.print("    -")
				else do fmt.printf(" %4d", moves)
			}
			fmt.printf("  %5.1f%%\n", never)
		}
	}
	seconds := time.duration_seconds(time.tick_since(start))
	total := options.games * len(options.chosen)
	fmt.printf("\n%d games in %.2f s on %d threads, %.0f per second\n", total, seconds, len(threads), f64(total) / max(seconds, 0.001))

	if options.apply do apply(text, changes)
}

work :: proc(w: Work) {
	for game := w.first; game < len(w.needed); game += w.stride {
		moves, ok := bots.moves_to_win(w.player, w.level, u32(game + 1) * 99991, MOST_MOVES)
		w.needed[game] = moves if ok else NEVER
	}
}

// Writes levels.txt, unless it is no longer what this program was built with.
apply :: proc(text: string, changes: int) {
	now, problem := os.read_entire_file(LEVELS_FILE, context.allocator)
	if problem != nil do stop("levels.txt could not be read:", fmt.tprint(problem))
	if string(now) != rules.LEVELS_TEXT do stop("levels.txt changed in the meantime, so it was left alone. Run this again.")
	if changes > 0 {
		if failure := os.write_entire_file(LEVELS_FILE, text); failure != nil do stop("levels.txt could not be written:", fmt.tprint(failure))
	}
	fmt.printf("%d limits changed in levels.txt\n", changes)
}

// The text of levels.txt with another move limit for one level, counted from 1. Nothing else changes.
with_moves :: proc(text: string, number: int, moves: u32) -> string {
	start := 0
	for _ in 0 ..< number do start += strings.index(text[start:], "\nlevel ") + 1
	end := start + strings.index(text[start:], " moves")
	digits := end
	for text[digits - 1] >= '0' && text[digits - 1] <= '9' do digits -= 1
	return fmt.aprintf("%s%d%s", text[:digits], moves, text[end:])
}

// The smallest limit that lets at least this percentage of the games be won, or NEVER.
limit_for :: proc(needed: []u32, percent: f64) -> u32 {
	for limit in u32(1) ..= MOST_MOVES do if share(needed, limit) >= percent do return limit
	return NEVER
}

// The percentage of games won within `limit` moves.
share :: proc(needed: []u32, limit: u32) -> f64 {
	won := 0
	for moves in needed do if moves <= limit do won += 1
	return f64(won) * 100 / f64(len(needed))
}

// ---------- Options ----------

read_options :: proc(args: []string) -> (options: Options) {
	for a := 0; a < len(args); a += 1 {
		value := args[a + 1] if a + 1 < len(args) else ""
		switch args[a] {
		case "--games":
			options.games = strconv.parse_int(value, 10) or_else 0
			if options.games < 2 do stop("--games needs a number from 2 up, not", value)
			a += 1
		case "--smart":
			options.player = bots.Planner{}
		case "--mcts":
			try_outs := strconv.parse_int(value, 10) or_else 0
			if try_outs < 1 || try_outs > bots.MOST_TRY_OUTS do stop(fmt.tprintf("--mcts needs a number from 1 to %d, not", bots.MOST_TRY_OUTS), value)
			options.player = bots.Mcts{try_outs}
			a += 1
		case "--target":
			target, ok := read_target(value)
			if !ok do stop("--target needs a percentage from 1 to 99, or two such as 87-75, not", value)
			options.target = target
			a += 1
		case "--feature":
			rest := value
			if rest == "all" {
				rules.enable_all()
			} else {
				for len(rest) > 0 {
					name := rules.trim(rules.cut(&rest, ','))
					if len(name) == 0 do continue
					if !rules.enable(name) do stop(fmt.tprintf("--feature needs a name from rules/flags.odin, or all, not"), name)
				}
			}
			a += 1
		case "--apply":
			options.apply = true
		case:
			number := strconv.parse_int(args[a], 10) or_else 0
			if number < 1 || number > len(rules.levels) do stop(fmt.tprintf("Levels go from 1 to %d. Not a level or an option:", len(rules.levels)), args[a])
			if !slice.contains(options.chosen[:], number) do append(&options.chosen, number)
		}
	}
	if options.apply && options.target == nil do stop("--apply needs a --target")
	if options.apply && len(options.chosen) == 0 do stop("--apply needs the numbers of the levels to change")
	if len(options.chosen) == 0 do for number in 1 ..= len(rules.levels) do append(&options.chosen, number)
	return
}

read_target :: proc(text: string) -> (target: [2]int, ok: bool) {
	first, dash, last := strings.partition(text, "-")
	target[0] = strconv.parse_int(first, 10) or_return
	target[1] = target[0] if dash == "" else strconv.parse_int(last, 10) or_return
	return target, min(target[0], target[1]) >= 1 && max(target[0], target[1]) <= 99
}

stop :: proc(problem: string, value := "") -> ! {
	fmt.eprintln(problem, value)
	os.exit(1)
}
