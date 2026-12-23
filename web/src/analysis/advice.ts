import adviceJson from '../../../Shared/advice.json'
import { PRIME_DAYS, REST_DAYS } from '../domain/beanAge'
import type { TasteAspect, TasteFeedback } from '../domain/models'
import type { AnalysisInput, PastBrew, Suggestion } from './analyzer'

// The brew tips as one small network: signals (0 to 1) in, points per tip out. The weights are Shared/advice.json, the
// same for AdviceNet.swift and AdviceNet.kt. About 200 multiplications per brew.

export type Signals = Record<string, number>
interface Tip { tip: string; key?: string; weights: Record<string, number> }
export interface Ranked { tip: string; key: string; score: number; because: string[] }

const TABLE = adviceJson as unknown as { show: number; signals: Record<string, string>; filter: Tip[]; espresso: Tip[] }

/** How far a value is on the way from `from` (0) to `to` (1). */
export const ramp = (value: number, from: number, to: number): number => Math.min(Math.max((value - from) / (to - from), 0), 1)

/** How much a coffee's age speaks for resting it (until two weeks) or for fresher beans (from six weeks on). */
export const ageSignals = (days: number | null): { fresh: number; stale: number } =>
  days == null ? { fresh: 0, stale: 0 } : { fresh: ramp(REST_DAYS - days, 0, 8), stale: ramp(days, PRIME_DAYS - 6, PRIME_DAYS + 14) }

/** Sums don't depend on the order they were added in. */
const even = (x: number) => Math.round(x * 1e6) / 1e6

/** All tips worth showing, best first, one per key. `because`: the signals behind it, strongest first. */
export function rankTips(kind: 'filter' | 'espresso', signals: Signals): Ranked[] {
  const best = new Map<string, Ranked>()
  for (const { tip, key = tip, weights } of TABLE[kind]) {
    let score = 0
    const parts = new Map<string, number>()
    for (const [when, weight] of Object.entries(weights)) {
      const terms = when.split(' ')
      const on = terms.reduce((product, term) => product * (term.startsWith('-') ? 1 - (signals[term.slice(1)] ?? 0) : signals[term] ?? 0), 1)
      score += on * weight
      if (on * weight > 0) for (const term of terms) if (!term.startsWith('-')) parts.set(term, (parts.get(term) ?? 0) + on * weight)
    }
    score = even(score)
    if (score < TABLE.show || score <= (best.get(key)?.score ?? 0)) continue
    best.set(key, { tip, key, score: Math.min(score, 100), because: [...parts].sort((a, b) => even(b[1]) - even(a[1]) || (a[0] < b[0] ? -1 : 1)).map(([name]) => name) })
  }
  return [...best.values()].sort((a, b) => b.score - a.score)
}

/** What was tasted: the words tapped, and where none was tapped what the stars and the parts of the taste tell. */
export function tasteSignals(input: AnalysisInput): Signals {
  const words = new Set<TasteFeedback>(input.feedback)
  const word = (name: TasteFeedback, otherwise = 0) => (words.has(name) ? 1 : words.size ? 0 : otherwise)
  const part = (name: TasteAspect) => input.tasteScores?.[name] ?? 0
  /** 1 at "barely there", 0 from 2.5 on. */
  const low = (name: TasteAspect) => (part(name) > 0 ? ramp(2.5 - part(name), 0, 1) : 0)
  const notSweet = low('sweetness')
  const stars = input.score ?? 0
  const s: Signals = {
    sour: word('sour', Math.min(ramp(part('acidity'), 3.5, 4.5), notSweet)),
    bitter: word('bitter'),
    astringent: word('astringent'),
    weak: word('weak', low('body')),
    strong: word('strong'),
    flat: word('flat', Math.min(low('aroma'), notSweet)),
    notSweet,
  }
  s.uneven = Math.min(s.sour, Math.max(s.bitter, s.astringent))
  const tasted = Math.max(s.sour, s.bitter, s.astringent, s.weak, s.strong, s.flat, notSweet)
  s.quiet = words.size === 0 && tasted === 0 && stars > 0 ? ramp(4 - stars, 0, 1) : 0
  s.negative = Math.max(tasted, s.quiet)
  s.untasted = words.size === 0 && tasted === 0 && stars === 0 ? 1 : 0
  const others = input.elsewhere ?? []
  s.sameElsewhere = others.length >= 3 ? ramp(others.filter((list) => list.some((item) => words.has(item))).length / others.length, 0.3, 0.7) : 0
  return s
}

/**
 * What the earlier brews of this bean teach: where a setting moved from one brew to the next, did the stars go up?
 * Same recipe only, so another recipe doesn't count as a finer grind.
 */
export function learnedSignals(input: AnalysisInput): Signals {
  const now: PastBrew = {
    date: Infinity, recipeId: input.recipe.id, grindValue: input.grinder?.currentValue ?? null, rating: input.score ?? 0, feedback: input.feedback,
    totalTime: input.totalTime, waterTemp: input.waterTemp, ratio: input.dose > 0 ? input.finalWeight / input.dose : 0,
  }
  const brews = [now, ...input.history].filter((b) => b.recipeId === input.recipe.id && b.rating > 0)
  const learn = (up: string, down: string, value: (b: PastBrew) => number | null | undefined, least: number): Signals => {
    const steps = brews.slice(1).flatMap((older, i) => {
      const [a, b] = [value(older), value(brews[i])]
      return a && b && Math.abs(b - a) >= least ? [Math.sign(b - a) * (brews[i].rating - older.rating)] : []
    })
    const gain = steps.length ? steps.reduce((sum, x) => sum + x, 0) / steps.length / 1.5 : 0
    return { [up]: ramp(gain, 0, 1), [down]: ramp(-gain, 0, 1) }
  }
  const finerIsLower = input.grinder?.spec.finerIsLower ?? true
  return {
    ...learn(finerIsLower ? 'helpedCoarser' : 'helpedFiner', finerIsLower ? 'helpedFiner' : 'helpedCoarser', (b) => b.grindValue, 1e-6),
    ...learn('helpedHotter', 'helpedCooler', (b) => b.waterTemp, 1),
    ...learn('helpedLonger', 'helpedShorter', (b) => b.ratio, input.recipe.method === 'espresso' ? 0.15 : 0.4),
  }
}

/** The best earlier brew of this bean and recipe at another grind, and by how much it was better (0 to 1). */
export function betterBefore(input: AnalysisInput): { brew: PastBrew; signal: number } | null {
  if (!input.grinder) return null
  const good = input.history.filter((h) => h.recipeId === input.recipe.id && h.grindValue != null && (h.rating >= 4 || h.feedback.includes('perfect')))
  const best = good.reduce<PastBrew | null>((top, h) => (top == null || h.rating > top.rating ? h : top), null)
  if (!best || best.grindValue === input.grinder.currentValue) return null
  const stars = input.score ?? 0
  return { brew: best, signal: stars > 0 ? ramp((best.rating || 5) - stars, 0, 0.8) : 1 }
}

/** The grind that lands on the planned time, read off this bean's brews at other grinds (null: not enough to tell). */
export function grindForTime(input: AnalysisInput, coarser: boolean): { target: number; secondsPerStep: number } | null {
  const grinder = input.grinder
  if (!grinder || grinder.currentValue == null || !(input.totalTime > 0)) return null
  const { spec, currentValue: value } = grinder
  const points = input.history.filter((h) => h.recipeId === input.recipe.id && h.grindValue != null && h.totalTime > 0)
    .slice(0, 8).map((h) => [h.grindValue!, h.totalTime]).concat([[value, input.totalTime]])
  const mean = (i: number) => points.reduce((sum, p) => sum + p[i], 0) / points.length
  const [x, y] = [mean(0), mean(1)]
  const spread = points.reduce((sum, p) => sum + (p[0] - x) ** 2, 0)
  if (spread < 1e-6) return null
  const slope = points.reduce((sum, p) => sum + (p[0] - x) * (p[1] - y), 0) / spread
  const secondsPerStep = (spec.finerIsLower ? -slope : slope) * spec.adjustStep
  // Finer has to be slower, by a believable amount.
  if (secondsPerStep < 1 || secondsPerStep > 40) return null
  const needed = (input.recipe.targetTime - input.totalTime) / secondsPerStep
  const steps = Math.min(Math.abs(needed), 3)
  if (steps < 0.5 || needed > 0 === coarser) return null
  const signed = steps * spec.adjustStep * (coarser === spec.finerIsLower ? 1 : -1)
  const raw = (value + signed) / spec.step
  const target = Math.max(0, Math.floor(raw + 0.5) * spec.step)
  return target === value ? null : { target, secondsPerStep }
}

/** Turns the ranking into suggestions: the words come from the analyzers, the reasons from the signals behind each tip. */
export function toSuggestions(ranked: Ranked[], signals: Signals, reasons: Record<string, string | null>,
  words: (tip: string) => Pick<Suggestion, 'title' | 'detail'> & Partial<Suggestion> | null, better: { brew: PastBrew } | null): Suggestion[] {
  const list = ranked.flatMap(({ tip, key, score, because }) => {
    const text = words(tip)
    if (!text) return []
    const evidence = [...new Set(because.filter((name) => signals[name] >= 0.5).map((name) => reasons[name]).filter((r): r is string => !!r))]
    return [{ key, priority: Math.round(score), grindTarget: null, waterTemp: null, ...text, evidence: [...evidence, ...(text.evidence ?? [])].slice(0, 3) }]
  })
  // The grind tip leads to the best brew already.
  return list.filter((s) => s.key !== 'history' || !list.some((other) => other.grindTarget === better?.brew.grindValue))
}

/** The grind to use next time: only when the grind is the first setting to change. One change at a time shows what helped. */
export function nextGrind(suggestions: Suggestion[]): number | null {
  return suggestions.find((s) => s.grindTarget != null || s.waterTemp != null)?.grindTarget ?? null
}
