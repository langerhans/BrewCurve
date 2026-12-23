import { describe, expect, it } from 'vitest'
import { dailyBeans, pickMoment } from '../src/analysis/dailyBean'
import { type Bean, type Brew, newBean } from '../src/domain/models'

const NOW = new Date(2026, 11, 23, 8) // a Wednesday morning
const ago = (days: number, from = NOW) => from.getTime() - days * 86_400_000
const bean = (id: string, fields: Partial<Bean> = {}) => newBean({ id, name: id, ...fields })
const brew = (beanId: string, days: number, fields: Partial<Brew> = {}) =>
  ({ id: `${beanId}-${days}`, date: ago(days), beanId, dose: 15, rating: 0, recipe: { method: 'v60' }, ...fields }) as Brew
const names = (beans: Bean[], brews: Brew[], espresso = false, now = NOW) => dailyBeans(beans, brews, espresso, now).map((p) => p.bean.id)

describe('beans for today', () => {
  it('needs a choice', () => {
    expect(names([bean('a')], [])).toEqual([])
    expect(names([bean('a'), bean('b', { remaining: 10 })], [])).toEqual([])
    expect(names([bean('a'), bean('b', { isArchived: true })], [])).toEqual([])
  })
  it('offers a change after the same process again and again', () => {
    const beans = [bean('Guji'), bean('Yirga'), bean('Cake', { process: 'honey' })]
    const brews = [brew('Guji', 1), brew('Yirga', 2), brew('Guji', 3), brew('Cake', 5)]
    const [first] = dailyBeans(beans, brews, false, NOW)
    expect(first.bean.id).toBe('Cake')
    expect(first.reasons).toEqual(['A change after 3 washed coffees'])
  })
  it('offers a change after the same bag again and again', () => {
    const brews = [brew('Guji', 1), brew('Guji', 2), brew('Guji', 3), brew('Yirga', 4)]
    expect(dailyBeans([bean('Guji'), bean('Yirga')], brews, false, NOW)[0].reasons).toEqual(['A change after 3 cups of Guji'])
  })
  it('empties a bag', () => {
    const beans = [bean('rest', { remaining: 20, roastDate: ago(25) }), bean('open', { roastDate: ago(25) })]
    const picks = dailyBeans(beans, beans.map((b) => brew(b.id, 2)), false, NOW)
    expect(picks[0].bean.id).toBe('rest')
    expect(picks[0].reasons).toEqual(['Enough for one last cup', 'In its prime, 25 days off roast'])
  })
  it('waits until beans have rested for two weeks, then offers them', () => {
    const beans = [bean('soon', { remaining: 20, roastDate: ago(13) }), bean('ready', { roastDate: ago(14) }), bean('prime', { roastDate: ago(30) })]
    const picks = dailyBeans(beans, [], false, NOW)
    expect(picks.map((p) => p.bean.id)).toEqual(['ready', 'prime'])
    expect(picks[0].reasons).toEqual(['Rested 14 days, ready now', "You haven't tried it yet"])
    expect(names([bean('a', { roastDate: ago(2) }), bean('b', { roastDate: ago(9) })], [])).toEqual([])
    // Frozen: the roast date says nothing.
    const frozen = dailyBeans([bean('a', { roastDate: ago(2), frozenAt: ago(1) }), bean('b', { roastDate: ago(90), frozenAt: ago(60) })], [], false, NOW)
    expect(frozen.map((p) => p.reasons)).toEqual([["You haven't tried it yet"], ["You haven't tried it yet"]])
  })
  it('hurries with old beans and remembers forgotten ones', () => {
    const picks = dailyBeans([bean('old', { roastDate: ago(45) }), bean('now', { roastDate: ago(25) })], [brew('now', 1), brew('old', 12)], false, NOW)
    expect(picks[0].reasons).toEqual(['Drink it soon, 45 days off roast', 'You last had it 12 days ago'])
  })
  it('opens a new bag on the weekend', () => {
    const saturday = new Date(2026, 11, 26, 10)
    const picks = dailyBeans([bean('new'), bean('known')], [brew('known', 1)], false, saturday)
    expect(picks[0].reasons).toEqual(['Weekend, time to open a new one'])
    expect(dailyBeans([bean('new'), bean('known')], [brew('known', 1)], false, NOW)[0].reasons).toEqual(["You haven't tried it yet"])
  })
  it('keeps decaf for the evening', () => {
    const beans = [bean('Night Decaf'), bean('Guji', { roastDate: ago(25) }), bean('Yirga', { roastDate: ago(25) })]
    const brews = [brew('Guji', 1), brew('Night Decaf', 2), brew('Yirga', 3)]
    expect(names(beans, brews, false, new Date(2026, 11, 23, 20))[0]).toBe('Night Decaf')
    expect(names(beans, brews)).not.toContain('Night Decaf')
  })
  it('knows favourites and what is dialed in, and skips what you did not like', () => {
    const beans = [bean('best'), bean('meh'), bean('last')]
    const brews = [brew('last', 1), brew('best', 2, { rating: 5 }), brew('best', 3, { rating: 4, stars: 4.5 }), brew('meh', 4, { rating: 2 }), brew('meh', 5, { rating: 2 })]
    const picks = dailyBeans(beans, brews, false, NOW)
    expect(picks.map((p) => p.bean.id)).toEqual(['best'])
    expect(picks[0].reasons).toEqual(['One of your best, 4.8 stars', 'Dialed in, quick for the morning'])
  })
  it('does not offer espresso beans for filter', () => {
    const espresso = { recipe: { method: 'espresso' } } as Partial<Brew>
    const beans = [bean('blend', { roastLevel: 'dark', roastDate: ago(25) }), bean('filter', { roastDate: ago(25) })]
    const brews = [brew('blend', 2, espresso), brew('blend', 3, espresso), brew('filter', 4)]
    expect(names(beans, brews)[0]).toBe('filter')
  })
  it('starts over after the next cup', () => {
    expect(pickMoment([], NOW)).not.toBe(pickMoment([brew('a', 0)], NOW))
    expect(pickMoment([brew('a', 1)], NOW)).toBe(pickMoment([], NOW))
  })
})
