import * as THREE from 'three'
import { RoundedBoxGeometry } from 'three/addons/geometries/RoundedBoxGeometry.js'
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js'
import type { Tile } from './rules'

// Every tile is one merged geometry with vertex colours and one shared material:
// one draw call per tile, which phones handle easily.

export const TILE_COLORS = [0xf4503c, 0xffbf26, 0x35b558, 0x2f97f5, 0x9b5cf0]
const CRATE_COLOR = 0xb07a45
const EYE = 0x20151a
const WHITE = 0xffffff
const FRONT = 0.24 // z of a tile's face

export const material = new THREE.MeshPhongMaterial({ vertexColors: true, shininess: 45, specular: 0x333333 })

function paint(geometry: THREE.BufferGeometry, color: number): THREE.BufferGeometry {
  const g = geometry.index ? geometry.toNonIndexed() : geometry
  g.deleteAttribute('uv')
  g.clearGroups()
  const { r, g: green, b } = new THREE.Color(color)
  const count = g.attributes.position.count
  const colors = new Float32Array(count * 3)
  for (let i = 0; i < count; i++) colors.set([r, green, b], i * 3)
  g.setAttribute('color', new THREE.BufferAttribute(colors, 3))
  return g
}

const box = (color: number, w = 0.94, h = 0.94, d = 0.48, x = 0, y = 0, z = 0, turn = 0) =>
  paint(new RoundedBoxGeometry(w, h, d, 3, Math.min(w, h, d) * 0.3).rotateZ(turn).translate(x, y, z), color)

/** An ellipsoid sitting on the tile's face; `z` lifts it further out. */
const blob = (color: number, x: number, y: number, rx: number, ry = rx, z = 0, turn = 0, rz = 0.1) =>
  paint(new THREE.SphereGeometry(1, 16, 10).scale(rx, ry, rz).rotateZ(turn).translate(x, y, FRONT + z), color)

const ear = (color: number, x: number, y: number, size: number, turn: number, z = 0) =>
  paint(new THREE.ConeGeometry(size, size * 1.7, 12).scale(1, 1, 0.4).rotateZ(turn).translate(x, y, FRONT + z), color)

const both = (make: (side: 1 | -1) => THREE.BufferGeometry[]) => [...make(-1), ...make(1)]

const eyes = (x: number, y: number, z = 0.12, r = 0.05) =>
  both((s) => [blob(EYE, s * x, y, r, r * 1.2, z, 0, 0.04), blob(WHITE, s * x + 0.015, y + 0.022, 0.017, 0.017, z + 0.035, 0, 0.02)])

const animals = [
  // Red panda
  [
    ...both((s) => [blob(0xfff3e4, s * 0.27, 0.24, 0.12, 0.13), blob(0x6d2413, s * 0.26, 0.225, 0.065, 0.075, 0.06)]),
    blob(0xa8381a, 0, -0.03, 0.37, 0.31, 0.02),
    ...both((s) => [
      blob(0xfff3e4, s * 0.15, 0.12, 0.07, 0.04, 0.09, s * -0.4, 0.05),
      blob(0xfff3e4, s * 0.23, -0.1, 0.11, 0.12, 0.05),
    ]),
    blob(0xfff3e4, 0, -0.15, 0.14, 0.1, 0.09),
    blob(EYE, 0, -0.1, 0.05, 0.035, 0.18, 0, 0.04),
    ...eyes(0.14, 0.02),
  ],
  // Cat
  [
    ...both((s) => [ear(0xf08a24, s * 0.23, 0.24, 0.14, s * -0.35), ear(0xffb3b3, s * 0.225, 0.22, 0.075, s * -0.35, 0.05)]),
    blob(0xfff4dc, 0, -0.05, 0.37, 0.31, 0.02),
    blob(0xf08a24, 0, 0.17, 0.035, 0.08, 0.07, 0, 0.04),
    ...both((s) => [
      blob(0xf08a24, s * 0.1, 0.16, 0.03, 0.065, 0.07, s * -0.2, 0.04),
      blob(0xf08a24, s * 0.31, -0.08, 0.05, 0.02, 0.06, 0, 0.04),
      blob(0xf08a24, s * 0.29, -0.16, 0.05, 0.02, 0.06, 0, 0.04),
      blob(WHITE, s * 0.055, -0.15, 0.075, 0.06, 0.09, 0, 0.05),
    ]),
    blob(0xff7f8f, 0, -0.1, 0.045, 0.03, 0.14, 0, 0.04),
    ...eyes(0.16, 0),
  ],
  // Frog
  [
    blob(0xa6ec6b, 0, -0.07, 0.39, 0.28, 0.02),
    ...both((s) => [
      blob(0xa6ec6b, s * 0.19, 0.18, 0.14, 0.14, 0.02),
      blob(WHITE, s * 0.19, 0.19, 0.1, 0.1, 0.07),
      blob(EYE, s * 0.18, 0.18, 0.055, 0.065, 0.15, 0, 0.04),
      blob(0xff9d9d, s * 0.27, -0.09, 0.065, 0.04, 0.09, 0, 0.03),
      blob(0x2c7a35, s * 0.07, -0.15, 0.085, 0.018, 0.12, s * 0.25, 0.03),
    ]),
  ],
  // Penguin
  [
    blob(0x1f2f4d, 0, 0, 0.37, 0.37, 0.02),
    ...both((s) => [blob(WHITE, s * 0.12, 0.02, 0.16, 0.18, 0.06)]),
    blob(WHITE, 0, -0.15, 0.24, 0.16, 0.06),
    ...both((s) => [blob(0xffa3b5, s * 0.2, -0.1, 0.055, 0.035, 0.15, 0, 0.03)]),
    blob(0xff9a1f, 0, -0.07, 0.085, 0.055, 0.17, 0, 0.07),
    ...eyes(0.13, 0.05, 0.16),
  ],
  // Bunny
  [
    ...both((s) => [
      blob(WHITE, s * 0.14, 0.25, 0.085, 0.2, 0, s * -0.12),
      blob(0xffa9c6, s * 0.14, 0.25, 0.045, 0.14, 0.05, s * -0.12),
    ]),
    blob(WHITE, 0, -0.12, 0.34, 0.27, 0.03),
    ...both((s) => [
      blob(0xffbfd3, s * 0.22, -0.17, 0.06, 0.04, 0.1, 0, 0.03),
      blob(0xf3ecff, s * 0.05, -0.2, 0.065, 0.05, 0.11, 0, 0.04),
    ]),
    blob(0xff7fa5, 0, -0.15, 0.04, 0.028, 0.15, 0, 0.04),
    ...eyes(0.14, -0.07),
  ],
]

function rocket(vertical: boolean) {
  const parts = [
    new THREE.CylinderGeometry(0.2, 0.2, 0.44, 20),
    new THREE.ConeGeometry(0.2, 0.22, 20).translate(0, 0.33, 0),
    new THREE.ConeGeometry(0.2, 0.22, 20).rotateX(Math.PI).translate(0, -0.33, 0),
    new THREE.CylinderGeometry(0.215, 0.215, 0.09, 20),
  ]
  const merged = mergeGeometries(parts.map((p, i) => paint(p, [0xfdfdfd, 0xff4b4b, 0xff4b4b, 0x2f97f5][i])))
  return vertical ? merged : merged.rotateZ(Math.PI / 2)
}

const bomb = () =>
  mergeGeometries([
    paint(new THREE.SphereGeometry(0.36, 24, 16).translate(0, -0.05, 0), 0x3a3550),
    paint(new THREE.CylinderGeometry(0.09, 0.11, 0.12, 12).translate(0, 0.33, 0), 0x8d87a8),
    paint(new THREE.SphereGeometry(0.075, 10, 8).translate(0.03, 0.43, 0.05), 0xffb02e),
    paint(new THREE.SphereGeometry(0.08, 10, 8).scale(1, 0.7, 0.3).translate(-0.13, 0.1, 0.32), 0xb9b3d6),
  ])

/** A mirror ball: mostly the colour it clears, with bright facets. */
function disco(color: number) {
  const g = paint(new THREE.IcosahedronGeometry(0.42, 3), color)
  const colors = g.attributes.color
  const facets = [WHITE, 0xff8ad4, 0x8af3ff, 0xfff08a]
  for (let face = 0; face < colors.count / 3; face++) {
    if (face % 3) continue
    const c = new THREE.Color(facets[(face / 3) % facets.length])
    for (let v = 0; v < 3; v++) colors.setXYZ(face * 3 + v, c.r, c.g, c.b)
  }
  return g
}

const crate = () =>
  mergeGeometries([
    box(CRATE_COLOR),
    ...[-0.26, 0, 0.26].map((y) => box(0xd09a5e, 0.78, 0.2, 0.1, 0, y, FRONT)),
    box(0x8a5a30, 0.98, 0.13, 0.08, 0, 0, FRONT + 0.06, Math.PI / 4),
  ])

const geometries = new Map<string, THREE.BufferGeometry>()

function geometryFor({ type, color }: Pick<Tile, 'type' | 'color'>): THREE.BufferGeometry {
  const key = type === 'animal' || type === 'disco' ? type + color : type
  let g = geometries.get(key)
  if (!g) {
    if (type === 'animal') g = mergeGeometries([box(TILE_COLORS[color]), ...animals[color]])
    else if (type === 'disco') g = disco(TILE_COLORS[color])
    else if (type === 'bomb') g = bomb()
    else if (type === 'crate') g = crate()
    else g = rocket(type === 'rocketV')
    geometries.set(key, g)
  }
  return g
}

export const makeTile = (tile: Pick<Tile, 'type' | 'color'>) => new THREE.Mesh(geometryFor(tile), material)
export const restyle = (mesh: THREE.Mesh, tile: Tile) => void (mesh.geometry = geometryFor(tile))
export const colorOf = (tile: Tile) => (tile.type === 'crate' ? CRATE_COLOR : TILE_COLORS[tile.color])

export function addLights(scene: THREE.Scene) {
  scene.add(new THREE.HemisphereLight(0xffffff, 0xb9a9c9, 2.3))
  const sun = new THREE.DirectionalLight(0xffffff, 1.5)
  sun.position.set(-3, 6, 9)
  scene.add(sun)
}

/** Draws tiles to small images, for the goals in the page header. */
export function renderIcons(tiles: Pick<Tile, 'type' | 'color'>[]): string[] {
  const renderer = new THREE.WebGLRenderer({ alpha: true, antialias: true })
  renderer.setSize(96, 96, false)
  const camera = new THREE.OrthographicCamera(-0.52, 0.52, 0.52, -0.52, 0.1, 10)
  camera.position.z = 5
  const urls = tiles.map((tile) => {
    const scene = new THREE.Scene()
    addLights(scene)
    scene.add(makeTile(tile))
    renderer.render(scene, camera)
    return renderer.domElement.toDataURL()
  })
  renderer.dispose()
  renderer.forceContextLoss()
  return urls
}
