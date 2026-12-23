#+build darwin, linux
package game

// The system's setting for less motion isn't read here yet.
platform_calm :: proc() -> bool {
	return false
}
