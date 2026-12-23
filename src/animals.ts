import * as THREE from 'three'
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js'
import { EYE, WHITE, blob, both, cone, freeMaterial, material, smile, type Side } from './parts'

// In the order red panda, cat, frog, penguin, bunny. A face must stand out from its tile: animals.test.ts checks it.
export const TILE_COLORS = [0xffc531, 0xff9fce, 0x35b558, 0x2f97f5, 0x9b5cf0]
export const FACE_COLORS = [0xc9481c, 0x8a96ae, 0xa6ec6b, 0x1f2f4d, 0xffffff]

type G = THREE.BufferGeometry

// ---------- Models ----------

type Model = {
  head: G[]
  /** Closing the eyes squashes them towards `eyeY`. */
  eyes: G[]
  eyeY: number
  /** Ears turn around the point where they meet the head. */
  ears?: { x: number; y: number; make: (side: Side) => G[] }
}

const roundEyes = (x: number, y: number, z = 0.12, r = 0.05) =>
  both((s) => [blob(EYE, s * x, y, r, r * 1.2, z, 0, 0.04), blob(WHITE, s * x + 0.015, y + 0.022, 0.017, 0.017, z + 0.035, 0, 0.02)])

/** The cat is drawn small, then enlarged and centred on the tile. */
const fitCat = (parts: G[]) => parts.map((g) => g.scale(1.1, 1.1, 1).translate(0, -0.07, 0))

const models: Model[] = [
  // Red panda
  {
    ears: {
      x: 0.23,
      y: 0.15,
      make: (s) => [blob(0xfff3e4, s * 0.27, 0.24, 0.12, 0.13), blob(0x6d2413, s * 0.26, 0.225, 0.065, 0.075, 0.06)],
    },
    head: [
      blob(FACE_COLORS[0], 0, -0.03, 0.37, 0.31, 0.02),
      ...both((s) => [
        blob(0xfff3e4, s * 0.15, 0.12, 0.07, 0.04, 0.09, s * -0.4, 0.05),
        blob(0xfff3e4, s * 0.23, -0.1, 0.11, 0.12, 0.05),
      ]),
      blob(0xfff3e4, 0, -0.15, 0.14, 0.1, 0.09),
      blob(EYE, 0, -0.1, 0.05, 0.035, 0.18, 0, 0.04),
    ],
    eyes: roundEyes(0.14, 0.02),
    eyeY: 0.02,
  },
  // Cat: a grey tabby
  {
    ears: {
      x: 0.22,
      y: 0.08,
      make: (s) => fitCat([cone(0x76829b, s * 0.235, 0.27, 0.165, s * -0.3), cone(0xffb9c4, s * 0.23, 0.245, 0.095, s * -0.3, 0.05)]),
    },
    head: fitCat([
      blob(FACE_COLORS[1], 0, 0.04, 0.35, 0.29, 0.03),
      blob(0x4d5770, 0, 0.245, 0.028, 0.07, 0.07, 0, 0.05),
      ...both((s) => [
        blob(FACE_COLORS[1], s * 0.19, -0.05, 0.21, 0.19, 0.02),
        blob(0x4d5770, s * 0.085, 0.235, 0.024, 0.052, 0.07, s * -0.25, 0.05),
        blob(0x4d5770, s * 0.345, 0, 0.055, 0.02, 0.06, s * 0.2, 0.05),
        blob(0x4d5770, s * 0.35, -0.075, 0.05, 0.018, 0.06, s * -0.05, 0.05),
        blob(WHITE, s * 0.06, -0.115, 0.09, 0.07, 0.1, 0, 0.05),
        blob(0xffa9b5, s * 0.255, -0.12, 0.05, 0.03, 0.09, 0, 0.03),
        smile(0x4a4458, s * 0.032, -0.115, 0.032),
      ]),
      blob(0xff7f93, 0, -0.075, 0.036, 0.025, 0.15, 0, 0.03),
    ]),
    eyes: fitCat(
      both((s) => [
        blob(0x9df2c4, s * 0.16, 0.035, 0.092, 0.098, 0.11, 0, 0.04),
        blob(EYE, s * 0.155, 0.03, 0.064, 0.08, 0.13, 0, 0.035),
        blob(WHITE, s * 0.155 + 0.024, 0.065, 0.027, 0.029, 0.16, 0, 0.02),
      ]),
    ),
    eyeY: -0.03,
  },
  // Frog
  {
    head: [
      blob(FACE_COLORS[2], 0, -0.07, 0.39, 0.28, 0.02),
      ...both((s) => [
        blob(FACE_COLORS[2], s * 0.19, 0.18, 0.14, 0.14, 0.02),
        blob(0xff9d9d, s * 0.27, -0.09, 0.065, 0.04, 0.09, 0, 0.03),
        blob(0x2c7a35, s * 0.07, -0.15, 0.085, 0.018, 0.12, s * 0.25, 0.03),
      ]),
    ],
    eyes: both((s) => [blob(WHITE, s * 0.19, 0.19, 0.1, 0.1, 0.07), blob(EYE, s * 0.18, 0.18, 0.055, 0.065, 0.15, 0, 0.04)]),
    eyeY: 0.18,
  },
  // Penguin
  {
    head: [
      blob(FACE_COLORS[3], 0, 0, 0.37, 0.37, 0.02),
      ...both((s) => [blob(WHITE, s * 0.12, 0.02, 0.16, 0.18, 0.06), blob(0xffa3b5, s * 0.2, -0.1, 0.055, 0.035, 0.15, 0, 0.03)]),
      blob(WHITE, 0, -0.15, 0.24, 0.16, 0.06),
      blob(0xff9a1f, 0, -0.07, 0.085, 0.055, 0.17, 0, 0.07),
    ],
    eyes: roundEyes(0.13, 0.05, 0.16),
    eyeY: 0.05,
  },
  // Bunny
  {
    ears: {
      x: 0.12,
      y: 0.08,
      make: (s) => [
        blob(WHITE, s * 0.14, 0.25, 0.085, 0.2, 0, s * -0.12),
        blob(0xffa9c6, s * 0.14, 0.25, 0.045, 0.14, 0.05, s * -0.12),
      ],
    },
    head: [
      blob(FACE_COLORS[4], 0, -0.12, 0.34, 0.27, 0.03),
      ...both((s) => [
        blob(0xffbfd3, s * 0.22, -0.17, 0.06, 0.04, 0.1, 0, 0.03),
        blob(0xf3ecff, s * 0.05, -0.2, 0.065, 0.05, 0.11, 0, 0.04),
      ]),
      blob(0xff7fa5, 0, -0.15, 0.04, 0.028, 0.15, 0, 0.04),
    ],
    eyes: roundEyes(0.14, -0.07),
    eyeY: -0.07,
  },
]

/** Merged once per animal and shared by every face of that kind. */
const rigs = models.map(({ head, eyes, eyeY, ears }) => ({
  head: mergeGeometries(head),
  eyes: mergeGeometries(eyes).translate(0, -eyeY, 0),
  eyeY,
  ears: ears && ([-1, 1] as const).map((s) => ({
    x: s * ears.x,
    y: ears.y,
    geometry: mergeGeometries(ears.make(s)).translate(-s * ears.x, -ears.y, 0),
  })),
}))

// ---------- Poses ----------

/** How far a face is from rest. Angles in radians, distances in tiles. */
type Pose = {
  x: number
  y: number
  tilt: number
  wide: number
  tall: number
  /** 0 closed, 1 normal, above 1 wide open. */
  open: number
  look: number
  /** Positive turns an ear outwards. */
  earL: number
  earR: number
}

const REST: Pose = { x: 0, y: 0, tilt: 0, wide: 1, tall: 1, open: 1, look: 0, earL: 0, earR: 0 }

/** 0 to 1 and back. */
const bump = (k: number) => Math.sin(k * Math.PI)
/** Swings `n` times, starting and ending gently. */
const swing = (k: number, n: number) => Math.sin(k * Math.PI * 2 * n) * bump(k)

type Act = { seconds: number; pose: (k: number) => Partial<Pose> }

const glance: Act = { seconds: 1.3, pose: (k) => ({ look: 0.035 * Math.sign(0.5 - k) * Math.min(1, bump(k * 2 % 1) * 3) }) }

const acts: Act[][] = [
  // Red panda: tilts its head, wiggles its round ears
  [
    glance,
    { seconds: 1.1, pose: (k) => ({ tilt: 0.2 * Math.min(1, bump(k) * 1.6), earL: 0.15 * bump(k) }) },
    { seconds: 0.7, pose: (k) => ({ earL: 0.35 * swing(k, 3), earR: 0.35 * swing(k, 3) }) },
  ],
  // Cat: flicks one ear, slow blink
  [
    glance,
    { seconds: 0.45, pose: (k) => ({ earR: 0.45 * swing(k, 2) }) },
    { seconds: 0.45, pose: (k) => ({ earL: 0.45 * swing(k, 2) }) },
    { seconds: 1.4, pose: (k) => ({ open: 1 - 0.92 * Math.min(1, bump(k) * 1.8), tilt: 0.08 * bump(k) }) },
  ],
  // Frog: hops, puffs up
  [
    glance,
    { seconds: 0.5, pose: (k) => ({ y: 0.09 * bump(k), tall: 1 + 0.1 * swing(k, 1), wide: 1 - 0.07 * swing(k, 1) }) },
    { seconds: 0.9, pose: (k) => ({ wide: 1 + 0.1 * Math.abs(swing(k, 1)), tall: 1 - 0.07 * Math.abs(swing(k, 1)) }) },
  ],
  // Penguin: waddles
  [
    glance,
    { seconds: 1.2, pose: (k) => ({ tilt: 0.17 * swing(k, 2), x: -0.03 * swing(k, 2) }) },
  ],
  // Bunny: drops an ear, twitches its nose
  [
    glance,
    { seconds: 1, pose: (k) => ({ earR: 0.55 * Math.min(1, bump(k) * 1.5) }) },
    { seconds: 0.6, pose: (k) => ({ y: 0.018 * swing(k, 5), earL: 0.12 * swing(k, 2), earR: 0.12 * swing(k, 2) }) },
  ],
]

const BLINK = 0.15
const between = (a: number, b: number) => a + Math.random() * (b - a)

/** One animal's face, sitting on a tile. The random timing is only for show and never touches the game. */
export class Face {
  /** Place, spin or scale this; the pose is applied inside it. */
  readonly root = new THREE.Group()
  /** Set while a blast is on its way to this tile. */
  scared = false
  /** In ice: no blinking and no moving. */
  frozen = false

  private body = new THREE.Group()
  private eyes: THREE.Mesh
  private ears: THREE.Mesh[] = []
  private phase = Math.random() * Math.PI * 2
  private nextBlink = 0
  private nextAct = 0
  private act: Act | null = null
  private actStart = 0

  constructor(private kind: number) {
    const rig = rigs[kind]
    for (const ear of rig.ears ?? []) {
      const mesh = new THREE.Mesh(ear.geometry, material)
      mesh.position.set(ear.x, ear.y, 0)
      this.ears.push(mesh)
    }
    this.eyes = new THREE.Mesh(rig.eyes, material)
    this.eyes.position.y = rig.eyeY
    this.body.add(...this.ears, new THREE.Mesh(rig.head, material), this.eyes)
    this.root.add(this.body)
  }

  pose(change: Partial<Pose>) {
    const p = { ...REST, ...change }
    this.body.position.set(p.x, p.y, 0)
    this.body.rotation.z = p.tilt
    this.body.scale.set(p.wide, p.tall, 1)
    this.eyes.scale.set(p.open > 1 ? p.open : 1, Math.max(0.08, p.open), 1)
    this.eyes.position.x = p.look
    if (this.ears.length) {
      this.ears[0].rotation.z = p.earL
      this.ears[1].rotation.z = -p.earR
    }
  }

  /** Blinks, breathes and now and then does something in character. `now` is in seconds. */
  idle(now: number, calm: boolean) {
    if (this.frozen) return this.pose({})
    if (this.scared) {
      return this.pose({ open: 1.3, x: calm ? 0 : 0.018 * Math.sin(now * 70 + this.phase), earL: 0.3, earR: 0.3 })
    }
    // Also true after the app was in the background, so the faces don't all move at once.
    if (now > this.nextBlink + 1) this.nextBlink = now + between(0.5, 5)
    if (now > this.nextAct + 1 && !this.act) this.nextAct = now + between(1, 12)

    let change: Partial<Pose> = {}
    if (!calm) {
      if (!this.act && now >= this.nextAct) {
        this.act = acts[this.kind][Math.floor(Math.random() * acts[this.kind].length)]
        this.actStart = now
      }
      if (this.act) {
        const k = (now - this.actStart) / this.act.seconds
        if (k < 1) change = this.act.pose(k)
        else {
          this.act = null
          this.nextAct = now + between(5, 14)
        }
      }
      const breath = 0.014 * Math.sin(now * 2.4 + this.phase)
      change.wide = (change.wide ?? 1) - breath * 0.5
      change.tall = (change.tall ?? 1) + breath
    }
    if (now >= this.nextBlink) {
      const k = (now - this.nextBlink) / BLINK
      if (k < 1) change.open = Math.min(change.open ?? 1, Math.abs(k * 2 - 1))
      else this.nextBlink = now + (Math.random() < 0.2 ? 0.12 : between(2, 6)) // sometimes twice in a row
    }
    this.pose(change)
  }

  /** Lets the face be seen outside the board. */
  release() {
    this.root.traverse((o) => {
      if (o instanceof THREE.Mesh) o.material = freeMaterial
    })
  }
}
