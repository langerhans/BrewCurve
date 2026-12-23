import { beanPhase } from '../domain/beanAge'
import { grams, mmss, roundHalfAway } from '../domain/format'
import { num1, tr } from '../domain/lang'
import type { MachineSample, WeightSample } from '../domain/models'
import { ratio as recipeRatio, ratioText } from '../domain/recipe'
import { ageSignals, betterBefore, learnedSignals, nextGrind, ramp, rankTips, tasteSignals, toSuggestions, type Signals } from './advice'
import { type AnalysisInput, type BrewAnalysis, type ExtractionLean, type Finding, type Words, commonReasons, grindWords, historyWords, repeatTip, text } from './analyzer'

// Port of EspressoAnalyzer.swift (rule-based, no AI):
//  • Shot time is mostly grind: fast + sour → grind finer, slow + bitter → grind coarser.
//  • At a good shot time the ratio does the fine-tuning: sour → let it run longer, bitter → stop earlier.
//  • Temperature is the third lever: hotter for sour or light roasts, cooler for bitter or dark roasts.
//  • Sour and bitter together, very early first drops or a sudden pressure drop → channeling → puck prep.
//  • Weak / strong is the ratio or the dose.
// Which tip comes first is decided by the weights in Shared/advice.json (see advice.ts).

export const TIME_TOLERANCE = 3
export const RATIO_TOLERANCE = 0.2

/** Time of the first gram in the cup. */
export const firstDrops = (samples: WeightSample[]): number | null => samples.find((s) => s.w >= 1)?.t ?? null

export interface PressureSummary {
  peak: number
  /** Largest fall within 2 s while the pump was still pushing (not the ramp-down at the end). */
  suddenDrop: number
  dropTime: number | null
  averageTemperature: number | null
}

export function pressureSummary(machine: MachineSample[]): PressureSummary | null {
  if (machine.length < 4) return null
  const peakSample = machine.reduce((a, b) => (b.p > a.p ? b : a))
  if (peakSample.p < 1) return null
  const end = machine[machine.length - 1].t
  const window = machine.filter((s) => s.t >= peakSample.t && s.t <= end - 3)
  let drop = 0
  let dropTime: number | null = null
  window.forEach((sample, i) => {
    for (const later of window.slice(i + 1)) {
      if (later.t - sample.t > 2) break
      if (sample.p - later.p > drop) {
        drop = sample.p - later.p
        dropTime = later.t
      }
    }
  })
  const temps = machine.map((s) => s.c).filter((c): c is number => c != null)
  return { peak: peakSample.p, suddenDrop: drop, dropTime, averageTemperature: temps.length ? temps.reduce((a, b) => a + b, 0) / temps.length : null }
}

const LEVEL_ORDER = { good: 0, info: 1, warning: 2 } as const

export function analyzeEspresso(input: AnalysisInput): BrewAnalysis {
  const recipe = input.recipe
  const feedback = new Set(input.feedback)
  const hasCurve = input.usedScale && input.samples.length > 5
  const ratio = input.dose > 0 ? input.finalWeight / input.dose : 0
  const targetRatio = recipeRatio(recipe)
  const timeDelta = input.totalTime - recipe.targetTime
  const timeShort = timeDelta < -TIME_TOLERANCE
  const timeLong = timeDelta > TIME_TOLERANCE
  const timeVeryOff = Math.abs(timeDelta) > 8
  const ratioLow = ratio > 0 && ratio < targetRatio - RATIO_TOLERANCE
  const ratioHigh = ratio > targetRatio + RATIO_TOLERANCE
  const drops = hasCurve ? firstDrops(input.samples) : null
  const cupFlow = drops != null && input.totalTime - drops > 3 ? input.finalWeight / (input.totalTime - drops) : null
  const pressure = pressureSummary(input.machine ?? [])
  const targetPressure = recipe.pressure ?? 9
  const pressureLow = pressure != null && pressure.peak < targetPressure - 2
  const channelSign = (pressure != null && pressure.suddenDrop >= 2) || (drops != null && drops < 3)
  const roastIdx = input.roastLevel ? ['light', 'mediumLight', 'medium', 'mediumDark', 'dark'].indexOf(input.roastLevel) : null
  const temp = input.waterTemp

  // Findings
  const findings: Finding[] = []
  const find = (level: Finding['level'], key: string, args: Record<string, string | number> = {}) => {
    findings.push({ level, ...text(`espresso-findings.${key}`, args) })
  }
  const times = { time: mmss(input.totalTime), planned: mmss(recipe.targetTime), seconds: Math.trunc(Math.abs(timeDelta)), tolerance: TIME_TOLERANCE }
  if (!timeShort && !timeLong) find('good', 'time-good', times)
  else find('warning', timeShort ? 'time-short' : 'time-long', times)
  if (ratio > 0) {
    const amounts = { ratio: num1(ratio), planned: ratioText(recipe), actual: grams(input.finalWeight), target: grams(recipe.water), dose: num1(input.dose) }
    find(ratioLow || ratioHigh ? 'info' : 'good', ratioLow || ratioHigh ? 'ratio-off' : 'ratio-good', amounts)
  }
  if (drops != null) {
    if (drops < 3) find('warning', 'drops-early', { time: mmss(drops) })
    else if (drops > 12) find('info', 'drops-late', { time: mmss(drops) })
    else find('good', 'drops-good', { time: mmss(drops) })
  }
  if (cupFlow != null) {
    find(cupFlow >= recipe.flowMin && cupFlow <= recipe.flowMax ? 'good' : 'info', 'flow',
      { flow: num1(cupFlow), min: num1(recipe.flowMin), max: num1(recipe.flowMax) })
  }
  if (pressure) {
    find(pressureLow ? 'warning' : 'good', pressureLow ? 'pressure-low' : 'pressure-good', { bar: num1(pressure.peak), planned: Math.round(targetPressure) })
    if (pressure.suddenDrop >= 2 && pressure.dropTime != null) find('warning', 'pressure-fell', { bar: num1(pressure.suddenDrop), time: mmss(pressure.dropTime) })
    if (pressure.averageTemperature != null && Math.abs(pressure.averageTemperature - temp) > 2) {
      find('info', 'temp-off', { temp: num1(pressure.averageTemperature), planned: Math.trunc(temp) })
    }
  }
  if (input.daysOffRoast != null) {
    const phase = beanPhase(input.daysOffRoast)
    if (phase === 'resting' || phase === 'old') find('info', `beans-${phase}`, { days: input.daysOffRoast })
  }

  // Lean
  const taste = tasteSignals(input)
  const sour = taste.sour >= 0.5
  const bitter = Math.max(taste.bitter, taste.astringent) >= 0.5
  let lean: ExtractionLean
  if ((sour && bitter) || (channelSign && !timeLong)) lean = 'uneven'
  else if (timeShort || pressureLow) lean = 'under'
  else if (timeLong) lean = 'over'
  else if (sour) lean = 'under'
  else if (bitter) lean = 'over'
  else lean = 'balanced'

  // Suggestions: every number as a signal, 0.5 where it starts to stand out (Shared/advice.json has the weights)
  const measured = pressure?.averageTemperature ?? null
  const heat = measured ?? temp
  const roast = roastIdx ?? 2
  const light = roast === 0 ? 1 : roast === 1 ? 0.7 : 0
  const dark = roast === 4 ? 1 : roast === 3 ? 0.7 : 0
  const better = betterBefore(input)
  const fast = ramp(-timeDelta, 1, 2 * TIME_TOLERANCE - 1)
  const pressureLowSignal = pressure ? ramp(targetPressure - pressure.peak, 1, 3) : 0
  const signals: Signals = {
    ...taste,
    ...learnedSignals(input),
    timeShort: fast,
    timeLong: ramp(timeDelta, 1, 2 * TIME_TOLERANCE - 1),
    tooOpen: Math.max(fast, pressureLowSignal),
    channel: Math.max(pressure ? ramp(pressure.suddenDrop, 1, 3) : 0, drops != null ? ramp(4.5 - drops, 0, 3) : 0),
    heatOff: measured != null ? ramp(Math.abs(measured - temp), 1, 3) : 0,
    tempLow: Math.max(ramp(recipe.temperature - heat, 0, 4), roast <= 1 ? ramp(94 - heat, 0, 4) : 0),
    tempHigh: Math.max(ramp(heat - recipe.temperature, 0, 4), roast >= 3 ? ramp(heat, 90, 94) : 0),
    hotWater: ramp(heat, 95, 97),
    coolWater: ramp(88 - heat, 0, 3),
    ratioLow: ratio > 0 ? ramp(targetRatio - ratio, 0, 2 * RATIO_TOLERANCE) : 0,
    ratioHigh: ratio > 0 ? ramp(ratio - targetRatio, 0, 2 * RATIO_TOLERANCE) : 0,
    yieldLow: input.extraction != null ? ramp(19 - input.extraction, 0, 2) : 0,
    yieldHigh: input.extraction != null ? ramp(input.extraction - 21, 0, 2) : 0,
    strengthLow: input.tds != null ? ramp(8 - input.tds, 0, 2) : 0,
    strengthHigh: input.tds != null ? ramp(input.tds - 11, 0, 2) : 0,
    light, dark,
    ...ageSignals(input.daysOffRoast),
    waterLogged: input.waterLogged ? 1 : 0,
    betterBefore: better?.signal ?? 0,
  }
  const took = tr(timeDelta > 0 ? 'why.shot-longer' : 'why.shot-faster', times)
  const brewedAt = tr('why.shot-temp', { temp: Math.trunc(heat) })
  const shotRatio = tr('why.shot-ratio', { ratio: num1(ratio) })
  const reasons: Record<string, string | null> = {
    ...commonReasons(input),
    timeShort: took, timeLong: took,
    tooOpen: fast >= pressureLowSignal ? took : tr('why.low-pressure', { bar: num1(pressure?.peak ?? 0) }),
    channel: pressure && pressure.suddenDrop >= 2 && pressure.dropTime != null
      ? tr('why.pressure-fell', { bar: num1(pressure.suddenDrop), time: mmss(pressure.dropTime) }) : tr('why.first-drops', { time: mmss(drops ?? 0) }),
    heatOff: tr('why.heatOff', { actual: num1(heat), planned: Math.trunc(temp) }),
    tempLow: brewedAt, tempHigh: brewedAt,
    ratioLow: shotRatio, ratioHigh: shotRatio,
  }
  const yieldText = (r: number) => `1:${num1(r)} (${roundHalfAway(input.dose * r)} g)`

  // The words are in Shared/lang. Here is only what a tip needs beyond them: its numbers, and which detail fits.
  const words = (tip: string): Words | null => {
    const path = `espresso-tips.${tip}`
    const amounts = { target: grams(recipe.water), actual: grams(input.finalWeight) }
    switch (tip) {
      case 'grind-finer': case 'grind-coarser':
        return grindWords(input, tip === 'grind-coarser', timeVeryOff ? 2 : 1, tr(`${path}.why`))
      case 'ratio-longer':
        return ratioLow ? { title: tr(`${path}.title-stopped`, amounts), detail: tr(`${path}.detail-stopped`, amounts) }
          : text(path, { yield: yieldText(Math.max(ratio, targetRatio) + 0.3) })
      case 'ratio-shorter':
        return ratioHigh ? { title: tr(`${path}.title-overrun`, amounts), detail: tr(`${path}.detail-overrun`, amounts) }
          : text(path, { yield: yieldText(Math.max(Math.min(ratio, targetRatio) - 0.3, 1)) })
      case 'dose-up': return text(path, { dose: num1(input.dose + 1) })
      case 'temp-up': {
        const target = Math.min(Math.trunc(temp) + 2, 98)
        return { ...text(path, { temp: target }, light > 0 ? 'detail-light' : 'detail'), waterTemp: target }
      }
      case 'temp-down': {
        const target = Math.max(Math.trunc(temp) - 2, 85)
        return { ...text(path, { temp: target }, dark > 0 ? 'detail-dark' : 'detail'), waterTemp: target }
      }
      case 'history': return better ? historyWords(input, better.brew, 'espresso-tips') : null
      default: return text(path)
    }
  }
  const perfect = feedback.has('perfect')
  const sorted = perfect ? [repeatTip(input, 'espresso-tips')] : toSuggestions(rankTips('espresso', signals), signals, reasons, words, better)
  const suggestedGrind = perfect ? input.grinder?.currentValue ?? null : nextGrind(sorted)

  const headline = taste.quiet > 0 ? tr('headline.quiet')
    : taste.untasted ? tr(`espresso-headline.untasted-${lean}`)
    : perfect ? tr('headline.perfect')
    : lean === 'uneven' ? tr('espresso-headline.uneven')
    : sour && timeShort ? tr('espresso-headline.sour-under')
    : bitter && timeLong ? tr('espresso-headline.bitter-over')
    : tr('headline.change')

  return {
    pours: [],
    findings: findings.map((f, i) => ({ f, i })).sort((a, b) => LEVEL_ORDER[b.f.level] - LEVEL_ORDER[a.f.level] || a.i - b.i).map((x) => x.f),
    suggestions: sorted,
    lean,
    headline,
    suggestedGrind,
  }
}
