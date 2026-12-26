import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { loadSettings } from '../src/data/settings'
import { memoryStorage } from './helpers'

const KEY = 'brewlog.settings'

beforeEach(() => void vi.stubGlobal('localStorage', memoryStorage()))
afterEach(() => vi.unstubAllGlobals())

describe('settings', () => {
  it('drops a La Marzocco login from before: their server refuses web pages, and the password was readable', () => {
    localStorage.setItem(KEY, JSON.stringify({ machineKind: 'laMarzocco', laMarzoccoUser: 'a@b.c', laMarzoccoPassword: 'secret', laMarzoccoSerial: 'LM1', soundVolume: 0.4 }))
    const settings = loadSettings()
    expect(settings.machineKind).toBe('none')
    expect(settings.soundVolume).toBe(0.4)
    expect(JSON.stringify(settings)).not.toContain('secret')
    expect(JSON.parse(localStorage.getItem(KEY)!)).toEqual({ machineKind: 'laMarzocco', soundVolume: 0.4 })
  })

  it('leaves other stored settings untouched', () => {
    const before = JSON.stringify({ machineKind: 'gaggimate', machineHost: '192.168.1.5' })
    localStorage.setItem(KEY, before)
    expect(loadSettings().machineKind).toBe('gaggimate')
    expect(localStorage.getItem(KEY)).toBe(before)
  })
})
