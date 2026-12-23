import { describe, expect, it } from 'vitest'
import { FEEDBACK_INFO, brewScore, snappedStars, wholeStars, withScore } from '../src/domain/models'
import { parseBean, parseBrew } from '../src/domain/validation'

describe('rating', () => {
  it('keeps the rating of brews from before half stars', () => {
    const old = parseBrew({ id: 'a', rating: 4, feedback: ['perfect'] })!
    expect(brewScore(old)).toBe(4)
    expect(FEEDBACK_INFO[old.feedback[0]].title).toBe('Got the best out of it')
  })

  it('stores half stars next to whole ones', () => {
    const brew = withScore(parseBrew({ id: 'a' })!, 4.5)
    expect([brew.rating, brew.stars, brewScore(brew)]).toEqual([4, 4.5, 4.5])
    expect(wholeStars(0.5)).toBe(1)
    expect(brewScore({ ...brew, rating: 3 })).toBe(3)
    expect(brewScore(withScore(brew, 0))).toBe(0)
    expect(brewScore(parseBrew(JSON.parse(JSON.stringify(brew)))!)).toBe(4.5)
  })

  it('keeps tenths from sliding', () => {
    const brew = withScore(parseBrew({ id: 'a' })!, 4.3)
    expect([brew.rating, brew.stars, brewScore(brew)]).toEqual([4, 4.3, 4.3])
    expect([snappedStars(3.26), snappedStars(0.1), snappedStars(0)]).toEqual([3.3, 0.5, 0])
    expect(parseBrew({ rating: 4, stars: 4.3, tasteScores: { body: 2.4, aroma: 0.4 } })).toMatchObject({ stars: 4.3, tasteScores: { body: 2.4 } })
  })

  it('reads taste scores and the bean verdict, and drops what it does not know', () => {
    expect(parseBrew({ tasteScores: { body: 3, acidity: 8, x: 2, aroma: 'hi' } })!.tasteScores).toEqual({ body: 3 })
    expect(parseBean({ name: 'Guji', verdict: 'ordinary', buyAgain: 'no' })).toMatchObject({ verdict: 'ordinary', buyAgain: 'no' })
    expect(parseBean({ name: 'Guji', verdict: 'legendary' })).toMatchObject({ verdict: null, buyAgain: null })
  })
})
