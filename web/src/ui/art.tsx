import { useEffect, useState, type ReactNode } from 'react'
import type { LucideIcon } from 'lucide-react'
import { tr } from '../domain/lang'
import type { Bean, ProcessMethod, RoastLevel, TasteFeedback } from '../domain/models'
import type { BrewMethod, StepKind } from '../domain/recipe'

/** The app's colors next to the accent (styles.css): every brewer, step and taste has its own on every screen. */
export const METHOD_TINT: Record<BrewMethod, string> = {
  v60: 'var(--honey)', switch: 'var(--lagoon)', kalita: 'var(--rose)', universal: 'var(--sky)', espresso: 'var(--mocha)',
}
export const METHOD_SHORT: Record<BrewMethod, string> = {
  v60: 'V60', switch: 'Switch', get kalita() { return tr('Flat') }, get universal() { return tr('Any|method') }, espresso: 'Espresso',
}
export const STEP_TINT: Record<StepKind, string> = {
  bloom: 'var(--honey)', pour: 'var(--sky)', swirl: 'var(--plum)', stir: 'var(--plum)', closeValve: 'var(--lagoon)',
  openValve: 'var(--lagoon)', remove: 'var(--mocha)', preinfuse: 'var(--sky)', extract: 'var(--mocha)',
}
export const FEEDBACK_TINT: Record<TasteFeedback, string> = {
  perfect: 'var(--good)', sour: 'var(--honey)', bitter: 'var(--coral)', weak: 'var(--sky)', strong: 'var(--rose)',
  astringent: 'var(--leaf)', flat: 'var(--slate)',
}
const PROCESS_TINT: Partial<Record<ProcessMethod, string>> = {
  washed: 'var(--sky)', natural: 'var(--rose)', honey: 'var(--honey)', anaerobic: 'var(--plum)',
}
/** The color of a coffee: its drawn bag's, by process. */
export const beanTint = (bean: Pick<Bean, 'process'>): string => PROCESS_TINT[bean.process] ?? 'var(--leaf)'
const ROAST_COLOR: Record<RoastLevel, string> = {
  light: '#b98350', mediumLight: '#a06a3c', medium: '#80512c', mediumDark: '#613a1f', dark: '#432615',
}

let nextId = 0

/** The brewer as a small drawing with coffee in it (`water`: rinse water). It fills up when it appears. */
export function BrewerArt({ method, level = 0.6, size = 56, water }: { method: BrewMethod; level?: number; size?: number; water?: boolean }) {
  const [id] = useState(() => `vessel-${nextId++}`)
  const [filled, setFilled] = useState(false)
  useEffect(() => {
    const frame = requestAnimationFrame(() => setFilled(true))
    return () => cancelAnimationFrame(frame)
  }, [])
  const tint = METHOD_TINT[method]
  const espresso = method === 'espresso'
  const vessel = espresso ? 'M22 45H78C78 70 72 84 60 84H40C28 84 22 70 22 45Z' : 'M36 56H64C80 68 84 94 74 94H26C16 94 20 68 36 56Z'
  const top = espresso ? 50 : 60
  const bottom = espresso ? 84 : 94
  const surface = bottom - (bottom - top) * Math.min(Math.max(filled ? level : 0, 0), 1)
  return (
    <svg className="brewer-art" width={size} height={size} viewBox="0 0 100 100" aria-hidden>
      <clipPath id={id}><path d={vessel} /></clipPath>
      {espresso ? (
        <>
          <rect x="22" y="8" width="56" height="13" rx="5" fill={tint} />
          <rect x="40" y="20" width="20" height="7" rx="3" fill={tint} opacity="0.8" />
          <rect x="43" y="27" width="3.4" height="28" rx="1.7" fill="#db9e5c" />
          <rect x="54" y="27" width="3.4" height="28" rx="1.7" fill="#db9e5c" />
          <path d="M78 50A10 10 0 0 1 75 70" fill="none" stroke={tint} strokeWidth="5.5" strokeLinecap="round" />
        </>
      ) : (
        <>
          <path d="M81 15A9 9 0 0 1 76 32" fill="none" stroke={tint} strokeWidth="5" strokeLinecap="round" opacity="0.75" />
          <path d={method === 'kalita' ? 'M20 9H80L68 42H32Z' : 'M17 9H83L58 44H42Z'} fill={tint} />
          <path d={method === 'kalita' ? 'M36 15L41 37M50 15V37M64 15L59 37' : 'M34 15L45 37M50 15V37M66 15L55 37'}
            stroke="#fff" strokeOpacity="0.45" strokeWidth="2.6" strokeLinecap="round" />
          <rect x="13" y="6" width="74" height="7" rx="3.5" fill={tint} />
          <rect x="13" y="6" width="74" height="7" rx="3.5" fill="#fff" opacity="0.25" />
          {method === 'switch' ? (
            <><rect x="31" y="42" width="38" height="11" rx="4" fill={tint} /><rect x="64" y="44" width="17" height="6" rx="3" fill="#fff" opacity="0.8" /></>
          ) : <rect x="28" y="43" width="44" height="6" rx="3" fill={tint} />}
        </>
      )}
      <path d={vessel} fill="var(--text)" opacity="0.13" />
      <g clipPath={`url(#${id})`}>
        <g className="liquid" style={{ transform: `translateY(${surface}px)` }}>
          <rect width="100" height="100" fill={water ? '#5ba7e0' : '#8c5430'} />
          <rect width="100" height="3.5" fill={water ? '#b5dcf7' : '#db9e5c'} />
        </g>
      </g>
      <path d={vessel} fill="none" stroke={espresso ? tint : 'var(--text)'} strokeOpacity={espresso ? 1 : 0.3} strokeWidth={espresso ? 3.5 : 2.4} strokeLinejoin="round" />
      {espresso && <rect x="18" y="88" width="64" height="6" rx="3" fill={tint} />}
    </svg>
  )
}

export function BrewerTile({ method, level, size = 60 }: { method: BrewMethod; level?: number; size?: number }) {
  return (
    <span className="brewer-tile" style={{ width: size, height: size, borderRadius: size * 0.27, ['--tint' as string]: METHOD_TINT[method] }}>
      <BrewerArt method={method} level={level} size={size * 0.8} />
    </span>
  )
}

export function BeanGlyph({ filled = true, color = '#9e6135' }: { filled?: boolean; color?: string }) {
  return (
    <svg width="26" height="30" viewBox="0 0 26 30" aria-hidden>
      <g transform="rotate(24 13 15)">
        <ellipse cx="13" cy="15" rx="8.6" ry="13" fill={filled ? color : 'none'} stroke={filled ? 'none' : 'var(--muted)'} strokeOpacity="0.5"
          strokeWidth="1.5" strokeDasharray="3 3" />
        {filled && <path d="M13 3C6 11 20 19 13 27" fill="none" stroke="#000" strokeOpacity="0.4" strokeWidth="1.8" strokeLinecap="round" />}
      </g>
    </svg>
  )
}

/** A coffee bag in the color of the process with a bean in the color of the roast. */
export function BeanBagArt({ bean, height }: { bean: Pick<Bean, 'process' | 'roastLevel'>; height: number }) {
  return (
    <span className="bean-bag" style={{ height, ['--tint' as string]: beanTint(bean) }}>
      <svg height={height * 0.8} viewBox="0 0 60 80" aria-hidden>
        <g transform="rotate(-4 30 40)">
          <rect x="4" y="3" width="52" height="74" rx="7" fill="var(--tint)" />
          <rect x="4" y="3" width="52" height="12" rx="3" fill="#000" opacity="0.2" />
          <circle cx="30" cy="44" r="17" fill="#fff" opacity="0.9" />
          <g transform="translate(17 29)"><BeanGlyph color={ROAST_COLOR[bean.roastLevel]} /></g>
        </g>
      </svg>
    </span>
  )
}

export function IconTile({ icon: Icon, tint = 'var(--accent)', size = 30 }: { icon: LucideIcon; tint?: string; size?: number }) {
  return <span className="icon-tile" style={{ width: size, height: size, borderRadius: size * 0.3, ['--tint' as string]: tint }}><Icon size={size * 0.56} /></span>
}

export interface Segment<T extends string> { id: T; title: string; icon: ReactNode; tint?: string }

/** The filter bar: icon above its name, the choice slides over to what was tapped. */
export function SegmentBar<T extends string>({ options, selected, onSelect, label }: { options: Segment<T>[]; selected: T; onSelect: (id: T) => void; label: string }) {
  const index = Math.max(0, options.findIndex((o) => o.id === selected))
  return (
    <div className="segments" role="group" aria-label={label} style={{ ['--tint' as string]: options[index]?.tint ?? 'var(--accent)' }}>
      <span className="thumb" style={{ width: `calc((100% - 8px) / ${options.length})`, transform: `translateX(${index * 100}%)` }} />
      {options.map((o) => (
        <button key={o.id} className={o.id === selected ? 'active' : ''} aria-pressed={o.id === selected} onClick={() => onSelect(o.id)}>
          {o.icon}<span>{o.title}</span>
        </button>
      ))}
    </div>
  )
}

/** The weight curve of a brew, tiny. */
export function Sparkline({ samples, tint }: { samples: { t: number; w: number }[]; tint: string }) {
  const end = samples.at(-1)?.t ?? 0
  const peak = samples.reduce((max, s) => Math.max(max, s.w), 0)
  if (samples.length < 2 || end <= 0 || peak <= 1) return null
  const every = Math.max(1, Math.floor(samples.length / 40))
  const points = samples.filter((_, i) => i % every === 0 || i === samples.length - 1)
    .map((s) => `${((s.t / end) * 52).toFixed(1)},${(23 - (Math.max(s.w, 0) / peak) * 21).toFixed(1)}`).join(' ')
  return (
    <svg className="sparkline" width="52" height="24" viewBox="0 0 52 24" aria-hidden>
      <polygon points={`0,24 ${points} 52,24`} fill={tint} opacity="0.18" />
      <polyline points={points} pathLength={1} fill="none" stroke={tint} strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  )
}

/** What's left of the bag: green, then honey, then coral when it runs out. */
export function RemainingBar({ bean }: { bean: Pick<Bean, 'remaining' | 'bagWeight'> }) {
  if (bean.bagWeight <= 0) return null
  const share = Math.min(Math.max(bean.remaining / bean.bagWeight, 0), 1)
  const color = share > 0.4 ? 'var(--leaf)' : share > 0.15 ? 'var(--honey)' : 'var(--coral)'
  return <div className="progress" style={{ height: 7 }}><div className="fill" style={{ width: `${share * 100}%`, background: color }} /></div>
}
