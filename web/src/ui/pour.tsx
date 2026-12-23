import type { CSSProperties } from 'react'
import { tr } from '../domain/lang'
import type { PourStyle } from '../domain/recipe'

const TRAIL = 16

/** The bed from above with the stream on it: wandering in circles, or standing in the middle with rings around it. */
export function PourPattern({ style, size = 46 }: { style: PourStyle; size?: number }) {
  return (
    <svg className={`pour-pattern ${style}`} width={size} height={size} viewBox="-50 -50 100 100" role="img" aria-label={POUR_LABELS[style]}>
      <circle r="47" fill="var(--fill)" />
      <circle r="40" fill="#6d4527" />
      {style === 'circular' ? (
        <>
          <path d={SPIRAL} fill="none" stroke="#fff" strokeOpacity="0.16" strokeWidth="4" strokeLinecap="round" />
          {Array.from({ length: TRAIL }, (_, i) => TRAIL - 1 - i).map((i) => (
            <g key={i} className="turn" style={{ ['--late' as string]: `${i * 0.05}s`, opacity: i === 0 ? 1 : 0.55 * (1 - i / TRAIL) } as CSSProperties}>
              <circle className="out" r={i === 0 ? 8 : 7 - i * 0.25} fill={i === 0 ? '#e2f3ff' : '#8fd0fb'} />
            </g>
          ))}
        </>
      ) : (
        <>
          {[0, 1, 2].map((i) => <circle key={i} className="ring" r="34" fill="none" stroke="#8fd0fb" strokeWidth="4" style={{ ['--late' as string]: `${i * 0.6}s` } as CSSProperties} />)}
          <circle className="stream" r="10" fill="#e2f3ff" />
        </>
      )}
    </svg>
  )
}

export const POUR_LABELS: Record<PourStyle, string> = {
  get circular() { return tr('In circles') }, get straight() { return tr('Straight, in the middle') },
}

/** Two and a half turns outwards, as a guide under the stream. */
const SPIRAL = Array.from({ length: 61 }, (_, i) => {
  const angle = (i / 60) * Math.PI * 5, radius = 5 + (i / 60) * 25
  return `${i ? 'L' : 'M'}${(Math.cos(angle) * radius).toFixed(1)} ${(Math.sin(angle) * radius).toFixed(1)}`
}).join('')

/** 3-2-1 like start lights: yellow, orange, red, then all green. */
export function StartLights({ on, go }: { on: number; go: boolean }) {
  if (!on) return null
  return <div className={`start-lights ${go ? 'go' : ''}`} aria-hidden>{[0, 1, 2].map((i) => <i key={i} className={i < on ? 'on' : ''} />)}</div>
}
