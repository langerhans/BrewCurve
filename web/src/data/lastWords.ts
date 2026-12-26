import type { AppData } from '../domain/models'
import { parseAppData } from '../domain/validation'

// What was changed last when the page goes away. IndexedDB answers later, and a closing page doesn't wait for it; localStorage
// writes at once. The next start of the app, or another open copy, adds it to the journal.

const PREFIX = 'brewcurve.lastWords.'
const LISTS = ['beans', 'equipment', 'brews', 'customRecipes', 'deletedBrews'] as const
type Item = Record<string, unknown>
interface ListEdits { added: Item[]; edited: Record<string, Item>; removed: string[] }

export interface LastWords {
  key: string
  /** The revision the journal gets if these changes were stored after all. */
  revision: string
  apply: (data: AppData) => AppData
  curves: Map<string, unknown>
  purged: string[]
}

const idOf = (item: unknown): string => {
  const { id, brew } = item as { id?: string; brew?: { id: string } }
  return id ?? brew?.id ?? ''
}
const same = (a: unknown, b: unknown) => JSON.stringify(a ?? null) === JSON.stringify(b ?? null)

function editsOf(before: readonly object[], after: readonly object[]): ListEdits {
  const old = new Map(before.map((x) => [idOf(x), x as Item]))
  const edits: ListEdits = { added: [], edited: {}, removed: [] }
  for (const item of after as Item[]) {
    const id = idOf(item)
    const was = old.get(id)
    old.delete(id)
    if (was === item) continue
    if (!was) { edits.added.push(item); continue }
    const fields = [...new Set([...Object.keys(was), ...Object.keys(item)])].filter((key) => !same(was[key], item[key]))
    if (fields.length) edits.edited[id] = Object.fromEntries(fields.map((key) => [key, item[key] ?? null]))
  }
  edits.removed = [...old.keys()]
  return edits
}

/** Only items that are still there are edited: what another copy deleted stays deleted. */
function withEdits(list: readonly object[], { added, edited, removed }: ListEdits): object[] {
  const there = new Set(list.map(idOf))
  return [
    ...list.filter((x) => !removed.includes(idOf(x))).map((x) => (Object.hasOwn(edited, idOf(x)) ? { ...x, ...edited[idOf(x)] } : x)),
    ...added.filter((x) => !there.has(idOf(x))),
  ]
}

/** Keeps what turns `before` (the stored journal) into `after`. */
export function keepLastWords(key: string, revision: string, before: AppData, after: AppData, curves: Map<string, unknown>, purged: string[]): void {
  try {
    const lists = Object.fromEntries(LISTS.map((name) => [name, editsOf(before[name], after[name])]))
    localStorage.setItem(PREFIX + key, JSON.stringify({ revision, lists, curves: [...curves], purged }))
  } catch {
    // Full or switched off: IndexedDB may still make it.
  }
}

export function forgetLastWords(keys: Iterable<string>): void {
  try {
    for (const key of keys) localStorage.removeItem(PREFIX + key)
  } catch {
    // Switched off: there are none.
  }
}

export function readLastWords(): LastWords[] {
  try {
    const keys = Array.from({ length: localStorage.length }, (_, i) => localStorage.key(i)!).filter((key) => key.startsWith(PREFIX))
    return keys.flatMap((full) => {
      const key = full.slice(PREFIX.length)
      try {
        const { revision, lists, curves, purged } = JSON.parse(localStorage.getItem(full) ?? '') as
          { revision: string; lists: Record<string, ListEdits>; curves: [string, unknown][]; purged: string[] }
        const apply = (data: AppData) => {
          const next = { ...data, ...Object.fromEntries(LISTS.map((name) => [name, withEdits(data[name], lists[name])])) } as AppData
          // A new brew that was stored after all, and deleted since, stays in "Recently deleted".
          const added = new Set(lists.brews.added.map(idOf))
          const deleted = new Set(next.deletedBrews.map(idOf))
          return parseAppData({ ...next, brews: next.brews.filter((b) => !(added.has(b.id) && deleted.has(b.id))) })
        }
        // Damaged ones fail here, not while the journal is written.
        apply(parseAppData({}))
        return [{ key, revision, apply, curves: new Map(curves), purged }]
      } catch {
        forgetLastWords([key])
        return []
      }
    })
  } catch {
    return []
  }
}
