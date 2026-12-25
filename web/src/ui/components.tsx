import {
  ArrowUp, BadgeCheck, CalendarDays, ChartLine, ChevronLeft, CircleCheck, CircleEqual, CircleHelp, CircleMinus, CircleX, Coffee, Crosshair, Droplet, Droplets, FileText, Flame,
  FlaskConical, Gauge, Grip, Hourglass, Info, Leaf, Lock, LockOpen, Minus, Plus, RefreshCw, Scale, ShoppingCart, SlidersHorizontal, Sparkles, Star, Thermometer,
  ThumbsUp, Timer, TriangleAlert, Trophy, Wind, Wrench, Zap, type LucideIcon,
} from 'lucide-react'
import { type MouseEvent, type PointerEvent, type ReactNode, useEffect, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import type { FindingLevel } from '../analysis/analyzer'
import { formatNumber, parseNumber } from '../domain/format'
import { num, tr } from '../domain/lang'
import {
  ASPECT_NAMES, BEAN_VERDICTS, BUY_AGAIN, BUY_AGAIN_NAMES, VERDICT_NAMES, type Bean, type BeanVerdict, type BuyAgain, type TasteFeedback, scoreWord, snappedStars,
} from '../domain/models'
import type { StepKind, TasteProfile } from '../domain/recipe'
import { clamped } from '../domain/validation'
import { FEEDBACK_TINT, IconTile } from './art'

export function Card({ children, onClick, className = '', style }: { children: ReactNode; onClick?: () => void; className?: string; style?: React.CSSProperties }) {
  return (
    <div className={`card ${onClick ? 'clickable' : ''} ${className}`} onClick={onClick} style={style}
      role={onClick ? 'button' : undefined} tabIndex={onClick ? 0 : undefined}
      onKeyDown={onClick ? (e) => { if (e.key === 'Enter') onClick() } : undefined}>
      {children}
    </div>
  )
}

export function SectionHeader({ title, trailing, icon: Icon, tint }: { title: string; trailing?: string; icon?: LucideIcon; tint?: string }) {
  return (
    <div className="section-header">
      <span>{Icon && <Icon size={17} color={tint ?? 'var(--accent)'} />}{title}</span>
      {trailing && <span>{trailing}</span>}
    </div>
  )
}

export function TopBar({ title, onBack, actions, center }: { title: ReactNode; onBack?: () => void; actions?: ReactNode; center?: boolean }) {
  return (
    <header className={`topbar ${center ? 'center' : ''}`}>
      {onBack && <button className="icon-btn" onClick={onBack} aria-label={tr('Back')}><ChevronLeft size={26} /></button>}
      <div className="topbar-title">{typeof title === 'string' ? <h1>{title}</h1> : title}</div>
      {actions && <div className="topbar-actions">{actions}</div>}
    </header>
  )
}

export function Stat({ value, label, icon: Icon, tint }: { value: string; label: string; icon?: LucideIcon; tint?: string }) {
  return (
    <div className="stat">
      <div className="value">{Icon && <Icon size={15} color={tint ?? 'var(--muted)'} />}<span className="ellipsis tnum">{value}</span></div>
      <div className="label">{label}</div>
    </div>
  )
}

const TASTE_COLORS = { acidity: 'var(--honey)', sweetness: 'var(--rose)', body: 'var(--mocha)', clarity: 'var(--sky)' }

export function TasteBars({ profile }: { profile: TasteProfile }) {
  const rows: [string, keyof TasteProfile][] = [
    [ASPECT_NAMES.acidity, 'acidity'], [ASPECT_NAMES.sweetness, 'sweetness'], [ASPECT_NAMES.body, 'body'], [tr('Clarity'), 'clarity'],
  ]
  return (
    <div className="row" style={{ flexDirection: 'column', alignItems: 'stretch', gap: 8 }}>
      {rows.map(([label, key]) => (
        <div className="taste-row" key={key}>
          <span className="name">{label}</span>
          <span className="bars">
            {[1, 2, 3, 4, 5].map((i) => <span key={i} style={i <= profile[key] ? { background: TASTE_COLORS[key] } : undefined} />)}
          </span>
        </div>
      ))}
    </div>
  )
}

/** One star, filled to the half or fully. */
function StarIcon({ index, score, size }: { index: number; score: number; size: number }) {
  const share = Math.min(Math.max(score - (index - 1), 0), 1)
  return (
    <span className="star" style={{ width: size, height: size }}>
      <Star size={size} color="var(--muted)" strokeWidth={1.5} />
      {share > 0 && <span className="lit" style={{ width: `${share * 100}%` }}><Star size={size} fill="var(--star)" color="var(--star)" strokeWidth={1.5} /></span>}
    </span>
  )
}

/**
 * Sliding over an element: reports where the finger is (0…1) and commits when it lifts. Taps still reach the buttons
 * inside, and scrolling up and down stays with the page (`.slide` sets touch-action).
 */
export function useSlide(onSlide: (part: number) => void, onEnd: () => void) {
  const start = useRef<{ x: number; id: number } | null>(null)
  const sliding = useRef(false)
  const report = (e: PointerEvent<HTMLElement>) => {
    const box = e.currentTarget.getBoundingClientRect()
    onSlide(Math.min(Math.max((e.clientX - box.left) / box.width, 0), 1))
  }
  const end = () => {
    start.current = null
    if (!sliding.current) return
    onEnd()
    // The click that follows this pointerup is not a tap on a value.
    setTimeout(() => { sliding.current = false })
  }
  return {
    onPointerDown: (e: PointerEvent<HTMLElement>) => { if (e.isPrimary && e.button === 0) { start.current = { x: e.clientX, id: e.pointerId }; sliding.current = false } },
    onPointerMove: (e: PointerEvent<HTMLElement>) => {
      if (!start.current || start.current.id !== e.pointerId) return
      if (!sliding.current) {
        if (Math.abs(e.clientX - start.current.x) < 6) return
        sliding.current = true
        e.currentTarget.setPointerCapture(e.pointerId)
      }
      report(e)
    },
    onPointerUp: end,
    onPointerCancel: end,
    onClickCapture: (e: MouseEvent<HTMLElement>) => { if (sliding.current) { e.stopPropagation(); e.preventDefault() } },
  }
}

/** Coffee beans for a five-star cup. */
function BeanBurst() {
  return (
    <span className="bean-burst" aria-hidden>
      {Array.from({ length: 20 }, (_, i) => (
        <i key={i} style={{ ['--x' as string]: `${Math.round(((i * 0.618) % 1) * 300 - 150)}px`, ['--y' as string]: `${Math.round(-40 - ((i * 0.755) % 1) * 110)}px`, ['--r' as string]: `${Math.round(((i * 0.57) % 1) * 500 - 250)}deg` }} />
      ))}
    </span>
  )
}

/**
 * Five stars: tap the left half of a star for the half (the same value again clears the rating), slide for the values
 * in between. What it means stands below.
 */
export function StarRating({ rating, onChange }: { rating: number; onChange: (rating: number) => void }) {
  const [bursts, setBursts] = useState(0)
  const [draft, setDraft] = useState<number | null>(null)
  const shown = draft ?? rating
  const slide = useSlide(
    (part) => setDraft(part < 0.05 ? 0 : snappedStars(part * 5)),
    () => { if (draft != null && draft !== rating) choose(draft); setDraft(null) },
  )
  const choose = (value: number) => {
    if (value === 5) setBursts((n) => n + 1)
    onChange(value)
  }
  return (
    <>
    <div className="star-rating slide" {...slide}>
      {bursts > 0 && <BeanBurst key={bursts} />}
      {[1, 2, 3, 4, 5].map((i) => (
        <div key={i} className="star-slot">
          <span key={i - 0.5 <= rating ? rating : 0} className={i - 0.5 <= rating ? 'pop' : ''} style={{ lineHeight: 0 }}><StarIcon index={i} score={shown} size={36} /></span>
          {[i - 0.5, i].map((value) => (
            <button key={value} aria-label={tr(value === 1 ? '{n} star' : '{n} stars', { n: num(String(value)) })} aria-pressed={rating === value} onClick={() => choose(rating === value ? 0 : value)} />
          ))}
        </div>
      ))}
    </div>
    <div className={`small tnum ${shown ? '' : 'muted'}`} style={{ textAlign: 'center', fontWeight: 600 }}>
      {shown ? `${num(String(shown))} · ${scoreWord(shown)}` : scoreWord(0)}
    </div>
    </>
  )
}

export function Stars({ rating }: { rating: number }) {
  return (
    <span className="row" style={{ gap: 1 }} role="img" aria-label={tr('{n} of 5 stars', { n: num(String(rating)) })}>
      {[1, 2, 3, 4, 5].map((i) => <StarIcon key={i} index={i} score={rating} size={11} />)}
    </span>
  )
}

/** One part of the taste: tap for a whole value, slide for the ones in between. */
export function AspectRow({ name, value, onChange }: { name: string; value: number; onChange: (value: number) => void }) {
  const [draft, setDraft] = useState<number | null>(null)
  const shown = draft ?? value
  const slide = useSlide(
    // From 1 to 5 in tenths; all the way to the left clears it.
    (part) => setDraft(part < 0.05 ? 0 : Math.max(snappedStars(part * 5), 1)),
    () => { if (draft != null && draft !== value) onChange(draft); setDraft(null) },
  )
  return (
    <div className="aspect">
      <span className="name">{name}</span>
      <div className="steps slide" {...slide}>
        {[1, 2, 3, 4, 5].map((step) => (
          <button key={step} aria-label={tr('{name} {n} of 5', { name, n: step })} aria-pressed={value === step} onClick={() => onChange(value === step ? 0 : step)}>
            <span><i style={{ width: `${Math.min(Math.max(shown - (step - 1), 0), 1) * 100}%` }} /></span>
          </button>
        ))}
      </div>
      <span className="value tnum">{shown ? num(String(shown)) : '–'}</span>
    </div>
  )
}

export function Chip({ title, selected, onClick, icon: Icon, green, tint }: { title: string; selected: boolean; onClick: () => void; icon?: LucideIcon; green?: boolean; tint?: string }) {
  return (
    <button className={`chip ${selected ? 'selected' : ''} ${green ? 'green' : ''}`} onClick={onClick} aria-pressed={selected}
      style={tint ? { ['--tint' as string]: tint } : undefined}>
      {Icon && <Icon size={16} color={tint} />}{title}
    </button>
  )
}

export interface Option { id: string; name: string }

/** "Label ……… Selection ⌃⌄" using a native select (accessible, native picker on phones). */
export function SelectRow({ label, icon, options, value, onChange, noneLabel = tr('None') }:
  { label: string; icon: LucideIcon; options: Option[]; value: string | null; onChange: (id: string | null) => void; noneLabel?: string }) {
  return (
    <div className="select-row">
      <span className="label"><IconTile icon={icon} tint={iconTint(icon)} />{label}</span>
      <select aria-label={label} value={value ?? ''} onChange={(e) => onChange(e.target.value || null)}>
        <option value="">{noneLabel}</option>
        {options.map((o) => <option key={o.id} value={o.id}>{o.name}</option>)}
      </select>
    </div>
  )
}

export function Stepper({ label, value, onMinus, onPlus, icon: Icon }: { label: string; value: string; onMinus: () => void; onPlus: () => void; icon?: LucideIcon }) {
  return (
    <div className="row stepper-row">
      {Icon && <IconTile icon={Icon} tint={iconTint(Icon)} />}
      <span className="grow">{label}</span>
      <div className="stepper">
        <button className="round" onClick={onMinus} aria-label={tr('Less {label}', { label })}><Minus size={18} /></button>
        <span className="value tnum">{value}</span>
        <button className="round" onClick={onPlus} aria-label={tr('More {label}', { label })}><Plus size={18} /></button>
      </div>
    </div>
  )
}

export function Toggle({ label, detail, checked, onChange }: { label: string; detail?: string; checked: boolean; onChange: (checked: boolean) => void }) {
  return (
    <label className="row" style={{ cursor: 'pointer' }}>
      <span className="grow">
        <span>{label}</span>
        {detail && <span className="small muted" style={{ display: 'block' }}>{detail}</span>}
      </span>
      <span className="switch">
        <input type="checkbox" checked={checked} onChange={(e) => onChange(e.target.checked)} />
        <span />
      </span>
    </label>
  )
}

/** Decimal input that accepts "," and "." and reports parsed, clamped values. What you type stays until you leave the field. */
export function NumberInput({ label, value, onChange, min = 0, max = 100_000, decimals = 1, className = 'input', style, placeholder }:
  { label: string; value: number | null; onChange: (value: number | null) => void; min?: number; max?: number; decimals?: number; className?: string; style?: React.CSSProperties; placeholder?: string }) {
  const shown = value != null ? formatNumber(value, decimals) : ''
  const [text, setText] = useState(shown)
  const typing = useRef(false)
  const showValue = () => { if (parseNumber(text) !== value) setText(shown) }
  // The value can also change from outside, e.g. with the buttons next to the field.
  useEffect(() => {
    if (!typing.current) showValue()
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [value])
  useEffect(() => { typing.current = false })
  return (
    <input className={className} style={style} aria-label={label} placeholder={placeholder ?? label} inputMode="decimal" value={text} onBlur={showValue}
      onChange={(e) => {
        const next = e.target.value.replace(/[^0-9.,]/g, '').slice(0, 10)
        const parsed = parseNumber(next)
        // Too small may still grow while typing, too large can't shrink.
        const kept = parsed != null && parsed > max ? formatNumber(max, decimals) : next
        if (kept === text) return
        typing.current = true
        setText(kept)
        onChange(parsed == null ? null : clamped(parsed, min, max))
      }} />
  )
}

export function Field({ label, children }: { label: string; children: ReactNode }) {
  return <div className="field"><label>{label}</label>{children}</div>
}

export function TextInput({ label, value, onChange, max = 80, multiline }: { label: string; value: string; onChange: (value: string) => void; max?: number; multiline?: boolean }) {
  return multiline
    ? <textarea className="input" aria-label={label} placeholder={label} value={value} onChange={(e) => onChange(e.target.value.slice(0, max))} />
    : <input className="input" aria-label={label} placeholder={label} value={value} onChange={(e) => onChange(e.target.value.slice(0, max))} />
}

export function Sheet({ children, onClose }: { children: ReactNode; onClose: () => void }) {
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Escape') onClose() }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [onClose])
  // On the body, so nothing on the screen (like the bar with the start button) can lie on top of it.
  return createPortal(
    <div className="sheet-backdrop" onClick={(e) => { e.stopPropagation(); onClose() }}>
      <div className="sheet" onClick={(e) => e.stopPropagation()} role="dialog" aria-modal="true">
        <div className="grabber" />
        {children}
      </div>
    </div>, document.body)
}

export function EmptyState({ icon: Icon, title, message, action }: { icon: LucideIcon; title: string; message: string; action?: ReactNode }) {
  return (
    <div className="empty">
      <span className="float"><IconTile icon={Icon} tint={iconTint(Icon)} size={76} /></span>
      <div className="headline">{title}</div>
      <div className="muted">{message}</div>
      {action}
    </div>
  )
}

export function IconCircle({ icon: Icon, color, size = 40, strong }: { icon: LucideIcon; color: string; size?: number; strong?: boolean }) {
  return (
    <span className="icon-circle" style={{ width: size, height: size, background: `color-mix(in srgb, ${color} ${strong ? 22 : 14}%, transparent)`, color }}>
      <Icon size={size * 0.5} />
    </span>
  )
}

export function confirmAction(message: string): boolean {
  return window.confirm(message)
}

/** The same thing has the same color everywhere. */
export function iconTint(icon: LucideIcon): string {
  switch (icon) {
    case Scale: return 'var(--honey)'
    case Droplet: case Droplets: return 'var(--sky)'
    case Thermometer: case Flame: case Gauge: return 'var(--coral)'
    case Leaf: return 'var(--leaf)'
    case Coffee: return 'var(--mocha)'
    case Timer: case CalendarDays: return 'var(--plum)'
    case SlidersHorizontal: case Wrench: case FileText: return 'var(--slate)'
    default: return 'var(--accent)'
  }
}

// Icon mapping (SF Symbols on iOS → lucide)

export const FEEDBACK_ICONS: Record<TasteFeedback, LucideIcon> = {
  perfect: BadgeCheck, sour: FlaskConical, bitter: Flame, weak: Droplet, strong: Zap, astringent: Leaf, flat: CircleMinus,
}

export { FEEDBACK_TINT }

export const STEP_ICONS: Record<StepKind, LucideIcon> = {
  bloom: Sparkles, pour: Droplet, swirl: RefreshCw, stir: Wind, closeValve: Lock, openValve: LockOpen, remove: ArrowUp,
  preinfuse: Droplets, extract: Coffee,
}

export const FINDING_STYLE: Record<FindingLevel, { icon: LucideIcon; color: string }> = {
  good: { icon: CircleCheck, color: 'var(--good)' },
  info: { icon: Info, color: 'var(--info)' },
  warning: { icon: TriangleAlert, color: 'var(--warn)' },
}

export function suggestionIcon(key: string): LucideIcon {
  if (key === 'grind') return SlidersHorizontal
  if (key.startsWith('temp')) return Thermometer
  if (key === 'bloom') return Sparkles
  if (key.startsWith('ratio') || key === 'dose-up') return Droplet
  if (key === 'evenness' || key === 'walls' || key === 'puck') return Crosshair
  if (key === 'strength') return Droplet
  if (key === 'fines') return Grip
  if (key.startsWith('filter')) return FileText
  if (key === 'drawdown') return Hourglass
  if (key === 'rest' || key === 'fresh') return CalendarDays
  if (key.startsWith('steep')) return Timer
  if (key === 'history' || key === 'repeat') return Star
  if (key === 'agitation-up') return RefreshCw
  if (key === 'gentle' || key === 'rinse' || key === 'water') return Droplet
  if (key === 'clarity') return ChartLine
  return Coffee
}

export interface CapsuleOption<T extends string = string> {
  value?: T
  id?: T
  label?: string
  title?: string
  icon?: LucideIcon
}

export function CapsuleSwitch<T extends string>({
  options,
  selected,
  onChange,
  onSelect,
  className = '',
  fullWidth = false,
  style,
}: {
  options: CapsuleOption<T>[]
  selected: T
  onChange?: (value: T) => void
  onSelect?: (value: T) => void
  className?: string
  fullWidth?: boolean
  style?: React.CSSProperties
}) {
  const normalized = options.map((o) => ({
    value: (o.value ?? o.id) as T,
    label: (o.label ?? o.title) as string,
    icon: o.icon,
  }))
  const count = Math.max(1, normalized.length)
  const selectedIndex = Math.max(0, normalized.findIndex((o) => o.value === selected))
  const trigger = (val: T) => {
    onChange?.(val)
    onSelect?.(val)
  }

  return (
    <div className={`capsule-switch ${fullWidth ? 'full-width' : ''} ${className}`} role="tablist" style={style}>
      <div
        className="thumb"
        style={{
          width: `calc((100% - 6px) / ${count})`,
          transform: `translateX(${selectedIndex * 100}%)`,
        }}
      />
      {normalized.map((opt) => {
        const Icon = opt.icon
        return (
          <button
            key={opt.value}
            type="button"
            role="tab"
            aria-selected={opt.value === selected}
            className={opt.value === selected ? 'active' : ''}
            onClick={() => trigger(opt.value)}
          >
            {Icon && <Icon size={14} />}
            <span>{opt.label}</span>
          </button>
        )
      })}
    </div>
  )
}


/** Is the coffee a standout or nothing special, and would you buy it again? Kept with the bean, not the brew. */
export function BeanVerdictChips({ bean, onChange }: { bean: Pick<Bean, 'verdict' | 'buyAgain'>; onChange: (patch: Pick<Bean, 'verdict' | 'buyAgain'>) => void }) {
  return (
    <>
      <div className="small muted">{tr('Overall')}</div>
      <div className="chips">
        {BEAN_VERDICTS.map((v) => <Chip key={v} title={VERDICT_NAMES[v]} icon={VERDICT_ICONS[v]} selected={bean.verdict === v}
          onClick={() => onChange({ verdict: bean.verdict === v ? null : v })} />)}
      </div>
      <div className="small muted">{tr('Would you buy it again?')}</div>
      <div className="chips">
        {BUY_AGAIN.map((v) => <Chip key={v} title={BUY_AGAIN_NAMES[v]} icon={BUY_AGAIN_ICONS[v]} green={v === 'yes'} selected={bean.buyAgain === v}
          onClick={() => onChange({ buyAgain: bean.buyAgain === v ? null : v })} />)}
      </div>
    </>
  )
}

const VERDICT_ICONS: Record<BeanVerdict, LucideIcon> = { standout: Trophy, solid: ThumbsUp, ordinary: CircleEqual }
const BUY_AGAIN_ICONS: Record<BuyAgain, LucideIcon> = { yes: ShoppingCart, maybe: CircleHelp, no: CircleX }

/** The verdict as small icons for the bean list. */
export function BeanVerdictIcons({ bean }: { bean: Bean }) {
  return (
    <>
      {bean.verdict === 'standout' && <Trophy size={16} color="var(--star)" aria-label={VERDICT_NAMES.standout} />}
      {bean.buyAgain === 'yes' && <ShoppingCart size={16} color="var(--good)" aria-label={BUY_AGAIN_NAMES.yes} />}
      {bean.buyAgain === 'no' && <CircleX size={16} color="var(--muted)" aria-label={BUY_AGAIN_NAMES.no} />}
    </>
  )
}
