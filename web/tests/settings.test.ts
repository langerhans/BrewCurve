import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { loadSettings } from '../src/data/settings'

const KEY = 'brewlog.settings'
let stored: Map<string, string>

beforeEach(() => {
  stored = new Map()
  vi.stubGlobal('localStorage', {
    getItem: (key: string) => stored.get(key) ?? null,
    setItem: (key: string, value: string) => void stored.set(key, value),
  })
})
afterEach(() => vi.unstubAllGlobals())

describe('settings', () => {
  it('drops a La Marzocco login from before: their server refuses web pages, and the password was readable', () => {
    stored.set(KEY, JSON.stringify({ machineKind: 'laMarzocco', laMarzoccoUser: 'a@b.c', laMarzoccoPassword: 'secret', laMarzoccoSerial: 'LM1', soundVolume: 0.4 }))
    const settings = loadSettings()
    expect(settings.machineKind).toBe('none')
    expect(settings.soundVolume).toBe(0.4)
    expect(JSON.stringify(settings)).not.toContain('secret')
    expect(JSON.parse(stored.get(KEY)!)).toEqual({ machineKind: 'laMarzocco', soundVolume: 0.4 })
  })

  it('leaves other stored settings untouched', () => {
    const before = JSON.stringify({ machineKind: 'gaggimate', machineHost: '192.168.1.5' })
    stored.set(KEY, before)
    expect(loadSettings().machineKind).toBe('gaggimate')
    expect(stored.get(KEY)).toBe(before)
  })
})
