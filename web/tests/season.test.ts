import { describe, expect, it } from 'vitest'
import { existsSync } from 'node:fs'
import { SEASON_LOOK, SEASONS, easterSunday, seasonOn, seasonWish } from '../src/domain/season'

const on = (y: number, m: number, d: number) => seasonOn(new Date(y, m - 1, d, 12))

describe('season', () => {
  it('knows Easter', () => {
    expect([2024, 2025, 2026, 2027, 2028, 2038].map((y) => { const e = easterSunday(y); return `${e.month}/${e.day}` }))
      .toEqual(['3/31', '4/20', '4/5', '3/28', '4/16', '4/25'])
  })
  it('follows the date', () => {
    expect(on(2026, 11, 30)).toBe('autumn')
    expect(on(2026, 12, 1)).toBe('christmas')
    expect(on(2026, 12, 26)).toBe('christmas')
    expect(on(2026, 12, 27)).toBe('winter')
    expect(on(2026, 12, 31)).toBe('newYear')
    expect(on(2027, 1, 1)).toBe('newYear')
    expect(on(2027, 1, 2)).toBe('winter')
    expect(on(2027, 2, 3)).toBe('winter')
    expect(on(2027, 2, 4)).toBe('carnival')
    expect(on(2027, 2, 9)).toBe('carnival')
    expect(on(2027, 2, 10)).toBe('winter')
    expect(on(2027, 2, 14)).toBe('valentine')
    expect(on(2027, 3, 20)).toBe('spring')
    expect(on(2027, 3, 21)).toBe('easter')
    expect(on(2027, 3, 29)).toBe('easter')
    expect(on(2027, 3, 30)).toBe('spring')
    expect(on(2027, 6, 1)).toBe('summer')
    expect(on(2027, 10, 1)).toBe('coffeeDay')
    expect(on(2027, 10, 24)).toBe('halloween')
    expect(on(2027, 11, 1)).toBe('autumn')
    // Valentine's Day inside carnival.
    expect(on(2026, 2, 14)).toBe('valentine')
    expect(on(2026, 2, 13)).toBe('carnival')
  })
  it('wishes only on the feast itself', () => {
    expect(seasonWish('christmas', new Date(2026, 11, 23))).toBeNull()
    expect(seasonWish('christmas', new Date(2026, 11, 24))).toBe('Merry Christmas')
    expect(seasonWish('newYear', new Date(2026, 11, 31))).toBe("New Year's Eve")
    expect(seasonWish('newYear', new Date(2027, 0, 1))).toBe('Happy New Year')
    expect(seasonWish('easter', new Date(2027, 2, 27))).toBeNull()
    expect(seasonWish('easter', new Date(2027, 2, 28))).toBe('Happy Easter')
    expect(seasonWish('halloween', null)).toBe('Happy Halloween')
    expect(seasonWish('winter', null)).toBeNull()
  })
  it('has every drawing', () => {
    for (const s of SEASONS) for (const name of [SEASON_LOOK[s].hat, ...SEASON_LOOK[s].falling, ...SEASON_LOOK[s].burst]) {
      expect(existsSync(`../art/season/${name}.svg`), name).toBe(true)
    }
  })
})
