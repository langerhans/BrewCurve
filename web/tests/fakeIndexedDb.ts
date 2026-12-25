// The little of IndexedDB that db.ts uses, with failures on demand: one store, transactions that run one after the other over all
// connections, commit when no request is left, rollback on abort. Results arrive in later tasks, as in a browser.

const later = (task: () => void) => void setTimeout(task, 0)

class FakeTransaction {
  oncomplete: (() => void) | null = null
  onabort: (() => void) | null = null
  error: DOMException | null = null
  private requests: (() => void)[] = []
  private records = new Map<string, unknown>()
  private state: 'waiting' | 'active' | 'finished' = 'waiting'
  private finished!: () => void

  constructor(private readonly db: FakeIndexedDb, private readonly mode: string) {
    void db.queue.then(() => { this.records = new Map(db.records); this.state = 'active'; later(() => this.step()) })
    db.queue = new Promise((resolve) => { this.finished = resolve })
  }

  objectStore() {
    const request = (work: () => unknown) => {
      if (this.state === 'finished') throw new DOMException('finished', 'TransactionInactiveError')
      const result: { result?: unknown; onsuccess?: () => void } = {}
      this.requests.push(() => { result.result = work(); result.onsuccess?.() })
      return result
    }
    return {
      transaction: this,
      get: (key: string) => request(() => {
        if (this.db.failReads) throw this.db.failReads
        return structuredClone(this.records.get(key))
      }),
      getAllKeys: () => request(() => {
        if (this.db.failReads) throw this.db.failReads
        return [...this.records.keys()]
      }),
      put: (value: unknown, key: string) => {
        const copy = structuredClone(value)
        return request(() => {
          if (this.db.failWrites) throw this.db.failWrites
          this.records.set(key, copy)
        })
      },
      delete: (key: string) => request(() => this.records.delete(key)),
    }
  }

  abort(error: DOMException | null = null): void {
    if (this.state === 'finished') return
    this.state = 'finished'
    this.error = error
    later(() => { this.onabort?.(); this.finished() })
  }

  private step(): void {
    if (this.state === 'finished') return
    const next = this.requests.shift()
    if (next) {
      try {
        next()
      } catch (error) {
        return this.abort(error as DOMException)
      }
      return later(() => this.step())
    }
    // Everything succeeded, but the disk is full when it is committed.
    if (this.mode === 'readwrite' && this.db.failCommits) return this.abort(this.db.failCommits)
    this.state = 'finished'
    if (this.mode === 'readwrite') this.db.records = this.records
    this.oncomplete?.()
    this.finished()
  }
}

class FakeConnection {
  onclose: (() => void) | null = null
  onversionchange: (() => void) | null = null
  closed = false
  constructor(private readonly db: FakeIndexedDb) {}
  createObjectStore() {}
  close() { this.closed = true }
  transaction(_store: string, mode: string) {
    if (this.closed) throw new DOMException('The database connection is closing', 'InvalidStateError')
    return new FakeTransaction(this.db, mode)
  }
}

export class FakeIndexedDb {
  records = new Map<string, unknown>()
  queue: Promise<void> = Promise.resolve()
  connections: FakeConnection[] = []
  failOpen: DOMException | null = null
  failReads: DOMException | null = null
  failWrites: DOMException | null = null
  failCommits: DOMException | null = null

  open() {
    const request: { result?: FakeConnection; error?: DOMException; onsuccess?: () => void; onerror?: () => void } = {}
    later(() => {
      if (this.failOpen) {
        request.error = this.failOpen
        return request.onerror?.()
      }
      request.result = new FakeConnection(this)
      this.connections.push(request.result)
      request.onsuccess?.()
    })
    return request
  }

  /** The browser drops every connection; `silently` without telling the app. */
  closeAll(silently = false): void {
    for (const connection of this.connections.splice(0)) {
      connection.closed = true
      if (!silently) connection.onclose?.()
    }
  }
}
