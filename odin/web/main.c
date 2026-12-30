// What the game needs from the browser. platform_web.odin calls these.

#include <emscripten.h>
#include <stdbool.h>

EM_JS_DEPS(game, "$stringToUTF8,$UTF8ToString")

EM_JS(unsigned, js_seed, (void), {
  return crypto.getRandomValues(new Uint32Array(1))[0];
})

EM_JS(bool, js_calm, (void), {
  return matchMedia('(prefers-reduced-motion: reduce)').matches;
})

// For profiling, see prof.odin. The trace is left where a driver can fetch it.
EM_JS(double, js_now, (void), {
  return performance.now();
})

EM_JS(void, js_profile, (const char *trace, int length, const char *summary, int summaryLength), {
  globalThis.spallTrace = HEAPU8.slice(trace, trace + length);
  console.log(UTF8ToString(summary, summaryLength));
})

// ?replay=CODE or ?level=2&seed=42, and ?debug or &debug for the debug menu, as in the web game
EM_JS(int, js_words, (char *buffer, int size), {
  const q = new URLSearchParams(location.search);
  const words = q.get('replay') ?? `${q.get('level') ?? ""} ${q.get('seed') ?? ""}`;
  return stringToUTF8((q.has('debug') ? 'debug ' : "") + words, buffer, size);
})

// Browsers refuse it before the first tap, and iPhones don't have it.
EM_JS(void, js_buzz, (int milliseconds), {
  if (navigator.userActivation?.hasBeenActive) navigator.vibrate?.(milliseconds);
})

EM_JS(int, js_ask, (char *buffer, int size), {
  const text = prompt('Seed or replay code');
  return text === null ? -1 : stringToUTF8(text, buffer, size);
})

EM_JS(int, js_address, (char *buffer, int size), {
  return stringToUTF8(location.origin + location.pathname, buffer, size);
})

// Before the first save, the progress of the older TypeScript game counts, if it was played at the same address.
EM_JS(int, js_load, (char *buffer, int size), {
  try {
    let text = localStorage.getItem('animal-blast-odin');
    if (text === null) {
      const old = JSON.parse(localStorage.getItem('animal-blast') ?? '{}');
      text = (old.stars ?? []).join("") + '\n' + (old.board ?? "");
    }
    return stringToUTF8(text, buffer, size);
  } catch {
    return 0; // storage is blocked, or the old progress is broken
  }
})

EM_JS(void, js_store, (const char *text, int length), {
  try {
    localStorage.setItem('animal-blast-odin', UTF8ToString(text, length));
  } catch {
    // Storage is full or blocked: the game goes on, it just won't be remembered.
  }
})

// The linker only finds the functions above when C calls them.
unsigned web_seed(void) { return js_seed(); }
double web_now(void) { return js_now(); }
void web_profile(const char *trace, int length, const char *summary, int summaryLength) { js_profile(trace, length, summary, summaryLength); }
bool web_calm(void) { return js_calm(); }
int web_words(char *buffer, int size) { return js_words(buffer, size); }
void web_buzz(int milliseconds) { js_buzz(milliseconds); }
int web_ask(char *buffer, int size) { return js_ask(buffer, size); }
int web_address(char *buffer, int size) { return js_address(buffer, size); }
int web_load(char *buffer, int size) { return js_load(buffer, size); }
void web_store(const char *text, int length) { js_store(text, length); }

// Emscripten starts a program from C's main, and Odin keeps that name to itself.
void start_game(void);
int main(void) {
  start_game();
  return 0;
}
