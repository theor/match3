import * as THREE from 'three'
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js'
import { Face, TILE_COLORS } from './animals'
import { makeIce } from './ice'
import { FRONT, WHITE, box, material, paint } from './parts'
import type { Tile } from './rules'

const CRATE_COLOR = 0xb07a45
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
    if (type === 'animal') g = box(TILE_COLORS[color])
    else if (type === 'disco') g = disco(TILE_COLORS[color])
    else if (type === 'bomb') g = bomb()
    else if (type === 'crate') g = crate()
    else g = rocket(type === 'rocketV')
    geometries.set(key, g)
  }
  return g
}

/** A tile's mesh, with the animal's face and ice on it if it has them. */
export function makeTile(tile: Pick<Tile, 'type' | 'color' | 'frozen'>): { mesh: THREE.Mesh; face?: Face; ice?: THREE.Mesh } {
  const mesh = new THREE.Mesh(geometryFor(tile), material)
  if (tile.type !== 'animal') return { mesh }
  const face = new Face(tile.color)
  mesh.add(face.root)
  if (!tile.frozen) return { mesh, face }
  const ice = makeIce()
  mesh.add(ice)
  face.frozen = true
  return { mesh, face, ice }
}

/** A block of ice with nobody in it, for the goal. */
export function makeIceBlock(): THREE.Mesh {
  const mesh = new THREE.Mesh(box(0x7cc8f5), material)
  mesh.add(makeIce())
  return mesh
}

export const restyle = (mesh: THREE.Mesh, tile: Tile) => void (mesh.geometry = geometryFor(tile))
export const colorOf = (tile: Tile) => (tile.type === 'crate' ? CRATE_COLOR : TILE_COLORS[tile.color])

export function addLights(scene: THREE.Scene) {
  scene.add(new THREE.HemisphereLight(0xffffff, 0xb9a9c9, 2.3))
  const sun = new THREE.DirectionalLight(0xffffff, 1.5)
  sun.position.set(-3, 6, 9)
  scene.add(sun)
}

/** Draws tiles to small images, for the goals in the page header. */
export function renderIcons(meshes: THREE.Mesh[]): string[] {
  const renderer = new THREE.WebGLRenderer({ alpha: true, antialias: true })
  renderer.setSize(96, 96, false)
  const camera = new THREE.OrthographicCamera(-0.52, 0.52, 0.52, -0.52, 0.1, 10)
  camera.position.z = 5
  const urls = meshes.map((mesh) => {
    const scene = new THREE.Scene()
    addLights(scene)
    scene.add(mesh)
    renderer.render(scene, camera)
    return renderer.domElement.toDataURL()
  })
  renderer.dispose()
  renderer.forceContextLoss()
  return urls
}
