import { beanPhase } from '../domain/beanAge'
import { fmt1, grams, mmss, roundHalfAway } from '../domain/format'
import type { MachineSample, WeightSample } from '../domain/models'
import { ratio as recipeRatio, ratioText } from '../domain/recipe'
import { ageSignals, betterBefore, learnedSignals, nextGrind, ramp, rankTips, tasteSignals, toSuggestions, type Signals } from './advice'
import { type AnalysisInput, type BrewAnalysis, type ExtractionLean, type Finding, type Words, commonReasons, grindWords, historyWords, repeatTip } from './analyzer'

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
  if (!timeShort && !timeLong) {
    findings.push({ level: 'good', title: `Shot time ${mmss(input.totalTime)}`, detail: `Right on the ${mmss(recipe.targetTime)} target (±${TIME_TOLERANCE} s).` })
  } else if (timeShort) {
    findings.push({ level: 'warning', title: `Fast shot: ${mmss(input.totalTime)}`,
      detail: `${Math.trunc(-timeDelta)} s faster than the ${mmss(recipe.targetTime)} target. Usually the grind is too coarse or the dose too low.` })
  } else {
    findings.push({ level: 'warning', title: `Slow shot: ${mmss(input.totalTime)}`,
      detail: `${Math.trunc(timeDelta)} s slower than the ${mmss(recipe.targetTime)} target. Usually the grind is too fine or the dose too high.` })
  }
  if (ratio > 0) {
    const text = `1:${fmt1(ratio)}`
    findings.push(ratioLow || ratioHigh
      ? { level: 'info', title: `Ratio ${text}, planned ${ratioText(recipe)}`, detail: `${grams(input.finalWeight)} in the cup instead of ${grams(recipe.water)}.` }
      : { level: 'good', title: `Ratio ${text}`, detail: `${grams(input.finalWeight)} from ${fmt1(input.dose)} g, as planned.` })
  }
  if (drops != null) {
    if (drops < 3) findings.push({ level: 'warning', title: `Early first drops (${mmss(drops)})`, detail: 'Coffee came through almost at once. That points to a coarse grind or a channel through the puck.' })
    else if (drops > 12) findings.push({ level: 'info', title: `Late first drops (${mmss(drops)})`, detail: 'A fine grind or a long pre-infusion. Fine if the taste is right.' })
    else findings.push({ level: 'good', title: `First drops at ${mmss(drops)}`, detail: 'A normal start for a shot.' })
  }
  if (cupFlow != null) {
    findings.push({ level: cupFlow >= recipe.flowMin && cupFlow <= recipe.flowMax ? 'good' : 'info', title: `Flow ${fmt1(cupFlow)} g/s`,
      detail: `Average in the cup after the first drops. Recipe: ${fmt1(recipe.flowMin)}–${fmt1(recipe.flowMax)} g/s.` })
  }
  if (pressure) {
    findings.push(pressureLow
      ? { level: 'warning', title: `Low pressure: ${fmt1(pressure.peak)} bar`, detail: `The recipe expects about ${Math.round(targetPressure)} bar. The puck gave little resistance: grind finer or dose a little more.` }
      : { level: 'good', title: `Peak pressure ${fmt1(pressure.peak)} bar`, detail: `Recipe: about ${Math.round(targetPressure)} bar.` })
    if (pressure.suddenDrop >= 2 && pressure.dropTime != null) {
      findings.push({ level: 'warning', title: `Pressure fell ${fmt1(pressure.suddenDrop)} bar at ${mmss(pressure.dropTime)}`, detail: 'A sudden drop during the shot usually means a channel opened in the puck.' })
    }
    if (pressure.averageTemperature != null && Math.abs(pressure.averageTemperature - temp) > 2) {
      findings.push({ level: 'info', title: `Brew temperature ${fmt1(pressure.averageTemperature)} °C`, detail: `Planned ${Math.trunc(temp)} °C. Let the machine heat up fully and flush before the shot.` })
    }
  }
  if (input.daysOffRoast != null) {
    const phase = beanPhase(input.daysOffRoast)
    if (phase === 'resting') findings.push({ level: 'info', title: `Beans still resting (${input.daysOffRoast} d)`, detail: 'Lots of CO₂ makes shots gush and channel. Beans taste best from two weeks after roasting.' })
    else if (phase === 'old') findings.push({ level: 'info', title: `Older beans (${input.daysOffRoast} d)`, detail: 'Flavour fades and shots run faster. Grind finer to compensate, or use fresher beans.' })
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
  const off = `${mmss(input.totalTime)}, ${Math.trunc(Math.abs(timeDelta))} s ${timeDelta > 0 ? 'longer' : 'faster'} than planned`
  const reasons: Record<string, string | null> = {
    ...commonReasons(input),
    timeShort: `Shot took ${off}`, timeLong: `Shot took ${off}`,
    tooOpen: fast >= pressureLowSignal ? `Shot took ${off}` : `Peak pressure only ${fmt1(pressure?.peak ?? 0)} bar`,
    channel: pressure && pressure.suddenDrop >= 2 && pressure.dropTime != null ? `Pressure fell ${fmt1(pressure.suddenDrop)} bar at ${mmss(pressure.dropTime)}`
      : `First drops after ${mmss(drops ?? 0)}`,
    heatOff: `Machine at ${fmt1(heat)} °C, ${Math.trunc(temp)} °C planned`,
    tempLow: `Brewed at ${Math.trunc(heat)} °C`, tempHigh: `Brewed at ${Math.trunc(heat)} °C`,
    ratioLow: `Ratio 1:${fmt1(ratio)}`, ratioHigh: `Ratio 1:${fmt1(ratio)}`,
  }
  const yieldText = (r: number) => `1:${fmt1(r)} (${roundHalfAway(input.dose * r)} g)`

  const words = (tip: string): Words | null => {
    switch (tip) {
      case 'puck':
        return { title: 'Improve the puck prep', detail: 'Break up clumps with a WDT tool, level the bed and tamp straight. Through a channel the water rushes past: one part turns bitter and dry while the rest stays sour.' }
      case 'grind-finer': case 'grind-coarser':
        return grindWords(input, tip === 'grind-coarser', timeVeryOff ? 2 : 1, tip === 'grind-coarser'
          ? 'Coarser coffee lets the water through faster: a quicker, less bitter shot.'
          : 'Finer coffee slows the shot down: sweeter, less sour.')
      case 'ratio-longer':
        return ratioLow
          ? { title: `Let it run to ${grams(recipe.water)}`, detail: `You stopped at ${grams(input.finalWeight)}. A longer shot is less intense and sweeter.` }
          : { title: `Longer ratio: ${yieldText(Math.max(ratio, targetRatio) + 0.3)}`, detail: 'A few more grams make the shot sweeter and less intense, without touching the grind.' }
      case 'ratio-shorter':
        return ratioHigh
          ? { title: `Stop at ${grams(recipe.water)}`, detail: `You let it run to ${grams(input.finalWeight)}. The last grams are the thinnest and most bitter.` }
          : { title: `Shorter ratio: ${yieldText(Math.max(Math.min(ratio, targetRatio) - 0.3, 1))}`, detail: 'Stop a few grams earlier: the last ones are the most bitter. The grind can stay.' }
      case 'dose-up':
        return { title: `Dose 1 g more (${fmt1(input.dose + 1)} g)`, detail: 'Keep the ratio with a little more coffee for a heavier shot. Go a touch coarser if it then runs slow.' }
      case 'temp-up': {
        const target = Math.min(Math.trunc(temp) + 2, 98)
        return { title: `Brew hotter: ${target} °C`, detail: light > 0 ? 'Light roasts need the heat to turn sweet.' : 'Hotter water brings out more sweetness and aroma.', waterTemp: target }
      }
      case 'temp-down': {
        const target = Math.max(Math.trunc(temp) - 2, 85)
        return { title: `Brew cooler: ${target} °C`, detail: dark > 0 ? 'Dark roasts give everything away easily and turn bitter when hot.' : 'Cooler water leaves more of the harsh part behind.', waterTemp: target }
      }
      case 'preinfusion':
        return { title: 'Pre-infuse longer', detail: 'Start with 5–8 s at 2–4 bar, so the whole puck is wet before the full pressure.' }
      case 'heat': return { title: 'Let the machine heat up fully', detail: 'Wait a few minutes longer and flush through the portafilter before the shot.' }
      case 'fresh': return { title: 'Use fresher beans', detail: 'Espresso shows it first when the aroma fades. It is best two to six weeks off roast.' }
      case 'rest': return { title: 'Let the beans rest', detail: 'Fresh beans are full of gas: shots gush and channel. Give them two weeks after roasting.' }
      case 'water': return { title: 'Check your water', detail: 'Very soft water tastes flat or sour, very hard water dulls everything and scales up the machine. Aim for about 50–100 ppm hardness.' }
      case 'clean': return { title: 'Clean machine and grinder', detail: 'Old coffee oils taste bitter and dry, whatever the bean. Backflush and brush out the grinder.' }
      case 'history': return better ? historyWords(input, better.brew, 'shot') : null
      default: return null
    }
  }
  const perfect = feedback.has('perfect')
  const sorted = perfect ? [repeatTip(input, 'shot')] : toSuggestions(rankTips('espresso', signals), signals, reasons, words, better)
  const suggestedGrind = perfect ? input.grinder?.currentValue ?? null : nextGrind(sorted)

  let headline: string
  if (taste.quiet > 0) headline = 'Tap what you tasted, then the tips get more exact.'
  else if (taste.untasted) {
    headline = lean === 'balanced' ? 'The shot went to plan. Now taste it and tell BrewCurve how it was.'
      : lean === 'under' ? 'The shot ran fast: watch for sourness.'
        : lean === 'over' ? 'The shot ran slow: watch for bitterness.'
          : lean === 'uneven' ? 'The data hints at channeling. Taste it and tell BrewCurve how it was.'
            : 'Taste it and tell BrewCurve how it was to get tailored tips.'
  } else if (perfect) headline = 'Nailed it. These settings are your reference for this coffee.'
  else if (lean === 'uneven') headline = 'Sour and bitter together points to channeling. Start with the puck prep.'
  else if (sour && timeShort) headline = 'Under-extracted: the fast shot explains the sourness.'
  else if (bitter && timeLong) headline = 'Over-extracted: the slow shot explains the bitterness.'
  else headline = "Here's what to change next time, most impactful first."

  return {
    pours: [],
    findings: findings.map((f, i) => ({ f, i })).sort((a, b) => LEVEL_ORDER[b.f.level] - LEVEL_ORDER[a.f.level] || a.i - b.i).map((x) => x.f),
    suggestions: sorted,
    lean,
    headline,
    suggestedGrind,
  }
}
