// Which festive look the app wears on a day: feasts first (movable ones follow Easter), else the season.
// Mirrors BrewCurve/App/Season.swift and android/app …/domain/Season.kt.

import { tr } from './lang'

export const SEASONS = ['christmas', 'newYear', 'winter', 'carnival', 'valentine', 'spring', 'easter', 'summer', 'coffeeDay', 'autumn', 'halloween'] as const
export type Season = (typeof SEASONS)[number]

interface SeasonLook {
  title: string
  /** When it shows, for the settings. */
  when: string
  /** Drawings in art/season. */
  hat: string
  /** What drifts down behind the cards; empty: nothing falls. */
  falling: string[]
  /** What flies out of a tapped title. */
  burst: string[]
  snow?: boolean
}

export const SEASON_LOOK: Record<Season, SeasonLook> = {
  christmas: { get title() { return tr('Christmas') }, get when() { return tr('1–26 December') }, hat: 'hat_santa', falling: ['bit_snow', 'bit_snow', 'bit_flake'], burst: ['bit_flake', 'bit_star', 'bit_snow'], snow: true },
  newYear: { get title() { return tr('New Year') }, get when() { return tr('31 December and 1 January') }, hat: 'hat_party', falling: ['bit_confetti1', 'bit_confetti2', 'bit_confetti3'], burst: ['bit_star', 'bit_confetti1', 'bit_confetti2', 'bit_confetti3'] },
  winter: { get title() { return tr('Winter') }, get when() { return tr('December to February') }, hat: 'hat_beanie', falling: ['bit_snow', 'bit_snow', 'bit_flake'], burst: ['bit_flake', 'bit_snow'], snow: true },
  carnival: { get title() { return tr('Carnival') }, get when() { return tr('Thursday to Tuesday before Ash Wednesday') }, hat: 'hat_jester', falling: ['bit_confetti1', 'bit_confetti2', 'bit_confetti3'], burst: ['bit_confetti1', 'bit_confetti2', 'bit_confetti3'] },
  valentine: { get title() { return tr("Valentine's Day") }, get when() { return tr('14 February') }, hat: 'hat_hearts', falling: ['bit_heart'], burst: ['bit_heart'] },
  spring: { get title() { return tr('Spring') }, get when() { return tr('March to May') }, hat: 'hat_blossom', falling: ['bit_petal'], burst: ['bit_petal'] },
  easter: { get title() { return tr('Easter') }, get when() { return tr('Palm Sunday to Easter Monday') }, hat: 'hat_bunny', falling: ['bit_petal'], burst: ['bit_egg', 'bit_petal'] },
  summer: { get title() { return tr('Summer') }, get when() { return tr('June to August') }, hat: 'hat_straw', falling: [], burst: ['bit_ice'] },
  coffeeDay: { get title() { return tr('International Coffee Day') }, get when() { return tr('1 October') }, hat: 'hat_crown', falling: ['bit_bean'], burst: ['bit_bean', 'bit_star'] },
  autumn: { get title() { return tr('Autumn') }, get when() { return tr('September to November') }, hat: 'hat_leaf', falling: ['bit_leaf_red', 'bit_leaf_gold'], burst: ['bit_leaf_red', 'bit_leaf_gold'] },
  halloween: { get title() { return tr('Halloween') }, get when() { return tr('24–31 October') }, hat: 'hat_witch', falling: ['bit_bat', 'bit_leaf_gold'], burst: ['bit_bat'] },
}

/** Easter Sunday (Gregorian), as month 1–12 and day. */
export function easterSunday(year: number): { month: number; day: number } {
  const a = year % 19, b = Math.floor(year / 100), c = year % 100
  const h = (19 * a + b - Math.floor(b / 4) - Math.floor((b - Math.floor((b + 8) / 25) + 1) / 3) + 15) % 30
  const l = (32 + 2 * (b % 4) + 2 * Math.floor(c / 4) - h - (c % 4)) % 7
  const m = Math.floor((a + 11 * h + 22 * l) / 451)
  const n = h + l - 7 * m + 114
  return { month: Math.floor(n / 31), day: (n % 31) + 1 }
}

/** Days from Easter Sunday of the same year; negative before it. */
function fromEaster(date: Date): number {
  const { month, day } = easterSunday(date.getFullYear())
  return Math.round((Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()) - Date.UTC(date.getFullYear(), month - 1, day)) / 86_400_000)
}

export function seasonOn(date: Date): Season {
  const month = date.getMonth() + 1, day = date.getDate()
  if ((month === 12 && day === 31) || (month === 1 && day === 1)) return 'newYear'
  if (month === 12 && day <= 26) return 'christmas'
  if (month === 2 && day === 14) return 'valentine'
  const easter = fromEaster(date)
  if (easter >= -52 && easter <= -47) return 'carnival'
  if (easter >= -7 && easter <= 1) return 'easter'
  if (month === 10 && day === 1) return 'coffeeDay'
  if (month === 10 && day >= 24) return 'halloween'
  if (month === 12 || month <= 2) return 'winter'
  return month <= 5 ? 'spring' : month <= 8 ? 'summer' : 'autumn'
}

/** The wish that replaces "Good morning" on the feast itself. `date` null: the look was picked by hand. */
export function seasonWish(season: Season, date: Date | null): string | null {
  const month = date ? date.getMonth() + 1 : null, day = date?.getDate() ?? 0
  switch (season) {
    case 'christmas': return !date || day >= 24 ? tr('Merry Christmas') : null
    case 'newYear': return tr(month === 12 ? "New Year's Eve" : 'Happy New Year')
    case 'carnival': return tr('Happy Carnival')
    case 'valentine': return tr("Happy Valentine's")
    case 'easter': return !date || fromEaster(date) >= 0 ? tr('Happy Easter') : null
    case 'coffeeDay': return tr('Happy Coffee Day')
    case 'halloween': return !date || day === 31 ? tr('Happy Halloween') : null
    default: return null
  }
}
