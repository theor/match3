import * as THREE from 'three'

// Every loose bit and sparkle on the board. Each kind is drawn in one go, however many there are.

type Particle = {
  x: number; y: number; vx: number; vy: number
  /** Seconds lived, and how long it lasts. It is not born yet while `age` is below zero. */
  age: number; life: number
  size: number; long: number; turn: number; spin: number; gravity: number
  color: THREE.Color
}

export type Spray = {
  colors: readonly number[]
  count: number
  /** Fastest speed, in cells per second. */
  speed?: number
  size?: number
  life?: number
  gravity?: number
  /** Stretches each bit: 1 is square, 3 a splinter. */
  long?: number
  /** Starts anywhere up to this far from the centre. */
  spread?: number
}

const MOST = 700
const DRAG = 2.2
const calm = window.matchMedia('(prefers-reduced-motion: reduce)')
const white = new THREE.Color(0xffffff)

class Kind {
  readonly mesh: THREE.InstancedMesh
  private alive: Particle[] = []
  private at = new THREE.Object3D()

  constructor(geometry: THREE.BufferGeometry, material: THREE.Material, z: number, private tumbles: boolean) {
    this.mesh = new THREE.InstancedMesh(geometry, material, MOST)
    this.mesh.position.z = z
    this.mesh.frustumCulled = false
    this.mesh.count = 0
    this.mesh.setColorAt(0, white) // makes room for the colours
  }

  spray(x: number, y: number, { colors, count, speed = 4, size = 0.14, life = 0.6, gravity = 9, long = 1, spread = 0.25 }: Spray) {
    const n = calm.matches ? Math.ceil(count / 4) : count
    for (let i = 0; i < n; i++) {
      const angle = ((i + Math.random()) / n) * Math.PI * 2
      const v = speed * (0.35 + 0.65 * Math.random())
      const from = spread * Math.random()
      this.alive.push({
        x: x + Math.cos(angle) * from,
        y: y + Math.sin(angle) * from,
        vx: Math.cos(angle) * v,
        vy: Math.sin(angle) * v + gravity * 0.12, // a little hop before falling
        age: 0,
        life: life * (0.6 + 0.4 * Math.random()),
        size: size * (0.55 + 0.45 * Math.random()),
        long,
        turn: Math.random() * Math.PI * 2,
        spin: (Math.random() - 0.5) * 16,
        gravity,
        color: new THREE.Color(colors[Math.floor(Math.random() * colors.length)]).lerp(white, Math.random() * 0.45),
      })
    }
    if (this.alive.length > MOST) this.alive.splice(0, this.alive.length - MOST) // the oldest are nearly gone anyway
  }

  clear() {
    this.alive = []
    this.mesh.count = 0
  }

  update(dt: number) {
    if (!this.alive.length && !this.mesh.count) return
    const slow = Math.exp(-DRAG * dt)
    this.alive = this.alive.filter((p) => (p.age += dt) < p.life)
    this.alive.forEach((p, i) => {
      p.vx *= slow
      p.vy = p.vy * slow - p.gravity * dt
      p.x += p.vx * dt
      p.y += p.vy * dt
      p.turn += p.spin * dt
      const k = p.age / p.life
      const size = p.size * Math.min(1, k * 12 + 0.4) * (1 - k ** 3)
      this.at.position.set(p.x, p.y, 0)
      this.at.rotation.set(this.tumbles ? p.turn * 0.8 : 0, this.tumbles ? p.turn * 0.6 : 0, p.turn)
      this.at.scale.set(size * p.long, size, size)
      this.at.updateMatrix()
      this.mesh.setMatrixAt(i, this.at.matrix)
      this.mesh.setColorAt(i, p.color)
    })
    this.mesh.count = this.alive.length
    this.mesh.instanceMatrix.needsUpdate = true
    this.mesh.instanceColor!.needsUpdate = true
  }
}

export class Particles {
  /** Chips that tumble and fall, in flat bright colours. */
  readonly bits = new Kind(new THREE.BoxGeometry(1, 1, 0.5), new THREE.MeshBasicMaterial(), 1.5, true)
  /** Four-pointed stars. */
  readonly sparks = new Kind(
    new THREE.PlaneGeometry(1, 1),
    new THREE.MeshBasicMaterial({ map: drawStar(), transparent: true, depthWrite: false }),
    2.5,
    false,
  )

  addTo(parent: THREE.Object3D) {
    parent.add(this.bits.mesh, this.sparks.mesh)
  }

  clear() {
    this.bits.clear()
    this.sparks.clear()
  }

  update(dt: number) {
    this.bits.update(dt)
    this.sparks.update(dt)
  }
}

function drawStar() {
  const canvas = document.createElement('canvas')
  canvas.width = canvas.height = 64
  const ctx = canvas.getContext('2d')!
  ctx.fillStyle = '#fff'
  ctx.fill(new Path2D('M32 1 Q35 29 63 32 Q35 35 32 63 Q29 35 1 32 Q29 29 32 1 Z'))
  ctx.beginPath()
  ctx.arc(32, 32, 9, 0, Math.PI * 2)
  ctx.fill()
  const map = new THREE.CanvasTexture(canvas)
  map.colorSpace = THREE.SRGBColorSpace
  return map
}
