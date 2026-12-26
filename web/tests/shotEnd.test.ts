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
function setUp({ scaleReady = true, kind = 'gaggimate' as MachineKind, stopLag = 0 } = {}) {
  const scale: ScaleCommands & { tares: number } = {
    isReady: scaleReady, tares: 0, tare() { this.tares++ }, prepareForBrew: () => undefined, prepareForDosing: () => undefined,
    dosingFinished: () => undefined, brewStarted: () => undefined, brewFinished: () => undefined,
  }
  const machine = new MachineManager(kind, 'gaggimate.local', () => undefined)
  if (kind !== 'none') machine.start()
  const saved: { time: number; weight: number; usedScale: boolean }[] = []
  const session = new BrewSession(recipe, scale, () => ({ ...settings, shotStopLag: stopLag }), () => undefined, undefined, machine)
  session.onAutoFinish = () => {
    session.finish()
    saved.push({ time: session.elapsed, weight: session.finalWeight, usedScale: session.usesScale })
  }
  session.attach()
  let grams: number | ((t: number) => number) = 0
  let weighedFrom = 0
  let brewing = false
  let online = true
  const status = () => {
    if (online) FakeSocket.last?.onmessage?.({ data: JSON.stringify({ tp: 'evt:status', m: 1, ct: 93, pr: brewing ? 9 : 0, fl: 0, process: { a: brewing ? 1 : 0, s: 'brew' } }) })
  }
  const run = (seconds: number) => {
    for (let i = 0; i < seconds * 10; i++) {
      vi.advanceTimersByTime(100)
      const t = (performance.now() - weighedFrom) / 1000
      if (i % 5 === 4) status()
      if (scaleReady) session.ingest(typeof grams === 'function' ? grams(t) : grams, performance.now())
      session.tick()
    }
  }
  FakeSocket.last?.onopen?.()
  status()
  return {
    session, scale, machine, saved, run,
    /** A weight, or one by the seconds from now. */
    weigh: (g: typeof grams) => { grams = g; weighedFrom = performance.now() },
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
    expect(saved).toEqual([{ time: expect.closeTo(20, 0), weight: recipe.water, usedScale: false }])
  })
})

describe('the end of a shot', () => {
  const shot = (options?: Parameters<typeof setUp>[0]) => {
    const all = setUp(options)
    all.session.ready()
    all.run(1)
    all.pump(true)
    return all
  }

  it('is when the pump stops; the last drops only count for the weight', () => {
    const { run, weigh, pump, saved, session } = shot()
    weigh((t) => t * 1.2)
    run(25)
    pump(false)
    weigh((t) => Math.min(30 + t, 32))
    run(4)
    expect(saved).toHaveLength(1)
    expect(saved[0].time).toBeCloseTo(25, 0)
    expect(saved[0].weight).toBeCloseTo(32, 0)
    expect(session.recordedSamples().at(-1)!.t).toBeCloseTo(28, 0)
  })

  it('does not come when the machine starts again', () => {
    const { run, pump, saved, session } = shot()
    run(5)
    pump(false)
    run(1)
    pump(true)
    run(10)
    expect(saved).toEqual([])
    expect(session.elapsed).toBeCloseTo(16, 0)
    pump(false)
    run(4)
    expect(saved[0].time).toBeCloseTo(16, 0)
  })

  it('does not come after the brew was discarded', () => {
    const { run, pump, saved, session } = shot()
    run(5)
    pump(false)
    run(1)
    session.discard()
    run(10)
    expect(saved).toEqual([])
  })

  it('is not a lost connection: the scale goes on until the cup settles', () => {
    const { run, weigh, drop, saved, session } = shot()
    weigh((t) => t)
    run(15)
    drop()
    weigh((t) => Math.min(15 + t, 36))
    run(20)
    expect(saved).toEqual([])
    expect(session.elapsed).toBeCloseTo(35, 0)
    run(5)
    expect(saved).toHaveLength(1)
    expect(saved[0].weight).toBeCloseTo(36, 0)
  })

  it('goes on when the machine comes back brewing', () => {
    const { run, drop, reconnect, pump, saved } = shot({ scaleReady: false })
    run(10)
    drop()
    run(6)
    reconnect()
    run(40)
    expect(saved).toEqual([])
    pump(false)
    run(4)
    expect(saved[0].time).toBeCloseTo(56, 0)
  })

  it('is when the cup stopped filling if the machine comes back idle', () => {
    const { session, saved, run, weigh, pump, drop, reconnect } = setUp()
    session.ready()
    run(1)
    pump(true)
    weigh((t) => Math.min(t, 24))
    run(20)
    drop()
    pump(false)
    run(7)
    reconnect()
    run(4)
    expect(saved).toHaveLength(1)
    expect(saved[0].time).toBeGreaterThan(22)
    expect(saved[0].time).toBeLessThan(24.5)
    expect(saved[0].weight).toBeCloseTo(24, 0)
  })

  it('ends the pressure curve too: 0 bar afterwards is not channeling', () => {
    const { session, run, weigh, pump } = setUp()
    session.ready()
    run(1)
    pump(true)
    weigh((t) => t)
    run(20)
    pump(false)
    run(2)
    expect(session.recordedMachineSamples().length).toBeGreaterThan(10)
    expect(session.recordedMachineSamples().filter((s) => s.p === 0)).toEqual([])
  })

  it('without a scale is the time of the loss, after 30 s without the machine', () => {
    const { run, drop, saved } = shot({ scaleReady: false })
    run(20)
    drop()
    run(28)
    expect(saved).toEqual([])
    run(3)
    expect(saved).toHaveLength(1)
    expect(saved[0].time).toBeCloseTo(20, 0)
  })

  it('without a scale is the time of the loss when the machine comes back idle', () => {
    const { run, drop, reconnect, pump, saved } = shot({ scaleReady: false })
    run(20)
    drop()
    run(6)
    pump(false)
    reconnect()
    run(4)
    expect(saved).toHaveLength(1)
    expect(saved[0].time).toBeCloseTo(20, 0)
  })

  it('with only a scale waits for the cup to settle after "Stop now"', () => {
    const { run, weigh, saved, session } = setUp({ kind: 'none' })
    session.ready()
    run(1)
    weigh((t) => Math.min(t * 1.5, 40))
    run(25)
    expect(session.stopRequested).toBe(true)
    expect(saved).toEqual([])
    run(5)
    expect(saved[0].weight).toBeCloseTo(40, 0)
  })

  it('with only a scale comes when the cup is taken away after "Stop now"', () => {
    const { run, weigh, saved, session } = setUp({ kind: 'none' })
    session.ready()
    run(1)
    weigh((t) => t * 1.5)
    run(24)
    expect(session.stopRequested).toBe(true)
    weigh(-182)
    run(2)
    expect(saved).toHaveLength(1)
    expect(saved[0].weight).toBeGreaterThan(33)
    expect(saved[0].time).toBeLessThan(25)
  })

  it('with only a scale also comes when the cup stays short of the yield', () => {
    const { run, weigh, saved, session } = setUp({ kind: 'none', stopLag: 1 })
    session.ready()
    run(1)
    // Fast enough for "Stop now", then nothing more comes.
    weigh((t) => Math.min(t * 6, 31))
    run(20)
    expect(session.stopRequested).toBe(true)
    expect(saved).toHaveLength(1)
    expect(saved[0].weight).toBeCloseTo(31, 0)
    expect(saved[0].time).toBeLessThan(8)
  })

  it('comes 30 s after the last change when the machine stays away', () => {
    const { session, run, weigh, pump, drop, saved } = setUp()
    session.ready()
    run(1)
    pump(true)
    weigh((t) => Math.min(t, 20))
    run(20)
    drop()
    run(28)
    expect(saved).toEqual([])
    run(6)
    expect(saved).toHaveLength(1)
    expect(saved[0].time).toBeGreaterThan(18)
    expect(saved[0].time).toBeLessThan(21)
  })

  it('stops the pump when the shot is discarded', () => {
    const { session, run, pump } = setUp()
    session.ready()
    run(1)
    pump(true)
    run(5)
    session.discard()
    expect(FakeSocket.last.sent).toContain('req:process:deactivate')
  })
})
