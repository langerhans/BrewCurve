import { afterEach, describe, expect, it } from 'vitest'
import de from '../../Shared/lang/de.json'
import en from '../../Shared/lang/en.json'
import adviceJson from '../../Shared/advice.json'
import { analyze } from '../src/analysis/analyzer'
import { PRESET_RECIPES } from '../src/domain/library'
import { hasText, num, pickLanguage, setLanguage, tr } from '../src/domain/lang'

// Every language file in Shared/lang has to be here.
const LANGUAGES = { de }

type Section = { [key: string]: string | Section }
const paths = (section: Section, path = ''): [string, string][] =>
  Object.entries(section).flatMap(([key, value]) => (typeof value === 'string' ? [[path + key, value] as [string, string]] : paths(value, `${path}${key}.`)))
const placeholders = (text: string) => [...text.matchAll(/\{\w+\}/g)].map((m) => m[0]).sort()

afterEach(() => setLanguage('en'))

describe.each(Object.entries(LANGUAGES))('%s.json', (_, file) => {
  const { app, ...rest } = file
  const { app: _app, ...english } = en

  it('has exactly the texts of en.json', () => {
    expect(paths(rest).map(([key]) => key).sort()).toEqual(paths(english).map(([key]) => key).sort())
  })

  it('keeps the placeholders', () => {
    const translated = new Map(paths(rest))
    for (const [key, text] of paths(english)) expect([key, placeholders(translated.get(key)!)]).toEqual([key, placeholders(text)])
    for (const [key, text] of Object.entries(app)) expect([key, placeholders(text)]).toEqual([key, placeholders(key)])
  })
})

describe('languages', () => {
  it('takes the first language of the browser it speaks, else English', () => {
    expect(pickLanguage(['de-AT', 'en'])).toBe('de')
    expect(pickLanguage(['fr-FR', 'de'])).toBe('de')
    expect(pickLanguage(['fr-FR'])).toBe('en')
    expect(pickLanguage([])).toBe('en')
  })

  it('fills in values and falls back to the English text', () => {
    setLanguage('de')
    expect(tr('{n} clicks', { n: 3 })).toBe('3 Klicks')
    expect(tr('Not translated yet: {n}', { n: 3 })).toBe('Not translated yet: 3')
    expect(num('15.7')).toBe('15,7')
  })

  it('has words for every tip of the table', () => {
    const missing = [
      ...adviceJson.filter.flatMap(({ tip }) => ['title', 'detail'].map((part) => `tips.${tip}.${part}`)),
      ...adviceJson.espresso.flatMap(({ tip }) => (tip.startsWith('grind-') ? ['why'] : ['title', 'detail']).map((part) => `espresso-tips.${tip}.${part}`)),
    ].filter((key) => !hasText(key))
    expect(missing).toEqual([])
  })

  it('analyses a brew in German', () => {
    setLanguage('de')
    const recipe = PRESET_RECIPES.find((r) => r.id === 'everyday-3-pour')!
    const a = analyze({
      recipe, samples: [], usedScale: false, totalTime: 205, finalWeight: 250, dose: recipe.dose, waterTemp: 94, roastLevel: 'light', daysOffRoast: 14,
      filterName: 'Paper', filterFlow: null, filterIdealRoast: null, feedback: ['bitter'], history: [],
      grinder: { name: 'C40', spec: { unit: 'clicks', step: 1, adjustStep: 2, finerIsLower: true, rangeNote: '' }, currentValue: 24 },
    })
    expect(a.suggestions[0].title).toBe('Gröber mahlen: 28 Klicks')
    expect(a.suggestions[0].detail).toBe('Stell deine C40 von 24 Klicks auf 28 Klicks. Gröberer Kaffee gibt weniger ab und läuft schneller durch: weniger bitter, weniger harsch.')
    expect(a.suggestions[0].evidence[0]).toBe('Die Brühung dauerte 3:25, 40 s länger als geplant')
    expect(a.headline).toBe('Überextrahiert: Die Brühdaten passen zum bitteren Geschmack.')
  })
})
