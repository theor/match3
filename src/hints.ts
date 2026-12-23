import * as THREE from 'three'
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js'
import type { Face } from './animals'
import { boosterFor, groupAt, type State } from './rules'

// Marks each group big enough to make a booster: the faces give way to blank tiles
// with the booster engraved in them, and an outline runs around the group.

type Icon = 'rocket' | 'bomb' | 'disco'

const FADE_MS = 180
const GLOW_LOW = new THREE.Color(0xffe27a)
const GLOW_HIGH = new THREE.Color(0xffffff)
const calm = window.matchMedia('(prefers-reduced-motion: reduce)')

const edgeMaterial = new THREE.MeshBasicMaterial({ color: 0x2b1a52 })
const glowMaterial = new THREE.MeshBasicMaterial({ color: GLOW_LOW })
const plate = new THREE.PlaneGeometry(0.84, 0.84)
const engravings = new Map<Icon, THREE.MeshBasicMaterial>()

export class Hints {
  readonly group = new THREE.Group()
  private engraved: { mesh: THREE.Mesh; face: Face; plate: THREE.Mesh }[] = []
  private shownAt = 0

  /** `find` looks up an animal's tile by its id. */
  show(s: State, find: (id: number) => { mesh: THREE.Mesh; face?: Face }) {
    this.clear()
    this.shownAt = performance.now()
    const seen = new Set<number>()
    s.cells.forEach((tile, i) => {
      if (tile?.type !== 'animal' || seen.has(i)) return
      const cells = groupAt(s, i)
      cells.forEach((c) => seen.add(c))
      const icon = boosterFor(cells.length)
      if (!icon) return
      for (const c of cells) {
        const { mesh, face } = find(s.cells[c]!.id)
        if (!face) continue
        const mark = new THREE.Mesh(plate, engraving(icon))
        mark.position.z = 0.25 // just above the front of the tile
        this.engraved.push({ mesh, face, plate: mark })
        face.root.visible = false
        mesh.add(mark)
      }
      const spots = cells.map((c) => ({ x: c % s.width, y: Math.floor(c / s.width) }))
      this.group.add(outline(spots, 0.16, 0.7, edgeMaterial), outline(spots, 0.085, 0.72, glowMaterial))
    })
  }

  /** Gives every tile its face back. */
  clear() {
    for (const { mesh, face, plate } of this.engraved) {
      face.root.visible = true
      mesh.remove(plate)
    }
    this.engraved = []
    for (const child of this.group.children) (child as THREE.Mesh).geometry.dispose()
    this.group.clear()
  }

  /** A slow, soft pulse on the outline. */
  animate(now: number) {
    const k = calm.matches ? 0.5 : 0.5 + 0.5 * Math.sin(now / 420)
    glowMaterial.color.lerpColors(GLOW_LOW, GLOW_HIGH, k)
    const shown = Math.min(1, Math.max(0, now - this.shownAt) / FADE_MS)
    for (const material of engravings.values()) material.opacity = shown
  }
}

type Spot = { x: number; y: number }
/** A bar on every side that borders another group, with round joints at the corners. */
function outline(spots: Spot[], thickness: number, z: number, material: THREE.Material) {
  const inside = new Set(spots.map((p) => `${p.x},${p.y}`))
  const parts: THREE.BufferGeometry[] = []
  const joints = new Map<string, Spot>()
  for (const { x, y } of spots) {
    for (const [dx, dy] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
      if (inside.has(`${x + dx},${y + dy}`)) continue
      const mx = x + dx / 2
      const my = y + dy / 2
      parts.push(new THREE.PlaneGeometry(dx ? thickness : 1, dx ? 1 : thickness).translate(mx, my, z))
      for (const side of [-0.5, 0.5]) {
        const joint = { x: mx + (dx ? 0 : side), y: my + (dx ? side : 0) }
        joints.set(`${joint.x},${joint.y}`, joint)
      }
    }
  }
  for (const { x, y } of joints.values()) parts.push(new THREE.CircleGeometry(thickness / 2, 12).translate(x, y, z))
  const merged = mergeGeometries(parts)
  parts.forEach((p) => p.dispose())
  return new THREE.Mesh(merged, material)
}

// ---------- Engraving ----------
// Only black and white with transparency, so one texture works on every tile colour:
// a darker floor, a shadow under the top edge and a light lip along the bottom edge.

const SIZE = 256

function layer(draw: (ctx: CanvasRenderingContext2D) => void) {
  const canvas = document.createElement('canvas')
  canvas.width = canvas.height = SIZE
  draw(canvas.getContext('2d')!)
  return canvas
}

/** A shape in one flat colour, with `cut` (moved down by `dy`) taken out of it. */
const tinted = (shape: HTMLCanvasElement, color: string, shift = 0, cut?: HTMLCanvasElement, dy = 0) =>
  layer((ctx) => {
    ctx.drawImage(shape, 0, shift)
    ctx.globalCompositeOperation = 'source-in'
    ctx.fillStyle = color
    ctx.fillRect(0, 0, SIZE, SIZE)
    if (!cut) return
    ctx.globalCompositeOperation = 'destination-out'
    ctx.drawImage(cut, 0, dy)
  })

function engraving(icon: Icon) {
  let material = engravings.get(icon)
  if (!material) {
    const shape = layer((ctx) => {
      ctx.scale(SIZE / 100, SIZE / 100) // draw on a 100 x 100 grid
      ctx.lineJoin = ctx.lineCap = 'round'
      shapes[icon](ctx)
    })
    const canvas = layer((ctx) => {
      ctx.drawImage(tinted(shape, 'rgba(255,255,255,0.75)', 8, shape), 0, 0)
      ctx.drawImage(tinted(shape, 'rgba(20,8,45,0.42)'), 0, 0)
      ctx.drawImage(tinted(shape, 'rgba(20,8,45,0.5)', 0, shape, 10), 0, 0)
    })
    const map = new THREE.CanvasTexture(canvas)
    map.colorSpace = THREE.SRGBColorSpace
    material = new THREE.MeshBasicMaterial({ map, transparent: true, depthWrite: false })
    engravings.set(icon, material)
  }
  return material
}

function circle(x: number, y: number, r: number) {
  const path = new Path2D()
  path.arc(x, y, r, 0, Math.PI * 2)
  return path
}

/** Everything drawn inside `draw` is left standing at tile height. */
function leave(ctx: CanvasRenderingContext2D, draw: () => void) {
  ctx.globalCompositeOperation = 'destination-out'
  draw()
  ctx.globalCompositeOperation = 'source-over'
}

const shapes: Record<Icon, (ctx: CanvasRenderingContext2D) => void> = {
  rocket(ctx) {
    ctx.translate(47, 53)
    ctx.rotate(Math.PI / 4)
    const body = new Path2D('M0 -48 C20 -32 22 -4 14 26 L-14 26 C-22 -4 -20 -32 0 -48 Z')
    ctx.fill(new Path2D('M-12 0 L-33 21 L-33 34 L-10 26 Z M12 0 L33 21 L33 34 L10 26 Z'))
    leave(ctx, () => {
      ctx.lineWidth = 9
      ctx.stroke(body)
    })
    ctx.fill(body)
    ctx.fill(new Path2D('M-10 33 L10 33 L0 49 Z'))
    leave(ctx, () => ctx.fill(circle(0, -12, 8.5)))
  },
  bomb(ctx) {
    ctx.lineWidth = 9
    ctx.stroke(new Path2D('M62 31 Q68 16 80 20'))
    ctx.fill(circle(84, 21, 8))
    ctx.fill(circle(44, 58, 34))
    leave(ctx, () => {
      ctx.lineWidth = 7
      ctx.stroke(new Path2D('M24 58 A20 20 0 0 1 43 38'))
    })
  },
  disco(ctx) {
    // Curved mirror tiles: alternate bands and ellipses, combined with the even-odd rule.
    const ball = circle(44, 58, 36)
    const facets = new Path2D()
    for (const y of [22, 50, 78]) facets.rect(0, y - 4, 100, 14)
    facets.ellipse(44, 58, 26, 36, 0, 0, Math.PI * 2)
    facets.closePath()
    facets.moveTo(53, 58)
    facets.ellipse(44, 58, 9, 36, 0, 0, Math.PI * 2)
    ctx.save()
    ctx.clip(ball)
    ctx.fill(facets, 'evenodd')
    ctx.restore()
    ctx.lineWidth = 5
    ctx.stroke(ball)
    // Sparkle
    leave(ctx, () => ctx.fill(circle(80, 22, 21)))
    ctx.fill(new Path2D('M80 2 Q82 20 98 22 Q82 24 80 42 Q78 24 62 22 Q78 20 80 2 Z'))
  },
}
