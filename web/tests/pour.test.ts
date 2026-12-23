import { describe, expect, it } from 'vitest'
import { isPourTime, pourStyle, startLights, type Recipe, type RecipeStep } from '../src/domain/recipe'
import { parseRecipe } from '../src/domain/validation'

const pour = (note: string | null, extra: Partial<RecipeStep> = {}): RecipeStep => ({ kind: 'pour', time: 30, target: 120, note, ...extra })
const recipe = parseRecipe({
  name: 'Test', water: 220, targetTime: 135, flowMin: 6, flowMax: 10,
  steps: [{ kind: 'bloom', time: 0, target: 40 }, { kind: 'pour', time: 30, target: 120 }, { kind: 'pour', time: 60, target: 220, pour: 'straight' }],
}) as Recipe

describe('how to pour', () => {
  it('is in circles unless the recipe says otherwise', () => {
    for (const note of [null, '', 'Gentle pour.', 'Pour to 60 % of the water.', 'Pour in concentric circles from center out.', 'Kreisend von der Mitte nach außen.', 'Pour straight away.']) {
      expect(pourStyle(pour(note)), String(note)).toBe('circular')
    }
  })
  it('reads a straight pour from the note', () => {
    for (const note of ['Pour central stream to 250 g.', 'Final pour: 65 g center pour.', 'Gentle 40 g bloom in the centre.', 'Straight pour.', 'In die Mitte gießen.']) {
      expect(pourStyle(pour(note)), note).toBe('straight')
    }
  })
  it('follows the setting of the step first, and keeps it when saving', () => {
    expect(pourStyle(pour('Slow circles', { pour: 'straight' }))).toBe('straight')
    expect(recipe.steps.map((step) => step.pour ?? null)).toEqual([null, null, 'straight'])
  })
  it('knows without a scale when water should run', () => {
    expect([0, 4, 6, 26, 28, 39, 41].map((t) => isPourTime(recipe, t))).toEqual([true, true, false, false, true, true, false])
  })
})

describe('start lights', () => {
  it('counts the last three seconds and then turns green', () => {
    expect([26.9, 27, 27.9, 28, 29.5, 29.99].map((t) => startLights(recipe, t).on)).toEqual([0, 1, 1, 2, 3, 3])
    expect(startLights(recipe, 30.2)).toEqual({ on: 3, go: true })
    expect(startLights(recipe, 31).on).toBe(0)
  })
  it('also counts to the end of the brew, but not into the start', () => {
    expect(startLights(recipe, 0)).toEqual({ on: 0, go: false })
    expect(startLights(recipe, 133.5).on).toBe(2)
    expect(startLights(recipe, 140).on).toBe(0)
  })
})
