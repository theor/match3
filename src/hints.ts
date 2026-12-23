import * as THREE from 'three'
import type { Face } from './animals'
import { boosterFor, clearedFrom, groupAt, type State } from './rules'

// Marks each group big enough to make a booster: every animal in it holds the booster,
// low and to one side, because eyes and ears are what tell the animals apart.
// The whole group bounces together, which shows where it begins and ends.

type Icon = 'rocket' | 'bomb' | 'disco'

const FACE_SIZE = 0.93
const FACE_X = -0.03
const FACE_Y = 0.03
const PROP_SIZE = 0.48
const PROP_X = 0.27
const PROP_Y = -0.27
const APPEAR_MS = 260
const BOUNCE_MS = 1100
const calm = window.matchMedia('(prefers-reduced-motion: reduce)')

const plane = new THREE.PlaneGeometry(PROP_SIZE, PROP_SIZE)
const propMaterials = new Map<Icon, THREE.MeshBasicMaterial>()

export class Hints {
  private held: { mesh: THREE.Mesh; face: Face; prop: THREE.Mesh; beat: number }[] = []
  private shownAt = 0

  /** `find` looks up an animal's tile by its id. */
  show(s: State, find: (id: number) => { mesh: THREE.Mesh; face?: Face }) {
    this.clear()
    this.shownAt = performance.now()
    const seen = new Set<number>()
    let groups = 0
    s.cells.forEach((tile, i) => {
      if (tile?.type !== 'animal' || seen.has(i)) return
      const cells = groupAt(s, i)
      cells.forEach((c) => seen.add(c))
      const cleared = clearedFrom(s, cells)
      const icon = boosterFor(cleared.length)
      if (!icon) return
      const beat = groups++ * 0.37 // groups side by side bounce at different moments
      for (const c of cleared) {
        const { mesh, face } = find(s.cells[c]!.id)
        if (!face) continue
        const prop = new THREE.Mesh(plane, propMaterial(icon))
        prop.position.set(PROP_X, PROP_Y, 0.7)
        mesh.add(prop)
        this.held.push({ mesh, face, prop, beat })
      }
    })
    this.animate(this.shownAt)
  }

  /** Takes the boosters away and puts every face back in place. */
  clear() {
    for (const { mesh, face, prop } of this.held) {
      mesh.remove(prop)
      face.root.position.set(0, 0, 0)
      face.root.scale.setScalar(1)
    }
    this.held = []
  }

  animate(now: number) {
    const k = Math.min(1, Math.max(0, now - this.shownAt) / APPEAR_MS)
    const pop = 1 + 2.7 * (k - 1) ** 3 + 1.7 * (k - 1) ** 2
    for (const { face, prop, beat } of this.held) {
      const phase = (now / BOUNCE_MS + beat) % 1
      // Two quick hops, then a rest.
      const hop = calm.matches || phase > 0.6 ? 0 : Math.abs(Math.sin((phase / 0.3) * Math.PI)) * (phase < 0.3 ? 1 : 0.5)
      face.root.scale.setScalar(1 + (FACE_SIZE - 1) * k)
      face.root.position.set(FACE_X * k, FACE_Y * k + hop * 0.03, 0)
      prop.scale.setScalar(Math.max(0.01, pop) * (1 + hop * 0.06))
      prop.position.y = PROP_Y + hop * 0.07
      prop.rotation.z = calm.matches ? 0 : Math.sin(phase * Math.PI * 2) * 0.09
    }
  }
}

// ---------- Boosters: full-colour stickers with a white border and a dark edge ----------

/** A filled shape, or a line if it has a `line` width. */
type Part = { path: Path2D; color: string; line?: number }

const DARK = '#2b1a52'

function propMaterial(icon: Icon) {
  let material = propMaterials.get(icon)
  if (!material) {
    const canvas = document.createElement('canvas')
    canvas.width = canvas.height = 256
    const ctx = canvas.getContext('2d')!
    ctx.scale(2.56, 2.56) // draw on a 100 x 100 grid
    ctx.lineJoin = ctx.lineCap = 'round'
    const { turn = 0, parts, details } = drawings[icon]
    ctx.translate(50, 50)
    ctx.rotate(turn)
    ctx.translate(-50, -50)
    for (const [border, color] of [[20, DARK], [12, '#fff']] as const) {
      ctx.strokeStyle = color
      for (const { path, line = 0 } of parts) {
        ctx.lineWidth = line + border
        ctx.stroke(path)
      }
    }
    for (const { path, color, line } of parts) {
      ctx.fillStyle = ctx.strokeStyle = color
      ctx.lineWidth = line ?? 0
      if (line) ctx.stroke(path)
      else ctx.fill(path)
    }
    details(ctx)
    const map = new THREE.CanvasTexture(canvas)
    map.colorSpace = THREE.SRGBColorSpace
    material = new THREE.MeshBasicMaterial({ map, transparent: true, depthWrite: false })
    propMaterials.set(icon, material)
  }
  return material
}

function circle(x: number, y: number, r: number) {
  const path = new Path2D()
  path.arc(x, y, r, 0, Math.PI * 2)
  return path
}

const rocketBody = new Path2D('M50 12 C66 24 68 48 62 70 L38 70 C32 48 34 24 50 12 Z')
const ball = circle(48, 52, 34)

const drawings: Record<Icon, { turn?: number; parts: Part[]; details: (ctx: CanvasRenderingContext2D) => void }> = {
  rocket: {
    turn: 0.35,
    parts: [
      { path: new Path2D('M41 72 L59 72 L50 89 Z'), color: '#ffa51f' },
      { path: new Path2D('M38 48 L21 66 L21 78 L39 70 Z M62 48 L79 66 L79 78 L61 70 Z'), color: '#ff3b4e' },
      { path: rocketBody, color: '#eef2ff' },
    ],
    details(ctx) {
      ctx.save()
      ctx.clip(rocketBody)
      ctx.fillStyle = '#ff3b4e'
      ctx.fillRect(0, 0, 100, 32)
      ctx.restore()
      ctx.fillStyle = DARK
      ctx.fill(circle(50, 47, 9))
      ctx.fillStyle = '#4cc3ff'
      ctx.fill(circle(50, 47, 6))
    },
  },
  bomb: {
    parts: [
      { path: new Path2D('M62 34 Q66 20 78 22'), color: '#b98a5a', line: 7 },
      { path: circle(44, 58, 30), color: '#3b3356' },
      { path: circle(80, 22, 9), color: '#ff8a1f' },
    ],
    details(ctx) {
      ctx.fillStyle = '#ffe45c'
      ctx.fill(circle(80, 22, 5))
      ctx.strokeStyle = '#fff'
      ctx.lineWidth = 6
      ctx.stroke(new Path2D('M26 56 A19 19 0 0 1 40 40'))
    },
  },
  disco: {
    parts: [{ path: ball, color: '#ffffff' }],
    details(ctx) {
      // Curved mirror tiles, each in its own bright colour.
      const tints = ['#ff2f9e', '#ffc800', '#12b5ff', '#8a45ff', '#2fd673']
      const across = [-34, -13, 13, 34]
      ctx.save()
      ctx.clip(ball)
      for (let row = 0; row < 4; row++) {
        const y0 = 18 + row * 17
        for (let col = 0; col < 3; col++) {
          const at = (x: number, y: number) => 48 + x * Math.sqrt(Math.max(0, 1 - ((y - 52) / 34) ** 2))
          const y1 = y0 + 17
          const tile = new Path2D()
          tile.moveTo(at(across[col], y0), y0)
          tile.lineTo(at(across[col + 1], y0), y0)
          tile.lineTo(at(across[col + 1], y1), y1)
          tile.lineTo(at(across[col], y1), y1)
          tile.closePath()
          ctx.fillStyle = tints[(row * 2 + col) % 5]
          ctx.fill(tile)
          ctx.strokeStyle = '#fff'
          ctx.lineWidth = 1.5
          ctx.stroke(tile)
        }
      }
      ctx.restore()
      ctx.fillStyle = '#fff'
      ctx.fill(new Path2D('M36 26 Q37 37 48 38 Q37 39 36 50 Q35 39 24 38 Q35 37 36 26 Z'))
    },
  },
}
