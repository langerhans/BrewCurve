import { fmt1, formatDate, mmss, roundHalfAway } from '../domain/format'
import {
  type FilterFlow, type GrinderSpec, type MachineSample, type ProcessMethod, type RoastLevel, type TasteAspect, type TasteFeedback, type WeightSample,
  adjustGrind, formatGrind, formatGrindDelta, roastIndex as indexOfRoast,
} from '../domain/models'
import { pourSteps, ratio as recipeRatio, ratioText, isPour, type Recipe, type RecipeStep } from '../domain/recipe'
import { clearerAlternative } from '../domain/recipeFilter'
import { betterBefore, grindForTime, learnedSignals, nextGrind, ramp, rankTips, tasteSignals, toSuggestions, type Signals } from './advice'
import { analyzeEspresso } from './espresso'

// Rule-based (no AI) brew analysis. 1:1 port of BrewAnalyzer.swift / BrewAnalyzer.kt.
// Keep keys, thresholds and priorities identical across platforms (the tests share the same scenarios).

export interface GrinderContext { name: string; spec: GrinderSpec; currentValue: number | null }

/** A previous brew of the same bean (and grinder), used to bracket the grind setting. */
export interface PastBrew {
  date: number
  recipeId: string
  grindValue: number | null
  rating: number
  feedback: TasteFeedback[]
  totalTime: number
  waterTemp?: number
  /** Water per gram of coffee. */
  ratio?: number
}

export interface AnalysisInput {
  recipe: Recipe
  samples: WeightSample[]
  usedScale: boolean
  totalTime: number
  finalWeight: number
  dose: number
  waterTemp: number
  roastLevel: RoastLevel | null
  daysOffRoast: number | null
  filterName: string
  filterFlow: FilterFlow | null
  filterIdealRoast: RoastLevel | null
  grinder: GrinderContext | null
  feedback: TasteFeedback[]
  /** Earlier brews with the same bean and grinder, newest first. */
  history: PastBrew[]
  /** Espresso: pressure, temperature and flow from the machine or pressure sensor. */
  machine?: MachineSample[]
  /** Recipes BrewCurve may point to (built-in list); the brewed recipe itself is never suggested. */
  alternatives?: Recipe[]
  /** Exact stars, 0 = not rated. */
  score?: number
  tasteScores?: Partial<Record<TasteAspect, number>>
  process?: ProcessMethod | null
  /** Measured extraction and strength in %. */
  extraction?: number | null
  tds?: number | null
  /** The brewing water was chosen. */
  waterLogged?: boolean
  /** What the last brews with other beans tasted like. */
  elsewhere?: TasteFeedback[][]
}

export type FindingLevel = 'good' | 'info' | 'warning'
const LEVEL_ORDER: Record<FindingLevel, number> = { good: 0, info: 1, warning: 2 }
export interface Finding { level: FindingLevel; title: string; detail: string }

export interface Suggestion {
  key: string
  title: string
  detail: string
  priority: number
  /** What in the brew data triggered this suggestion (empty = general advice). */
  evidence: string[]
  grindTarget: number | null
  /** Water temperature to brew with next time. */
  waterTemp: number | null
}

export interface PourResult {
  number: number
  stepIndex: number
  step: RecipeStep
  target: number
  actualStart: number | null
  actualEnd: number | null
  reached: number | null
  averageFlow: number | null
}
export const startDelta = (p: PourResult): number | null => (p.actualStart != null ? p.actualStart - p.step.time : null)
export const weightDelta = (p: PourResult): number | null => (p.reached != null ? p.reached - p.target : null)

export type ExtractionLean = 'under' | 'balanced' | 'over' | 'uneven' | 'unknown'
export const LEAN_TITLES: Record<ExtractionLean, string> = {
  under: 'Leaning under-extracted',
  balanced: 'Balanced extraction',
  over: 'Leaning over-extracted',
  uneven: 'Uneven extraction',
  unknown: 'Mixed signals',
}

export interface BrewAnalysis {
  pours: PourResult[]
  findings: Finding[]
  suggestions: Suggestion[]
  lean: ExtractionLean
  headline: string
  /** Grind to use next time (pre-filled in the brew setup for this bean and grinder). */
  suggestedGrind: number | null
}

// MARK: - Pour detection

export interface Segment { start: number; end: number; startWeight: number; endWeight: number }
const duration = (s: Segment) => Math.max(s.end - s.start, 0.1)
const poured = (s: Segment) => s.endWeight - s.startWeight

/** Smoothed flow (g/s) for each sample using a ~1 s backward window (used for analysis). */
export function flows(samples: WeightSample[]): number[] {
  const result: number[] = []
  let j = 0
  for (let i = 0; i < samples.length; i++) {
    while (j < i && samples[i].t - samples[j].t > 1) j++
    const dt = samples[i].t - samples[j].t
    result.push(dt > 0.3 ? (samples[i].w - samples[j].w) / dt : 0)
  }
  return result
}

/** Flow (g/s) centred on each sample (±half the window). Lines up with the weight curve, so used for charts. */
export function centeredFlows(samples: WeightSample[], window = 1): number[] {
  if (samples.length <= 1) return samples.map(() => 0)
  const half = window / 2
  const result = new Array<number>(samples.length).fill(0)
  let lo = 0
  let hi = 0
  for (let i = 0; i < samples.length; i++) {
    const t = samples[i].t
    while (lo < i && samples[lo].t < t - half) lo++
    if (hi < i) hi = i
    while (hi + 1 < samples.length && samples[hi + 1].t <= t + half) hi++
    const dt = samples[hi].t - samples[lo].t
    result[i] = dt >= 0.3 ? (samples[hi].w - samples[lo].w) / dt : 0
  }
  return result
}

/** Splits the weight curve into pour segments (periods where weight rises). */
export function detectSegments(samples: WeightSample[]): Segment[] {
  if (samples.length <= 5) return []
  const flow = flows(samples)
  const raw: [number, number][] = []
  let inPour = false
  let startIndex = 0
  let lowSince: number | null = null

  for (let i = 0; i < samples.length; i++) {
    if (!inPour) {
      if (flow[i] > 1) {
        inPour = true
        lowSince = null
        // Walk back to where the weight actually started rising.
        let windowStart = 0
        for (let k = 0; k < samples.length; k++) if (samples[k].t <= samples[i].t - 1) windowStart = k
        const base = samples[windowStart].w
        let k = i
        while (k > windowStart && samples[k - 1].w > base + 0.3) k--
        startIndex = Math.max(k - 1, 0)
      }
    } else if (flow[i] < 0.4) {
      const low: number = lowSince ?? i
      lowSince = low
      if (samples[i].t - samples[low].t >= 0.8) {
        raw.push([startIndex, i])
        inPour = false
        lowSince = null
      }
    } else {
      lowSince = null
    }
  }
  if (inPour) raw.push([startIndex, samples.length - 1])

  const segments = raw.map(([from, to]) => {
    let peak = -Infinity
    for (let i = from; i <= to; i++) peak = Math.max(peak, samples[i].w)
    let endIndex = to
    for (let i = from; i <= to; i++) {
      if (samples[i].w >= peak - 0.3) {
        endIndex = i
        break
      }
    }
    return { start: samples[from].t, end: samples[endIndex].t, startWeight: samples[from].w, endWeight: peak }
  })

  // Merge segments separated by tiny pauses.
  const merged: Segment[] = []
  for (const segment of segments) {
    const last = merged[merged.length - 1]
    if (last && segment.start - last.end < 1.5) {
      merged[merged.length - 1] = { ...last, end: segment.end, endWeight: Math.max(last.endWeight, segment.endWeight) }
    } else {
      merged.push(segment)
    }
  }
  return merged.filter((s) => poured(s) >= 2)
}

/** Splits continuous pours that run through an intermediate target (e.g. pouring 0:45→1:45 without pausing). */
export function splitAtTargets(segments: Segment[], samples: WeightSample[], recipe: Recipe): Segment[] {
  const pours = pourSteps(recipe)
  if (pours.length <= 1) return segments
  const result: Segment[] = []
  for (const segment of segments) {
    let current = segment
    for (let offset = 0; offset < pours.length - 1; offset++) {
      const target = pours[offset].target
      if (target == null) continue
      const nextTime = pours[offset + 1].time
      if (current.startWeight >= target - 5 || current.endWeight <= target + 5) continue
      if (nextTime <= current.start - 10 || nextTime >= current.end + 10) continue
      const start = current.start
      const crossing = samples.find((s) => s.t >= start && s.w >= target)
      if (!crossing) continue
      result.push({ start: current.start, end: crossing.t, startWeight: current.startWeight, endWeight: crossing.w })
      current = { start: crossing.t, end: current.end, startWeight: crossing.w, endWeight: current.endWeight }
    }
    result.push(current)
  }
  return result.filter((s) => poured(s) >= 2)
}

export function matchPours(recipe: Recipe, segments: Segment[]): PourResult[] {
  const pourIndices = recipe.steps.map((s, i) => (isPour(s.kind) && s.target != null ? i : -1)).filter((i) => i >= 0)
  const assigned = new Map<number, Segment[]>()
  let minPosition = 0
  for (const segment of segments) {
    if (minPosition >= pourIndices.length) break
    let best = minPosition
    let bestDistance = Infinity
    for (let position = minPosition; position < pourIndices.length; position++) {
      const distance = Math.abs(segment.start - recipe.steps[pourIndices[position]].time)
      if (distance < bestDistance) {
        bestDistance = distance
        best = position
      }
    }
    const list = assigned.get(pourIndices[best]) ?? []
    list.push(segment)
    assigned.set(pourIndices[best], list)
    minPosition = best
  }

  let pourCounter = 0
  return pourIndices.map((index) => {
    const step = recipe.steps[index]
    // The bloom is "B"; pours after it are numbered 1, 2, 3…
    const number = step.kind === 'bloom' ? 0 : ++pourCounter
    const result: PourResult = {
      number, stepIndex: index, step, target: step.target ?? 0,
      actualStart: null, actualEnd: null, reached: null, averageFlow: null,
    }
    const segs = assigned.get(index)
    if (segs?.length) {
      const first = segs[0]
      const last = segs[segs.length - 1]
      const pouredTime = segs.reduce((sum, s) => sum + duration(s), 0)
      result.actualStart = first.start
      result.actualEnd = last.end
      result.reached = last.endWeight
      result.averageFlow = (last.endWeight - first.startWeight) / Math.max(pouredTime, 0.5)
    }
    return result
  })
}

// MARK: - Main analysis

export function analyze(input: AnalysisInput): BrewAnalysis {
  if (input.recipe.method === 'espresso') return analyzeEspresso(input)
  const recipe = input.recipe
  const samples = input.samples
  const hasCurve = input.usedScale && samples.length > 10

  let segments: Segment[] = []
  let pours: PourResult[] = []
  if (hasCurve) {
    segments = splitAtTargets(detectSegments(samples), samples, recipe)
    pours = matchPours(recipe, segments)
  }

  const tolerance = Math.max(15, recipe.targetTime * 0.08)
  const timeDelta = input.totalTime - recipe.targetTime
  const ratio = input.dose > 0 ? input.finalWeight / input.dose : 0

  const totalPoured = segments.reduce((sum, s) => sum + poured(s), 0)
  const totalPourTime = segments.reduce((sum, s) => sum + duration(s), 0)
  const averageFlow = totalPourTime > 2 ? totalPoured / totalPourTime : null

  const valveRecipe = recipe.steps.some((s) => s.kind === 'openValve' || s.valve === 'closed')
  let drawdown: number | null = null
  let expectedDrawdown: number | null = null
  // Finish was tapped (almost) right after the last pour, so the total time doesn't include the drawdown.
  let drawdownMissing = false
  const lastSegment = segments[segments.length - 1]
  if (valveRecipe) {
    const open = [...recipe.steps].reverse().find((s) => s.kind === 'openValve')
    if (open) {
      drawdown = input.totalTime - open.time
      expectedDrawdown = recipe.targetTime - open.time
    }
  } else if (lastSegment && input.totalTime - lastSegment.end < 5) {
    drawdownMissing = true
  } else if (lastSegment) {
    drawdown = input.totalTime - lastSegment.end
    const planned = pourSteps(recipe)
    const last = planned[planned.length - 1]
    if (last?.target != null) {
      const previousTarget = planned.length > 1 ? planned[planned.length - 2].target ?? 0 : 0
      const idealFlow = Math.max((recipe.flowMin + recipe.flowMax) / 2, 1)
      expectedDrawdown = Math.max(recipe.targetTime - (last.time + (last.target - previousTarget) / idealFlow), 20)
    }
  }

  const bloomStep = recipe.steps.find((s) => s.kind === 'bloom')
  let bloomRatio: number | null = null
  let bloomDuration: number | null = null
  if (bloomStep?.target != null && input.dose > 0) {
    const actual = pours[0]?.reached ?? bloomStep.target
    bloomRatio = actual / input.dose
    const planned = pourSteps(recipe)
    if (pours.length > 1) bloomDuration = pours[1].actualStart ?? pours[1].step.time
    else if (planned.length > 1) bloomDuration = planned[1].time
  }

  // Signals (total time is only trusted when the drawdown was recorded)
  const timeLong = !drawdownMissing && timeDelta > tolerance
  const timeShort = !drawdownMissing && timeDelta < -tolerance
  const timeVeryOff = !drawdownMissing && Math.abs(timeDelta) > tolerance * 2
  const drawdownSlow = drawdown != null && expectedDrawdown != null && drawdown > expectedDrawdown + 25
  const drawdownFast = drawdown != null && expectedDrawdown != null && drawdown < expectedDrawdown - 25
  const flowFast = averageFlow != null && averageFlow > recipe.flowMax * 1.15
  const flowSlow = averageFlow != null && averageFlow < recipe.flowMin * 0.85
  const roastIndex = input.roastLevel != null ? indexOfRoast(input.roastLevel) : null
  const tempLow = input.waterTemp > 0 &&
    (input.waterTemp < recipe.temperature - 2.5 || ((roastIndex ?? 2) <= 1 && input.waterTemp < 92))
  const tempHigh = input.waterTemp > 0 &&
    (input.waterTemp > recipe.temperature + 2.5 || ((roastIndex ?? 0) >= 3 && input.waterTemp > 93))
  const targetRatio = recipeRatio(recipe)
  const ratioLow = ratio > 0 && ratio < targetRatio - 0.7
  const ratioHigh = ratio > 0 && ratio > targetRatio + 0.7
  const bloomSmall = bloomRatio != null && bloomRatio < 1.8
  const bloomShort = bloomDuration != null && bloomDuration < 25
  const tooFresh = input.daysOffRoast != null && input.daysOffRoast < 4
  const stale = input.daysOffRoast != null && input.daysOffRoast > 45
  const filterSlowish = input.filterFlow === 'slow' || input.filterFlow === 'medium'
  const filterFast = input.filterFlow === 'fast'

  // MARK: Findings
  const findings: Finding[] = []
  const planned = `${mmss(input.totalTime)} vs ${mmss(recipe.targetTime)} planned.`
  if (drawdownMissing) {
    findings.push({ level: 'info', title: 'Drawdown not recorded',
      detail: 'Finish was tapped right after the last pour. Tap Finish when the bed is dry so total time and drawdown can be analysed.' })
  } else if (Math.abs(timeDelta) <= tolerance) {
    findings.push({ level: 'good', title: 'Brew time on target', detail: planned })
  } else {
    findings.push({ level: 'warning',
      title: timeLong ? `Brew ran long (+${Math.trunc(timeDelta)} s)` : `Brew finished fast (−${Math.trunc(-timeDelta)} s)`,
      detail: `${planned} Contact time is one of the biggest extraction levers.` })
  }
  if (drawdown != null && expectedDrawdown != null) {
    if (drawdownSlow) {
      findings.push({ level: 'warning', title: 'Slow drawdown',
        detail: `${mmss(drawdown)} after the last pour (expected about ${mmss(expectedDrawdown)}). Usually caused by a fine grind, lots of fines, a slow paper or too much agitation at the end.` })
    } else if (drawdownFast) {
      findings.push({ level: 'info', title: 'Fast drawdown',
        detail: `${mmss(drawdown)} after the last pour (expected about ${mmss(expectedDrawdown)}). The water passed through quickly, so there was less contact time.` })
    }
  }
  if (bloomRatio != null) {
    findings.push(bloomSmall
      ? { level: 'warning', title: `Small bloom (${fmt1(bloomRatio)}× dose)`, detail: 'Aim for 2–3× the coffee weight so that all grounds are wet and degas evenly.' }
      : { level: 'good', title: `Bloom ${fmt1(bloomRatio)}× dose`, detail: 'Enough water to saturate the bed.' })
  }
  if (bloomDuration != null && bloomShort) {
    findings.push({ level: 'info', title: `Short bloom (${Math.trunc(bloomDuration)} s)`, detail: '30–45 s gives CO₂ time to escape so water can extract evenly.' })
  }
  for (const pour of pours) {
    const label = pour.step.kind === 'bloom' ? 'Bloom' : `Pour ${pour.number}`
    if (pour.actualStart == null) {
      findings.push({ level: 'info', title: `${label} not detected`, detail: `No clear pour around ${mmss(pour.step.time)}.` })
      continue
    }
    const sd = startDelta(pour)
    if (sd != null && Math.abs(sd) > 5 && pour.step.time > 0) {
      findings.push({ level: 'info', title: `${label} started ${roundHalfAway(Math.abs(sd))} s ${sd > 0 ? 'late' : 'early'}`,
        detail: `Planned at ${mmss(pour.step.time)}, started at ${mmss(pour.actualStart)}.` })
    }
    const wd = weightDelta(pour)
    if (wd != null) {
      const weightTolerance = Math.max(3, pour.target * 0.04)
      const reached = roundHalfAway(pour.reached ?? 0)
      if (wd > weightTolerance) {
        findings.push({ level: 'warning', title: `${label} overpoured by ${roundHalfAway(wd)} g`,
          detail: `Reached ${reached} g, target ${Math.trunc(pour.target)} g. Try a bigger ping buffer in Settings.` })
      } else if (wd < -weightTolerance) {
        findings.push({ level: 'info', title: `${label} underpoured by ${roundHalfAway(Math.abs(wd))} g`,
          detail: `Reached ${reached} g, target ${Math.trunc(pour.target)} g.` })
      }
    }
  }
  if (averageFlow != null) {
    const range = `${Math.trunc(recipe.flowMin)}–${Math.trunc(recipe.flowMax)} g/s`
    if (flowFast) findings.push({ level: 'warning', title: `Fast pours (${fmt1(averageFlow)} g/s)`, detail: `The recipe suggests ${range}. Fast, high pours add agitation and can dig channels.` })
    else if (flowSlow) findings.push({ level: 'info', title: `Slow pours (${fmt1(averageFlow)} g/s)`, detail: `The recipe suggests ${range}. Very gentle pours add little agitation and the slurry cools down.` })
    else findings.push({ level: 'good', title: `Pour rate on point (${fmt1(averageFlow)} g/s)`, detail: `Within the recipe's ${range}.` })
  }
  if (input.usedScale) {
    const delta = input.finalWeight - recipe.water
    if (Math.abs(delta) > Math.max(4, recipe.water * 0.02)) {
      findings.push({ level: 'warning', title: `Total water ${delta > 0 ? 'over' : 'under'} by ${roundHalfAway(Math.abs(delta))} g`,
        detail: `Brewed at 1:${fmt1(ratio)} instead of ${ratioText(recipe)}. More water = weaker but more extracted. Less water = stronger.` })
    } else {
      findings.push({ level: 'good', title: `Ratio 1:${fmt1(ratio)}`, detail: `Right on the recipe's ${ratioText(recipe)}.` })
    }
  }
  if (input.waterTemp > 0) {
    const temp = Math.trunc(input.waterTemp)
    if (roastIndex != null && roastIndex <= 1 && input.waterTemp < 92) {
      findings.push({ level: 'warning', title: 'Cool water for a light roast', detail: `Light roasts are dense and extract best at 93–100 °C. You used ${temp} °C.` })
    } else if (roastIndex != null && roastIndex >= 3 && input.waterTemp > 93) {
      findings.push({ level: 'warning', title: 'Hot water for a dark roast', detail: `Dark roasts extract easily. 83–90 °C keeps bitterness down. You used ${temp} °C.` })
    } else if (Math.abs(input.waterTemp - recipe.temperature) > 2.5) {
      findings.push({ level: 'info', title: `Water ${temp} °C (recipe ${Math.trunc(recipe.temperature)} °C)`, detail: 'Hotter water extracts more. Cooler water extracts less.' })
    }
  }
  if (input.daysOffRoast != null) {
    if (tooFresh) findings.push({ level: 'info', title: `Very fresh beans (${input.daysOffRoast} days)`, detail: 'Trapped CO₂ pushes water away and causes uneven extraction. Light roasts often peak 7–21 days after roasting.' })
    else if (stale) findings.push({ level: 'info', title: `Beans are ${input.daysOffRoast} days off roast`, detail: 'Aromatics fade over time, so cups get flatter and more papery.' })
  }
  if (input.filterIdealRoast != null && roastIndex != null) {
    if (input.filterIdealRoast === 'dark' && roastIndex <= 1) {
      findings.push({ level: 'info', title: 'Dark-roast paper with a light roast', detail: `${input.filterName} is tuned for dark roasts at about 83 °C. With light roasts, a T-92 or T-90 usually extracts better.` })
    } else if (input.filterIdealRoast === 'light' && roastIndex >= 3) {
      findings.push({ level: 'info', title: 'Light-roast paper with a dark roast', detail: `${input.filterName} is tuned for light roasts. A T-83 or T-90 brings more body and less harshness to darker roasts.` })
    }
  }
  if (input.grinder == null) {
    findings.push({ level: 'info', title: 'No grinder selected', detail: 'Add your grinder in Gear and log the setting so suggestions can say exactly how many clicks to change.' })
  } else if (input.grinder.currentValue == null) {
    findings.push({ level: 'info', title: 'Grind setting not logged', detail: 'Log the grind setting so suggestions can give you an exact number.' })
  }

  // MARK: Extraction lean (data only)
  let over = 0
  let under = 0
  if (timeLong) over += 1
  if (timeShort) under += 1
  if (drawdownSlow) over += 0.5
  if (drawdownFast) under += 0.5
  if (tempHigh) over += 0.5
  if (tempLow) under += 0.5
  if (ratioHigh) over += 0.5
  if (ratioLow) under += 0.5
  if (bloomSmall || bloomShort) under += 0.3
  if (flowFast) over += 0.3
  let lean: ExtractionLean =
    over - under >= 1 ? 'over' : under - over >= 1 ? 'under' : over < 0.5 && under < 0.5 ? 'balanced' : 'unknown'

  const feedback = new Set(input.feedback)
  const taste = tasteSignals(input)
  if (taste.uneven >= 0.5) lean = 'uneven'

  // MARK: Suggestions: every number as a signal, 0.5 where it starts to stand out (Shared/advice.json has the weights)
  const starts = pours.map((p) => (p.step.time > 0 ? startDelta(p) : null)).filter((d): d is number => d != null)
  const offPlan = starts.length ? starts.reduce((sum, d) => sum + Math.abs(d), 0) / starts.length : 0
  const roast = roastIndex ?? 2
  const light = roast === 0 ? 1 : roast === 1 ? 0.7 : 0
  const dark = roast === 4 ? 1 : roast === 3 ? 0.7 : 0
  const temp = input.waterTemp
  const drawdownDelta = drawdown != null && expectedDrawdown != null ? drawdown - expectedDrawdown : 0
  const flow = averageFlow ?? 0
  const better = betterBefore(input)
  const signals: Signals = {
    ...taste,
    ...learnedSignals(input),
    timeShort: drawdownMissing ? 0 : ramp(-timeDelta, tolerance * 0.5, tolerance * 1.5),
    timeLong: drawdownMissing ? 0 : ramp(timeDelta, tolerance * 0.5, tolerance * 1.5),
    drawdownFast: ramp(-drawdownDelta, 10, 40),
    drawdownSlow: ramp(drawdownDelta, 10, 40),
    flowFast: ramp(flow / recipe.flowMax, 1, 1.3),
    flowSlow: averageFlow != null ? ramp(1 - flow / recipe.flowMin, 0, 0.3) : 0,
    pourTiming: ramp(offPlan, 3, 11),
    bloomPoor: Math.max(bloomRatio != null ? ramp(2.1 - bloomRatio, 0, 0.6) : 0, bloomDuration != null ? ramp(30 - bloomDuration, 0, 10) : 0),
    tempLow: temp > 0 ? Math.max(ramp(recipe.temperature - temp, 1, 4), roast <= 1 ? ramp(94 - temp, 0, 4) : 0) : 0,
    tempHigh: temp > 0 ? Math.max(ramp(temp - recipe.temperature, 1, 4), roast >= 3 ? ramp(temp, 91, 95) : 0) : 0,
    hotWater: temp > 0 ? ramp(temp, 97, 99) : 1,
    coolWater: temp > 0 ? ramp(90 - temp, 0, 4) : 1,
    ratioLow: ratio > 0 ? ramp(targetRatio - ratio, 0.2, 1.2) : 0,
    ratioHigh: ratio > 0 ? ramp(ratio - targetRatio, 0.2, 1.2) : 0,
    yieldLow: input.extraction != null ? ramp(19 - input.extraction, 0, 2) : 0,
    yieldHigh: input.extraction != null ? ramp(input.extraction - 21, 0, 2) : 0,
    strengthLow: input.tds != null ? ramp(1.25 - input.tds, 0, 0.2) : 0,
    strengthHigh: input.tds != null ? ramp(input.tds - 1.4, 0, 0.2) : 0,
    light, dark,
    natural: input.process === 'natural' || input.process === 'anaerobic' ? 1 : 0,
    fresh: input.daysOffRoast != null ? ramp(6 - input.daysOffRoast, 0, 4) : 0,
    stale: input.daysOffRoast != null ? ramp(input.daysOffRoast, 30, 60) : 0,
    filterFast: filterFast ? 1 : 0,
    filterSlow: input.filterFlow === 'slow' ? 1 : input.filterFlow === 'medium' ? 0.5 : 0,
    paperForDark: input.filterIdealRoast === 'dark' ? 1 : 0,
    paperForLight: input.filterIdealRoast === 'light' ? 1 : 0,
    waterLogged: input.waterLogged ? 1 : 0,
    fourSix: recipe.id.startsWith('kasuya-46') ? 1 : 0,
    immersion: recipe.steps.some((s) => s.valve === 'closed') ? 1 : 0,
    betterBefore: better?.signal ?? 0,
  }

  const drawdownText = drawdown != null && expectedDrawdown != null ? `Drawdown ${mmss(drawdown)}, about ${mmss(expectedDrawdown)} expected` : null
  const off = `${mmss(input.totalTime)}, ${Math.trunc(Math.abs(timeDelta))} s ${timeDelta > 0 ? 'longer' : 'faster'} than planned`
  const reasons: Record<string, string | null> = {
    ...commonReasons(input),
    timeShort: `Brew took ${off}`, timeLong: `Brew took ${off}`,
    drawdownFast: drawdownText, drawdownSlow: drawdownText,
    flowFast: `Average pour rate ${fmt1(flow)} g/s`, flowSlow: `Average pour rate ${fmt1(flow)} g/s`,
    pourTiming: `Pours started ${roundHalfAway(offPlan)} s off the plan on average`,
    bloomPoor: bloomSmall || !bloomShort ? `Bloom was ${fmt1(bloomRatio ?? 0)}× dose` : `Bloom lasted ${Math.trunc(bloomDuration ?? 0)} s`,
    tempLow: `Water was ${Math.trunc(temp)} °C`, tempHigh: `Water was ${Math.trunc(temp)} °C`,
    ratioLow: `Brewed at 1:${fmt1(ratio)}`, ratioHigh: `Brewed at 1:${fmt1(ratio)}`,
    filterFast: `${input.filterName} drains fast`,
  }

  const words = (tip: string): Words | null => {
    switch (tip) {
      case 'grind-finer': case 'grind-coarser':
        return grindWords(input, tip === 'grind-coarser', timeVeryOff ? 2 : 1, tip === 'grind-coarser'
          ? 'Coarser coffee gives less away and drains faster: less bitter, less harsh.'
          : 'Finer coffee gives more away and slows the water: sweeter, less sour.')
      case 'temp-up': {
        const target = Math.min(Math.max(temp + 3, light > 0 && temp < 92 ? 94 : 0), 100)
        return { title: `Use hotter water: ${Math.trunc(target)} °C`, detail: 'Heat dissolves more sweetness and aroma, without changing the flow.', waterTemp: Math.trunc(target) }
      }
      case 'temp-down': {
        const target = Math.max(Math.min(temp - 3, dark > 0 && temp > 93 ? 90 : 100), 80)
        return { title: `Use cooler water: ${Math.trunc(target)} °C`, detail: `${dark > 0 ? 'Dark roasts dissolve easily and turn harsh when the water is too hot.' : 'Cooler water leaves more of the bitter part behind.'}`, waterTemp: Math.trunc(target) }
      }
      case 'evenness':
        return taste.uneven >= 0.5
          ? { title: 'Even out the extraction', detail: 'Sour and bitter together: water rushes past some of the coffee and stays too long in the rest. Pour gently in the centre, and swirl after the bloom and the last pour so the bed is flat.' }
          : timeLong
            ? { title: 'Even out the extraction', detail: 'Slow but still sour: the water found a channel or the paper clogged, so a finer grind won\'t help. Pour gently in the centre and swirl so the bed is flat.' }
            : { title: 'Even out the extraction', detail: 'Quick but still bitter: usually a channel, or water too hot for this roast. Pour gently in the centre.' }
      case 'fines': return { title: 'Reduce fines', detail: 'Coffee dust clogs the paper and over-extracts. Go a little coarser, or sift the dust out.' }
      case 'bloom': return { title: 'Bloom longer and bigger', detail: 'Use 2–3× the dose in water for 40–45 s, and swirl so nothing stays dry.' }
      case 'ratio-more': return { title: 'Use all of the water', detail: `You stopped short of ${Math.trunc(recipe.water)} g. Less water makes the cup stronger and extracts less.` }
      case 'ratio-less': return { title: `Stop at ${Math.trunc(recipe.water)} g`, detail: 'More water than planned dilutes the cup and keeps pulling out the late, bitter part.' }
      case 'dose-up': return { title: 'Use a bit more coffee', detail: `Strength is mostly the ratio. Try 1 g more (about 1:${fmt1(Math.max(targetRatio - 1, 12))}) with the same water.` }
      case 'ratio-longer': return { title: 'Use a longer ratio', detail: `Try about 1:${fmt1(targetRatio + 1)}: the same coffee with more water, or 1 g less coffee.` }
      case 'steep-longer': return { title: 'Steep longer', detail: 'Open the valve 20–30 s later: stronger, and more extracted.' }
      case 'steep-shorter': return { title: 'Steep shorter', detail: 'Open the valve 20–30 s earlier: lighter, and less bitter.' }
      case '46-sweet': return { title: 'Shift the 4:6 balance toward sweetness', detail: 'The first 40 % set the balance. Make the first pour smaller and the second larger (e.g. 50 g, then 70 g).' }
      case '46-more': return { title: 'Split the last 60 % into more pours', detail: 'In 4:6 the number of pours after the first two sets the strength. One more makes it stronger.' }
      case '46-fewer': return { title: 'Use fewer pours for the last 60 %', detail: 'In 4:6 two larger pours instead of three give a lighter cup.' }
      case 'agitation-up': return { title: 'Add a little agitation', detail: 'Pour a bit faster, or swirl gently after the bloom and the last pour.' }
      case 'gentle': return { title: 'Pour more gently', detail: 'Lower the kettle and keep a thin, steady stream. Hard pours stir up the bed and pull out bitter, drying compounds.' }
      case 'drawdown':
        return { title: 'Speed up the drawdown', detail: `Swirl gently instead of stirring at the end, and stay off the paper walls.${filterSlowish ? ' A faster paper (CAFEC Abaca+, T-92, Hario tabbed or Sibarist FAST) helps too.' : ''}` }
      case 'walls': return { title: 'Pour in the centre and flatten the bed', detail: 'Water poured onto the paper runs past the coffee. Finish with a gentle swirl.' }
      case 'rinse': return { title: 'Rinse the paper well', detail: 'Plenty of hot water takes the paper taste away and heats the brewer.' }
      case 'timing': return { title: 'Stay closer to the pour times', detail: 'Early or late pours change the contact time, so cups differ even at the same grind. Let the sounds call out the next pour.' }
      case 'filter-slower': return { title: 'Try a slower paper', detail: 'CAFEC T-90 or the Hario standard paper keep the water in contact longer.' }
      case 'paper-dark': return { title: 'Use a dark-roast paper', detail: 'CAFEC T-83 (or T-90) gives dark roasts more body and less harshness.' }
      case 'paper-light': return { title: 'Use a light-roast paper', detail: `${input.filterName} is made for dark roasts. CAFEC T-92 or T-90 gets more out of light ones.` }
      case 'fresh': return { title: 'Use fresher beans', detail: 'Aroma and sweetness fade with time, so cups turn flat and bitterness stands out.' }
      case 'rest': return { title: 'Let the beans rest', detail: 'Fresh beans release gas that pushes the water away. Give them a few more days.' }
      case 'water': return { title: 'Check your water', detail: 'Very soft water tastes flat or sour, very hard water dulls the acidity. Aim for about 50–100 ppm hardness.' }
      case 'clean': return { title: 'Clean grinder and brewer', detail: 'Old coffee oils taste bitter and dry, whatever the bean.' }
      case 'clarity': return clarityAdvice(recipe, input)
      case 'history': return better ? historyWords(input, better.brew, 'brew') : null
      default: return null
    }
  }

  const perfect = feedback.has('perfect')
  const sorted = perfect ? [repeatTip(input, 'brew')] : toSuggestions(rankTips('filter', signals), signals, reasons, words, better)
  const suggestedGrind = perfect ? input.grinder?.currentValue ?? null : nextGrind(sorted)
  const sour = taste.sour >= 0.5
  const bitter = taste.bitter >= 0.5

  let headline: string
  if (taste.quiet > 0) headline = 'Tap what you tasted, then the tips get more exact.'
  else if (taste.untasted) {
    headline = lean === 'balanced' ? 'Everything went to plan. Now taste it and tell BrewCurve how it was.'
      : lean === 'over' ? 'The data leans over-extracted: watch for bitterness.'
        : lean === 'under' ? 'The data leans under-extracted: watch for sourness.'
          : 'Taste it and tell BrewCurve how it was to get tailored tips.'
  } else if (perfect) headline = 'Nailed it. These settings are your reference for this coffee.'
  else if (lean === 'uneven') headline = 'Sour and bitter at the same time points to uneven extraction.'
  else if (sour && lean === 'under') headline = 'Under-extracted: the brew data agrees with the sourness.'
  else if (bitter && lean === 'over') headline = 'Over-extracted: the brew data agrees with the bitterness.'
  else if (sour || bitter) headline = "Here's what to change next time, most impactful first."
  else headline = 'A few tweaks for next time.'

  return {
    pours,
    findings: findings.map((f, i) => ({ f, i })).sort((a, b) => LEVEL_ORDER[b.f.level] - LEVEL_ORDER[a.f.level] || a.i - b.i).map((x) => x.f),
    suggestions: sorted,
    lean,
    headline,
    suggestedGrind,
  }
}

const isCoarser = (spec: GrinderSpec, a: number, than: number) => (spec.finerIsLower ? a > than : a < than)

/**
 * If an earlier brew at a setting in the requested direction went too far the other way,
 * split the difference instead of jumping a full step.
 */
export function bracketed(coarser: boolean, current: number, grinder: GrinderContext, history: PastBrew[]): number | null {
  const spec = grinder.spec
  const candidates = history.flatMap((past) => {
    const value = past.grindValue
    if (value == null || value === current) return []
    if (coarser) return isCoarser(spec, value, current) && (past.feedback.includes('sour') || past.feedback.includes('weak')) ? [value] : []
    return !isCoarser(spec, value, current) && (past.feedback.includes('bitter') || past.feedback.includes('astringent')) ? [value] : []
  })
  if (!candidates.length) return null
  const nearest = candidates.reduce((a, b) => (Math.abs(b - current) < Math.abs(a - current) ? b : a))
  const mid = roundHalfAway((current + nearest) / 2 / spec.step) * spec.step
  return mid === current || mid === nearest ? null : mid
}

export type Words = Pick<Suggestion, 'title' | 'detail'> & Partial<Suggestion>

/** Reasons that read the same for filter and espresso. */
export function commonReasons(input: AnalysisInput): Record<string, string | null> {
  const days = input.daysOffRoast != null ? `${input.daysOffRoast} days off roast` : null
  const extraction = input.extraction != null ? `Extraction ${fmt1(input.extraction)} %` : null
  const strength = input.tds != null ? `Strength ${input.tds.toFixed(2)} %` : null
  return {
    fresh: days, stale: days, yieldLow: extraction, yieldHigh: extraction, strengthLow: strength, strengthHigh: strength,
    helpedFiner: 'Finer got this bean more stars before', helpedCoarser: 'Coarser got this bean more stars before',
    helpedHotter: 'Hotter water got this bean more stars before', helpedCooler: 'Cooler water got this bean more stars before',
    helpedLonger: 'More water got this bean more stars before', helpedShorter: 'Less water got this bean more stars before',
    sameElsewhere: 'Your other beans tasted like this lately',
  }
}

/**
 * The next grind in numbers: where this bean was best, else between two brews that were off in opposite ways, else as far as this bean's own times say,
 * else a step (half a step when the cup was good already).
 */
export function grindWords(input: AnalysisInput, coarser: boolean, steps: number, why: string): Words {
  const direction = coarser ? 'coarser' : 'finer'
  const grinder = input.grinder
  if (!grinder) return { title: `Grind ${direction}`, detail: `Make a small step ${direction}. ${why} Add your grinder in Gear to get exact numbers.` }
  const { spec, currentValue: value } = grinder
  if (value == null) {
    return { title: `Grind ${direction}`, detail: `Move your ${grinder.name} about ${formatGrindDelta(spec, spec.adjustStep * steps)} ${direction}. Log the setting next time for exact numbers. ${why}` }
  }
  const best = betterBefore(input)?.brew.grindValue ?? null
  const known = best != null && best !== value && isCoarser(spec, best, value) === coarser ? best : null
  const between = bracketed(coarser, value, grinder, input.history.filter((h) => h.recipeId === input.recipe.id))
  const timed = known == null && between == null ? grindForTime(input, coarser) : null
  const small = (input.score ?? 0) >= 4.3 && steps === 1 ? 0.5 : steps
  let target = known ?? between ?? timed?.target ?? adjustGrind(spec, value, coarser, small)
  if (target === value) target = adjustGrind(spec, value, coarser, 1)
  return {
    title: `Grind ${direction}: ${formatGrind(spec, target)}`,
    detail: `Go from ${formatGrind(spec, value)} to ${formatGrind(spec, target)} on your ${grinder.name}. ${why}`,
    grindTarget: target,
    evidence: known != null ? ['Your best cup of this bean was there']
      : between != null ? ['Between two of your brews that were off in opposite ways']
      : timed ? [`${formatGrindDelta(spec, spec.adjustStep)} make about ${roundHalfAway(timed.secondsPerStep)} s with this bean`] : [],
  }
}

export function historyWords(input: AnalysisInput, best: PastBrew, cup: string): Words | null {
  if (!input.grinder || best.grindValue == null) return null
  const grind = formatGrind(input.grinder.spec, best.grindValue)
  return {
    title: `Your best ${cup} of this bean: ${grind}`,
    detail: `On ${formatDate(best.date)} it got ${best.rating}★ at ${grind} (${mmss(best.totalTime)}).`,
  }
}

export function repeatTip(input: AnalysisInput, cup: string): Suggestion {
  const at = input.grinder?.currentValue != null ? ` at ${formatGrind(input.grinder.spec, input.grinder.currentValue)}` : ''
  return {
    key: 'repeat', title: 'Repeat it', priority: 100, evidence: [], grindTarget: null, waterTemp: null,
    detail: `This ${cup} is saved as your reference${at}. BrewCurve will suggest the same settings next time you use this bean.`,
  }
}

/** "Flat" cup: point to a clearer recipe for the same brewer (never the one just brewed) and/or a fast paper. */
export function clarityAdvice(recipe: Recipe, input: AnalysisInput): { title: string; detail: string } | null {
  const alternative = clearerAlternative(recipe, input.alternatives ?? [])
  const paper = input.filterFlow === 'fast' ? null : 'A fast paper like CAFEC T-92 or Abaca+ brings out brighter, more defined flavours.'
  if (!alternative) return paper ? { title: 'Try a faster paper', detail: paper } : null
  const by = alternative.author ? ` by ${alternative.author}` : ''
  return {
    title: `Try ${alternative.name} for more clarity`,
    detail: `${alternative.name}${by} is cleaner and brighter than ${recipe.name}.${paper ? ` ${paper}` : ''}`,
  }
}
