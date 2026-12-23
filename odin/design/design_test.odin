package design

import "../bots"
import "../rules"
import "core:testing"

@(private = "file")
GOOD :: Measured {
	wins        = 90,
	simple_wins = 30,
	skill       = 2,
	fair        = 15,
	close       = 40,
	drag        = 15,
	merges      = 1,
}

@(test)
fatal_flaws_are_found :: proc(t: ^testing.T) {
	testing.expect_value(t, flaw(GOOD, 0.4), "")
	testing.expect_value(t, flaw(GOOD, 0), "a copy")
	bad := GOOD
	bad.wins = 0
	testing.expect_value(t, flaw(bad, 0.4), "its limit is too low")
	bad = GOOD
	bad.fair = NEVER
	testing.expect_value(t, flaw(bad, 0.4), "often can't be won at all")
	bad = GOOD
	bad.drag = 82
	testing.expect_value(t, flaw(bad, 0.4), "one goal drags on")
}

@(test)
scores_stay_between_0_and_1 :: proc(t: ^testing.T) {
	best := score({skill = 9, close = 100, drag = 0, merges = 50}, 1)
	worst := score({skill = 0.5, close = 0, drag = 100, merges = 0}, 0)
	testing.expect(t, abs(best.total - 1) < 1e-9 && worst.total == 0)
}

// One test, because loading levels replaces the ones that were there.
@(test)
levels_are_compared_and_measured :: proc(t: ^testing.T) {
	rules.load_levels()
	for &a in rules.levels {
		testing.expect(t, difference(&a, &a) < 1e-9)
		for &b in rules.levels do testing.expect(t, abs(difference(&a, &b) - difference(&b, &a)) < 1e-9)
	}

	// The level's own limit has no say in the fair one, nor in how close the games are.
	level := rules.levels[0]
	a := measure(&level, 8, 20, 0)
	level.moves = 1
	b := measure(&level, 8, 20, 0)
	testing.expect_value(t, b.wins, 0)
	testing.expect(t, a.fair == b.fair && a.close == b.close && a.skill == b.skill)
	testing.expect(t, play_one(bots.Greedy{}, &level, 5) == play_one(bots.Greedy{}, &level, 5))
}
