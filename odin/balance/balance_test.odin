package balance

import "../rules"
import "core:strings"
import "core:testing"

@(test)
a_new_move_limit_changes_only_that_number :: proc(t: ^testing.T) {
	text := "Help\n\nlevel A: 4 animals, 16 moves, cat 9\n##\n\nlevel B: 16 moves, 5 animals, cat 16\n##\n"
	changed := with_moves(text, 2, 7)
	defer delete(changed)
	testing.expect_value(t, changed, "Help\n\nlevel A: 4 animals, 16 moves, cat 9\n##\n\nlevel B: 7 moves, 5 animals, cat 16\n##\n")
}

@(test)
the_last_level_of_the_real_file_can_change :: proc(t: ^testing.T) {
	rules.load_levels()
	changed := with_moves(rules.LEVELS_TEXT, len(rules.levels), 123)
	defer delete(changed)
	last := strings.last_index(changed, "\nlevel ")
	testing.expect(t, last > 0 && strings.contains(changed[last:], " 123 moves"))
	testing.expect_value(t, strings.count(changed, " 123 moves"), 1)
}

@(test)
limits_are_the_smallest_that_do :: proc(t: ^testing.T) {
	needed := []u32{4, 5, 6, NEVER}
	testing.expect_value(t, limit_for(needed, 50), 5)
	testing.expect_value(t, limit_for(needed, 75), 6)
	testing.expect_value(t, limit_for(needed, 76), NEVER)
}

@(test)
targets :: proc(t: ^testing.T) {
	one, ok := read_target("75")
	testing.expect(t, ok && one == {75, 75})
	two, fine := read_target("87-75")
	testing.expect(t, fine && two == {87, 75})
	for text in ([]string{"", "0", "100", "87-", "-75", "a"}) {
		_, good := read_target(text)
		testing.expectf(t, !good, "%q was accepted", text)
	}
}
