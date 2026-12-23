#+build !freestanding
package check

import "../rules"
import "core:fmt"
import "core:os"
import "core:strings"

// With "record", writes the recording again instead of comparing with it.
main :: proc() {
	rules.load_levels(LEVELS)
	if len(os.args) > 1 && os.args[1] == "record" {
		out := strings.builder_make()
		for number in 0 ..< game_count() {
			fmt.sbprintf(&out, "%08x", play_game(number))
			if (number + 1) % (len(rules.levels) * 2) == 0 do strings.write_byte(&out, '\n')
		}
		if failure := os.write_entire_file("check/games.txt", strings.to_string(out)); failure != nil {
			fmt.eprintln("check/games.txt could not be written:", failure)
			os.exit(1)
		}
		fmt.printf("%d games recorded\n", game_count())
		return
	}

	if number := int(first_difference()); number >= 0 {
		fmt.eprintf("Game %d, on level %d of check/levels.txt, went differently than recorded\n", number, number / 2 % len(rules.levels) + 1)
		os.exit(1)
	}
	fmt.printf("%d games went as recorded\n", game_count())
}
