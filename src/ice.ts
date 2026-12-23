import * as THREE from 'three'

// A block of ice around an animal: a thick frame with snow and icicles, see-through in the middle.

export const ICE_COLOR = 0xc4efff
const SIZE = 256

function drawIce() {
  const canvas = document.createElement('canvas')
  canvas.width = canvas.height = SIZE
  const ctx = canvas.getContext('2d')!
  ctx.scale(SIZE / 100, SIZE / 100) // draw on a 100 x 100 grid
  const block = new Path2D()
  block.roundRect(2, 2, 96, 96, 18)
  ctx.clip(block)

  // Clear in the middle, so the animal and its tile colour still show.
  ctx.fillStyle = 'rgba(170, 228, 255, 0.22)'
  ctx.fillRect(0, 0, 100, 100)

  // A thick frame: deep blue edge, pale ice, then a bright inner bevel.
  const line = (path: Path2D, color: string, width: number) => {
    ctx.strokeStyle = color
    ctx.lineWidth = width
    ctx.stroke(path)
  }
  ctx.lineCap = ctx.lineJoin = 'round'
  const inner = new Path2D()
  inner.roundRect(14, 14, 72, 72, 12)
  line(block, '#a5e3ff', 28)
  line(inner, 'rgba(255, 255, 255, 0.95)', 3.5)
  line(block, '#2f8fd6', 9)

  // Facets across the frame's corners
  line(new Path2D('M8 24 L24 8 M76 92 L92 76'), '#ffffff', 5)
  line(new Path2D('M10 84 L18 92'), '#ffffff', 4)

  // Glints
  line(new Path2D('M24 56 L42 38'), 'rgba(255, 255, 255, 0.9)', 6)
  line(new Path2D('M26 68 L34 60 M66 82 L80 68'), 'rgba(255, 255, 255, 0.9)', 4)

  // Snow on top, hanging down in icicles
  const snow = new Path2D(
    'M4 4 H96 V20 Q93 29 89 20 Q85 14 80 20 L76 36 L71 19 Q65 13 59 18 Q55 24 51 18 Q45 13 39 18 L34 31 L29 19 Q23 13 18 21 L13 39 L8 22 Q5 24 4 18 Z',
  )
  line(snow, '#2f8fd6', 5)
  ctx.fillStyle = '#ffffff'
  ctx.fill(snow)
  const map = new THREE.CanvasTexture(canvas)
  map.colorSpace = THREE.SRGBColorSpace
  return map
}

const plane = new THREE.PlaneGeometry(1.04, 1.04)
let material: THREE.MeshBasicMaterial | undefined

export function makeIce(): THREE.Mesh {
  material ??= new THREE.MeshBasicMaterial({
    map: drawIce(),
    transparent: true,
    depthWrite: false,
    // Only shows on the board, like the tiles: hidden while it passes behind a hole.
    stencilWrite: true,
    stencilRef: 1,
    stencilFunc: THREE.EqualStencilFunc,
  })
  const mesh = new THREE.Mesh(plane, material)
  mesh.position.z = 0.62 // in front of the face
  return mesh
}
