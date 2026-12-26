import type { AppData } from '../domain/models'
import { LIMITS, clamped, parseAppData } from '../domain/validation'

// The changes that aren't stored yet when the page goes away. IndexedDB answers later, and a closing page doesn't wait for it;
// localStorage writes at once. The next start of the app, or another open copy, adds them to the journal.

const PREFIX = 'brewcurve.lastWords.'
/** Brews first: whether the bags follow depends on them. */
const LISTS = ['brews', 'deletedBrews', 'beans', 'equipment', 'customRecipes'] as const
type ListName = (typeof LISTS)[number]
type Item = Record<string, unknown>
/** `edited`: the changed fields of an item, before and after. */
interface ListEdits { added: Item[]; edited: Record<string, { before: Item; after: Item }>; removed: string[] }
export type Edits = Partial<Record<ListName, ListEdits>>

/** One change, as it can be written down. `seq` counts the changes of a copy of the app, see `Change`. */
export interface Word { seq: number; edits: Edits; curves: [string, unknown][]; purged: string[] }
export interface LastWords { copy: string; at: number; words: Word[] }

const idOf = (item: unknown): string => {
  const { id, brew } = item as { id?: string; brew?: { id: string } }
  return id ?? brew?.id ?? ''
}
const same = (a: unknown, b: unknown) => JSON.stringify(a ?? null) === JSON.stringify(b ?? null)

/** What turns `before` into `after`. */
export function editsOf(before: AppData, after: AppData): Edits {
  const edits: Edits = {}
  for (const name of LISTS) if (before[name] !== after[name]) edits[name] = listEdits(before[name], after[name])
  return edits
}

function listEdits(before: readonly object[], after: readonly object[]): ListEdits {
  const old = new Map(before.map((x) => [idOf(x), x as Item]))
  const edits: ListEdits = { added: [], edited: {}, removed: [] }
  for (const item of after as Item[]) {
    const id = idOf(item)
    const was = old.get(id)
    old.delete(id)
    if (was === item) continue
    if (!was) { edits.added.push(item); continue }
    const fields = [...new Set([...Object.keys(was), ...Object.keys(item)])].filter((key) => !same(was[key], item[key]))
    const only = (x: Item) => Object.fromEntries(fields.map((key) => [key, x[key] ?? null]))
    if (fields.length) edits.edited[id] = { before: only(was), after: only(item) }
  }
  edits.removed = [...old.keys()]
  return edits
}

/**
 * Repeats a change on a journal that others may have written since. What they changed or deleted stays that way: a field is only
 * edited if it still is what it was. The rest in a bag moves by the difference, unless the brew it belongs to had moved on.
 */
export function withEdits(data: AppData, edits: Edits): AppData {
  try {
    let brewsFit = true
    const next: Record<string, unknown> = { ...data }
    for (const name of LISTS) {
      const list = edits[name]
      if (!list) continue
      const there = new Set(data[name].map(idOf))
      let fits = [...list.removed, ...Object.keys(list.edited)].every((id) => there.has(id)) && !list.added.some((x) => there.has(idOf(x)))
      const edit = (item: Item): Item => {
        const id = idOf(item)
        if (!Object.hasOwn(list.edited, id)) return item
        const { before, after } = list.edited[id]
        // Stored values are cleaned up when they are read (spaces, limits), so the old ones have to be too.
        const was = (parseAppData({ [name]: [{ ...item, ...before }] })[name] as unknown as Item[])[0] ?? {}
        const result = { ...item }
        for (const [key, value] of Object.entries(after)) {
          if (name === 'beans' && key === 'remaining') {
            if (brewsFit) result[key] = clamped(Number(item[key]) + Number(value) - Number(before[key]), 0, LIMITS.maxBagWeight)
          } else if (same(item[key], was[key])) result[key] = value
          else fits = false
        }
        return result
      }
      const added = list.added.filter((x) => !there.has(idOf(x)))
      const kept = (data[name] as unknown as Item[]).filter((x) => !list.removed.includes(idOf(x))).map(edit)
      next[name] = [...kept, ...added]
      if (name === 'brews' || name === 'deletedBrews') brewsFit &&= fits
    }
    return parseAppData(next)
  } catch {
    // Damaged. Nothing else may fail because of it.
    return data
  }
}

/** Replaces what this copy wrote down before. */
export function keepLastWords(note: LastWords): void {
  try {
    localStorage.setItem(PREFIX + note.copy, JSON.stringify(note))
  } catch {
    // Full or switched off: IndexedDB may still make it.
  }
}

export function forgetLastWords(copy: string): void {
  try {
    localStorage.removeItem(PREFIX + copy)
  } catch {
    // Switched off: there are none.
  }
}

/** What all copies wrote down, oldest first. */
export function readLastWords(): LastWords[] {
  try {
    const keys = Array.from({ length: localStorage.length }, (_, i) => localStorage.key(i)!).filter((key) => key.startsWith(PREFIX))
    return keys.flatMap((key) => {
      const copy = key.slice(PREFIX.length)
      try {
        const { at, words } = JSON.parse(localStorage.getItem(key) ?? '') as LastWords
        if (!words.every((w) => Number.isSafeInteger(w.seq) && w.edits && Array.isArray(w.curves) && Array.isArray(w.purged))) throw new Error('damaged')
        return [{ copy, at: Number(at), words }]
      } catch {
        forgetLastWords(copy)
        return []
      }
    }).sort((a, b) => a.at - b.at)
  } catch {
    return []
  }
}
