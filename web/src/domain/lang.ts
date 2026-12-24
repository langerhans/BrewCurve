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

/** The name of each language in itself, for the picker in Settings. */
export const LANGUAGE_NAMES: Record<Language, string> = { en: 'English', de: 'Deutsch' }

/** English until another language is picked in Settings (`language` in AppSettings; main.tsx sets it before the first render). */
let current: Language = 'en'

export const language = (): Language => current
export const setLanguage = (next: Language): void => { current = next }
/** For dates and the voice: the language of the app, the region of the browser. */
export const locale = (): string => {
  const region = typeof navigator !== 'undefined' ? navigator.language?.split('-')[1] : undefined
  return region?.length === 2 ? `${current}-${region}` : current
}
export const isLanguage = (value: unknown): value is Language => typeof value === 'string' && Object.hasOwn(TEXTS, value)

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
