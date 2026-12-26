import { describe, expect, it } from 'vitest'
import { StepAnnouncement } from '../src/audio/voicePrompter'
import { BrewSession, type BrewCue } from '../src/brewing/brewSession'
import { DEFAULT_SETTINGS, type AppSettings } from '../src/domain/models'
import { valveChange, type Recipe } from '../src/domain/recipe'
import { FakeScale, testRecipe } from './helpers'

describe('StepAnnouncement and Valve Changes', () => {
  it('formats step announcements', () => {
    expect(StepAnnouncement.text({ kind: 'bloom', time: 0, target: 45 })).toBe('Bloom to 45 grams.')
    expect(StepAnnouncement.text({ kind: 'pour', time: 45, target: 150.4, note: 'Slow spiral' })).toBe('Pour to 150 grams. Slow spiral.')
    expect(StepAnnouncement.text({ kind: 'swirl', time: 90 })).toBe('Swirl gently.')
    expect(StepAnnouncement.text({ kind: 'openValve', time: 120 })).toBe('Open the valve.')
    expect(StepAnnouncement.preview({ kind: 'pour', time: 75, target: 250, note: 'Long note is not read ahead' })).toBe('Next, pour to 250 grams.')
    expect(StepAnnouncement.text({ kind: 'stir', time: 10, note: 'word '.repeat(30) })).toBe('Stir.')
    expect(StepAnnouncement.grams(1.0)).toBe('1 gram')
    expect(StepAnnouncement.grams(2.0)).toBe('2 grams')
  })

  it('detects valve changes between steps', () => {
    const recipe = testRecipe({
      method: 'switch',
      steps: [
        { kind: 'bloom', time: 0, target: 60, valve: 'open' },
        { kind: 'pour', time: 30, target: 120, valve: 'open' },
        { kind: 'pour', time: 75, target: 280, valve: 'closed' },
        { kind: 'swirl', time: 90 },
        { kind: 'openValve', time: 105, valve: 'open' },
      ],
    })
    expect([0, 1, 2, 3, 4, 9].map((i) => valveChange(recipe, i))).toEqual([null, null, 'closed', null, 'open', null])
  })

  function runSession(recipe: Recipe, settings: Partial<AppSettings>, untilSec: number): { cues: [number, BrewCue][]; spoken: string[] } {
    let now = 0
    const cues: [number, BrewCue][] = []
    const spoken: string[] = []
    const session = new BrewSession(recipe, new FakeScale(false), () => ({ ...DEFAULT_SETTINGS, weighBeansFirst: false, ...settings }),
      (cue) => cues.push([now, cue]), () => now, null, null, (text) => spoken.push(text))
    session.prepare()
    session.ready()
    session.startManually()
    while (now < untilSec * 1000) {
      now += 50
      session.tick()
    }
    return { cues, spoken }
  }

  it('ticks before valve changes even if countdown ticks are disabled', () => {
    const recipe = testRecipe({
      method: 'switch',
      targetTime: 70,
      steps: [
        { kind: 'bloom', time: 0, target: 60, valve: 'closed' },
        { kind: 'pour', time: 30, target: 120, valve: 'closed' },
        { kind: 'openValve', time: 60, valve: 'open' },
      ],
    })
    const ticks = (valveCountdown: boolean) =>
      runSession(recipe, { countdownTicks: false, valveCountdown }, 62).cues.filter(([, cue]) => cue === 'tick').map(([time]) => time)
    // 3-2-1 before 1:00 (valve opens), nothing before 0:30 (valve stays closed)
    expect(ticks(true)).toHaveLength(3)
    expect(ticks(true).every((t) => t >= 57000 && t <= 60000)).toBe(true)
    expect(ticks(false)).toEqual([])
  })

  it('speaks step announcements and previews ahead', () => {
    const recipe = testRecipe({
      method: 'v60',
      targetTime: 120,
      steps: [
        { kind: 'bloom', time: 0, target: 45 },
        { kind: 'pour', time: 45, target: 150 },
        { kind: 'pour', time: 75, target: 250 },
      ],
    })
    expect(runSession(recipe, { voicePrompts: true, voiceAnnounceAhead: true }, 80).spoken).toEqual([
      'Bloom to 45 grams.', 'Next, pour to 150 grams.', 'Pour to 150 grams.', 'Next, pour to 250 grams.', 'Pour to 250 grams.',
    ])
    expect(runSession(recipe, { voicePrompts: false }, 80).spoken).toEqual([])
  })
})
