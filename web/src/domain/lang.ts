import { fmt1 } from './format'
import de from '../../../Shared/lang/de.json'
import en from '../../../Shared/lang/en.json'

// The words of the app: one file per language in Shared/lang, the same for Lang.swift and Lang.kt (docs/languages.md).
// `tr` takes the path of a text ("tips.fines.title") or, for the "app" section, the English text itself.

type Section = { [key: string]: string | Section }
export type Language = 'en' | 'de'

function flat(section: Section, path = '', into = new Map<string, string>()): Map<string, string> {
  for (const [key, value] of Object.entries(section)) {
    if (typeof value === 'string') into.set(path + key, value)
    else flat(value, path === '' && key === 'app' ? '' : `${path}${key}.`, into)
  }
  return into
}

const TEXTS: Record<Language, Map<string, string>> = { en: flat(en), de: flat(de) }

/** The first language of the browser that the app speaks, else English. */
export function pickLanguage(wanted: readonly string[]): Language {
  for (const tag of wanted) {
    const code = tag.toLowerCase().split('-')[0]
    if (code in TEXTS) return code as Language
  }
  return 'en'
}

let current: Language = pickLanguage(typeof document !== 'undefined' ? navigator.languages : [])

export const language = (): Language => current
export const setLanguage = (next: Language): void => { current = next }

/** The text in the current language, else in English, else the key itself (up to a `|`). `{name}` is replaced by `args.name`. */
export function tr(key: string, args: Record<string, string | number> = {}): string {
  const text = TEXTS[current].get(key) ?? TEXTS.en.get(key) ?? key.split('|')[0]
  return text.replace(/\{(\w+)\}/g, (all, name: string) => (name in args ? String(args[name]) : all))
}

/** Whether there is such a text (in English, so in every language). */
export const hasText = (key: string): boolean => TEXTS.en.has(key)

/** A formatted number the way the language writes it: "15.7" → "15,7". */
export const num = (text: string): string => text.replace('.', tr('format.decimal'))
export const num1 = (value: number): string => num(fmt1(value))
