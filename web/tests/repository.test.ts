import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import type { Repository } from '../src/data/repository'
import type { AppData, Bean, Brew } from '../src/domain/models'
import type { Recipe } from '../src/domain/recipe'
import { parseAppData } from '../src/domain/validation'
import { FakeIndexedDb } from './fakeIndexedDb'

class FakeLocalStorage {
  items = new Map<string, string>()
  full = false
  get length() { return this.items.size }
  key(index: number) { return [...this.items.keys()][index] ?? null }
  getItem(key: string) { return this.items.get(key) ?? null }
  setItem(key: string, value: string) {
    if (this.full) throw quota()
    this.items.set(key, value)
  }
  removeItem(key: string) { this.items.delete(key) }
}

let db: FakeIndexedDb
let local: FakeLocalStorage
const open: Repository[] = []

beforeEach(() => {
  db = new FakeIndexedDb()
  vi.stubGlobal('indexedDB', db)
  local = new FakeLocalStorage()
  vi.stubGlobal('localStorage', local)
})
afterEach(() => {
  for (const repository of open.splice(0) as unknown as { channel: BroadcastChannel | null; saveTimer?: ReturnType<typeof setTimeout>; pending: unknown[] }[]) {
    repository.channel?.close()
    // What it couldn't store must not end up in the next test.
    clearTimeout(repository.saveTimer)
    repository.pending = []
  }
  vi.unstubAllGlobals()
})

/** Another open copy of the app: its own modules, memory and database connection. `following` hears what the others save. */
async function newCopy(following = false): Promise<Repository> {
  vi.resetModules()
  const { Repository } = await import('../src/data/repository')
  const repository = new Repository()
  open.push(repository)
  if (following) repository.followOtherCopies()
  return repository
}
async function openCopy(following = false): Promise<Repository> {
  const repository = await newCopy(following)
  await repository.load()
  return repository
}

const brew = (id: string, more: Partial<Brew> = {}): Brew =>
  ({ ...parseAppData({ brews: [{ id, recipeName: 'V60', dose: 15, targetWater: 250, finalWeight: 250, totalTime: 180, date: Date.now() }] }).brews[0], ...more })
const bean = (id: string, more: Partial<Bean> = {}): Bean => ({ ...parseAppData({ beans: [{ id, name: 'Guji', remaining: 250 }] }).beans[0], ...more })
const stored = (): AppData => parseAppData(db.records.get('appdata'))
const ids = (list: { id: string }[]) => list.map((x) => x.id).sort()
const quota = () => new DOMException('full', 'QuotaExceededError')

/** What the real app has in the store before this version: no revision. */
const seed = (data: Partial<AppData>) => db.records.set('appdata', structuredClone({ ...parseAppData({}), ...data }))

describe('two open copies', () => {
  it('keep the brews of both', async () => {
    const a = await openCopy()
    const b = await openCopy()
    a.upsertBean(bean('x'))
    await a.save()
    b.saveNewBrew(brew('b1'), [{ t: 0, w: 0 }, { t: 180, w: 250 }])
    await b.save()
    a.flush()
    a.saveNewBrew(brew('a1'), [])
    await a.save()
    expect(ids(stored().brews)).toEqual(['a1', 'b1'])
    expect(ids(stored().beans)).toEqual(['x'])
    expect(db.records.get('samples:b1')).toHaveLength(2)
    expect(ids(a.data.get().brews)).toEqual(['a1', 'b1'])
  })

  it('writes nothing when nothing is pending, also after the timer has fired', async () => {
    const a = await openCopy()
    a.upsertBean(bean('x'))
    await new Promise((resolve) => setTimeout(resolve, 300))
    await a.save()
    const before = db.records.get('appdata')
    a.flush()
    await a.save()
    expect(db.records.get('appdata')).toBe(before)
  })

  it('saving at the same moment loses neither', async () => {
    seed({ beans: [bean('x')] })
    const [a, b] = [await openCopy(), await openCopy()]
    a.saveNewBrew(brew('a1', { beanId: 'x' }), [])
    b.saveNewBrew(brew('b1', { beanId: 'x' }), [])
    await Promise.all([a.save(), b.save()])
    expect(ids(stored().brews)).toEqual(['a1', 'b1'])
    expect(stored().beans[0].remaining).toBe(220)
  })

  it('edit different fields of the same brew', async () => {
    seed({ brews: [brew('1')] })
    const [a, b] = [await openCopy(), await openCopy()]
    a.updateBrew('1', (x) => ({ ...x, notes: 'floral' }))
    await a.save()
    b.updateBrew('1', (x) => ({ ...x, tds: 1.4 }))
    await b.save()
    expect(stored().brews[0]).toMatchObject({ notes: 'floral', tds: 1.4 })
  })

  it('a deleted brew stays deleted when the other copy saves, and an edit of it is kept for restoring', async () => {
    seed({ brews: [brew('1'), brew('2')] })
    const [a, b] = [await openCopy(), await openCopy()]
    a.deleteBrew('1')
    await a.save()
    b.updateBrew('1', (x) => ({ ...x, notes: 'late' }))
    b.updateBrew('2', (x) => ({ ...x, notes: 'kept' }))
    await b.save()
    expect(stored().brews.map((x) => [x.id, x.notes])).toEqual([['2', 'kept']])
    expect(stored().deletedBrews.map((d) => d.brew.notes)).toEqual(['late'])
    expect(ids(b.data.get().brews)).toEqual(['2'])
  })

  it('a brew deleted for good does not come back, with its curves', async () => {
    const a = await openCopy()
    a.saveNewBrew(brew('1'), [{ t: 0, w: 0 }], [{ t: 0, p: 9 }])
    a.deleteBrew('1')
    await a.save()
    const b = await openCopy()
    a.purgeBrews(['1'])
    await a.save()
    b.restoreBrew('1')
    b.upsertBean(bean('x'))
    await b.save()
    expect([stored().brews, stored().deletedBrews]).toEqual([[], []])
    expect([...db.records.keys()]).toEqual(['appdata'])
  })

  it('purging keeps the curves of a brew the other copy has restored', async () => {
    const a = await openCopy()
    a.saveNewBrew(brew('1'), [{ t: 0, w: 0 }])
    a.deleteBrew('1')
    await a.save()
    const b = await openCopy()
    a.restoreBrew('1')
    await a.save()
    b.purgeBrews(['1'])
    await b.save()
    expect(ids(stored().brews)).toEqual(['1'])
    expect(db.records.has('samples:1')).toBe(true)
  })

  it('deleted beans, gear and recipes stay deleted when the other copy edits them', async () => {
    seed({ beans: [bean('x')], brews: [brew('1', { beanId: 'x' })] })
    const [a, b] = [await openCopy(), await openCopy()]
    a.deleteBean('x')
    await a.save()
    b.upsertBean(bean('x', { notes: 'edited' }))
    await b.save()
    expect(stored().beans).toEqual([])
    expect(stored().brews[0].beanId).toBe(null)
  })

  it('a form that was open for long only changes what was edited in it', async () => {
    seed({ beans: [bean('x')], brews: [brew('1', { beanId: 'x' })] })
    const [a, b] = [await openCopy(), await openCopy()]
    const openedBean = a.data.get().beans[0]
    const openedBrew = a.data.get().brews[0]
    b.saveNewBrew(brew('2', { beanId: 'x' }), [])
    b.updateBrew('1', (x) => ({ ...x, tds: 1.3 }))
    await b.save()
    await a.refresh()
    a.upsertBean({ ...openedBean, roaster: 'Local' }, openedBean)
    a.editBrew(openedBrew, { ...openedBrew, dose: 18, waterTemp: 92 })
    await a.save()
    expect(stored().beans[0]).toMatchObject({ roaster: 'Local', remaining: 232 })
    expect(stored().brews.find((x) => x.id === '1')).toMatchObject({ tds: 1.3, dose: 18, waterTemp: 92 })
  })

  it('imports into what the other copy has saved', async () => {
    const [a, b] = [await openCopy(), await openCopy()]
    b.saveNewBrew(brew('b1'), [])
    await b.save()
    const summary = await a.applyImport({ kind: 'brewlog', backup: { app: 'BrewLog', data: { brews: [brew('b1'), brew('i1')] }, samples: { i1: [[0, 0], [5, 40]] } } }, new Set())
    expect([summary.brews, summary.skippedBrews]).toEqual([1, 1])
    expect(ids(stored().brews)).toEqual(['b1', 'i1'])
    expect(ids(a.data.get().brews)).toEqual(['b1', 'i1'])
    expect(await a.samples('i1')).toHaveLength(2)
  })

  it('show what the other one saves, and keep their own unsaved changes', async () => {
    const [a, b] = [await openCopy(true), await openCopy(true)]
    a.saveNewBrew(brew('a1'), [])
    await a.save()
    await vi.waitFor(() => expect(ids(b.data.get().brews)).toEqual(['a1']))
    db.failWrites = quota()
    b.updateBrew('a1', (x) => ({ ...x, notes: 'mine' }))
    await b.save()
    db.failWrites = null
    a.saveNewBrew(brew('a2'), [])
    await a.save()
    await vi.waitFor(() => expect(ids(b.data.get().brews)).toEqual(['a1', 'a2']))
    expect(b.data.get().brews.find((x) => x.id === 'a1')?.notes).toBe('mine')
    await b.save()
    expect(stored().brews.find((x) => x.id === 'a1')?.notes).toBe('mine')
  })

  it('notices a copy that still runs an older version and writes no revision', async () => {
    const a = await openCopy()
    a.saveNewBrew(brew('1'), [])
    await a.save()
    seed({ ...stored(), brews: [...stored().brews, brew('old')] })
    a.saveNewBrew(brew('2'), [])
    await a.save()
    expect(ids(stored().brews)).toEqual(['1', '2', 'old'])
  })
})

describe('reading fails', () => {
  it.each(['failOpen', 'failReads'] as const)('%s: rejects, writes nothing, and works after a retry', async (failure) => {
    seed({ brews: [brew('1')] })
    const before = db.records.get('appdata')
    const a = await newCopy()
    db[failure] = new DOMException('Internal error', 'UnknownError')
    await expect(a.load()).rejects.toThrow('Internal error')
    a.upsertBean(bean('x'))
    a.flush()
    await a.save()
    await expect(a.applyImport({ kind: 'recipes', recipes: [] as Recipe[] }, new Set())).rejects.toThrow()
    db[failure] = null
    await a.save()
    expect(db.records.get('appdata')).toBe(before)

    await a.load()
    await a.save()
    expect(ids(a.data.get().brews)).toEqual(['1'])
    expect([ids(stored().brews), ids(stored().beans)]).toEqual([['1'], ['x']])
  })

  it('leaves a damaged journal alone', async () => {
    db.records.set('appdata', 'garbage')
    const a = await newCopy()
    await expect(a.load()).rejects.toThrow('The stored journal is damaged.')
    a.flush()
    await a.save()
    expect(db.records.get('appdata')).toBe('garbage')
  })

  it('writes the journal back if the browser cleared it under the running app', async () => {
    seed({ brews: [brew('1')] })
    const a = await openCopy()
    db.records.clear()
    await a.refresh()
    a.upsertBean(bean('x'))
    await a.save()
    expect(ids(stored().brews)).toEqual(['1'])
  })

  it.each([['with', false], ['without', true]])('opens the database again after it was closed %s notice', async (_, silently) => {
    seed({ brews: [brew('1')] })
    const a = await openCopy()
    db.closeAll(silently)
    a.saveNewBrew(brew('2'), [{ t: 0, w: 0 }])
    await a.save()
    expect(a.saveProblem.get()).toBe(null)
    expect(ids(stored().brews)).toEqual(['1', '2'])
  })

  it('makes way for a newer version of the database', async () => {
    const a = await openCopy()
    const [connection] = db.connections
    connection.onversionchange?.()
    expect(connection.closed).toBe(true)
    a.upsertBean(bean('x'))
    await a.save()
    expect(ids(stored().beans)).toEqual(['x'])
  })
})

describe('writing fails', () => {
  it.each([['failWrites', 'QuotaExceededError', 'full'], ['failCommits', 'QuotaExceededError', 'full'], ['failCommits', 'UnknownError', 'failed']] as const)(
    '%s with %s: says so, keeps the changes and saves them later', async (failure, name, problem) => {
      seed({ beans: [bean('x')] })
      const a = await openCopy()
      db[failure] = new DOMException('no', name)
      a.saveNewBrew(brew('1', { beanId: 'x' }), [{ t: 0, w: 0 }], [{ t: 0, p: 9 }])
      await a.save()
      expect(a.saveProblem.get()).toBe(problem)
      expect([...db.records.keys()]).toEqual(['appdata'])
      expect(stored().brews).toEqual([])
      expect(await a.machineSamples('1')).toHaveLength(1)

      db[failure] = null
      await a.save()
      expect(a.saveProblem.get()).toBe(null)
      expect(ids(stored().brews)).toEqual(['1'])
      expect(stored().beans[0].remaining).toBe(235)
      expect(db.records.has('samples:1') && db.records.has('machine:1')).toBe(true)
    })

  it('the backup has the changes that could not be saved', async () => {
    const a = await openCopy()
    a.saveNewBrew(brew('1'), [{ t: 0, w: 0 }])
    await a.save()
    db.failWrites = quota()
    a.saveNewBrew(brew('2'), [{ t: 0, w: 0 }, { t: 1, w: 5 }], [{ t: 0, p: 9 }])
    const backup = JSON.parse(await a.exportBackup())
    expect(ids(backup.data.brews)).toEqual(['1', '2'])
    expect(backup.samples).toEqual({ 1: [[0, 0]], 2: [[0, 0], [1, 5]] })
    expect(Object.keys(backup.machine)).toEqual(['2'])

    db.failReads = new DOMException('Internal error', 'UnknownError')
    await expect(a.exportBackup()).rejects.toThrow('Internal error')
    expect(ids(JSON.parse(await a.exportBackup(true)).data.brews)).toEqual(['1', '2'])
  })

  it('a failed import changes nothing', async () => {
    const a = await openCopy()
    db.failCommits = quota()
    await expect(a.applyImport({ kind: 'brewlog', backup: { app: 'BrewLog', data: { brews: [brew('1')] } } }, new Set())).rejects.toThrow('full')
    expect(a.data.get().brews).toEqual([])
    db.failCommits = null
    a.upsertBean(bean('x'))
    await a.save()
    expect(stored().brews).toEqual([])
  })

  it('says when the browser offers no storage', async () => {
    db.failOpen = new DOMException('denied', 'SecurityError')
    const a = await openCopy()
    a.upsertBean(bean('x'))
    await a.save()
    expect(a.saveProblem.get()).toBe('memory')
    expect(ids(JSON.parse(await a.exportBackup()).data.beans)).toEqual(['x'])
  })
})

describe('last words', () => {
  /** The page goes away while it still waits for IndexedDB: nothing it does from now on is stored. */
  function close(copy: Repository) {
    copy.flush()
    const gone = db
    db = new FakeIndexedDb()
    db.records = new Map(gone.records)
    vi.stubGlobal('indexedDB', db)
    // Not an error that makes it connect again.
    gone.failWrites = quota()
  }

  it('typed right before closing are there at the next start, once', async () => {
    seed({ beans: [bean('x')], brews: [brew('1', { notes: 'flo', tds: 1.3 })] })
    const a = await openCopy()
    a.updateBrew('1', (b) => ({ ...b, notes: 'floral', tds: null }))
    a.saveNewBrew(brew('2', { beanId: 'x' }), [{ t: 0, w: 0 }], [{ t: 0, p: 9 }])
    close(a)
    expect(stored().brews).toHaveLength(1)

    const b = await openCopy()
    expect(b.data.get().brews[0]).toMatchObject({ notes: 'floral', tds: null })
    await b.save()
    expect(ids(stored().brews)).toEqual(['1', '2'])
    expect(stored().beans[0].remaining).toBe(235)
    expect(db.records.has('samples:2') && db.records.has('machine:2')).toBe(true)
    expect(local.items.size).toBe(0)
  })

  it('leave nothing behind when the journal was stored in time', async () => {
    const a = await openCopy()
    a.upsertBean(bean('x'))
    a.flush()
    expect(local.items.size).toBe(1)
    await a.save()
    expect(local.items.size).toBe(0)
  })

  it('that were stored after all do not undo what came later', async () => {
    const a = await openCopy()
    a.upsertBean(bean('x'))
    await a.save()
    const b = await openCopy()
    a.upsertBean(bean('x', { notes: 'old' }))
    await a.save()
    a.upsertBean(bean('x', { notes: 'last' }))
    a.flush()
    const words = new Map(local.items)
    await a.save()
    // The page was gone before it could tidy up, and the other copy writes before it looks.
    local.items = words
    b.upsertBean(bean('x', { notes: 'newer' }))
    await b.save()
    await b.refresh()
    await b.save()
    expect(stored().beans[0].notes).toBe('newer')
    expect(local.items.size).toBe(0)
  })

  it('only touch what was changed, and leave deleted items deleted', async () => {
    seed({ beans: [bean('x'), bean('y')], brews: [brew('1')] })
    const [a, b] = [await openCopy(), await openCopy()]
    a.upsertBean(bean('x', { notes: 'late' }))
    a.updateBrew('1', (x) => ({ ...x, notes: 'floral' }))
    a.deleteBean('y')
    close(a)
    const c = await openCopy()
    expect(b.data.get().beans).toHaveLength(2)
    await c.save()
    expect(ids(stored().beans)).toEqual(['x'])

    c.updateBrew('1', (x) => ({ ...x, notes: 'gone soon' }))
    c.upsertBean(bean('x', { notes: 'gone soon' }))
    close(c)
    const words = new Map(local.items)
    local.items = new Map()
    const d = await openCopy()
    d.deleteBean('x')
    d.updateBrew('1', (x) => ({ ...x, tds: 1.4 }))
    await d.save()
    local.items = words
    await d.refresh()
    await d.save()
    expect(stored().beans).toEqual([])
    expect(stored().brews[0]).toMatchObject({ notes: 'gone soon', tds: 1.4 })
  })

  it.each([0, 1, 2, 3, 4, 5, 6])('written down while saving (%i tasks in) do not undo what came later', async (tasks) => {
    seed({ beans: [bean('x', { remaining: 250 })] })
    const a = await openCopy()
    a.upsertBean(bean('x', { notes: 'last' }))
    a.saveNewBrew(brew('1', { beanId: 'x' }), [])
    for (let i = 0; i < tasks; i++) await new Promise((resolve) => setTimeout(resolve, 0))
    a.flush()
    const words = new Map(local.items)
    await a.save()
    const b = await openCopy()
    b.upsertBean({ ...b.data.get().beans[0], notes: 'newer' })
    b.deleteBrew('1')
    await b.save()
    local.items = words
    const c = await openCopy()
    await c.save()
    expect(stored().beans[0]).toMatchObject({ notes: 'newer', remaining: 235 })
    expect([stored().brews.length, stored().deletedBrews.length]).toEqual([0, 1])
    expect(local.items.size).toBe(0)
  })

  it('made after the write that still got through are the only ones added', async () => {
    seed({ beans: [bean('x')] })
    const a = await openCopy()
    a.saveNewBrew(brew('1', { beanId: 'x' }), [])
    // The first save has started, the second change isn't part of it.
    await new Promise((resolve) => setTimeout(resolve, 0))
    a.saveNewBrew(brew('2', { beanId: 'x' }), [])
    a.flush()
    const words = new Map(local.items)
    expect(JSON.parse([...words.values()][0]).words).toHaveLength(2)
    while (!stored().brews.length) await new Promise((resolve) => setTimeout(resolve, 0))
    expect(ids(stored().brews)).toEqual(['1'])
    close(a)
    local.items = words
    const b = await openCopy()
    await b.save()
    expect(ids(stored().brews)).toEqual(['1', '2'])
    expect(stored().beans[0].remaining).toBe(220)
  })

  it('and a brew of another copy both come out of the bag', async () => {
    seed({ beans: [bean('x')] })
    const a = await openCopy()
    a.saveNewBrew(brew('a', { beanId: 'x' }), [])
    close(a)
    const words = new Map(local.items)
    local.items = new Map()
    const b = await openCopy()
    b.saveNewBrew(brew('b', { beanId: 'x' }), [])
    await b.save()
    local.items = words
    await b.refresh()
    await b.save()
    expect(ids(stored().brews)).toEqual(['a', 'b'])
    expect(stored().beans[0].remaining).toBe(220)
  })

  it('leave alone what another copy has changed since', async () => {
    seed({ beans: [bean('x')], brews: [brew('1', { beanId: 'x' })] })
    const a = await openCopy()
    a.upsertBean(bean('x', { notes: 'older ', roaster: 'Local' }))
    a.deleteBrew('1', true)
    close(a)
    const words = new Map(local.items)
    local.items = new Map()
    const b = await openCopy()
    b.upsertBean(bean('x', { notes: 'newer' }))
    b.deleteBrew('1', true)
    await b.save()
    local.items = words
    await b.refresh()
    await b.save()
    expect(stored().beans[0]).toMatchObject({ notes: 'newer', roaster: 'Local', remaining: 265 })
    expect(stored().deletedBrews).toHaveLength(1)
  })

  it('fit when the saved text was tidied up', async () => {
    seed({ beans: [bean('x')] })
    const a = await openCopy()
    a.upsertBean(bean('x', { notes: 'floral ' }))
    await a.save()
    a.upsertBean(bean('x', { notes: 'floral and sweet' }))
    close(a)
    const b = await openCopy()
    expect(b.data.get().beans[0].notes).toBe('floral and sweet')
  })

  it('of several copies are added in the order they were written', async () => {
    seed({ brews: [brew('1')] })
    const word = (seq: number, before: string, after: string) => ({ seq, curves: [], purged: [], edits: { brews: { added: [], removed: [], edited: { 1: { before: { notes: before }, after: { notes: after } } } } } })
    local.items.set('brewcurve.lastWords.b', JSON.stringify({ at: 2, words: [word(1, 'one', 'two')] }))
    local.items.set('brewcurve.lastWords.a', JSON.stringify({ at: 1, words: [word(1, '', 'one')] }))
    const a = await openCopy()
    expect(a.data.get().brews[0].notes).toBe('two')
  })

  it('taken over from a copy that is still open are not stored twice', async () => {
    seed({ beans: [bean('x')] })
    const [a, b] = [await openCopy(), await openCopy()]
    db.failWrites = quota()
    a.saveNewBrew(brew('1', { beanId: 'x' }), [])
    a.flush()
    await a.save()
    db.failWrites = null
    await b.refresh()
    b.deleteBrew('1', true)
    await b.save()
    a.upsertBean(bean('y'))
    await a.save()
    expect(stored().brews).toEqual([])
    expect(stored().deletedBrews).toHaveLength(1)
    expect(stored().beans.map((x) => x.remaining)).toEqual([250, 250])
    expect(a.data.get().beans[0].remaining).toBe(250)
    expect(local.items.size).toBe(0)
  })

  it('of a new brew that was deleted since do not list it twice', async () => {
    const a = await openCopy()
    a.saveNewBrew(brew('1'), [])
    a.flush()
    const words = new Map(local.items)
    await a.save()
    a.deleteBrew('1')
    await a.save()
    local.items = words
    const b = await openCopy()
    await b.save()
    expect([stored().brews.length, stored().deletedBrews.length]).toEqual([0, 1])
  })

  it('that are damaged, or do not fit, stop nothing', async () => {
    local.items.set('brewcurve.lastWords.a', '{"revision":"r","lists":{"beans"')
    local.items.set('brewcurve.lastWords.b', '{"at":1,"words":[{"seq":1}]}')
    local.items.set('other', 'stays')
    const a = await openCopy()
    expect([...local.items.keys()]).toEqual(['other'])
    local.items.set('brewcurve.lastWords.c', JSON.stringify({ at: 1, words: [{ seq: 1, edits: { beans: { added: 5 } }, curves: [], purged: [] }] }))
    await a.refresh()
    await a.save()
    expect([...local.items.keys()]).toEqual(['other'])
    local.full = true
    a.upsertBean(bean('x'))
    a.flush()
    await a.save()
    expect(ids(stored().beans)).toEqual(['x'])
    vi.stubGlobal('localStorage', undefined)
    a.upsertBean(bean('y'))
    a.flush()
    await a.save()
    expect(ids(stored().beans)).toEqual(['x', 'y'])
  })
})

describe('an open form', () => {
  const recipe = (id: string, more: Partial<Recipe> = {}): Recipe => ({ ...parseAppData({ customRecipes: [{ id, name: 'Mine', method: 'v60', dose: 15, water: 250, steps: [] }] }).customRecipes[0], ...more })

  it('does not bring back what was deleted elsewhere', async () => {
    seed({ beans: [bean('x')], customRecipes: [recipe('r')] })
    const [a, b] = [await openCopy(), await openCopy()]
    const [openedBean, openedRecipe] = [a.data.get().beans[0], a.data.get().customRecipes[0]]
    b.deleteBean('x')
    b.deleteRecipe('r')
    await b.save()
    await a.refresh()
    a.upsertBean({ ...openedBean, notes: 'edited' }, openedBean)
    a.upsertRecipe({ ...openedRecipe, name: 'Edited' }, openedRecipe)
    a.upsertRecipe({ ...openedRecipe, id: 'copy' }, openedRecipe)
    a.upsertRecipe(recipe('preset'), { ...recipe('preset'), isCustom: null })
    await a.save()
    expect(stored().beans).toEqual([])
    expect(ids(stored().customRecipes)).toEqual(['copy', 'preset'])
  })
})
