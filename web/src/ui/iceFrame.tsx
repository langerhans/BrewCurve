/** The ice around frozen beans. The same edge as IceFrame in BeanViews.swift and Art.kt. */
import { useId, useLayoutEffect, useRef, useState } from 'react'

const ICICLES = [20, 11, 28, 14, 9, 23, 12, 17]
const FROST = [10, 3, 12, 5, 9, 2]

/** Where the ice ends on the inside: icicles at the top, uneven frost on the other sides. */
export function iceEdge(w: number, h: number): string {
  let d = 'M5 24 Q5 6 20 6'
  const count = Math.max(1, Math.round((w - 44) / 11)), step = (w - 44) / count
  for (let i = 0; i <= count; i++) {
    const x = 22 + step * i
    // Short on the right, where a tile shows the verdict.
    const tip = x > w - 62 ? Math.min(ICICLES[i % 8], 11) : ICICLES[i % 8]
    d += ` L${x - 4.5} 6 Q${x - 1} 7 ${x} ${tip} Q${x + 1} 7 ${x + 4.5} 6`
  }
  d += ` L${w - 20} 6 Q${w - 5} 6 ${w - 5} 24`
  const rows = Math.max(1, Math.round((h - 46) / 24)), tall = (h - 46) / rows
  for (let i = 0; i < rows; i++) d += ` Q${w - FROST[i % 6]} ${24 + tall * (i + 0.5)} ${w - 5} ${24 + tall * (i + 1)}`
  d += ` Q${w - 5} ${h - 5} ${w - 22} ${h - 5}`
  const columns = Math.max(1, Math.round((w - 44) / 26)), wide = (w - 44) / columns
  for (let i = 0; i < columns; i++) d += ` Q${w - 22 - wide * (i + 0.5)} ${h - FROST[i % 6]} ${w - 22 - wide * (i + 1)} ${h - 5}`
  d += ` Q5 ${h - 5} 5 ${h - 22}`
  for (let i = 0; i < rows; i++) d += ` Q${FROST[(i + 2) % 6]} ${h - 22 - tall * (i + 0.5)} 5 ${h - 22 - tall * (i + 1)}`
  return `${d} Z`
}

/** Lies over a card (position: relative, overflow: hidden). */
export function IceFrame() {
  const box = useRef<SVGSVGElement>(null)
  const id = useId()
  const [size, setSize] = useState({ w: 0, h: 0 })
  useLayoutEffect(() => {
    const el = box.current!
    const measure = () => setSize({ w: el.clientWidth, h: el.clientHeight })
    measure()
    const observer = new ResizeObserver(measure)
    observer.observe(el)
    return () => observer.disconnect()
  }, [])
  const { w, h } = size
  const edge = w > 60 && h > 60 ? iceEdge(w, h) : null
  return (
    <svg ref={box} className="ice-frame" aria-hidden="true">
      <defs>
        <linearGradient id={`${id}ice`} x1="0" y1="0" x2="1" y2="1">
          <stop offset="0" stopColor="#ffffff" stopOpacity="0.95" />
          <stop offset="0.5" stopColor="#cdebff" stopOpacity="0.9" />
          <stop offset="1" stopColor="#8fcbf7" stopOpacity="0.9" />
        </linearGradient>
        <linearGradient id={`${id}chill`} x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#bfe6ff" stopOpacity="0.3" />
          <stop offset="0.6" stopColor="#bfe6ff" stopOpacity="0" />
        </linearGradient>
      </defs>
      {edge && <>
        <rect width={w} height={h} fill={`url(#${id}chill)`} />
        <path d={`M0 0 H${w} V${h} H0 Z ${edge}`} fillRule="evenodd" fill={`url(#${id}ice)`} />
        <path d={edge} fill="none" stroke="#ffffff" strokeOpacity="0.75" />
      </>}
    </svg>
  )
}
