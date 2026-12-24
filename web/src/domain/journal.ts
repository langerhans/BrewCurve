import { locale, tr } from './lang'

/** The journal by time: Today, Yesterday, Last 7 days, then month by month. Port of JournalSections.swift. */
export function journalSections<T extends { date: number }>(brews: T[], now = Date.now()): { title: string; brews: T[] }[] {
  const sections = new Map<string, T[]>()
  for (const brew of brews) {
    const title = sectionTitle(brew.date, now)
    sections.set(title, [...(sections.get(title) ?? []), brew])
  }
  return [...sections].map(([title, items]) => ({ title, brews: items }))
}

const startOfDay = (time: number): Date => {
  const day = new Date(time)
  day.setHours(0, 0, 0, 0)
  return day
}

function sectionTitle(date: number, now: number): string {
  // Rounded, because a day with a clock change has 23 or 25 hours.
  const days = Math.round((startOfDay(now).getTime() - startOfDay(date).getTime()) / 86_400_000)
  if (days <= 0) return tr('Today')
  if (days === 1) return tr('Yesterday')
  if (days < 7) return tr('Last 7 days')
  const sameYear = new Date(date).getFullYear() === new Date(now).getFullYear()
  return new Date(date).toLocaleDateString(locale(), sameYear ? { month: 'long' } : { month: 'long', year: 'numeric' })
}

/** Cups per day over the last seven days, oldest first, today last. */
export function lastWeek(dates: number[], now = Date.now()): { date: number; cups: number }[] {
  return Array.from({ length: 7 }, (_, i) => {
    const day = startOfDay(now)
    day.setDate(day.getDate() - (6 - i))
    return { date: day.getTime(), cups: dates.filter((d) => startOfDay(d).getTime() === day.getTime()).length }
  })
}
