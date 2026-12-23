package bots

import "../rules"
import "base:runtime"
import "core:testing"
import "core:thread"

// The tests run side by side, so the levels are read before any of them.
@(init, private)
prepare :: proc "contextless" () {
	context = runtime.default_context()
	rules.load_levels()
}

@(private = "file")
wins :: proc(bot: Bot, level: ^rules.Level, games: u32) -> (won: int) {
	for game in 1 ..= games do if _, ok := moves_to_win(bot, level, game * 99991, level.moves); ok do won += 1
	return
}

@(private = "file")
moves_needed :: proc(bot: Bot, level: ^rules.Level, games: u32) -> (sum: u32) {
	for game in 1 ..= games {
		moves, ok := moves_to_win(bot, level, game * 99991, 90)
		sum += moves if ok else 90
	}
	return
}

@(test)
planner_beats_greedy :: proc(t: ^testing.T) {
	level := &rules.levels[5]
	testing.expect(t, wins(Planner{}, level, 40) > wins(Greedy{}, level, 40) + 10)
}

@(test)
mcts_plays_the_same_way_every_time :: proc(t: ^testing.T) {
	for &level in rules.levels {
		s := rules.create(&level, 7)
		move, ok := choose(Mcts{100}, &s)
		again, _ := choose(Mcts{100}, &s)
		testing.expect(t, ok && rules.can_tap(&s, move))
		testing.expect_value(t, again, move)
	}
}

@(test)
mcts_beats_greedy_and_thinking_longer_helps :: proc(t: ^testing.T) {
	level := &rules.levels[5]
	greedy := moves_needed(Greedy{}, level, 40)
	short := moves_needed(Mcts{20}, level, 40)
	long := moves_needed(Mcts{300}, level, 40)
	testing.expect(t, short < greedy)
	testing.expect(t, long < short)
}

// A safety net against typing mistakes. How hard a level should be is decided with the balancing tool.
// Spread over threads, because these are a thousand games.
@(test)
no_level_is_close_to_impossible :: proc(t: ^testing.T) {
	THREADS :: 6
	won: [200]int
	threads: [THREADS]^thread.Thread
	for &th, first in threads do th = thread.create_and_start_with_poly_data2(first, &won, proc(first: int, won: ^[200]int) {
		for i := first; i < len(rules.levels); i += THREADS do won[i] = wins(Planner{}, &rules.levels[i], 60)
	})
	for th in threads {
		thread.join(th)
		thread.destroy(th)
	}
	for level, i in rules.levels do testing.expectf(t, won[i] > 12, "%s: the planner wins %d of 60", level.name, won[i])
}
