import { readFileSync, writeFileSync } from 'fs'
import { describe, expect, it } from 'vitest'
import adviceJson from '../../Shared/advice.json'
import { analyze, type AnalysisInput, type BrewAnalysis } from '../src/analysis/analyzer'
import { grindForTime, learnedSignals, rankTips, tasteSignals } from '../src/analysis/advice'
import { PRESET_RECIPES } from '../src/domain/library'
import type { FilterFlow, MachineSample, ProcessMethod, RoastLevel, TasteAspect, TasteFeedback, WeightSample } from '../src/domain/models'

// scripts/advice-cases.json holds brews with the tips they get. Swift, Kotlin and this app have to agree on every word.
// After a change to the weights or texts: UPDATE_CASES=1 npx vitest run tests/advice.test.ts, then read the diff.

const FILE = new URL('../../scripts/advice-cases.json', import.meta.url)
interface Past { recipe?: string; grind?: number; stars: number; words?: TasteFeedback[]; time: number; temp?: number; ratio?: number }
export interface Case {
  name: string; recipe: string; time: number; water: number; dose?: number; temp: number; roast?: RoastLevel; days?: number; process?: ProcessMethod
  paper?: string; flow?: FilterFlow; paperFor?: RoastLevel; grind?: number; words?: TasteFeedback[]; stars?: number; scores?: Partial<Record<TasteAspect, number>>
  extraction?: number; tds?: number; waterLogged?: boolean; elsewhere?: TasteFeedback[][]; history?: Past[]
  /** Corners of the weight curve [s, g] and of the machine's curve [s, bar, °C]. */
  curve?: number[][]; machine?: number[][]
  tips: string[]; headline: string; nextGrind: number | null
}

/** The curve between its corners, ten readings a second. */
function readings(corners: number[][], step: number): number[][] {
  const out: number[][] = []
  const end = corners[corners.length - 1][0]
  let k = 0
  for (let i = 0; i <= Math.round(end / step); i++) {
    const t = i * step
    while (k < corners.length - 2 && t > corners[k + 1][0]) k++
    const [a, b] = [corners[k], corners[k + 1]]
    const part = Math.min(Math.max((t - a[0]) / (b[0] - a[0]), 0), 1)
    out.push([t, ...a.slice(1).map((v, j) => v + (b[j + 1] - v) * part)])
  }
  return out
}

function build(c: Case): AnalysisInput {
  const recipe = PRESET_RECIPES.find((r) => r.id === c.recipe)!
  const samples: WeightSample[] = c.curve ? readings(c.curve, 0.1).map(([t, w]) => ({ t, w })) : []
  const machine: MachineSample[] = c.machine ? readings(c.machine, 0.5).map(([t, p, temp]) => ({ t, p, c: temp })) : []
  const spec = { unit: 'clicks' as const, step: 1, adjustStep: 2, finerIsLower: true, rangeNote: '' }
  return {
    recipe, samples, usedScale: samples.length > 0, totalTime: c.time, finalWeight: c.water, dose: c.dose ?? recipe.dose, waterTemp: c.temp,
    roastLevel: c.roast ?? null, daysOffRoast: c.days ?? null, filterName: c.paper ?? 'Paper', filterFlow: c.flow ?? null, filterIdealRoast: c.paperFor ?? null,
    grinder: c.grind != null ? { name: 'C40', spec, currentValue: c.grind } : null, feedback: c.words ?? [], machine, alternatives: PRESET_RECIPES,
    score: c.stars ?? 0, tasteScores: c.scores ?? {}, process: c.process ?? null, extraction: c.extraction ?? null, tds: c.tds ?? null,
    waterLogged: c.waterLogged ?? false, elsewhere: c.elsewhere ?? [],
    history: (c.history ?? []).map((h, i) => ({ date: -i * 86_400_000, recipeId: h.recipe ?? c.recipe, grindValue: h.grind ?? null, rating: h.stars,
      feedback: h.words ?? [], totalTime: h.time, waterTemp: h.temp ?? c.temp, ratio: h.ratio ?? c.water / (c.dose ?? recipe.dose) })),
  }
}

/** A suggestion in one line. The date in "your best brew" depends on the region. */
const lines = (a: BrewAnalysis) => a.suggestions.map((s) =>
  [`${s.key} ${s.priority}`, s.title, s.key === 'history' ? '' : s.detail, s.evidence.join('; ')].join(' | '))

describe('brew tips', () => {
  const cases = JSON.parse(readFileSync(FILE, 'utf8')) as Case[]
  if (process.env.UPDATE_CASES) {
    for (const c of cases) {
      const a = analyze(build(c))
      Object.assign(c, { tips: lines(a), headline: a.headline, nextGrind: a.suggestedGrind })
    }
    writeFileSync(FILE, '[\n' + cases.map((c) => JSON.stringify(c)).join(',\n') + '\n]\n')
  }

  it.each(cases.map((c) => [c.name, c] as const))('%s', (_, c) => {
    const a = analyze(build(c))
    expect({ tips: lines(a), headline: a.headline, nextGrind: a.suggestedGrind }).toEqual({ tips: c.tips, headline: c.headline, nextGrind: c.nextGrind })
  })

  it('every tip of the table shows up in a case', () => {
    const seen = new Set(cases.flatMap((c) => c.tips.map((t) => (c.recipe.startsWith('espresso') ? 'e:' : 'f:') + t.split(' ')[0])))
    const missing = (['filter', 'espresso'] as const).flatMap((kind) => adviceJson[kind].map((t) => `${kind[0]}:${('key' in t ? t.key : null) ?? t.tip}`)).filter((k) => !seen.has(k))
    expect(missing).toEqual([])
  })

  it('knows every signal it weighs', () => {
    const used = new Set([...adviceJson.filter, ...adviceJson.espresso].flatMap((t) => Object.keys(t.weights)).flatMap((w) => w.split(' ')).map((w) => w.replace('-', '')))
    expect([...used].sort()).toEqual(Object.keys(adviceJson.signals).sort())
  })

  const base: Case = { name: '', recipe: 'everyday-3-pour', time: 180, water: 250, temp: 94, grind: 24, tips: [], headline: '', nextGrind: null }

  it('weighs all signals together', () => {
    const top = (signals: Record<string, number>) => rankTips('filter', signals)[0]
    expect(top({ sour: 1, timeShort: 1 }).tip).toBe('grind-finer')
    expect(top({ sour: 1, tempLow: 1 }).tip).toBe('temp-up')
    expect(top({ sour: 1, tempLow: 1 }).because.slice(0, 2)).toEqual(['sour', 'tempLow'])
    expect(top({ weak: 1 }).tip).toBe('dose-up')
    expect(top({ weak: 1, sour: 1 }).tip).toBe('grind-finer')
    expect(rankTips('filter', {})).toEqual([])
  })

  it('reads the taste from the sliders when no word was tapped', () => {
    const signals = tasteSignals(build({ ...base, scores: { acidity: 5, sweetness: 1 } }))
    expect(signals.sour).toBe(1)
    expect(tasteSignals(build({ ...base, words: ['bitter'], scores: { acidity: 5, sweetness: 1 } })).sour).toBe(0)
    expect(tasteSignals(build({ ...base, stars: 3 })).quiet).toBe(1)
    expect(tasteSignals(build({ ...base, stars: 5 })).quiet).toBe(0)
  })

  it('learns from earlier brews of the bean', () => {
    const better = learnedSignals(build({ ...base, stars: 4, history: [{ grind: 28, stars: 2.5, time: 160 }] }))
    expect([better.helpedFiner, better.helpedCoarser]).toEqual([1, 0])
    const otherRecipe = learnedSignals(build({ ...base, stars: 4, history: [{ recipe: 'rao-v60', grind: 28, stars: 2.5, time: 160 }] }))
    expect(otherRecipe.helpedFiner).toBe(0)
  })

  it('reads the grind for the planned time off the earlier brews', () => {
    const time = PRESET_RECIPES.find((r) => r.id === 'everyday-3-pour')!.targetTime
    const input = build({ ...base, time: time - 30, history: [{ grind: 28, stars: 0, time: time - 50 }] })
    expect(grindForTime(input, false)).toEqual({ target: 18, secondsPerStep: 10 })
    expect(grindForTime(input, true)).toBeNull()
    expect(grindForTime(build({ ...base, time: time - 30 }), false)).toBeNull()
  })
})
