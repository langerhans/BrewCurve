import { readdirSync, readFileSync } from 'fs'
import { afterEach, describe, expect, it } from 'vitest'
import de from '../../Shared/lang/de.json'
import en from '../../Shared/lang/en.json'
import adviceJson from '../../Shared/advice.json'
import { analyze } from '../src/analysis/analyzer'
import { PRESET_RECIPES } from '../src/domain/library'
import { hasText, num, isLanguage, setLanguage, tr } from '../src/domain/lang'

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
  it('knows its languages', () => {
    expect(['en', 'de', 'fr', 'toString', null].map(isLanguage)).toEqual([true, true, false, false, false])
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

/** The texts written inside `tr(…)` in a source file: its first argument, also where that picks between texts. */
function textsIn(code: string): string[] {
  const found: string[] = []
  for (const call of code.matchAll(/(?<![\w.])tr\(/g)) {
    let depth = 0
    for (let i = call.index + call[0].length; i < code.length; i++) {
      const c = code[i]
      if (c === '"' || c === "'" || c === '`') {
        let end = i + 1
        while (end < code.length && code[end] !== c) end += code[end] === '\\' ? 2 : 1
        const literal = code.slice(i + 1, end)
        const compared = /[=!]=+\s*$/.test(code.slice(0, i)) || /^\s*[=!]=/.test(code.slice(end + 1))
        if (!compared) {
          found.push(literal.replace(/\\u\{?([0-9a-fA-F]{4})\}?/g, (_, hex: string) => String.fromCharCode(parseInt(hex, 16))).replace(/\\n/g, '\n').replace(/\\(.)/g, '$1'))
        }
        i = end
      } else if (c === '(' || c === '[' || c === '{') depth++
      else if (c === ')' || c === ']' || c === '}') { if (depth-- === 0) break }
      else if (c === ',' && depth === 0) break
    }
  }
  return found
}

/** These take their texts by path ("tips.fines.title"), which are checked above. */
const BY_PATH = /(BrewAnalyzer|EspressoAnalyzer|AdviceNet|GrindRecommender|BrewAnalysis\+Brew|Lang)\.(kt|swift)$|(analyzer|espresso|recommender|lang)\.ts$/

describe.each(Object.entries(LANGUAGES))('the code of the apps in %s', (_, file) => {
  const root = new URL('../../', import.meta.url)
  const sources = ['web/src', 'android/app/src/main/java', 'android/shared/src', 'BrewCurve', 'BrewCurveWidgets', 'ActivityShared']
  it.each(sources)('has every text of %s', (folder) => {
    const files = (readdirSync(new URL(folder, root), { recursive: true }) as string[]).filter((name) => /\.(tsx?|kt|swift)$/.test(name) && !BY_PATH.test(name))
    const texts = files.flatMap((name) => textsIn(readFileSync(new URL(`${folder}/${name}`, root), 'utf8')))
    expect([...new Set(texts)].filter((text) => !Object.hasOwn(file.app, text)).sort()).toEqual([])
  })
})
