import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { BrewSession } from '../src/brewing/brewSession'
import { DEFAULT_SETTINGS, type AppSettings, type MachineKind } from '../src/domain/models'
import { PRESET_RECIPES } from '../src/domain/library'
import { MachineManager } from '../src/machine/machineManager'
import type { ScaleCommands } from '../src/scale/scaleManager'

/** A GaggiMate on the other end of the connection. */
class FakeSocket {
  static readonly OPEN = 1
  static all: FakeSocket[] = []
  readyState = 1
  sent: string[] = []
  onopen?: () => void
  onmessage?: (event: { data: string }) => void
  onclose?: () => void
  onerror?: () => void
  constructor() { FakeSocket.all.push(this) }
  send(text: string) { this.sent.push((JSON.parse(text) as { tp: string }).tp) }
  close() { this.readyState = 3 }
  static get last() { return FakeSocket.all[FakeSocket.all.length - 1] }
}

const recipe = PRESET_RECIPES.find((r) => r.id === 'espresso-classic')!
const settings: AppSettings = { ...DEFAULT_SETTINGS, rinsePaper: false, weighBeansFirst: false, autoStopShot: true, shotStopLag: 0 }

beforeEach(() => {
  vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout', 'setInterval', 'clearInterval', 'performance', 'Date'] })
  vi.stubGlobal('WebSocket', FakeSocket)
  FakeSocket.all = []
})
afterEach(() => {
  vi.useRealTimers()
  vi.unstubAllGlobals()
})

/** The live screen without its looks: ticks, passes the scale on and saves what the session finishes. */
function setUp({ scaleReady = true, kind = 'gaggimate' as MachineKind } = {}) {
  const scale: ScaleCommands & { tares: number } = {
    isReady: scaleReady, tares: 0, tare() { this.tares++ }, prepareForBrew: () => undefined, prepareForDosing: () => undefined,
    dosingFinished: () => undefined, brewStarted: () => undefined, brewFinished: () => undefined,
  }
  const machine = new MachineManager(kind, 'gaggimate.local', () => undefined)
  if (kind !== 'none') machine.start()
  const saved: { time: number; weight: number; usedScale: boolean }[] = []
  const session = new BrewSession(recipe, scale, () => settings, () => undefined, undefined, machine)
  session.onAutoFinish = () => {
    session.finish()
    saved.push({ time: session.elapsed, weight: session.finalWeight, usedScale: session.usesScale })
  }
  session.attach()
  let grams: number | ((t: number) => number) = 0
  let brewing = false
  let online = true
  const status = () => {
    if (online) FakeSocket.last?.onmessage?.({ data: JSON.stringify({ tp: 'evt:status', m: 1, ct: 93, pr: brewing ? 9 : 0, fl: 0, process: { a: brewing ? 1 : 0, s: 'brew' } }) })
  }
  const run = (seconds: number) => {
    const from = performance.now()
    for (let i = 0; i < seconds * 10; i++) {
      vi.advanceTimersByTime(100)
      const t = (performance.now() - from) / 1000
      if (i % 5 === 4) status()
      if (scaleReady) session.ingest(typeof grams === 'function' ? grams(t) : grams, performance.now())
      session.tick()
    }
  }
  FakeSocket.last?.onopen?.()
  status()
  return {
    session, scale, machine, saved, run,
    weigh: (g: typeof grams) => { grams = g },
    pump: (on: boolean) => { brewing = on; status() },
    drop: () => { online = false; FakeSocket.last.onclose?.() },
    reconnect: () => { online = true; FakeSocket.last.onopen?.(); status() },
  }
}

describe('the cup on the scale', () => {
  it('does not stop a shot that starts before the tare arrives', () => {
    const { session, machine, run, weigh, pump } = setUp()
    session.ready()
    weigh(182)
    run(0.1)
    pump(true)
    run(1)
    expect(FakeSocket.last.sent).not.toContain('req:process:deactivate')
    weigh(0)
    run(1)
    weigh((t) => t * 2)
    run(17)
    expect(FakeSocket.last.sent).not.toContain('req:process:deactivate')
    run(3)
    expect(machine.isConnected).toBe(true)
    expect(session.firstDropsTime).toBeGreaterThan(2)
  })

  it('does not stop a shot when it was put on after Ready', () => {
    const { session, scale, run, weigh, pump } = setUp()
    session.ready()
    run(1)
    weigh(182)
    run(5)
    const before = scale.tares
    pump(true)
    run(3)
    expect(FakeSocket.last.sent).not.toContain('req:process:deactivate')
    expect(scale.tares).toBe(before + 1)
  })

  it('is not saved as the yield when the scale never got to zero', () => {
    const { session, run, weigh, pump, saved } = setUp()
    session.ready()
    weigh(182)
    pump(true)
    run(20)
    pump(false)
    run(4)
    expect(saved).toEqual([{ time: expect.any(Number), weight: recipe.water, usedScale: false }])
  })
})
