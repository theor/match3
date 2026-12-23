import './debug.css'
import { LEVEL_COUNT, decodeReplay, encodeReplay, hashState, runReplay, type Replay, type State } from './rules'
import type { BoardView } from './view'

// Loaded only by the dev server, or in a build opened with ?debug.
// Nothing here edits a game in progress: every action starts, rebuilds or replays one,
// so replay codes stay true.

export type DebugHooks = {
  view: BoardView
  state: () => State
  replay: () => Replay
  /** Starts a level; without a seed it picks a new one. */
  play: (level: number, seed?: number) => void
  /** Rebuilds a game at once, ready to play on from its last move. */
  resume: (replay: Replay) => void
  watch: (replay: Replay) => Promise<void>
  /** Whether this board is saved and can earn stars. */
  counts: () => boolean
  unlockAll: () => void
  clearProgress: () => void
}

const MAX_SEED = 0xffffffff

export function addDebugMenu({ view, state, replay, play, resume, watch, counts, unlockAll, clearProgress }: DebugHooks) {
  const app = document.getElementById('app')!
  app.insertAdjacentHTML('beforeend', `
    <button id="debug-open" aria-expanded="false" aria-controls="debug">Debug</button>
    <section id="debug" aria-label="Debug menu" hidden>
      <div class="row">
        <h2>Level</h2>
        <button data-do="previous" aria-label="Previous level">‹</button>
        <button data-do="next" aria-label="Next level">›</button>
        <button data-do="close" class="end">Close</button>
      </div>
      <div class="row" id="debug-levels"></div>

      <h2><label for="debug-seed">Seed</label></h2>
      <div class="row">
        <input id="debug-seed" inputmode="numeric" autocomplete="off" />
        <button data-do="load-seed">Load</button>
        <button data-do="new-seed">New</button>
      </div>
      <div class="row">
        <button data-do="same-seed">Restart same board</button>
        <button data-do="undo">Undo move</button>
      </div>

      <h2><label for="debug-replay">Replay code</label></h2>
      <div class="row"><input id="debug-replay" autocomplete="off" autocapitalize="off" spellcheck="false" /></div>
      <div class="row">
        <button data-do="watch">Watch</button>
        <button data-do="resume">Jump to end</button>
        <button data-do="copy-link">Copy board link</button>
      </div>

      <h2>Saved progress</h2>
      <div class="row">
        <button data-do="unlock">Unlock all levels</button>
        <button data-do="clear">Erase progress</button>
      </div>

      <h2>Animation speed</h2>
      <div class="row" id="debug-speeds"></div>

      <pre id="debug-info"></pre>
      <p id="debug-message" role="status"></p>
    </section>`)

  const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T
  const panel = $('debug')
  const opener = $('debug-open')
  const seedInput = $<HTMLInputElement>('debug-seed')
  const replayInput = $<HTMLInputElement>('debug-replay')
  const say = (text: string) => ($('debug-message').textContent = text)

  const levelButtons = Array.from({ length: LEVEL_COUNT }, (_, i) => {
    const b = document.createElement('button')
    b.textContent = String(i + 1)
    b.setAttribute('aria-label', `Go to level ${i + 1}`)
    b.onclick = () => run(() => play(i + 1))
    return b
  })
  $('debug-levels').append(...levelButtons)

  const speedButtons = [0.1, 0.25, 1, 2].map((speed) => {
    const b = document.createElement('button')
    b.textContent = `${speed}×`
    b.onclick = () => run(() => (view.speed = speed))
    return { b, speed }
  })
  $('debug-speeds').append(...speedButtons.map(({ b }) => b))

  const readSeed = () => {
    const seed = Number(seedInput.value.trim())
    if (!seedInput.value.trim() || !Number.isInteger(seed) || seed < 0 || seed > MAX_SEED)
      throw new Error(`A seed is a whole number from 0 to ${MAX_SEED}`)
    return seed
  }

  const step = (by: number) => play(((state().level - 1 + by + LEVEL_COUNT) % LEVEL_COUNT) + 1)

  const actions: Record<string, () => unknown> = {
    close: () => toggle(false),
    previous: () => step(-1),
    next: () => step(1),
    'load-seed': () => play(state().level, readSeed()),
    'new-seed': () => play(state().level),
    'same-seed': () => play(state().level, state().seed),
    undo: () => {
      const r = replay()
      if (!r.moves.length) throw new Error('No move to undo')
      resume({ ...r, moves: r.moves.slice(0, -1) })
    },
    watch: () => {
      const r = decodeReplay(replayInput.value)
      runReplay(r) // complain about a bad code before closing the menu
      toggle(false)
      void watch(r)
    },
    resume: () => resume(decodeReplay(replayInput.value)),
    unlock: unlockAll,
    clear: clearProgress,
    'copy-link': async () => {
      const link = `${location.origin}${location.pathname}?level=${state().level}&seed=${state().seed}`
      try {
        await navigator.clipboard.writeText(link)
        say('Link copied')
      } catch {
        say(link) // copying needs https, so on a phone over Wi-Fi show it instead
      }
    },
  }

  function run(action: () => unknown) {
    say('')
    try {
      action()
    } catch (error) {
      say(error instanceof Error ? error.message : String(error))
      return
    }
    ;(document.activeElement as HTMLElement | null)?.blur()
    refresh()
  }

  panel.addEventListener('click', (e) => {
    const name = (e.target as HTMLElement).closest<HTMLElement>('[data-do]')?.dataset.do
    if (name) run(actions[name])
  })
  seedInput.addEventListener('keydown', (e) => e.key === 'Enter' && run(actions['load-seed']))
  replayInput.addEventListener('keydown', (e) => e.key === 'Enter' && run(actions.watch))
  opener.addEventListener('click', () => toggle(panel.hidden !== false))

  function toggle(open: boolean) {
    panel.hidden = !open
    opener.setAttribute('aria-expanded', String(open))
    say('')
    if (open) refresh()
  }

  // ---------- Live readout ----------

  let frames = 0
  let slowest = 0
  let last = performance.now()
  let since = last
  let speedText = ''

  function refresh() {
    const s = state()
    const r = replay()
    if (document.activeElement !== seedInput) seedInput.value = String(s.seed)
    if (document.activeElement !== replayInput) replayInput.value = encodeReplay(r)
    levelButtons.forEach((b, i) => b.setAttribute('aria-pressed', String(i + 1 === s.level)))
    speedButtons.forEach(({ b, speed }) => b.setAttribute('aria-pressed', String(speed === view.speed)))
    // Replays the game so far from nothing and compares: this must always say yes.
    const same = hashState(runReplay(r)) === hashState(s)
    $('debug-info').textContent = [
      `Moves made   ${r.moves.length}, ${s.movesLeft} left (${s.status})`,
      `Counts       ${counts() ? 'yes' : 'no, progress is left alone'}`,
      `State hash   ${hashState(s)}`,
      `Replay match ${same ? 'yes' : 'NO'}`,
      `Speed        ${speedText || '…'}`,
      `Draw calls   ${view.drawCalls}`,
    ].join('\n')
  }

  function measure(now: number) {
    frames++
    slowest = Math.max(slowest, now - last)
    last = now
    if (now - since > 500) {
      speedText = `${Math.round((frames * 1000) / (now - since))} fps, slowest frame ${Math.round(slowest)} ms`
      frames = slowest = 0
      since = now
      if (!panel.hidden) refresh()
    }
    requestAnimationFrame(measure)
  }
  requestAnimationFrame(measure)
}
