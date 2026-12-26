import { describe, expect, it } from 'vitest'
import { analysisInput } from '../src/analysis/recommender'
import { despiked, settledFinalWeight } from '../src/analysis/weightCleanup'
import { BrewSession } from '../src/brewing/brewSession'
import { PRESET_RECIPES } from '../src/domain/library'
import { DEFAULT_SETTINGS } from '../src/domain/models'
import { parseAppData } from '../src/domain/validation'

// The same cases as WeightCleanupTests.swift.
const samples = (values: number[], step = 0.5) => values.map((w, i) => ({ t: i * step, w }))
const repeat = (w: number, count: number) => new Array<number>(count).fill(w)

describe('despiked', () => {
  it('removes a single spike and keeps a real step', () => {
    expect(despiked(samples([100, 100, 160, 100, 100, 100])).map((s) => s.w)).toEqual(repeat(100, 6))
    const step = despiked(samples([100, 100, 100, 150, 150, 150, 150]))
    expect([step[0].w, step.at(-1)!.w]).toEqual([100, 150])
  })

  it('keeps a fast pour at 10 readings a second', () => {
    const values = [...repeat(100, 30), ...Array.from({ length: 20 }, (_, i) => 100 + i * 5), ...repeat(200, 30)]
    expect(despiked(samples(values, 0.1)).map((s) => s.w)).toEqual(values)
  })

  it('removes a knock of several readings', () => {
    const values = [...Array.from({ length: 116 }, (_, i) => i * 2), ...repeat(230, 200)]
    values.fill(326, 60, 64).fill(265, 250, 255)
    const cleaned = despiked(samples(values, 0.1))
    expect(Math.max(...cleaned.map((s) => s.w))).toBe(230)
    expect(cleaned[62].w).toBe(132)
    expect(settledFinalWeight(samples(values, 0.1))).toBe(230)
  })
})

describe('settledFinalWeight', () => {
  it('ignores spikes at the end', () => {
    expect(settledFinalWeight(samples([0, 0, 0, 0, 100, 180, 220, ...repeat(230, 60), 236, 230, 230, 233]))).toBe(230)
  })
  it('takes the longest plateau', () => {
    expect(settledFinalWeight(samples([...repeat(228, 10), ...repeat(230, 40), 231]))).toBe(230)
  })
  it('ignores lifting the dripper', () => {
    expect(settledFinalWeight(samples([...repeat(230, 40), ...repeat(180, 120)]))).toBe(230)
  })
  it('keeps decimals', () => {
    expect(settledFinalWeight(samples([...repeat(36.4, 20), 36.6]))).toBe(36.4)
  })
  it('needs a curve', () => {
    expect(settledFinalWeight([])).toBeNull()
    expect(settledFinalWeight(samples([0, 0, 0]))).toBeNull()
  })
  it('ignores a longer bump above the brew', () => {
    const values = [...repeat(100, 100), ...repeat(298, 15), ...Array.from({ length: 60 }, (_, i) => 100 + i * 2.2), ...repeat(230, 700), ...repeat(0, 50)]
    expect(settledFinalWeight(samples(values, 0.1))).toBe(230)
  })
  it('works for a shot that ends right after the yield', () => {
    const values = [...repeat(0, 30), ...Array.from({ length: 100 }, (_, i) => i * 0.375), ...repeat(37.5, 15)]
    expect(settledFinalWeight(samples(values, 0.1))).toBe(37.5)
  })
})

it('a knock on the scale is neither the final weight nor part of the analysis', () => {
  const recipe = PRESET_RECIPES.find((r) => r.id === 'everyday-3-pour')!
  let now = 0
  const none = () => undefined
  const scale = { isReady: true, tare: none, prepareForBrew: none, prepareForDosing: none, dosingFinished: none, brewStarted: none, brewFinished: none }
  const session = new BrewSession(recipe, scale, () => DEFAULT_SETTINGS, none, () => now)
  session.ready()
  for (let i = 0; i < 1500; i++) {
    now = i * 100
    session.ingest(i === 1200 ? 440 : Math.min(Math.max(i - 10, 0) * 0.5, 250), now)
    session.tick()
  }
  session.finish()
  expect(session.finalWeight).toBe(250)
  const brew = { ...parseAppData({ brews: [{ id: 'a', recipe, recipeName: 'x', dose: 15, finalWeight: 250, totalTime: 150, usedScale: true }] }).brews[0], recipe }
  expect(Math.max(...analysisInput(brew, [], null, session.recordedSamples())!.samples.map((s) => s.w))).toBe(250)
})
