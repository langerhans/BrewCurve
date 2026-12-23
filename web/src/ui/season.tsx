import { type ReactNode, useEffect, useMemo, useState } from 'react'
import { settings } from '../app'
import { useStore } from '../data/store'
import { SEASON_LOOK, type Season, seasonOn } from '../domain/season'

const files = import.meta.glob<string>('../../../art/season/*.svg', { eager: true, query: '?inline', import: 'default' })
const art = (name: string): string => files[`../../../art/season/${name}.svg`]
const calm = (): boolean => window.matchMedia('(prefers-reduced-motion: reduce)').matches

/** Today, renewed when the app comes back to the front on another day. */
export function useToday(): Date {
  const [today, setToday] = useState(() => new Date())
  useEffect(() => {
    const check = () => setToday((old) => (old.toDateString() === new Date().toDateString() ? old : new Date()))
    document.addEventListener('visibilitychange', check)
    const timer = setInterval(check, 60_000)
    return () => { document.removeEventListener('visibilitychange', check); clearInterval(timer) }
  }, [])
  return today
}

/** The look worn now, null when it is switched off. */
export function useSeason(): Season | null {
  const { seasonal, seasonTheme } = useStore(settings)
  const today = useToday()
  if (!seasonal) return null
  return seasonTheme === 'auto' ? seasonOn(today) : seasonTheme
}

/** A tab's title with the season's hat on its first letter. Tapping it makes the hat hop and throws a handful of the season. */
export function SeasonTitle({ children, className = '' }: { children: ReactNode; className?: string }) {
  const season = useSeason()
  const { seasonHats, seasonTaps } = useStore(settings)
  const [hops, setHops] = useState(0)
  const [taps, setTaps] = useState<number[]>([])
  if (!season) return <span className={className}>{children}</span>
  const look = SEASON_LOOK[season]
  const tap = (e: React.MouseEvent<HTMLElement>) => {
    if (!seasonTaps) return
    setHops((n) => n + 1)
    const box = e.currentTarget.getBoundingClientRect()
    toss(look.burst, box.left + Math.min(box.width / 2, 60), box.top)
    const now = Date.now(), recent = [...taps.filter((t) => now - t < 2500), now]
    setTaps(recent.length >= 5 ? [] : recent)
    if (recent.length >= 5) storm(look.burst)
  }
  return (
    <span className={`season-title ${className}`} onClick={tap}>
      {seasonHats && <img key={hops} className={`season-hat ${hops ? 'hop' : ''}`} src={art(look.hat)} alt="" draggable={false} />}
      {children}
    </span>
  )
}

/** Snow, leaves or petals drifting down behind the cards. */
export function SeasonFalling() {
  const season = useSeason()
  const on = useStore(settings).seasonFalling
  const bits = useMemo(() => {
    const kinds = season ? SEASON_LOOK[season].falling : []
    const dots = kinds.includes('bit_snow')
    return !kinds.length ? [] : Array.from({ length: dots ? 34 : 14 }, (_, i) => {
      const kind = kinds[i % kinds.length]
      const size = kind === 'bit_snow' ? 4 + Math.random() * 5 : 11 + Math.random() * 9
      const time = 11 + Math.random() * 12
      return { kind, size, time, left: Math.random() * 100, delay: -Math.random() * time, sway: 10 + Math.random() * 26, turn: kind === 'bit_bat' ? 14 : 360, alpha: 0.45 + Math.random() * 0.45 }
    })
  }, [season])
  if (!on || !bits.length) return null
  return (
    <div className="season-falling" aria-hidden="true">
      {bits.map((b, i) => (
        <img key={i} src={art(b.kind)} alt="" style={{
          left: `${b.left}%`, width: b.size, height: b.size, opacity: b.alpha, animationDuration: `${b.time}s`, animationDelay: `${b.delay}s`,
          ['--sway' as string]: `${b.sway}px`, ['--turn' as string]: `${b.turn}deg`,
        }} />
      ))}
    </div>
  )
}

/** Snow lying on the start button. */
export function SnowOnTop() {
  const season = useSeason()
  const on = useStore(settings).seasonFalling
  if (!season || !on || !SEASON_LOOK[season].snow) return null
  return <><img className="drift" src={art('drift')} alt="" /><img className="drift right" src={art('drift')} alt="" /></>
}

function fly(kind: string, size: number, frames: Keyframe[], options: KeyframeAnimationOptions) {
  const bit = document.createElement('img')
  bit.src = art(kind)
  bit.alt = ''
  bit.className = 'season-bit'
  bit.style.width = bit.style.height = `${size}px`
  document.body.append(bit)
  bit.animate(frames, { fill: 'both', ...options }).finished.finally(() => bit.remove())
}

/** A handful thrown up from the title. */
function toss(kinds: string[], x: number, y: number) {
  if (calm()) return
  for (let i = 0; i < 14; i++) {
    const dx = (Math.random() - 0.5) * 260, up = 10 + Math.random() * 50, turn = (Math.random() - 0.5) * 720
    const at = (px: number, py: number, r: number, opacity: number): Keyframe => ({ transform: `translate(${x + px}px, ${y + py}px) rotate(${r}deg)`, opacity })
    fly(kinds[i % kinds.length], 12 + Math.random() * 12, [
      { ...at(0, 0, 0, 1), easing: 'cubic-bezier(0.2, 0.7, 0.5, 1)' },
      { ...at(dx * 0.6, -up, turn / 2, 1), offset: 0.35, easing: 'cubic-bezier(0.5, 0, 0.9, 0.6)' },
      at(dx, 170 + Math.random() * 120, turn, 0),
    ], { duration: 1300 + Math.random() * 600 })
  }
}

/** Five quick taps: a few seconds of the season over the whole screen. */
function storm(kinds: string[]) {
  if (calm()) return
  for (let i = 0; i < 70; i++) {
    const x = Math.random() * innerWidth, drift = (Math.random() - 0.3) * 160
    fly(kinds[i % kinds.length], 14 + Math.random() * 20, [
      { transform: `translate(${x}px, -40px) rotate(0deg)` },
      { transform: `translate(${x + drift}px, ${innerHeight + 40}px) rotate(${(Math.random() - 0.5) * 900}deg)` },
    ], { duration: 1800 + Math.random() * 1800, delay: Math.random() * 2200, easing: 'linear' })
  }
}
