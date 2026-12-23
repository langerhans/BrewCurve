import { describe, expect, it } from 'vitest'
import { emptyAppData, newBean } from '../src/domain/models'
import { expiredBrews, restoreBrew, trashBrew, trashDaysLeft } from '../src/domain/trash'
import { parseAppData, parseBrew } from '../src/domain/validation'

// The same cases as BrewTrashTests.swift and TrashTest.kt.
const DAY = 86_400_000
const now = Date.parse('2026-12-23T08:00:00Z')
const data = () => ({
  ...emptyAppData(),
  beans: [newBean({ id: 'guji', name: 'Guji', remaining: 100, createdAt: now })],
  brews: [parseBrew({ id: 'b1', date: now, recipeName: 'Everyday 3-Pour', dose: 15, beanId: 'guji', rating: 4, stars: 4.3 })!],
})

describe('Recently deleted', () => {
  it('brings a brew back as it was', () => {
    const deleted = trashBrew(data(), 'b1', false, now)
    expect(deleted.brews).toEqual([])
    expect(deleted.deletedBrews.map((d) => d.brew.recipeName)).toEqual(['Everyday 3-Pour'])
    expect(deleted.beans[0].remaining).toBe(100)
    expect(restoreBrew(deleted, 'b1')).toEqual(data())
  })

  it('takes the coffee of a discarded brew along again', () => {
    const deleted = trashBrew(data(), 'b1', true, now)
    expect(deleted.beans[0].remaining).toBe(115)
    expect(restoreBrew(deleted, 'b1').beans[0].remaining).toBe(100)
  })

  it('restores without beans that are gone', () => {
    const deleted = { ...trashBrew(data(), 'b1', true, now), beans: [] }
    expect(restoreBrew(deleted, 'b1').brews[0].beanId).toBeNull()
  })

  it('keeps it for 30 days, also over a restart', () => {
    const deleted = parseAppData(JSON.parse(JSON.stringify(trashBrew(data(), 'b1', true, now))))
    expect(deleted.deletedBrews[0]).toMatchObject({ deletedAt: now, putBack: true })
    expect(trashDaysLeft(now, now + 29.5 * DAY)).toBe(1)
    expect(expiredBrews(deleted, now + 29.5 * DAY)).toEqual([])
    expect(expiredBrews(deleted, now + 30.5 * DAY)).toEqual(['b1'])
  })

  it('ignores unknown brews', () => {
    expect(trashBrew(data(), 'x', false, now)).toEqual(data())
    expect(restoreBrew(data(), 'b1')).toEqual(data())
  })
})
