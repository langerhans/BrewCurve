import { formatDate, mmss, roundHalfAway } from '../domain/format'
import { num, num1, tr } from '../domain/lang'
import {
  type FilterFlow, type GrinderSpec, type MachineSample, type ProcessMethod, type RoastLevel, type TasteAspect, type TasteFeedback, type WeightSample,
  adjustGrind, formatGrind, formatGrindDelta, roastIndex as indexOfRoast,
} from '../domain/models'
import { pourSteps, ratio as recipeRatio, ratioText, isPour, type Recipe, type RecipeStep } from '../domain/recipe'
import { clearerAlternative } from '../domain/recipeFilter'
import { beanPhase } from '../domain/beanAge'
import { ageSignals, betterBefore, grindForTime, learnedSignals, nextGrind, ramp, rankTips, tasteSignals, toSuggestions, type Signals } from './advice'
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
  const filterSlowish = input.filterFlow === 'slow' || input.filterFlow === 'medium'
  const filterFast = input.filterFlow === 'fast'

  // MARK: Findings
  const findings: Finding[] = []
  const find = (level: Finding['level'], key: string, args: Args = {}) => { findings.push({ level, ...text(`findings.${key}`, args) }) }
  const times = { time: mmss(input.totalTime), planned: mmss(recipe.targetTime), seconds: Math.trunc(Math.abs(timeDelta)) }
  if (drawdownMissing) find('info', 'drawdown-missing')
  else if (Math.abs(timeDelta) <= tolerance) find('good', 'time-good', times)
  else find('warning', timeLong ? 'time-long' : 'time-short', times)
  if (drawdown != null && expectedDrawdown != null) {
    const drained = { time: mmss(drawdown), expected: mmss(expectedDrawdown) }
    if (drawdownSlow) find('warning', 'drawdown-slow', drained)
    else if (drawdownFast) find('info', 'drawdown-fast', drained)
  }
  if (bloomRatio != null) find(bloomSmall ? 'warning' : 'good', bloomSmall ? 'bloom-small' : 'bloom-good', { ratio: num1(bloomRatio) })
  if (bloomDuration != null && bloomShort) find('info', 'bloom-short', { seconds: Math.trunc(bloomDuration) })
  for (const pour of pours) {
    const name = pour.step.kind === 'bloom' ? tr('findings.bloom-name') : tr('findings.pour-name', { number: pour.number })
    if (pour.actualStart == null) {
      find('info', 'pour-missing', { pour: name, time: mmss(pour.step.time) })
      continue
    }
    const sd = startDelta(pour)
    if (sd != null && Math.abs(sd) > 5 && pour.step.time > 0) {
      find('info', sd > 0 ? 'pour-late' : 'pour-early',
        { pour: name, seconds: roundHalfAway(Math.abs(sd)), planned: mmss(pour.step.time), time: mmss(pour.actualStart) })
    }
    const wd = weightDelta(pour)
    if (wd != null) {
      const weightTolerance = Math.max(3, pour.target * 0.04)
      const amounts = { pour: name, grams: roundHalfAway(Math.abs(wd)), reached: roundHalfAway(pour.reached ?? 0), target: Math.trunc(pour.target) }
      if (wd > weightTolerance) find('warning', 'pour-over', amounts)
      else if (wd < -weightTolerance) find('info', 'pour-under', amounts)
    }
  }
  if (averageFlow != null) {
    find(flowFast ? 'warning' : flowSlow ? 'info' : 'good', flowFast ? 'flow-fast' : flowSlow ? 'flow-slow' : 'flow-good',
      { flow: num1(averageFlow), range: `${Math.trunc(recipe.flowMin)}–${Math.trunc(recipe.flowMax)} g/s` })
  }
  if (input.usedScale) {
    const delta = input.finalWeight - recipe.water
    const amounts = { grams: roundHalfAway(Math.abs(delta)), ratio: num1(ratio), planned: ratioText(recipe) }
    if (Math.abs(delta) > Math.max(4, recipe.water * 0.02)) find('warning', delta > 0 ? 'water-over' : 'water-under', amounts)
    else find('good', 'ratio-good', amounts)
  }
  if (input.waterTemp > 0) {
    const temps = { temp: Math.trunc(input.waterTemp), planned: Math.trunc(recipe.temperature) }
    if (roastIndex != null && roastIndex <= 1 && input.waterTemp < 92) find('warning', 'temp-cool-light', temps)
    else if (roastIndex != null && roastIndex >= 3 && input.waterTemp > 93) find('warning', 'temp-hot-dark', temps)
    else if (Math.abs(input.waterTemp - recipe.temperature) > 2.5) find('info', 'temp-off', temps)
  }
  if (input.daysOffRoast != null) {
    const phase = beanPhase(input.daysOffRoast)
    if (phase === 'resting' || phase === 'old') find('info', `beans-${phase}`, { days: input.daysOffRoast })
  }
  if (input.filterIdealRoast != null && roastIndex != null) {
    if (input.filterIdealRoast === 'dark' && roastIndex <= 1) find('info', 'paper-for-dark', { paper: input.filterName })
    else if (input.filterIdealRoast === 'light' && roastIndex >= 3) find('info', 'paper-for-light', { paper: input.filterName })
  }
  if (input.grinder == null) find('info', 'no-grinder')
  else if (input.grinder.currentValue == null) find('info', 'grind-not-logged')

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
    ...ageSignals(input.daysOffRoast),
    filterFast: filterFast ? 1 : 0,
    filterSlow: input.filterFlow === 'slow' ? 1 : input.filterFlow === 'medium' ? 0.5 : 0,
    paperForDark: input.filterIdealRoast === 'dark' ? 1 : 0,
    paperForLight: input.filterIdealRoast === 'light' ? 1 : 0,
    waterLogged: input.waterLogged ? 1 : 0,
    fourSix: recipe.id.startsWith('kasuya-46') ? 1 : 0,
    immersion: recipe.steps.some((s) => s.valve === 'closed') ? 1 : 0,
    betterBefore: better?.signal ?? 0,
  }

  const drained = drawdown != null && expectedDrawdown != null
    ? tr('why.drawdown', { time: mmss(drawdown), expected: mmss(expectedDrawdown) }) : null
  const took = tr(timeDelta > 0 ? 'why.brew-longer' : 'why.brew-faster', times)
  const pourRate = tr('why.flow', { flow: num1(flow) })
  const waterTemp = tr('why.water-temp', { temp: Math.trunc(temp) })
  const brewedAt = tr('why.ratio', { ratio: num1(ratio) })
  const reasons: Record<string, string | null> = {
    ...commonReasons(input),
    timeShort: took, timeLong: took,
    drawdownFast: drained, drawdownSlow: drained,
    flowFast: pourRate, flowSlow: pourRate,
    pourTiming: tr('why.pourTiming', { seconds: roundHalfAway(offPlan) }),
    bloomPoor: bloomSmall || !bloomShort ? tr('why.bloom-ratio', { ratio: num1(bloomRatio ?? 0) }) : tr('why.bloom-time', { seconds: Math.trunc(bloomDuration ?? 0) }),
    tempLow: waterTemp, tempHigh: waterTemp,
    ratioLow: brewedAt, ratioHigh: brewedAt,
    filterFast: tr('why.filterFast', { paper: input.filterName }),
  }

  // The words are in Shared/lang. Here is only what a tip needs beyond them: its numbers, and which detail fits.
  const words = (tip: string): Words | null => {
    const say = (args: Args = {}, detail = 'detail') => text(`tips.${tip}`, args, detail)
    switch (tip) {
      case 'grind-finer': case 'grind-coarser':
        return grindWords(input, tip === 'grind-coarser', timeVeryOff ? 2 : 1, tr(`tips.${tip}.why`))
      case 'temp-up': {
        const target = Math.trunc(Math.min(Math.max(temp + 3, light > 0 && temp < 92 ? 94 : 0), 100))
        return { ...say({ temp: target }), waterTemp: target }
      }
      case 'temp-down': {
        const target = Math.trunc(Math.max(Math.min(temp - 3, dark > 0 && temp > 93 ? 90 : 100), 80))
        return { ...say({ temp: target }, dark > 0 ? 'detail-dark' : 'detail'), waterTemp: target }
      }
      case 'evenness': return say({}, taste.uneven >= 0.5 ? 'detail-uneven' : timeLong ? 'detail-slow' : 'detail')
      case 'drawdown': return say({}, filterSlowish ? 'detail-slow-paper' : 'detail')
      case 'dose-up': return say({ ratio: num1(Math.max(targetRatio - 1, 12)) })
      case 'ratio-longer': return say({ ratio: num1(targetRatio + 1) })
      case 'clarity': return clarityAdvice(recipe, input)
      case 'history': return better ? historyWords(input, better.brew, 'tips') : null
      default: return say({ water: Math.trunc(recipe.water), paper: input.filterName })
    }
  }

  const perfect = feedback.has('perfect')
  const sorted = perfect ? [repeatTip(input, 'tips')] : toSuggestions(rankTips('filter', signals), signals, reasons, words, better)
  const suggestedGrind = perfect ? input.grinder?.currentValue ?? null : nextGrind(sorted)
  const sour = taste.sour >= 0.5
  const bitter = taste.bitter >= 0.5

  const headline = tr(`headline.${
    taste.quiet > 0 ? 'quiet'
    : taste.untasted ? (lean === 'balanced' || lean === 'over' || lean === 'under' ? `untasted-${lean}` : 'untasted')
    : perfect ? 'perfect'
    : lean === 'uneven' ? 'uneven'
    : sour && lean === 'under' ? 'sour-under'
    : bitter && lean === 'over' ? 'bitter-over'
    : sour || bitter ? 'change' : 'tweaks'}`)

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

type Args = Record<string, string | number>

/** Title and detail of one entry in Shared/lang. `detail`: which of its details, where it has several. */
export const text = (path: string, args: Args = {}, detail = 'detail'): { title: string; detail: string } =>
  ({ title: tr(`${path}.title`, args), detail: tr(`${path}.${detail}`, args) })

/** Reasons that read the same for filter and espresso. */
export function commonReasons(input: AnalysisInput): Record<string, string | null> {
  const days = input.daysOffRoast != null ? tr('why.days', { days: input.daysOffRoast }) : null
  const extraction = input.extraction != null ? tr('why.extraction', { value: num1(input.extraction) }) : null
  const strength = input.tds != null ? tr('why.strength', { value: num(input.tds.toFixed(2)) }) : null
  const learned = ['helpedFiner', 'helpedCoarser', 'helpedHotter', 'helpedCooler', 'helpedLonger', 'helpedShorter', 'sameElsewhere']
  return {
    fresh: days, stale: days, yieldLow: extraction, yieldHigh: extraction, strengthLow: strength, strengthHigh: strength,
    ...Object.fromEntries(learned.map((name) => [name, tr(`why.${name}`)])),
  }
}

/**
 * The next grind in numbers: where this bean was best, else between two brews that were off in opposite ways, else as far as this bean's own times say,
 * else a step (half a step when the cup was good already).
 */
export function grindWords(input: AnalysisInput, coarser: boolean, steps: number, why: string): Words {
  const path = coarser ? 'tips.grind-coarser' : 'tips.grind-finer'
  const grinder = input.grinder
  if (!grinder) return { title: tr(`${path}.title-no-number`), detail: tr(`${path}.detail-no-grinder`, { why }) }
  const { spec, currentValue: value } = grinder
  if (value == null) {
    return { title: tr(`${path}.title-no-number`),
      detail: tr(`${path}.detail-not-logged`, { grinder: grinder.name, step: formatGrindDelta(spec, spec.adjustStep * steps), why }) }
  }
  const best = betterBefore(input)?.brew.grindValue ?? null
  const known = best != null && best !== value && isCoarser(spec, best, value) === coarser ? best : null
  const between = bracketed(coarser, value, grinder, input.history.filter((h) => h.recipeId === input.recipe.id))
  const timed = known == null && between == null ? grindForTime(input, coarser) : null
  const small = (input.score ?? 0) >= 4.3 && steps === 1 ? 0.5 : steps
  let target = known ?? between ?? timed?.target ?? adjustGrind(spec, value, coarser, small)
  if (target === value) target = adjustGrind(spec, value, coarser, 1)
  return {
    ...text(path, { from: formatGrind(spec, value), to: formatGrind(spec, target), grinder: grinder.name, why }),
    grindTarget: target,
    evidence: known != null ? [tr('why.best-cup')]
      : between != null ? [tr('why.between')]
      : timed ? [tr('why.timed', { step: formatGrindDelta(spec, spec.adjustStep), seconds: roundHalfAway(timed.secondsPerStep) })] : [],
  }
}

/** `section`: "tips" for a brew, "espresso-tips" for a shot. */
export function historyWords(input: AnalysisInput, best: PastBrew, section: string): Words | null {
  if (!input.grinder || best.grindValue == null) return null
  return text(`${section}.history`, {
    grind: formatGrind(input.grinder.spec, best.grindValue), date: formatDate(best.date), stars: num(String(best.rating)), time: mmss(best.totalTime),
  })
}

export function repeatTip(input: AnalysisInput, section: string): Suggestion {
  const value = input.grinder?.currentValue
  const words = input.grinder && value != null
    ? text(`${section}.repeat`, { grind: formatGrind(input.grinder.spec, value) }, 'detail-grind') : text(`${section}.repeat`)
  return { key: 'repeat', ...words, priority: 100, evidence: [], grindTarget: null, waterTemp: null }
}

/** "Flat" cup: point to a clearer recipe for the same brewer (never the one just brewed) and/or a fast paper. */
export function clarityAdvice(recipe: Recipe, input: AnalysisInput): { title: string; detail: string } | null {
  const alternative = clearerAlternative(recipe, input.alternatives ?? [])
  const paper = input.filterFlow === 'fast' ? null : tr('tips.clarity.paper')
  if (!alternative) return paper ? { title: tr('tips.clarity.title-paper'), detail: paper } : null
  const { title, detail } = text('tips.clarity', { recipe: alternative.name, author: alternative.author ?? '', brewed: recipe.name },
    alternative.author ? 'detail-author' : 'detail')
  return { title, detail: paper ? `${detail} ${paper}` : detail }
}
