import { LEVELS } from './levels'
import { TILE_COLORS } from './animals'
import { makeIceBlock, makeTile, renderIcons } from './meshes'
import {
  applyMove, createGame, decodeReplay, encodeReplay, hashState, runReplay,
  type Goal, type Replay, type State,
} from './rules'
import { BoardView } from './view'

const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T
const canvas = $<HTMLCanvasElement>('game')
const overlay = $('overlay')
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
let run = 0 // goes up on every new board, so an abandoned animation can't touch the next one

const newSeed = () => crypto.getRandomValues(new Uint32Array(1))[0]
const currentReplay = (): Replay => ({ level: state.level, seed: state.seed, moves })

function open(level: number, seed: number) {
  run++
  state = createGame(level, seed)
  moves = []
  busy = false
  overlay.hidden = true
  drawHud()
  view.reset(state)
}

function play(level: number, seed = newSeed()) {
  watching = false
  open(level, seed)
}

/** Rebuilds a game from its moves at once, to play on from there. */
function resume(replay: Replay) {
  const rebuilt = runReplay(replay) // throws on a broken code before anything changes
  play(replay.level, replay.seed)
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
  drawHud()
  const mine = run
  await view.play(steps, state)
  if (mine !== run) return
  busy = false
  if (state.status !== 'playing' && !watching) showEnd()
}

async function watch(replay: Replay) {
  runReplay(replay) // throws on a broken code before anything is shown
  watching = true
  open(replay.level, replay.seed)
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

function showEnd() {
  const won = state.status === 'won'
  const lastLevel = state.level === LEVELS.length
  const { level } = state
  $('overlay-title').textContent = won ? 'Level cleared!' : state.status === 'lost' ? 'Out of moves' : 'End of replay'
  $('overlay-text').textContent = won ? `${state.movesLeft} moves left over` : 'So close. Give it another go!'
  const main = $<HTMLButtonElement>('overlay-main')
  main.textContent = !won ? 'Try again' : lastLevel ? 'Back to level 1' : 'Next level'
  main.onclick = () => play(!won ? level : lastLevel ? 1 : level + 1)
  $('overlay-watch').onclick = () => void watch(currentReplay())
  const copy = $<HTMLButtonElement>('overlay-copy')
  const code = encodeReplay(currentReplay())
  copy.textContent = 'Copy replay code'
  copy.onclick = async () => {
    try {
      await navigator.clipboard.writeText(code)
      copy.textContent = 'Copied'
    } catch {
      copy.textContent = code // no clipboard access: show it instead
    }
  }
  overlay.hidden = false
}

canvas.addEventListener('pointerdown', (e) => {
  if (!e.isPrimary || busy || watching || state.status !== 'playing') return
  const cell = view.cellAt(e.clientX, e.clientY)
  if (cell !== null) void tap(cell)
})

$('restart').addEventListener('click', () => play(state.level))

// ?replay=CODE opens a replay; ?level=2&seed=42 opens an exact board.
const params = new URLSearchParams(location.search)
const code = params.get('replay')
try {
  if (code) void watch(decodeReplay(code)).catch(fallback)
  else play(Number(params.get('level') ?? 1), params.has('seed') ? Number(params.get('seed')) : undefined)
} catch (error) {
  fallback(error)
}

function fallback(error: unknown) {
  console.warn(error)
  play(1)
}

if (import.meta.env.DEV || params.has('debug')) {
  void import('./debug').then(({ addDebugMenu }) =>
    addDebugMenu({ view, state: () => state, replay: currentReplay, play, resume, watch }),
  )
}
if (import.meta.env.DEV) {
  Object.assign(window, {
    blast: { state: () => state, code: () => encodeReplay(currentReplay()), hash: () => hashState(state), busy: () => busy || watching },
  })
}
