import { TILE_COLORS } from './animals'
import { drawMap, starRow } from './map'
import { makeIceBlock, makeTile, renderIcons } from './meshes'
import { furthest, load, starsFor, store, type Save } from './progress'
import {
  LEVEL_COUNT, applyMove, createGame, decodeReplay, encodeReplay, hashState, runReplay,
  type Goal, type Replay, type State,
} from './rules'
import { BoardView } from './view'

const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T
const canvas = $<HTMLCanvasElement>('game')
const overlay = $('overlay')
const map = $('map')
const view = new BoardView(canvas, () => $('hud').offsetHeight)

const animalNames = ['Red pandas', 'Cats', 'Frogs', 'Penguins', 'Bunnies']
const [crateIcon, iceIcon, ...animalIcons] = renderIcons([
  makeTile({ type: 'crate', color: 0 }).mesh,
  makeIceBlock(),
  ...TILE_COLORS.map((_, color) => makeTile({ type: 'animal', color }).mesh),
])

function goalPicture(target: Goal['target']): { src: string; alt: string } {
  if (target === 'crate') return { src: crateIcon, alt: 'Crates' }
  if (target === 'ice') return { src: iceIcon, alt: 'Ice' }
  return { src: animalIcons[target], alt: animalNames[target] }
}

let state: State
let moves: number[] = []
let busy = false
let watching = false
let save = load()
let counts = false // whether this board is saved and can earn stars
let run = 0 // goes up on every new board, so an abandoned animation can't touch the next one

const newSeed = () => crypto.getRandomValues(new Uint32Array(1))[0]
const currentReplay = (): Replay => ({ level: state.level, seed: state.seed, moves })

function remember(changes: Partial<Save>) {
  save = { ...save, ...changes }
  store(save)
}

function open(level: number, seed: number) {
  run++
  state = createGame(level, seed)
  moves = []
  busy = false
  overlay.hidden = true
  map.hidden = true
  view.asleep = false
  drawHud()
  view.reset(state)
}

/** Starts a level. A chosen seed or a locked level is only for trying things out, so it leaves the progress alone. */
function play(level: number, seed?: number) {
  open(level, seed ?? newSeed())
  watching = false
  counts = seed === undefined && level <= furthest(save)
}

/** Rebuilds a game from its moves at once, to play on from there. */
function resume(replay: Replay, counting = false) {
  const rebuilt = runReplay(replay) // throws on a broken code before anything changes
  play(replay.level, replay.seed)
  counts = counting
  state = rebuilt
  moves = [...replay.moves]
  drawHud()
  view.reset(state)
  if (state.status !== 'playing') showEnd()
}

async function tap(index: number) {
  const steps = applyMove(state, index)
  if (!steps) return view.refuse(state, index)
  moves.push(index)
  busy = true
  if (counts) record() // before the animation, in case the game is closed during it
  drawHud()
  const mine = run
  await view.play(steps, state)
  if (mine !== run) return
  busy = false
  if (state.status !== 'playing' && !watching) showEnd()
}

function record() {
  const stars = [...save.stars]
  if (state.status === 'won') stars[state.level - 1] = Math.max(stars[state.level - 1], starsFor(state.movesLeft, moves.length))
  remember({ stars, board: state.status === 'playing' ? encodeReplay(currentReplay()) : null })
}

async function watch(replay: Replay) {
  runReplay(replay) // throws on a broken code before anything is shown
  open(replay.level, replay.seed)
  watching = true
  counts = false
  drawHud()
  const mine = run
  for (const move of replay.moves) {
    await view.wait(0.35)
    if (mine !== run) return
    await tap(move)
    if (mine !== run) return
  }
  watching = false
  showEnd()
}

// ---------- Page ----------

function drawHud() {
  $('level').textContent = watching ? 'Replay' : `Level ${state.level}`
  $('moves').textContent = String(state.movesLeft)
  $('goals').replaceChildren(
    ...state.goals.map((g) => {
      const item = document.createElement('div')
      const img = document.createElement('img')
      Object.assign(img, goalPicture(g.target))
      const count = document.createElement('b')
      count.textContent = g.left ? String(g.left) : '✓'
      item.append(img, count)
      return item
    }),
  )
}

type Choice = { text: string; quiet?: boolean; do: (button: HTMLButtonElement) => unknown }

function showOverlay(title: string, text: string, stars: number, choices: Choice[]) {
  $('overlay-title').textContent = title
  $('overlay-text').textContent = text
  $('overlay-stars').innerHTML = stars ? starRow(stars) : ''
  $('overlay-buttons').replaceChildren(
    ...choices.map((choice) => {
      const button = document.createElement('button')
      button.textContent = choice.text
      if (choice.quiet) button.className = 'quiet'
      button.onclick = () => choice.do(button)
      return button
    }),
  )
  overlay.hidden = false
}

const toMap: Choice = { text: 'Level map', quiet: true, do: showMap }

function showPause() {
  const { level } = state
  showOverlay(watching ? 'Replay' : 'Paused', `Level ${level}`, 0, [
    { text: watching ? 'Keep watching' : 'Keep playing', do: () => (overlay.hidden = true) },
    {
      text: watching ? 'Play this level' : 'Start over',
      quiet: true,
      do: () => {
        if (counts) remember({ board: null })
        play(level)
      },
    },
    toMap,
  ])
}

function showEnd() {
  const won = state.status === 'won'
  const { level, movesLeft } = state
  const finished = currentReplay()
  const code = encodeReplay(finished)
  const main: Choice = !won
    ? { text: 'Try again', do: () => play(level) }
    : level < LEVEL_COUNT
      ? { text: 'Next level', do: () => play(level + 1) }
      : { ...toMap, quiet: false }
  showOverlay(
    won ? 'Level cleared!' : state.status === 'lost' ? 'Out of moves' : 'End of replay',
    won ? `${movesLeft} ${movesLeft === 1 ? 'move' : 'moves'} left over` : 'So close. Give it another go!',
    won ? starsFor(movesLeft, moves.length) : 0,
    [
      main,
      ...(main.do === showMap ? [] : [toMap]),
      { text: 'Watch replay', quiet: true, do: () => watch(finished) },
      {
        text: 'Copy replay code',
        quiet: true,
        do: async (button) => {
          try {
            await navigator.clipboard.writeText(code)
            button.textContent = 'Copied'
          } catch {
            button.textContent = code // no clipboard access: show it instead
          }
        },
      },
    ],
  )
}

// ---------- Level map ----------

/** The board to go on with, or null. One that no longer fits the levels is dropped. */
function savedGame(): { replay: Replay; state: State } | null {
  if (!save.board) return null
  try {
    const replay = decodeReplay(save.board)
    const rebuilt = runReplay(replay)
    if (rebuilt.status === 'playing' && replay.level <= furthest(save)) return { replay, state: rebuilt }
  } catch {
    // made by another version of the game
  }
  remember({ board: null })
  return null
}

function showMap() {
  run++ // whatever was still moving is over
  watching = false
  overlay.hidden = true
  view.asleep = true
  map.hidden = false
  const unfinished = savedGame()
  drawMap(map, save, unfinished?.replay.level ?? null, animalIcons, (level) => {
    if (unfinished?.replay.level === level) resume(unfinished.replay, true)
    else play(level)
  })
}

canvas.addEventListener('pointerdown', (e) => {
  if (!e.isPrimary || busy || watching || state.status !== 'playing') return
  const cell = view.cellAt(e.clientX, e.clientY)
  if (cell !== null) void tap(cell)
})

$('pause').addEventListener('click', showPause)

// ?replay=CODE opens a replay; ?level=2&seed=42 opens an exact board.
const params = new URLSearchParams(location.search)
const code = params.get('replay')
try {
  if (code) void watch(decodeReplay(code)).catch(fallback)
  else if (params.has('level')) play(Number(params.get('level')), params.has('seed') ? Number(params.get('seed')) : undefined)
  else start()
} catch (error) {
  fallback(error)
}

function fallback(error: unknown) {
  console.warn(error)
  start()
}

/** Opens the map, with a board ready behind it. */
function start() {
  play(furthest(save))
  showMap()
}

if (import.meta.env.DEV || params.has('debug')) {
  void import('./debug').then(({ addDebugMenu }) =>
    addDebugMenu({
      view, state: () => state, replay: currentReplay, play, resume, watch,
      counts: () => counts,
      unlockAll: () => {
        remember({ stars: save.stars.map((n) => n || 1) })
        showMap()
      },
      clearProgress: () => {
        remember({ stars: save.stars.map(() => 0), board: null })
        counts = false
        showMap()
      },
    }),
  )
}
if (import.meta.env.DEV) {
  Object.assign(window, {
    blast: { state: () => state, code: () => encodeReplay(currentReplay()), hash: () => hashState(state), busy: () => busy || watching },
  })
}
