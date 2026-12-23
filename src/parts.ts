import * as THREE from 'three'
import { RoundedBoxGeometry } from 'three/addons/geometries/RoundedBoxGeometry.js'

// Small coloured shapes that the tiles and animals are built from.
// Colours live in the vertices, so everything shares one material.

export const EYE = 0x20151a
export const WHITE = 0xffffff
export const FRONT = 0.24 // z of a tile's face

export const material = new THREE.MeshPhongMaterial({ vertexColors: true, shininess: 45, specular: 0x333333 })
/** The same look for things that fly outside the board. */
export const freeMaterial = material.clone()

/** Marks where the board is, so tiles waiting above it or passing behind a hole stay hidden. */
export const boardMaterial = new THREE.MeshBasicMaterial({
  color: 0x4b3a78,
  stencilWrite: true,
  stencilRef: 1,
  stencilZPass: THREE.ReplaceStencilOp,
})
material.stencilWrite = true
material.stencilRef = 1
material.stencilFunc = THREE.EqualStencilFunc

export function paint(geometry: THREE.BufferGeometry, color: number): THREE.BufferGeometry {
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

export const box = (color: number, w = 0.94, h = 0.94, d = 0.48, x = 0, y = 0, z = 0, turn = 0) =>
  paint(new RoundedBoxGeometry(w, h, d, 3, Math.min(w, h, d) * 0.3).rotateZ(turn).translate(x, y, z), color)

/** An ellipsoid sitting on the tile's face; `z` lifts it further out. */
export const blob = (color: number, x: number, y: number, rx: number, ry = rx, z = 0, turn = 0, rz = 0.1) =>
  paint(new THREE.SphereGeometry(1, 16, 10).scale(rx, ry, rz).rotateZ(turn).translate(x, y, FRONT + z), color)

export const cone = (color: number, x: number, y: number, size: number, turn: number, z = 0) =>
  paint(new THREE.ConeGeometry(size, size * 1.7, 12).scale(1, 1, 0.4).rotateZ(turn).translate(x, y, FRONT + z), color)

/** A small upturned curve; two side by side make a cat's mouth. */
export const smile = (color: number, x: number, y: number, size: number) =>
  paint(new THREE.TorusGeometry(size, 0.01, 6, 10, Math.PI).rotateZ(Math.PI).translate(x, y, FRONT + 0.14), color)

export type Side = 1 | -1
export const both = (make: (side: Side) => THREE.BufferGeometry[]) => [...make(-1), ...make(1)]
