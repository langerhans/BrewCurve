// Tiny key-value store on IndexedDB. Falls back to memory only where the browser offers no storage at all (e.g. some private modes).

const DB_NAME = 'brewlog'
const STORE = 'kv'
const memory = new Map<string, unknown>()
let dbPromise: Promise<IDBDatabase | null> | null = null

/** The open database, or null without any storage. A failed attempt isn't kept, so the next call tries again. */
function open(): Promise<IDBDatabase | null> {
  if (dbPromise) return dbPromise
  const opening = connect()
  dbPromise = opening
  opening.then((db) => {
    if (!db) return
    // The browser closed it (storage trouble, cleared data) or a newer version of the app needs it: open it again next time.
    db.onclose = () => forget(opening)
    db.onversionchange = () => { forget(opening); db.close() }
  }, () => forget(opening))
  return opening
}

function forget(opening: typeof dbPromise): void {
  if (dbPromise === opening) dbPromise = null
}

function connect(): Promise<IDBDatabase | null> {
  return new Promise((resolve, reject) => {
    const failed = (error: unknown) => (nameOf(error) === 'SecurityError' ? resolve(null) : reject(error))
    try {
      if (typeof indexedDB === 'undefined') return resolve(null)
      const request = indexedDB.open(DB_NAME, 1)
      request.onupgradeneeded = () => request.result.createObjectStore(STORE)
      request.onsuccess = () => resolve(request.result)
      request.onerror = () => failed(request.error)
    } catch (error) {
      failed(error)
    }
  })
}

const nameOf = (error: unknown): string => (error as { name?: string } | null)?.name ?? ''
/** A closed or broken connection. */
const isLost = (error: unknown): boolean => ['InvalidStateError', 'UnknownError', 'AbortError'].includes(nameOf(error))
export const isStorageFull = (error: unknown): boolean => nameOf(error) === 'QuotaExceededError'

/** Runs one transaction and resolves once it is committed. `action` hands its result to `done`. */
function transact<T>(db: IDBDatabase, mode: IDBTransactionMode, action: (store: IDBObjectStore, done: (result: T) => void) => void): Promise<T> {
  return new Promise((resolve, reject) => {
    const transaction = db.transaction(STORE, mode)
    let result: T
    transaction.oncomplete = () => resolve(result)
    transaction.onabort = () => reject(transaction.error ?? new DOMException('The transaction was aborted', 'AbortError'))
    action(transaction.objectStore(STORE), (value) => { result = value })
  })
}

/** Like `transact`, and tries once more on a new connection if this one was lost. */
async function run<T>(db: IDBDatabase, mode: IDBTransactionMode, action: (store: IDBObjectStore, done: (result: T) => void) => void): Promise<T> {
  const opened = dbPromise
  try {
    return await transact(db, mode, action)
  } catch (error) {
    if (!isLost(error)) throw error
    forget(opened)
    db.close()
    const again = await open()
    if (!again) throw error
    return transact(again, mode, action)
  }
}

/** Nothing can be stored here: everything is gone when the app closes. */
export const isMemoryOnly = async (): Promise<boolean> => (await open()) === null

export async function dbGet<T>(key: string): Promise<T | undefined> {
  const db = await open()
  if (!db) return memory.get(key) as T | undefined
  return run<T | undefined>(db, 'readonly', (store, done) => {
    const request = store.get(key)
    request.onsuccess = () => done(request.result as T | undefined)
  })
}

/**
 * Reads a record and writes what follows from it, in one transaction: no other open copy of the app can write in between.
 * `change` returns the records to write (`undefined` deletes one). Either all of them are stored or none. It can run twice.
 */
export async function dbChange(key: string, change: (stored: unknown) => Map<string, unknown>): Promise<void> {
  const db = await open()
  if (!db) {
    for (const [k, value] of change(memory.get(key))) {
      if (value === undefined) memory.delete(k)
      else memory.set(k, value)
    }
    return
  }
  let failure: { error: unknown } | null = null
  try {
    await run<void>(db, 'readwrite', (store) => {
      const request = store.get(key)
      request.onsuccess = () => {
        try {
          for (const [k, value] of change(request.result)) {
            if (value === undefined) store.delete(k)
            else store.put(value, k)
          }
        } catch (error) {
          failure = { error }
          store.transaction.abort()
        }
      }
    })
  } catch (error) {
    throw failure ? (failure as { error: unknown }).error : error
  }
}

export async function dbKeys(prefix: string): Promise<string[]> {
  const db = await open()
  const keys = db
    ? await run<IDBValidKey[]>(db, 'readonly', (store, done) => {
        const request = store.getAllKeys()
        request.onsuccess = () => done(request.result)
      })
    : [...memory.keys()]
  return keys.map(String).filter((key) => key.startsWith(prefix))
}

/** Asks the browser not to evict our data under storage pressure. */
export async function requestPersistentStorage(): Promise<boolean> {
  try {
    return (await navigator.storage?.persist?.()) ?? false
  } catch {
    return false
  }
}
