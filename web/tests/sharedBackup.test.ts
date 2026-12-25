import { readFileSync } from 'node:fs'
import { describe, expect, it } from 'vitest'
import { withPresetGrind } from '../src/domain/library'
import { emptyAppData } from '../src/domain/models'
import { parseAppData, parseMachineSamples, parseSamples, sharedAppData } from '../src/domain/validation'
import { mergeAppData } from '../src/import/importer'

// samples/backups is read by the tests of all three apps: what one writes, the others have to understand.
const file = (name: string) => JSON.parse(readFileSync(new URL(`../../samples/backups/${name}`, import.meta.url), 'utf8'))
const read = (name: string) => mergeAppData(emptyAppData(), parseAppData(file(name).data), new Set()).data
const written = (data: ReturnType<typeof read>) => JSON.parse(JSON.stringify(sharedAppData(data)))

describe('shared backup files', () => {
  it('keeps every field on the way through this app', () => {
    const original = file('everything.json')
    const data = read('everything.json')
    const out = written(data)
    for (const list of ['beans', 'equipment', 'brews', 'customRecipes']) {
      expect(out[list]).toHaveLength(original.data[list].length)
      original.data[list].forEach((item: object, i: number) => expect(out[list][i]).toMatchObject(item))
    }
    // Also after a second start: everything stored goes through the parser again.
    expect(written(parseAppData(JSON.parse(JSON.stringify(data))))).toEqual(out)
    for (const [id, points] of Object.entries(original.samples)) expect(parseSamples(points).map((p) => [p.t, p.w])).toEqual(original.samples[id])
    for (const [id, points] of Object.entries(original.machine)) expect(parseMachineSamples(points)).toEqual(original.machine[id])
  })

  it('reads what it can from a messy one', () => {
    const data = read('messy.json')
    expect(data.beans.map((b) => [b.name, b.process, b.roastLevel, b.bagWeight])).toEqual([['House blend', 'washed', 'light', 250]])
    expect(data.equipment.map((g) => [g.name, g.type])).toEqual([['V60', 'brewer'], ['Kettle', 'brewer'], ['Soft', 'water']])
    expect(data.equipment[2].waterProfile).toMatchObject({ hardness: 60, alkalinity: 30 })
    expect(data.brews).toHaveLength(2)
    expect(data.brews[0]).toMatchObject({ beanId: 'bean-a', beverageWeight: 214, feedback: ['sour', 'weak'], rating: 4, notes: '' })
    expect(data.brews[1]).toMatchObject({ dose: 150, waterTemp: 0, recipe: null, tasteScores: { aroma: 4 } })
    expect(data.customRecipes.map((r) => [r.name, r.water, r.temperature, r.targetTime, r.flowMin, r.flowMax]))
      .toEqual([['Only a name and steps', 300, 94, 105, 3, 8]])
  })

  it('writes no null where the other apps expect a value', () => {
    for (const brew of written(read('messy.json')).brews) {
      expect(brew.waterName).toBe('')
      expect(brew.tasteScores).not.toBeNull()
    }
  })

  it('gives grinders from a preset the starting grind back that older versions lost', () => {
    const lost = parseAppData({ equipment: [
      { name: '1Zpresso J-Max', type: 'grinder', grinder: { unit: 'clicks', step: 1, adjustStep: 5 } },
      { name: 'My own', type: 'grinder', grinder: { unit: 'clicks', step: 1, adjustStep: 5 } },
    ] }).equipment.map(withPresetGrind)
    expect(lost.map((g) => g.grinder.defaultGrind)).toEqual([120, undefined])
  })

  it('never replaces your own recipe when a backup is merged', () => {
    const before = read('everything.json')
    const edited = { ...before, customRecipes: before.customRecipes.map((r) => ({ ...r, name: 'newer edit' })) }
    const result = mergeAppData(edited, parseAppData(file('everything.json').data), new Set())
    expect(result.data.customRecipes.map((r) => r.name)).toEqual(['newer edit', 'newer edit'])
    expect(result.summary.recipesAdded + result.summary.recipesUpdated).toBe(0)
  })
})
