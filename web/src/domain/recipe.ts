import { roundHalfAway } from './format'
import { num1 } from './lang'

// Port of Recipe.swift / Recipe.kt. JSON field names are identical, so recipes.json is shared by all platforms.

export type BrewMethod = 'v60' | 'switch' | 'kalita' | 'universal' | 'espresso'
export const BREW_METHODS: BrewMethod[] = ['v60', 'switch', 'kalita', 'universal', 'espresso']
export const METHOD_NAMES: Record<BrewMethod, string> = {
  v60: 'V60',
  switch: 'Hario Switch',
  kalita: 'Flat bottom',
  universal: 'Any pour-over',
  espresso: 'Espresso',
}

export type StepKind = 'bloom' | 'pour' | 'swirl' | 'stir' | 'closeValve' | 'openValve' | 'remove' | 'preinfuse' | 'extract'
export const STEP_KINDS: StepKind[] = ['bloom', 'pour', 'swirl', 'stir', 'closeValve', 'openValve', 'remove', 'preinfuse', 'extract']
export const STEP_TITLES: Record<StepKind, string> = {
  bloom: 'Bloom',
  pour: 'Pour',
  swirl: 'Swirl',
  stir: 'Stir',
  closeValve: 'Close valve',
  openValve: 'Open valve',
  remove: 'Remove dripper',
  preinfuse: 'Pre-infusion',
  extract: 'Extract',
}
/** Steps with a cumulative weight target on the scale. */
export const isPour = (kind: StepKind): boolean => kind === 'bloom' || kind === 'pour' || kind === 'extract'
export const isEspresso = (recipe: { method: BrewMethod } | null | undefined): boolean => recipe?.method === 'espresso'

export type ValveState = 'open' | 'closed'

/** How the water goes on the bed: in circles, or straight down in the middle. */
export type PourStyle = 'circular' | 'straight'

/** The step's own setting, otherwise what its note says; in circles when the recipe says nothing. */
export function pourStyle(step: RecipeStep): PourStyle {
  if (step.pour) return step.pour
  const note = step.note ?? ''
  if (/circ|spiral|kreis/i.test(note)) return 'circular'
  return /\b(cent(er|re|ral)|middle|mitt(e|ig)|zentr|straight(?! (away|after)))/i.test(note) ? 'straight' : 'circular'
}

/** Without a scale: whether the recipe has water running at this moment, from 3 seconds before a pour starts. */
export function isPourTime(recipe: Recipe, elapsed: number): boolean {
  const curve = targetCurve(recipe)
  return curve.some(([t, w], i) => i > 0 && w > curve[i - 1][1] && elapsed >= curve[i - 1][0] - 3 && elapsed < t)
}

/**
 * Three start lights before every step and the end of the brew: one more is on with each of the last three seconds,
 * then all are green for a moment.
 */
export function startLights(recipe: Recipe, elapsed: number): { on: number; go: boolean } {
  const times = [...recipe.steps.map((step) => step.time), recipe.targetTime].filter((time) => time > 0)
  if (times.some((time) => elapsed >= time && elapsed - time < 0.9)) return { on: 3, go: true }
  const remaining = Math.min(...times.filter((time) => time > elapsed)) - elapsed
  return { on: remaining <= 3 ? 4 - Math.ceil(remaining) : 0, go: false }
}

/** Whether a step changes the valve position compared to the last set position. */
export function valveChange(recipe: Recipe, stepIndex: number): ValveState | null {
  if (stepIndex <= 0 || stepIndex >= recipe.steps.length) return null
  const current = recipe.steps[stepIndex].valve
  if (!current) return null
  let previous: ValveState | null = null
  for (let i = stepIndex - 1; i >= 0; i--) {
    if (recipe.steps[i].valve) {
      previous = recipe.steps[i].valve ?? null
      break
    }
  }
  if (!previous) return null
  return current !== previous ? current : null
}

export interface RecipeStep {
  kind: StepKind
  /** Start time in seconds from brew start. */
  time: number
  /** Cumulative target weight in grams (pours/blooms only). */
  target?: number | null
  valve?: ValveState | null
  /** How to pour; without it the note decides (`pourStyle`). */
  pour?: PourStyle | null
  note?: string | null
}

export interface TasteProfile {
  acidity: number
  sweetness: number
  body: number
  clarity: number
}

export interface Recipe {
  id: string
  name: string
  author: string
  method: BrewMethod
  summary: string
  /** Plain-language description of how the cup should taste. */
  tasteNotes: string
  taste: TasteProfile
  dose: number
  water: number
  temperature: number
  grind: string
  /** Expected total brew time (incl. drawdown) in seconds. */
  targetTime: number
  /** Healthy average pour rate range in g/s. */
  flowMin: number
  flowMax: number
  steps: RecipeStep[]
  tips: string[]
  isCustom?: boolean | null
  /** Espresso: peak brew pressure in bar the recipe is designed for (e.g. 9, or 6 for turbo shots). */
  pressure?: number | null
}

export const ratio = (recipe: Recipe): number => (recipe.dose > 0 ? recipe.water / recipe.dose : 0)
export const ratioText = (recipe: Recipe): string => `1:${num1(ratio(recipe))}`
export const pourSteps = (recipe: Recipe): RecipeStep[] => recipe.steps.filter((s) => isPour(s.kind) && s.target != null)

export function stepHeadline(step: RecipeStep): string {
  if (isPour(step.kind) && step.target != null) {
    const verb = step.kind === 'bloom' ? 'Bloom to' : step.kind === 'extract' ? 'Extract to' : 'Pour to'
    return `${verb} ${roundHalfAway(step.target)} g`
  }
  return STEP_TITLES[step.kind]
}

/** Copy scaled to a new dose. Times stay the same; weights scale with the dose. */
export function scaled(recipe: Recipe, newDose: number): Recipe {
  if (recipe.dose <= 0 || newDose <= 0 || Math.abs(newDose - recipe.dose) <= 0.01) return recipe
  const factor = newDose / recipe.dose
  return {
    ...recipe,
    dose: newDose,
    water: roundHalfAway(recipe.water * factor),
    steps: recipe.steps.map((s) => (s.target != null ? { ...s, target: roundHalfAway(s.target * factor) } : s)),
  }
}

/** Expected cumulative weight over time, used to draw the "ideal" line on charts. */
export function targetCurve(recipe: Recipe): [number, number][] {
  const points: [number, number][] = [[0, 0]]
  let previous = 0
  const idealFlow = Math.max((recipe.flowMin + recipe.flowMax) / 2, 1)
  const pours = pourSteps(recipe)
  pours.forEach((step, offset) => {
    const target = step.target
    if (target == null) return
    const nextStart = offset + 1 < pours.length ? pours[offset + 1].time : recipe.targetTime
    let duration = (target - previous) / idealFlow
    duration = Math.min(duration, Math.max(nextStart - step.time - 1, 1))
    points.push([step.time, previous])
    points.push([step.time + duration, target])
    previous = target
  })
  points.push([recipe.targetTime, previous])
  return points
}
