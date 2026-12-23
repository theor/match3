import * as THREE from 'three'
import { addLights, colorOf, makeTile, material, restyle } from './meshes'
import { boosterFor, groupAt, type Blast, type State, type Step, type Tile } from './rules'

// Draws a State and animates Steps. It never decides anything about the game,
// so frame rate and cosmetic randomness here can't affect a replay.

const TICK = 0.04
const MARGIN = 0.3

type Tween = { t: number; duration: number; update: (k: number) => void; done: () => void }
type View = { mesh: THREE.Mesh; tile: Tile; badge?: THREE.Mesh }

const easeOutBack = (k: number) => 1 + 2.7 * (k - 1) ** 3 + 1.7 * (k - 1) ** 2

export class BoardView {
  private renderer: THREE.WebGLRenderer
  private scene = new THREE.Scene()
  private camera = new THREE.OrthographicCamera()
  private group = new THREE.Group()
  private tiles = new Map<number, View>()
  private tweens: Tween[] = []
  private clip = new THREE.Plane(new THREE.Vector3(0, -1, 0), 0)
  private chip = new THREE.SphereGeometry(0.09, 8, 6)
  private last = performance.now()
  private width = 8
  private height = 9

  constructor(private canvas: HTMLCanvasElement, private topInset: () => number) {
    this.renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: true })
    this.renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2))
    // New tiles drop in from behind the board's top edge.
    this.renderer.localClippingEnabled = true
    material.clippingPlanes = [this.clip]
    addLights(this.scene)
    this.scene.add(this.group)
    this.camera.position.z = 20
    new ResizeObserver(() => this.layout()).observe(canvas)
    requestAnimationFrame(this.frame)
  }

  /** Shows a state at once, dropping any animation still running. */
  reset(s: State) {
    this.tweens = []
    this.tiles.clear()
    this.group.clear()
    this.width = s.width
    this.height = s.height

    const back = new THREE.Mesh(
      new THREE.ShapeGeometry(roundedRect(s.width + 0.3, s.height + 0.3, 0.3)),
      new THREE.MeshBasicMaterial({ color: 0x4b3a78 }),
    )
    back.position.set((s.width - 1) / 2, (s.height - 1) / 2, -1)
    this.group.add(back)

    s.cells.forEach((tile, i) => tile && this.add(tile, i % s.width, Math.floor(i / s.width)))
    this.layout()
    this.showHints(s)
  }

  cellAt(clientX: number, clientY: number): number | null {
    const rect = this.canvas.getBoundingClientRect()
    const v = new THREE.Vector3(((clientX - rect.left) / rect.width) * 2 - 1, 1 - ((clientY - rect.top) / rect.height) * 2, 0)
    v.unproject(this.camera)
    const x = Math.round(v.x - this.group.position.x)
    const y = Math.round(v.y - this.group.position.y)
    return x >= 0 && y >= 0 && x < this.width && y < this.height ? y * this.width + x : null
  }

  /** A little shake for a tap that does nothing. */
  refuse(s: State, index: number) {
    const mesh = this.tiles.get(s.cells[index]?.id ?? -1)?.mesh
    if (mesh) void this.tween(0.25, (k) => (mesh.rotation.z = Math.sin(k * Math.PI * 4) * 0.12 * (1 - k)))
  }

  wait = (seconds: number) => this.tween(seconds, () => {})

  async play(steps: Step[], s: State) {
    this.clearHints()
    for (const step of steps) {
      if (step.type === 'clear') await this.playClear(step)
      else if (step.type === 'transform') await this.playTransform(step)
      else if (step.type === 'fall') await this.playFall(step)
      else await this.playShuffle(step)
    }
    this.showHints(s)
  }

  // ---------- Steps ----------

  private async playClear({ tiles, blasts, created }: Extract<Step, { type: 'clear' }>) {
    const waits: Promise<void>[] = blasts.map((b) => this.playBlast(b))
    for (const { id, tick } of tiles) {
      const view = this.tiles.get(id)
      if (!view) continue
      this.tiles.delete(id)
      const { mesh, tile } = view
      if (created && tile.type === 'animal') {
        // A big group rushes together to become the booster.
        const { x, y } = mesh.position
        const to = this.spot(created.index)
        waits.push(
          this.tween(0.18, (k) => mesh.position.set(x + (to.x - x) * k * k, y + (to.y - y) * k * k, 0.1)).then(() => {
            this.group.remove(mesh)
          }),
        )
      } else {
        waits.push(
          this.tween(0.1, (k) => mesh.scale.setScalar(1 + k * 0.25), tick * TICK).then(() => {
            this.group.remove(mesh)
            this.burst(mesh.position, colorOf(tile))
          }),
        )
      }
    }
    await Promise.all(waits)
    if (created) {
      const { x, y } = this.spot(created.index)
      const { mesh } = this.add(created.tile, x, y)
      await this.tween(0.2, (k) => mesh.scale.setScalar(Math.max(0.01, easeOutBack(k))))
    }
  }

  private async playTransform({ tiles }: Extract<Step, { type: 'transform' }>) {
    await Promise.all(
      tiles.map(({ tile }, i) => {
        const view = this.tiles.get(tile.id)!
        return this.tween(0, () => {}, i * TICK).then(() => {
          view.tile = tile
          restyle(view.mesh, tile)
          return this.tween(0.2, (k) => view.mesh.scale.setScalar(0.5 + 0.5 * easeOutBack(k)))
        })
      }),
    )
  }

  private async playFall({ moves, spawns }: Extract<Step, { type: 'fall' }>) {
    const drops = moves.map(({ id, index }) => ({ mesh: this.tiles.get(id)!.mesh, index }))
    for (const { tile, index, fromY } of spawns) drops.push({ mesh: this.add(tile, index % this.width, fromY).mesh, index })
    await Promise.all(
      drops.map(async ({ mesh, index }) => {
        const from = mesh.position.y
        const to = this.spot(index).y
        await this.tween(0.13 * Math.sqrt(from - to), (k) => (mesh.position.y = from + (to - from) * k * k))
        // The landing squash plays on after the move is over, so it never holds up the next tap.
        void this.tween(0.16, (k) => {
          const squash = Math.sin(k * Math.PI) * 0.12
          mesh.scale.set(1 + squash, 1 - squash, 1)
        })
      }),
    )
  }

  private async playShuffle({ tiles }: Extract<Step, { type: 'shuffle' }>) {
    await Promise.all(
      tiles.map(({ id, index }) => {
        const { mesh } = this.tiles.get(id)!
        const from = mesh.position.clone()
        const to = this.spot(index)
        return this.tween(0.45, (k) => {
          const e = k * k * (3 - 2 * k)
          mesh.position.set(from.x + (to.x - from.x) * e, from.y + (to.y - from.y) * e, 0)
        })
      }),
    )
  }

  // ---------- Effects ----------

  private playBlast({ type, index, tick }: Blast): Promise<void> {
    const { x, y } = this.spot(index)
    const glow = new THREE.MeshBasicMaterial({ color: 0xfff2b0, transparent: true, opacity: 0.9, clippingPlanes: [this.clip] })
    if (type === 'rocketH' || type === 'rocketV') {
      const across = type === 'rocketH'
      const reach = across ? this.width : this.height
      const streaks = [-1, 1].map((dir) => {
        const m = new THREE.Mesh(this.chip, glow)
        m.scale.set(across ? 9 : 2.5, across ? 2.5 : 9, 1)
        m.position.set(x, y, 2)
        m.visible = false
        this.group.add(m)
        return { m, dir }
      })
      return this.tween(reach * TICK, (k) => {
        for (const { m, dir } of streaks) {
          m.visible = true
          if (across) m.position.x = x + dir * k * reach
          else m.position.y = y + dir * k * reach
        }
        glow.opacity = 0.9 * (1 - k * k)
      }, tick * TICK).then(() => {
        streaks.forEach(({ m }) => this.group.remove(m))
        glow.dispose()
      })
    }
    const ring = new THREE.Mesh(new THREE.RingGeometry(0.75, 1, 40), glow)
    ring.position.set(x, y, 2)
    ring.visible = false
    this.group.add(ring)
    const size = type === 'disco' ? 6 : 2.2
    return this.tween(type === 'disco' ? 0.4 : 0.25, (k) => {
      ring.visible = true
      ring.scale.setScalar(0.2 + k * size)
      glow.opacity = 0.9 * (1 - k)
    }, tick * TICK).then(() => {
      this.group.remove(ring)
      ring.geometry.dispose()
      glow.dispose()
    })
  }

  private burst(at: THREE.Vector3, color: number) {
    const mat = new THREE.MeshBasicMaterial({ color })
    const chips = Array.from({ length: 5 }, (_, i) => {
      const mesh = new THREE.Mesh(this.chip, mat)
      mesh.position.set(at.x, at.y, 1.5)
      this.group.add(mesh)
      const angle = ((i + Math.random()) / 5) * Math.PI * 2
      return { mesh, dx: Math.cos(angle), dy: Math.sin(angle) }
    })
    void this.tween(0.4, (k) => {
      for (const { mesh, dx, dy } of chips) {
        mesh.position.set(at.x + dx * k * 1.1, at.y + dy * k * 1.1 - k * k * 0.9, 1.5)
        mesh.scale.setScalar(Math.max(0.01, 1 - k))
      }
    }).then(() => {
      chips.forEach(({ mesh }) => this.group.remove(mesh))
      mat.dispose()
    })
  }

  // ---------- Hints: a small booster on groups big enough to make one ----------

  private showHints(s: State) {
    const seen = new Set<number>()
    s.cells.forEach((tile, i) => {
      if (tile?.type !== 'animal' || seen.has(i)) return
      const group = groupAt(s, i)
      group.forEach((g) => seen.add(g))
      const booster = boosterFor(group.length)
      if (!booster) return
      for (const g of group) {
        const view = this.tiles.get(s.cells[g]!.id)!
        const badge = makeTile({ type: booster === 'rocket' ? 'rocketV' : booster, color: tile.color })
        badge.scale.setScalar(0.34)
        badge.position.set(0.31, -0.3, 0.6)
        view.mesh.add(badge)
        view.badge = badge
      }
    })
  }

  private clearHints() {
    for (const view of this.tiles.values()) {
      if (view.badge) view.mesh.remove(view.badge)
      view.badge = undefined
    }
  }

  // ---------- Plumbing ----------

  private spot = (index: number) => ({ x: index % this.width, y: Math.floor(index / this.width) })

  private add(tile: Tile, x: number, y: number): View {
    const mesh = makeTile(tile)
    mesh.position.set(x, y, 0)
    this.group.add(mesh)
    const view = { mesh, tile: { ...tile } }
    this.tiles.set(tile.id, view)
    return view
  }

  private tween(duration: number, update: (k: number) => void, delay = 0): Promise<void> {
    return new Promise((done) => this.tweens.push({ t: -delay, duration, update, done }))
  }

  private layout() {
    const w = this.canvas.clientWidth
    const h = this.canvas.clientHeight
    if (!w || !h) return
    const inset = this.topInset()
    const unit = Math.min(w / (this.width + MARGIN * 2), (h - inset) / (this.height + MARGIN * 2))
    this.renderer.setSize(w, h, false)
    this.camera.left = -w / unit / 2
    this.camera.right = w / unit / 2
    this.camera.top = h / unit / 2
    this.camera.bottom = -h / unit / 2
    this.camera.updateProjectionMatrix()
    this.group.position.set(-(this.width - 1) / 2, -(this.height - 1) / 2 - inset / unit / 2, 0)
    this.clip.constant = this.group.position.y + this.height - 0.4
  }

  private frame = (now: number) => {
    const dt = Math.min((now - this.last) / 1000, 0.05) // no jump after the app was in the background
    this.last = now
    const running = this.tweens
    this.tweens = []
    const alive = running.filter((tw) => {
      tw.t += dt
      if (tw.t < 0) return true
      const k = tw.duration ? Math.min(1, tw.t / tw.duration) : 1
      tw.update(k)
      if (k < 1) return true
      tw.done()
      return false
    })
    this.tweens = [...alive, ...this.tweens]
    this.renderer.render(this.scene, this.camera)
    requestAnimationFrame(this.frame)
  }
}

function roundedRect(w: number, h: number, r: number): THREE.Shape {
  const x = -w / 2
  const y = -h / 2
  const s = new THREE.Shape()
  s.moveTo(x + r, y)
  s.lineTo(x + w - r, y).quadraticCurveTo(x + w, y, x + w, y + r)
  s.lineTo(x + w, y + h - r).quadraticCurveTo(x + w, y + h, x + w - r, y + h)
  s.lineTo(x + r, y + h).quadraticCurveTo(x, y + h, x, y + h - r)
  s.lineTo(x, y + r).quadraticCurveTo(x, y, x + r, y)
  return s
}
