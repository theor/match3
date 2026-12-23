import './map.css'
import { furthest, type Save } from './progress'

// The winding path of levels, from the bottom up.

const GAP = 108
const BELOW = 170 // room for the play button under level 1
const ABOVE = 150

/** Where a level sits: across in percent, and up in pixels. Also works between two levels. */
const across = (i: number) => 50 + 29 * Math.sin(i * 0.95)
const up = (i: number) => BELOW + i * GAP

export const starRow = (count: number) =>
  `<span class="stars" aria-hidden="true">${[1, 2, 3].map((n) => `<i class="${n <= count ? 'on' : ''}">★</i>`).join('')}</span>`

export function drawMap(map: HTMLElement, save: Save, boardLevel: number | null, pictures: string[], pick: (level: number) => void) {
  const { stars } = save
  const last = furthest(save)
  const main = boardLevel ?? last
  const height = up(stars.length - 1) + ABOVE

  const steps = Array.from({ length: (stars.length - 1) * 8 + 1 }, (_, k) => k / 8)
  const line = (to: number) => steps.filter((i) => i <= to).map((i) => `${across(i).toFixed(2)},${height - up(i)}`).join(' ')

  map.innerHTML = `
    <header><h1>Animal Blast</h1><p aria-label="${stars.reduce((a, b) => a + b, 0)} of ${stars.length * 3} stars">
      <i class="on">★</i> ${stars.reduce((a, b) => a + b, 0)} / ${stars.length * 3}</p></header>
    <div id="path" style="height:${height}px">
      <svg viewBox="0 0 100 ${height}" preserveAspectRatio="none" aria-hidden="true">
        <polyline points="${line(stars.length)}" class="trail" />
        <polyline points="${line(last - 1)}" class="walked" />
      </svg>
      ${stars.map((count, i) => {
        const level = i + 1
        const locked = level > last
        const now = level === main
        const label = `Level ${level}, ${locked ? 'locked' : count ? `${count} of 3 stars` : 'not finished'}`
        return `<button data-level="${level}" class="${locked ? 'locked' : now ? 'now' : ''}" ${locked ? 'disabled' : ''}
          style="left:${across(i)}%;bottom:${up(i)}px" aria-label="${label}">
          ${now ? `<img src="${pictures[i % pictures.length]}" alt="" />` : ''}${level}${count ? starRow(count) : ''}</button>`
      }).join('')}
    </div>
    <footer><button data-level="${main}">${boardLevel ? 'Continue' : 'Play'} level ${main}</button></footer>`

  map.onclick = (e) => {
    const button = (e.target as HTMLElement).closest<HTMLButtonElement>('[data-level]')
    if (button) pick(Number(button.dataset.level))
  }
  map.querySelector('.now')!.scrollIntoView({ block: 'center' })
}
