// Deleted brews stay for 30 days. Mirrors BrewCurve/Models/BrewTrash.swift and the shared Trash.kt.
import type { AppData } from './models'

export const TRASH_DAYS = 30
const DAY = 86_400_000

const moveDose = (data: AppData, beanId: string | null, grams: number): AppData['beans'] =>
  data.beans.map((b) => (b.id === beanId ? { ...b, remaining: Math.max(0, b.remaining + grams) } : b))

/** `putBack`: the brew never counted (discarded), so its coffee goes back into the bag until it is restored. */
export function trashBrew(data: AppData, id: string, putBack: boolean, now: number): AppData {
  const brew = data.brews.find((b) => b.id === id)
  if (!brew) return data
  return {
    ...data,
    brews: data.brews.filter((b) => b.id !== id),
    beans: putBack ? moveDose(data, brew.beanId, brew.dose) : data.beans,
    deletedBrews: [{ brew, deletedAt: now, putBack }, ...data.deletedBrews.filter((d) => d.brew.id !== id)],
  }
}

export function restoreBrew(data: AppData, id: string): AppData {
  const entry = data.deletedBrews.find((d) => d.brew.id === id)
  if (!entry) return data
  const { brew } = entry
  return {
    ...data,
    brews: data.brews.some((b) => b.id === id) ? data.brews : [...data.brews, { ...brew, beanId: data.beans.some((b) => b.id === brew.beanId) ? brew.beanId : null }],
    beans: entry.putBack ? moveDose(data, brew.beanId, -brew.dose) : data.beans,
    deletedBrews: data.deletedBrews.filter((d) => d.brew.id !== id),
  }
}

export const trashDaysLeft = (deletedAt: number, now: number): number => Math.max(Math.ceil((deletedAt + TRASH_DAYS * DAY - now) / DAY), 0)
export const expiredBrews = (data: AppData, now: number): string[] =>
  data.deletedBrews.filter((d) => now - d.deletedAt >= TRASH_DAYS * DAY).map((d) => d.brew.id)
