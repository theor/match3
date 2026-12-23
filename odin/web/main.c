// Emscripten starts a program from C's main, and Odin keeps that name to itself.
void grid_start(void);
int main(void) { grid_start(); return 0; }
