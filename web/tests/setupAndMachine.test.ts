import { afterEach, describe, expect, it, vi } from 'vitest'
import {
  MACHINE_CAPABILITIES,
  defaultGrinderSpec,
  defaultStartingValue,
  machineCanControl,
  machineReadsPressure,
  suggestMachineKind,
  type Equipment,
  type GrinderSpec,
} from '../src/domain/models'
import { BrewSetup } from '../src/data/setup'
import { makeEquipment } from '../src/domain/library'
import { memoryStorage, testRecipe } from './helpers'

describe('Machine capabilities and suggestions', () => {
  it('suggests machine kind from brewer name', () => {
    expect(suggestMachineKind('Gaggia Classic (GaggiMate)')).toBe('gaggimate')
    expect(suggestMachineKind('Decent DE1')).toBe('decent')
    expect(suggestMachineKind('La Marzocco Linea Micra')).toBe('laMarzocco')
    expect(suggestMachineKind('la marzocco linea mini')).toBe('laMarzocco')
    expect(suggestMachineKind('Gaggia Classic')).toBeNull()
    expect(suggestMachineKind('Rancilio Silvia')).toBeNull()
    expect(suggestMachineKind('Hario V60 02')).toBeNull()
  })

  it('provides machine capabilities and control status', () => {
    expect(MACHINE_CAPABILITIES).toEqual({
      none: new Set(),
      gaggimate: new Set(['machineScale', 'profiles', 'startStop', 'temperatureNudge']),
      demo: new Set(['machineScale', 'profiles', 'startStop', 'temperatureNudge']),
      decent: new Set(['startStop']),
      laMarzocco: new Set(['power', 'temperatureNudge']),
    })

    expect(machineCanControl('gaggimate', true)).toBe(true)
    expect(machineCanControl('gaggimate', false)).toBe(false)
    expect(machineReadsPressure('gaggimate', { hasPressure: true })).toBe(true)
    expect(machineReadsPressure('gaggimate', { hasPressure: false })).toBe(false)

    expect(machineCanControl('laMarzocco', true)).toBe(false)
    expect(machineReadsPressure('laMarzocco', { hasPressure: true })).toBe(false)

    expect(machineCanControl('none', false)).toBe(false)
    expect(machineReadsPressure('none', { hasPressure: false })).toBe(false)
  })
})

describe('Grinder defaults and memory in BrewSetup', () => {
  afterEach(() => vi.unstubAllGlobals())

  it('computes default starting values', () => {
    const spec = (unit: GrinderSpec['unit'], rangeNote: string): GrinderSpec => ({ unit, step: 1, adjustStep: 2, finerIsLower: true, rangeNote })
    expect(defaultStartingValue(spec('clicks', '20–30 clicks'))).toBe(25)
    expect(defaultStartingValue({ ...spec('numbers', '5.0–7.0'), step: 0.1, adjustStep: 0.2 })).toBe(6)
    expect(defaultStartingValue(defaultGrinderSpec())).toBe(20)
  })

  it('remembers grind setting per grinder and restores upon switching', () => {
    vi.stubGlobal('localStorage', memoryStorage())
    const recipes = [testRecipe({ id: 'v60-1', method: 'v60' }), testRecipe({ id: 'espresso-1', method: 'espresso' })]
    const setup = new BrewSetup(() => recipes, 'filter')
    expect(setup.value.recipe.id).toBe('v60-1')
    expect(new BrewSetup(() => recipes, 'espresso').value.recipe.id).toBe('espresso-1')

    const c40 = makeEquipment({ name: 'Comandante C40', type: 'grinder', grinder: { unit: 'clicks', step: 1, adjustStep: 2, finerIsLower: true, rangeNote: '20–30 clicks', defaultGrind: 24 } })
    const kUltra = makeEquipment({ name: '1Zpresso K-Ultra', type: 'grinder', grinder: { unit: 'numbers', step: 0.1, adjustStep: 0.2, finerIsLower: true, rangeNote: '7.0–8.5', defaultGrind: 7.5 } })
    const grindOn = (grinder: Equipment) => {
      setup.selectGrinder(grinder.id, grinder, [])
      return setup.value.grindValue
    }
    expect(grindOn(c40)).toBe(24) // the grinder's own default
    setup.pinGrind(23)
    expect(grindOn(kUltra)).toBe(7.5)
    setup.pinGrind(7.2)
    expect(grindOn(c40)).toBe(23)
    expect(grindOn(kUltra)).toBe(7.2)
  })
})
