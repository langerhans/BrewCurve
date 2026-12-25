import { describe, expect, it } from 'vitest'
import { journalSections, lastWeek } from '../src/domain/journal'
import { parseBrew, parseEquipment } from '../src/domain/validation'

const day = (y: number, m: number, d: number, h = 9) => new Date(y, m - 1, d, h).getTime()
const now = day(2026, 12, 22, 18)

describe('journal', () => {
  it('groups the brews by time', () => {
    const brews = [day(2026, 12, 22), day(2026, 12, 21), day(2026, 12, 17), day(2026, 12, 16), day(2026, 12, 2), day(2026, 11, 30), day(2025, 12, 22)].map((date) => ({ date }))
    const sections = journalSections(brews, now)
    expect(sections.map((s) => s.title)).toEqual(['Today', 'Yesterday', 'Last 7 days', 'December', 'November', 'December 2025'])
    expect(sections.map((s) => s.brews.length)).toEqual([1, 1, 2, 1, 1, 1])
  })

  it('counts the cups of the last seven days', () => {
    const days = lastWeek([day(2026, 12, 22), day(2026, 12, 22, 14), day(2026, 12, 16), day(2026, 12, 15)], now)
    expect(days.map((d) => d.cups)).toEqual([1, 0, 0, 0, 0, 0, 2])
  })
})

describe('stored data', () => {
  it('keeps the refractometer reading, water and profile of a brew', () => {
    const brew = parseBrew({ id: 'b', tds: 1.38, beverageWeight: 251, waterId: 'w', waterName: 'Soft', profileId: 'p', profileName: 'Bloom' })
    expect(brew).toMatchObject({ tds: 1.38, beverageWeight: 251, waterId: 'w', waterName: 'Soft', profileId: 'p', profileName: 'Bloom' })
  })

  it('keeps the water profile of gear', () => {
    const waterProfile = { id: 'x', name: 'Soft', hardness: 60, alkalinity: 30 }
    expect(parseEquipment({ id: 'w', name: 'Soft', type: 'water', waterProfile })?.waterProfile).toMatchObject(waterProfile)
  })
})
