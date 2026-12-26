import { type AppData, type Bean, type Brew, type Equipment, type MachineSample, type WeightSample, emptyAppData } from '../domain/models'
import { withPresetGrind } from '../domain/library'
import type { Recipe } from '../domain/recipe'
import { LIMITS, clamped, parseAppData, parseMachineSamples, parseSamples, sharedAppData, validatedRecipe } from '../domain/validation'
import { type ImportSummary, type ParsedImport, importBeanconqueror, importRecipes, mergeAppData } from '../import/importer'
import { dbChange, dbGet, dbKeys, isMemoryOnly, isStorageFull } from './db'
import { type Word, editsOf, forgetLastWords, keepLastWords, readLastWords, withEdits } from './lastWords'
import { newId } from '../domain/format'
import { tr } from '../domain/lang'
import { expiredBrews, restoreBrew, trashBrew } from '../domain/trash'
import { Store } from './store'

const DATA_KEY = 'appdata'
const SAMPLES_PREFIX = 'samples:'
/** Espresso: pressure/temperature/flow curve per brew. */
const MACHINE_PREFIX = 'machine:'
const SAFE_ID = /^[A-Za-z0-9_-]{1,120}$/

/** One change to the journal. It is repeated on whatever is stored when it is saved, so it only touches what it is about. */
interface Change {
  apply: (data: AppData) => AppData
  /** Curves saved together with it, by key. */
  curves?: Map<string, unknown>
  /** Brews deleted for good: their curves go too. */
  purged?: string[]
}
/** A change on its way to the journal, numbered by the copy of the app it was made in: each is stored once, whoever stores it. */
interface PendingChange extends Change { copy: string; seq: number }

/** Why changes aren't kept: the storage is full, writing failed, or the browser offers no storage. */
export type SaveProblem = 'full' | 'failed' | 'memory'

/**
 * All app data in IndexedDB. Weight curves are stored per brew so the main record stays small.
 *
 * The app can be open more than once (a tab and the installed app), each copy with its own data in memory. So a copy never writes
 * its data as a whole: it keeps the changes made here and applies them to the stored journal, in one transaction. The other copies
 * are told and read it again.
 */
export class Repository {
  readonly data = new Store<AppData>(emptyAppData())
  /** The brew the undo bar offers to bring back. */
  readonly justDeleted = new Store<string | null>(null)
  readonly saveProblem = new Store<SaveProblem | null>(null)
  private undoTimer: ReturnType<typeof setTimeout> | null = null
  private readonly samplesCache = new Map<string, WeightSample[]>()
  private saveTimer: ReturnType<typeof setTimeout> | null = null
  /** Nothing is written before the journal was read. */
  private loaded = false
  /** The stored journal as last seen here, and its revision: every write gives it a new one. `data` is this plus `pending`. */
  private saved = emptyAppData()
  private revision: string | null = null
  /** Changes that aren't stored yet, oldest first. */
  private pending: PendingChange[] = []
  /** Reads and writes of the journal run one after the other. */
  private last: Promise<unknown> = Promise.resolve()
  private channel: BroadcastChannel | null = null
  /** This copy of the app, and how many changes were made in it. */
  private readonly copy = newId()
  private changeCount = 0
  /** The last change of each copy that is in the stored journal. */
  private stored: ReadonlyMap<string, number> = new Map()

  /** Rejects if the journal can't be read; then nothing is written until a later call succeeds. */
  async load(): Promise<void> {
    await this.read()
    this.takeOverLastWords()
    if (await isMemoryOnly()) this.saveProblem.set('memory')
    this.purgeBrews(expiredBrews(this.data.get(), Date.now()))
  }

  /** Takes over what other open copies of the app save. */
  followOtherCopies(): void {
    if (this.channel || typeof BroadcastChannel === 'undefined') return
    this.channel = new BroadcastChannel('brewlog')
    this.channel.onmessage = () => void this.refresh()
  }

  /** Reads the journal again, e.g. when the app comes back to the foreground. */
  async refresh(): Promise<void> {
    if (!this.loaded) return
    // If it can't be read now, the next write still starts from the stored journal.
    await this.read().catch(() => undefined)
    this.takeOverLastWords()
  }

  /** Changes a copy of the app wrote down before it was closed, or can't store. */
  private takeOverLastWords(): void {
    for (const { copy, words } of readLastWords()) {
      if (copy === this.copy) continue
      for (const { seq, edits, curves, purged } of words) {
        if (seq <= (this.stored.get(copy) ?? 0) || this.pending.some((c) => c.copy === copy && c.seq === seq)) continue
        this.change({ apply: (d) => withEdits(d, edits), curves: new Map(curves), purged }, copy, seq)
      }
    }
    this.tidyLastWords()
  }

  /** Removes the notes whose changes are all stored. */
  private tidyLastWords(): void {
    for (const { copy, words } of readLastWords()) {
      // Without storage, those of others were only taken over for now.
      if (copy !== this.copy && this.saveProblem.get() === 'memory') continue
      if (words.every((w) => w.seq <= (this.stored.get(copy) ?? 0))) forgetLastWords(copy)
    }
  }

  private read(): Promise<void> {
    return this.inOrder(async () => {
      const stored = await dbGet(DATA_KEY)
      const next = this.journalIn(stored)
      this.loaded = true
      if (next === this.saved) return
      this.saved = next
      this.revision = revisionOf(stored)
      this.stored = storedChanges(stored) ?? this.stored
      this.pending = this.pending.filter(notIn(this.stored))
      this.data.set(applied(next, this.pending))
    })
  }

  /** The stored journal, re-validated before use; `saved` itself if nobody else wrote it. */
  private journalIn(stored: unknown): AppData {
    // Never written, or the browser cleared it under a running app: go on with what this copy knows.
    if (stored === undefined) return this.saved
    if (typeof stored !== 'object' || stored === null || Array.isArray(stored)) throw new Error(tr('The stored journal is damaged.'))
    const revision = revisionOf(stored)
    if (revision !== null && revision === this.revision) return this.saved
    const journal = parseAppData(stored)
    return { ...journal, equipment: journal.equipment.map(withPresetGrind) }
  }

  private inOrder<T>(task: () => Promise<T>): Promise<T> {
    const result = this.last.then(task)
    this.last = result.catch(() => undefined)
    return result
  }

  /** `transform` has to give the same result each time it runs on the same data: no new ids or times inside. */
  update(transform: (data: AppData) => AppData): void {
    this.change({ apply: transform })
  }

  private change(change: Change, copy = this.copy, seq = this.changeCount + 1): void {
    const next = change.apply(this.data.get())
    if (Object.is(next, this.data.get()) && !change.curves && !change.purged) return
    if (copy === this.copy) this.changeCount = seq
    this.pending.push({ ...change, copy, seq })
    this.data.set(next)
    // The first change is saved right away, the ones that follow (typing) after a short pause.
    if (this.saveTimer) clearTimeout(this.saveTimer)
    else void this.save()
    this.saveTimer = setTimeout(() => {
      this.saveTimer = null
      void this.save()
    }, 250)
  }

  /** Writes pending changes immediately (e.g. before the page is hidden). */
  flush(): void {
    if (this.saveTimer) clearTimeout(this.saveTimer)
    this.saveTimer = null
    this.writeDownLastWords()
    void this.save()
  }

  private writeDownLastWords(): void {
    if (!this.loaded || !this.pending.some((c) => c.copy === this.copy)) return
    const words: Word[] = []
    let data = this.saved
    for (const { apply, curves, purged, copy, seq } of this.pending) {
      const next = apply(data)
      // The ones taken over are still in the note they came from.
      if (copy === this.copy) words.push({ seq, edits: editsOf(data, next), curves: [...(curves ?? [])], purged: purged ?? [] })
      data = next
    }
    keepLastWords({ copy: this.copy, at: Date.now(), words })
  }

  /** Stores the pending changes. If that fails they stay pending, `saveProblem` says why, and the next save tries again. */
  save(): Promise<void> {
    return this.inOrder(async () => {
      if (!this.loaded || !this.pending.length) return
      try {
        await this.write()
      } catch (error) {
        this.saveProblem.set(isStorageFull(error) ? 'full' : 'failed')
      }
    })
  }

  /** Applies the pending changes, and `extra` after them, to the stored journal. Only call it `inOrder`. */
  private async write(extra?: (data: AppData) => Omit<Change, 'apply'> & { data: AppData }): Promise<void> {
    const changes = [...this.pending]
    const revision = newId()
    let inJournal = this.stored
    let base = this.saved
    let next = base
    await dbChange(DATA_KEY, (stored) => {
      base = this.journalIn(stored)
      const before = storedChanges(stored) ?? this.stored
      // Another copy may have taken over some of them from this copy's last words.
      const missing = changes.filter(notIn(before))
      inJournal = withChanges(before, missing)
      next = applied(base, missing)
      const added = extra?.(next)
      if (added) next = added.data
      const writes = new Map<string, unknown>([[DATA_KEY, { ...next, revision, changes: Object.fromEntries(inJournal) }]])
      const kept = new Set([...next.brews, ...next.deletedBrews.map((d) => d.brew)].map((b) => b.id))
      for (const { curves, purged } of added ? [...missing, added] : missing) {
        for (const [key, curve] of curves ?? []) writes.set(key, curve)
        // Another copy may have restored the brew.
        for (const id of purged ?? []) if (SAFE_ID.test(id) && !kept.has(id)) writes.set(SAMPLES_PREFIX + id, undefined).set(MACHINE_PREFIX + id, undefined)
      }
      return writes
    })
    const news = base !== this.saved || extra !== undefined
    this.saved = next
    this.revision = revision
    this.stored = inJournal
    this.pending = this.pending.filter((c) => !changes.includes(c))
    if (news) this.data.set(applied(next, this.pending))
    if (this.saveProblem.get() !== 'memory') this.saveProblem.set(null)
    this.tidyLastWords()
    this.channel?.postMessage(revision)
  }

  // Brews

  saveNewBrew(brew: Brew, samples: WeightSample[], machineSamples: MachineSample[] = []): void {
    this.cacheSamples(brew.id, samples)
    const curves = new Map<string, unknown>()
    if (SAFE_ID.test(brew.id)) curves.set(SAMPLES_PREFIX + brew.id, samples)
    if (SAFE_ID.test(brew.id) && machineSamples.length) curves.set(MACHINE_PREFIX + brew.id, machineSamples)
    this.change({
      curves,
      apply: (d) => (d.brews.some((b) => b.id === brew.id) ? d : {
        ...d,
        brews: [...d.brews, brew],
        beans: brew.beanId ? d.beans.map((b) => (b.id === brew.beanId ? { ...b, remaining: Math.max(0, b.remaining - brew.dose) } : b)) : d.beans,
      }),
    })
  }

  updateBrew(id: string, transform: (brew: Brew) => Brew): void {
    this.update((d) => withBrew(d, id, transform))
  }

  /** Saves the brew form: what differs between `before` (the brew it was opened with) and `after`. A new dose moves between brew and bag. */
  editBrew(before: Brew, after: Brew): void {
    const edits = changedFields(before, after)
    this.update((d) => {
      const entry = d.deletedBrews.find((x) => x.brew.id === before.id)
      const brew = d.brews.find((b) => b.id === before.id) ?? entry?.brew
      if (!brew) return d
      const extraDose = entry?.putBack ? 0 : (edits.dose ?? brew.dose) - brew.dose
      return {
        ...withBrew(d, before.id, (b) => ({ ...b, ...edits })),
        beans: extraDose && brew.beanId
          ? d.beans.map((bean) => (bean.id === brew.beanId ? { ...bean, remaining: clamped(bean.remaining - extraDose, 0, LIMITS.maxBagWeight) } : bean))
          : d.beans,
      }
    })
  }

  /** Re-assigns the beans of a brew and moves the dose between the bags. */
  assignBean(brewId: string, beanId: string | null): void {
    this.update((d) => {
      const brew = d.brews.find((b) => b.id === brewId)
      if (!brew || brew.beanId === beanId) return d
      return {
        ...d,
        beans: d.beans.map((bean) =>
          bean.id === brew.beanId ? { ...bean, remaining: bean.remaining + brew.dose }
            : bean.id === beanId ? { ...bean, remaining: Math.max(0, bean.remaining - brew.dose) } : bean),
        brews: d.brews.map((b) => (b.id === brewId ? { ...b, beanId } : b)),
      }
    })
  }

  /** Moves a brew to "Recently deleted"; its curves stay until it is purged. */
  deleteBrew(id: string, putBack = false): void {
    const now = Date.now()
    this.update((d) => trashBrew(d, id, putBack, now))
    this.justDeleted.set(id)
    if (this.undoTimer) clearTimeout(this.undoTimer)
    this.undoTimer = setTimeout(() => this.justDeleted.set(null), 8000)
  }

  restoreBrew(id: string): void {
    this.update((d) => restoreBrew(d, id))
    if (this.justDeleted.get() === id) this.justDeleted.set(null)
  }

  /** Deletes brews from "Recently deleted" for good. */
  purgeBrews(ids: string[]): void {
    if (!ids.length) return
    this.change({ purged: ids, apply: (d) => ({ ...d, deletedBrews: d.deletedBrews.filter((x) => !ids.includes(x.brew.id)) }) })
    for (const id of ids) this.samplesCache.delete(id)
  }

  /** Espresso: the machine/pressure curve of a brew (empty for most brews). */
  async machineSamples(brewId: string): Promise<MachineSample[]> {
    if (!SAFE_ID.test(brewId)) return []
    return parseMachineSamples(await this.curve(MACHINE_PREFIX + brewId))
  }

  async samples(brewId: string): Promise<WeightSample[]> {
    const cached = this.samplesCache.get(brewId)
    if (cached) return cached
    if (!SAFE_ID.test(brewId)) return []
    const loaded = parseSamples(await this.curve(SAMPLES_PREFIX + brewId))
    this.cacheSamples(brewId, loaded)
    return loaded
  }

  private async curve(key: string): Promise<unknown> {
    return this.pending.find((c) => c.curves?.has(key))?.curves?.get(key) ?? (await dbGet(key))
  }

  /** Already loaded weight curve, so a screen can render it right away (e.g. after Back). */
  peekSamples(brewId: string): WeightSample[] | undefined {
    return this.samplesCache.get(brewId)
  }

  /** Keeps the most recently used curves in memory (bounded). */
  private cacheSamples(brewId: string, samples: WeightSample[]): void {
    this.samplesCache.delete(brewId)
    this.samplesCache.set(brewId, samples)
    while (this.samplesCache.size > 20) this.samplesCache.delete(this.samplesCache.keys().next().value!)
  }

  // Beans, gear, recipes

  // Forms pass the item they were opened with as `before`, so saving one only changes what was edited in it.

  upsertBean(bean: Bean, before?: Bean): void {
    const put = this.putInto(this.data.get().beans, bean, before)
    this.update((d) => ({ ...d, beans: put(d.beans) }))
  }

  deleteBean(id: string): void {
    this.update((d) => ({
      ...d,
      beans: d.beans.filter((b) => b.id !== id),
      brews: d.brews.map((b) => (b.beanId === id ? { ...b, beanId: null } : b)),
    }))
  }

  upsertEquipment(item: Equipment, before?: Equipment): void {
    const put = this.putInto(this.data.get().equipment, item, before)
    this.update((d) => ({ ...d, equipment: put(d.equipment) }))
  }

  deleteEquipment(id: string): void {
    this.update((d) => ({ ...d, equipment: d.equipment.filter((e) => e.id !== id) }))
  }

  upsertRecipe(recipe: Recipe, before?: Recipe): void {
    const put = this.putInto(this.data.get().customRecipes, { ...validatedRecipe(recipe), isCustom: true }, before?.isCustom ? before : undefined)
    this.update((d) => ({ ...d, customRecipes: put(d.customRecipes) }))
  }

  deleteRecipe(id: string): void {
    this.update((d) => ({ ...d, customRecipes: d.customRecipes.filter((r) => r.id !== id) }))
  }

  /** Adds an item that isn't there, otherwise edits it. One that was deleted since its form was opened (`before`) stays deleted. */
  private putInto<T extends { id: string }>(list: T[], item: T, before?: T): (list: T[]) => T[] {
    const current = list.find((x) => x.id === item.id)
    if (!current && before?.id === item.id) return (all) => all
    if (!current) return (all) => (all.some((x) => x.id === item.id) ? all : [...all, item])
    const edits = changedFields(before ?? current, item)
    return (all) => all.map((x) => (x.id === item.id ? { ...x, ...edits } : x))
  }

  // Backup

  /**
   * Everything as one JSON document, the BrewCurve backup format shared by iOS, Android and web (docs/data-formats.md):
   * `{ app: "BrewLog", format: 1, exportedAt, data, samples: {brewId: [[t, w], …]}, machine: {brewId: [{t, p, c, f}, …]} }`.
   * Includes changes that couldn't be saved. `skipUnreadable` leaves out stored curves that can't be read, instead of failing.
   */
  async exportBackup(skipUnreadable = false): Promise<string> {
    await this.save()
    const stored = async (prefix: string): Promise<Map<string, unknown>> => {
      const curves = new Map<string, unknown>()
      try {
        for (const key of await dbKeys(prefix)) curves.set(key, await dbGet(key))
      } catch (error) {
        if (!skipUnreadable) throw error
        if (prefix === SAMPLES_PREFIX) for (const [id, samples] of this.samplesCache) curves.set(prefix + id, samples)
      }
      for (const change of this.pending) for (const [key, curve] of change.curves ?? []) if (key.startsWith(prefix)) curves.set(key, curve)
      return curves
    }
    const current = this.data.get()
    const deleted = new Set(current.deletedBrews.map((d) => d.brew.id))
    const samples: Record<string, [number, number][]> = {}
    for (const [key, curve] of await stored(SAMPLES_PREFIX)) {
      const id = key.slice(SAMPLES_PREFIX.length)
      if (deleted.has(id)) continue
      samples[id] = parseSamples(curve).map((s) => [s.t, s.w])
    }
    const machine: Record<string, MachineSample[]> = {}
    for (const [key, curve] of await stored(MACHINE_PREFIX)) {
      const id = key.slice(MACHINE_PREFIX.length)
      if (!deleted.has(id)) machine[id] = parseMachineSamples(curve)
    }
    return JSON.stringify({ app: 'BrewLog', format: 1, exportedAt: new Date().toISOString(), data: sharedAppData(current), samples, machine })
  }

  /**
   * Applies an imported file. BrewCurve backups are merged: what isn't there yet (by id) is added, nothing is replaced.
   * The file is untrusted: everything is parsed, validated and limited.
   */
  async applyImport(parsed: ParsedImport, presetIds: Set<string>): Promise<ImportSummary> {
    let summary: ImportSummary | undefined
    // Merged into the stored journal and written at once: if that fails, nothing was imported.
    await this.inOrder(() => {
      if (!this.loaded) throw new Error('The journal is not loaded')
      return this.write((current) => {
        const result = imported(current, parsed, presetIds)
        summary = result.summary
        return result
      })
    })
    return summary!
  }
}

function imported(current: AppData, parsed: ParsedImport, presetIds: Set<string>): { data: AppData; curves?: Map<string, unknown>; summary: ImportSummary } {
  if (parsed.kind === 'recipes') return importRecipes(current, parsed.recipes.map(validatedRecipe), presetIds)
  if (parsed.kind === 'beanconqueror') {
    const result = importBeanconqueror(current, parsed.backup)
    return { ...result, data: parseAppData(result.data) }
  }
  const raw = parsed.backup as { app?: unknown; data?: unknown; samples?: unknown; machine?: unknown }
  const incoming = parseAppData(raw.app === 'BrewLog' ? raw.data : raw)
  const { data, summary, newBrewIds } = mergeAppData(current, incoming, presetIds)
  const curves = new Map<string, unknown>()
  const collect = (prefix: string, map: unknown, parse: (v: unknown) => unknown[]) => {
    if (typeof map !== 'object' || map === null) return
    for (const [id, value] of Object.entries(map as Record<string, unknown>).slice(0, LIMITS.maxBrews)) {
      if (SAFE_ID.test(id) && newBrewIds.has(id)) curves.set(prefix + id, parse(value))
    }
  }
  collect(SAMPLES_PREFIX, raw.samples, parseSamples)
  collect(MACHINE_PREFIX, raw.machine, parseMachineSamples)
  // A brew that came back with the backup isn't deleted any more.
  data.deletedBrews = data.deletedBrews.filter((d) => !newBrewIds.has(d.brew.id))
  return { data, curves, summary }
}

const applied = (data: AppData, changes: Change[]): AppData => changes.reduce((d, change) => change.apply(d), data)

const revisionOf = (stored: unknown): string | null => {
  const revision = (stored as { revision?: unknown } | undefined)?.revision
  return typeof revision === 'string' ? revision : null
}

/** The journal says which changes it has: the number of the last one by copy, the most recent copies last. Null if there is no journal. */
function storedChanges(stored: unknown): Map<string, number> | null {
  if (stored === undefined) return null
  const { changes } = stored as { changes?: unknown }
  if (typeof changes !== 'object' || changes === null) return new Map()
  return new Map(Object.entries(changes).filter((entry): entry is [string, number] => Number.isSafeInteger(entry[1])))
}

/** Copies that saved long ago have no last words left. */
const MAX_COPIES = 100

function withChanges(stored: ReadonlyMap<string, number>, changes: PendingChange[]): Map<string, number> {
  const next = new Map(stored)
  for (const { copy, seq } of changes) {
    const last = Math.max(seq, next.get(copy) ?? 0)
    next.delete(copy)
    next.set(copy, last)
  }
  return new Map([...next].slice(-MAX_COPIES))
}

const notIn = (stored: ReadonlyMap<string, number>) => ({ copy, seq }: PendingChange) => seq > (stored.get(copy) ?? 0)

/** Edits a brew, also one that was deleted meanwhile: restoring it brings the edit back too. */
const withBrew = (data: AppData, id: string, edit: (brew: Brew) => Brew): AppData => ({
  ...data,
  brews: data.brews.map((b) => (b.id === id ? edit(b) : b)),
  deletedBrews: data.deletedBrews.map((d) => (d.brew.id === id ? { ...d, brew: edit(d.brew) } : d)),
})

const changedFields = <T extends object>(before: T, after: T): Partial<T> =>
  Object.fromEntries(Object.entries(after).filter(([key, value]) => JSON.stringify(value ?? null) !== JSON.stringify(before[key as keyof T] ?? null))) as Partial<T>
