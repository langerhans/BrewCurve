// How far a coffee is after roasting. Beans give off gas first and taste best from two weeks on. The same days and words
// as ActivityShared/BeanAge.swift and android/shared …/domain/BeanAge.kt.
export const REST_DAYS = 14
/** Six weeks: from then on the aroma fades. */
export const PRIME_DAYS = 42

export type BeanPhase = 'resting' | 'prime' | 'old'
export const beanPhase = (days: number): BeanPhase => (days < REST_DAYS ? 'resting' : days <= PRIME_DAYS ? 'prime' : 'old')

/** "Ready in 9 days" while the beans rest, then "16 d off roast". */
export function ageText(days: number): string {
  if (beanPhase(days) !== 'resting') return `${days} d off roast`
  return days === REST_DAYS - 1 ? 'Ready tomorrow' : `Ready in ${REST_DAYS - days} days`
}

/** For a small label: "Ready in 9 d", then "16 d". */
export const ageShort = (days: number): string => (beanPhase(days) === 'resting' ? `Ready in ${REST_DAYS - days} d` : `${days} d`)

/** One line on where the beans stand. [ready] = the day they have rested for two weeks, written out. */
export const restText = (days: number, ready: string): string =>
  ({ resting: `Best from ${ready}, two weeks after roasting`, prime: 'Rested and in its prime', old: 'Past its prime, drink it soon' })[beanPhase(days)]
