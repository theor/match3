package main

// The entry point of the hot-reload library: empty on purpose. The host owns the
// window and the loop and calls the game's own entry points by name, so nothing
// may run while the library is being loaded — a main that starts the game would
// enter the window's event loop inside dlopen, and never come back.

import _ ".."

main :: proc() {}
