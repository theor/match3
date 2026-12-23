#+build !freestanding
package grid

import "core:math/rand"

random_below :: proc(n: int) -> u8 {
	return u8(rand.int_max(n))
}
