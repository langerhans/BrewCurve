import { despiked, settledFinalWeight } from '../analysis/weightCleanup'
import { Store } from '../data/store'
import { roundHalfAway } from '../domain/format'
import type { AppSettings, MachineSample, WeightSample } from '../domain/models'
import { isPour, valveChange, type Recipe } from '../domain/recipe'
import { LIMITS } from '../domain/validation'
import { acceptedDose, doseStatus, recipeForDose, stableWeight, type DoseStatus } from './dosing'
import { type GaggiMateStatus, hasWeight, isBrewing } from '../machine/gaggimate'
import type { MachineManager, ShotEvent } from '../machine/machineManager'
import type { PressureMonitor } from '../scale/pressure'
import { type ScaleCommands, monotonicMillis } from '../scale/scaleManager'
import { StepAnnouncement } from '../audio/voicePrompter'
import { ShotMonitor } from './shotMonitor'

// 1:1 port of BrewSession.swift / BrewSession.kt.

export type BrewCue = 'target' | 'nextStep' | 'finish' | 'tick'
export type BrewPhase = 'rinsing' | 'dosing' | 'preparing' | 'armed' | 'brewing' | 'finished'

/** Immutable snapshot of the live brew for the UI. */
export interface BrewSnapshot {
  phase: BrewPhase
  usesScale: boolean
  elapsed: number
  weight: number
  flowRate: number
  samples: WeightSample[]
  zeroConfirmed: boolean
  currentStepIndex: number | null
  nextStepIndex: number | null
  timeToNextStep: number | null
  countdownProgress: number
  activeTarget: number | null
  activePourBase: number
  /** The pour the scale is tracking; the next step already shortly before it starts. */
  activePourIndex: number | null
  overpour: number | null
  pingLead: number
  flash: BrewCue | null
  /** Espresso: pressure/temperature/flow recorded during the shot. */
  machineSamples: MachineSample[]
  /** The bean dose read from the scale, null when the beans weren't weighed. */
  weighedDose: number | null
  doseStatus: DoseStatus
  firstDropsTime: number | null
  liveRatio: number | null
  stopRequested: boolean
}

/** Hard limits so a forgotten brew or a misbehaving device can't grow memory without bound. */
export const MAX_RECENT_READINGS = 120
export const MAX_SAMPLES = LIMITS.maxBrewSeconds * 10 + 10
/** A shot that started before the scale was zeroed: tare again after this long without a zero reading. */
const SHOT_TARE_WAIT = 2_000
/** After the pump stopped, the last drops still count for the weight. */
const LAST_DROPS_WAIT = 3_000
/** A shot whose machine is gone ends after this long without a change in the cup. */
const LOST_MACHINE_WAIT = 30_000
/** After "Stop now", a cup that doesn't change for this long is done, even far from the yield. */
const STOP_NOW_WAIT = 5_000

/** Least-squares slope (g/s) over the last `window` seconds. */
export function slope(readings: readonly (readonly [number, number])[], window: number, nowMs: number): number {
  const points = readings.filter(([t]) => (nowMs - t) / 1000 <= window)
  if (points.length < 3) return 0
  const t0 = points[0][0]
  const xs = points.map(([t]) => (t - t0) / 1000)
  const ys = points.map(([, w]) => w)
  const meanX = xs.reduce((a, b) => a + b, 0) / xs.length
  const meanY = ys.reduce((a, b) => a + b, 0) / ys.length
  let numerator = 0
  let denominator = 0
  xs.forEach((x, i) => {
    numerator += (x - meanX) * (ys[i] - meanY)
    denominator += (x - meanX) * (x - meanX)
  })
  return denominator > 0.0001 ? numerator / denominator : 0
}

/** Drives a live brew: auto-start on first pour, step timing, buffered target pings, countdowns and recording. */
export class BrewSession {
  usesScale: boolean
  phase: BrewPhase = 'preparing'
  elapsed = 0
  /** Called when a brew runs past the maximum duration (e.g. the user walked away). */
  onAutoFinish: (() => void) | null = null

  private weight = 0
  private flowRate = 0
  private samples: WeightSample[] = []
  private maxWeight = 0
  private targetPinged = new Set<number>()
  private startPinged = new Set<number>()
  private zeroConfirmed = false
  private startMs: number | null = null
  private armMs: number | null = null
  private recent: [number, number][] = []
  private lastSampleT = -1
  private retareSent = false
  private finishPinged = false
  private lastTickSecond: number | null = null
  private flash: BrewCue | null = null
  private flashUntil = 0
  private readonly pourIndices: number[]
  private machineSamples: MachineSample[] = []
  private lastMachineSampleT = -1
  /** The weight comes from the scale connected to the espresso machine instead of BrewCurve's own connection. */
  private weighsViaMachine = false
  private weighedDose: number | null = null
  private dosePinged = false
  private prepared = false
  private shotMonitor: ShotMonitor | null = null
  private previewed = new Set<number>()
  stopRequested = false
  /** When the machine's pump stopped: the end of the shot. */
  private pumpStoppedAt: number | null = null
  /** The connection to the machine dropped during the shot; when it was last heard. */
  private machineLostAt: number | null = null
  /** The weight in the cup and when it last changed: a scale nothing happens on keeps sending too. */
  private changedWeight = 0
  private weightChangedAt = 0
  readonly state: Store<BrewSnapshot>

  /** The recipe brewed: the planned one, or scaled to the weighed dose when that is at least 0.5 g off. */
  recipe: Recipe
  /** The last settled reading while weighing; "Ready" keeps it even after the cup is lifted off. */
  private settledDose: number | null = null

  constructor(
    /** The recipe as planned (scaled to the dose chosen on the Brew tab). */
    readonly plannedRecipe: Recipe,
    private readonly scale: ScaleCommands,
    private readonly settings: () => AppSettings,
    private readonly onCue: (cue: BrewCue) => void,
    private readonly clock: () => number = monotonicMillis,
    private readonly machine: MachineManager | null = null,
    private readonly monitor: PressureMonitor | null = null,
    private readonly onSpeak?: ((text: string) => void) | null,
  ) {
    this.recipe = plannedRecipe
    this.usesScale = scale.isReady || (this.isEspresso && !!machine?.isConnected && hasWeight(machine.status))
    this.pourIndices = plannedRecipe.steps.map((s, i) => (isPour(s.kind) && s.target != null ? i : -1)).filter((i) => i >= 0)
    this.state = new Store(this.snapshot())
  }

  get firstDropsTime(): number | null {
    return this.shotMonitor?.firstDropsTime ?? null
  }

  get liveRatio(): number | null {
    return this.shotMonitor?.liveRatio ?? null
  }

  /** Water poured (or the shot's yield): where the weight settled, so neither a knock nor lifting the dripper counts. */
  get finalWeight(): number {
    if (!this.usesScale) return this.recipe.water
    return settledFinalWeight(this.samples) ?? this.maxWeight
  }

  recordedSamples(): WeightSample[] {
    return [...this.samples]
  }

  recordedMachineSamples(): MachineSample[] {
    return [...this.machineSamples]
  }

  get isEspresso(): boolean {
    return this.recipe.method === 'espresso'
  }

  /** Espresso with a connected machine: the shot timer starts and stops with the machine's pump. */
  get followsMachine(): boolean {
    return this.isEspresso && !!this.machine?.isConnected
  }

  /** Espresso with live pressure, from the BOOKOO Espresso Monitor or the machine. */
  get hasPressure(): boolean {
    return this.isEspresso && (!!this.monitor?.isReady || (!!this.machine?.isConnected && this.machine.status.hasPressure !== false))
  }

  /** Listens to the machine and the pressure sensor (espresso only). Returns the cleanup. */
  attach(): () => void {
    if (!this.isEspresso) return () => undefined
    const cleanups = [
      this.machine?.onShot((event, at) => this.machineShot(event, at)),
      this.machine?.onReading((status, at) => this.machineReading(status, at)),
      this.monitor?.onPressure((bar, at) => this.monitorReading(bar, at)),
    ]
    return () => cleanups.forEach((cleanup) => cleanup?.())
  }

  /** The planned bean dose (the recipe is already scaled to it). */
  get plannedDose(): number {
    return this.plannedRecipe.dose
  }

  /** The dose to save with the brew. */
  get dose(): number {
    return this.weighedDose ?? this.plannedDose
  }

  /** Weighing the beans needs BrewCurve's own scale. */
  get canWeighBeans(): boolean {
    return this.scale.isReady && (this.phase === 'preparing' || this.phase === 'dosing')
  }

  /** Called once when the live screen opens: starts by weighing the beans if that's switched on. */
  prepare(): void {
    // Only once per brew, so re-mounting the screen doesn't ask again.
    if (this.prepared) return
    this.prepared = true
    if (this.settings().rinsePaper && !this.isEspresso) {
      this.phase = 'rinsing'
      this.publish()
    } else if (this.settings().weighBeansFirst) {
      this.weighBeans()
    }
  }

  /** Paper rinsed (or skipped): on to weighing the beans if that's switched on. */
  rinseDone(): void {
    if (this.phase !== 'rinsing') return
    this.phase = 'preparing'
    if (this.settings().weighBeansFirst) this.weighBeans()
    else this.publish()
  }

  /** Tare the scale and weigh the beans against the planned dose. */
  weighBeans(): void {
    if (!this.scale.isReady || this.phase !== 'preparing') return
    this.phase = 'dosing'
    this.dosePinged = false
    this.settledDose = null
    this.scale.prepareForDosing(this.plannedDose)
    this.publish()
  }

  /** Tare while weighing (e.g. after putting the cup on the scale). */
  tareDose(): void {
    if (this.phase !== 'dosing') return
    this.scale.tare()
    this.settledDose = null
    this.dosePinged = false
    this.recent = []
    this.publish()
  }

  /** Ends weighing: keeps the settled (or current) reading and scales the recipe from 0.5 g off. Nothing weighed: the plan stays. */
  private finishDosing(): void {
    if (this.phase !== 'dosing') return
    const reading = this.settledDose ?? (doseStatus(this.weight, this.plannedDose) === 'empty' ? null : this.weight)
    if (reading != null) {
      const dose = acceptedDose(reading, this.plannedDose)
      this.weighedDose = dose
      this.recipe = recipeForDose(this.plannedRecipe, dose)
    }
    this.scale.dosingFinished()
    this.phase = 'preparing'
  }

  /** Optional: brew with the planned dose without weighing. */
  skipDosing(): void {
    if (this.phase !== 'dosing') return
    this.scale.dosingFinished()
    this.phase = 'preparing'
    this.publish()
  }

  /** "Ready": tare the scale and wait for the first pour. While weighing it keeps the weighed dose first. */
  ready(): void {
    this.finishDosing()
    this.weighsViaMachine = !this.scale.isReady && this.isEspresso && !!this.machine?.isConnected && hasWeight(this.machine.status)
    this.usesScale = this.scale.isReady || this.weighsViaMachine
    this.phase = 'armed'
    this.armMs = this.clock()
    this.zeroConfirmed = false
    this.retareSent = false
    this.recent = []
    if (this.weighsViaMachine) this.machine?.tareScale()
    else if (this.usesScale) this.scale.prepareForBrew(this.recipe)
    if (this.followsMachine) this.machine?.prepareForShot(this.recipe)
    if (this.isEspresso) this.monitor?.prepareForShot(this.recipe)
    this.publish()
  }

  /** Espresso: starts the shot on the machine if it can be controlled, otherwise just the timer. */
  startShot(): void {
    if (this.followsMachine) this.machine?.startShot()
    else this.startManually()
  }

  private machineShot(event: ShotEvent, atMs: number): void {
    if (event === 'started') {
      if (this.phase === 'preparing' || this.phase === 'dosing' || this.phase === 'rinsing') {
        this.ready()
        this.begin(atMs)
      } else if (this.phase === 'armed') {
        this.begin(atMs)
      }
      this.pumpStoppedAt = null
      this.machineLostAt = null
    } else if (this.phase === 'brewing') {
      if (event === 'lost') {
        // The pump may still run: keep recording. The settled cup or you end the shot now.
        this.machineLostAt = atMs
        this.shotMonitor?.watchAgain()
      } else {
        // Stopped while the connection was gone: the cup says how long coffee still ran, otherwise the loss is the last known.
        const lost = this.machineLostAt
        this.pumpStoppedAt = lost == null ? atMs : Math.max(lost, this.cupFilledAt ?? lost)
        this.machineLostAt = null
      }
    }
  }

  /** When the last gram fell into the cup, null without a scale. Taking the cup away afterwards doesn't count. */
  private get cupFilledAt(): number | null {
    if (!this.usesScale || !this.zeroConfirmed || this.startMs == null) return null
    const filled = this.finalWeight - 1
    const sample = despiked(this.samples).find((s) => s.w >= filled)
    return sample ? this.startMs + sample.t * 1000 : null
  }

  /** Seconds since the start; stands still once the pump stopped. */
  private shotTime(startMs: number): number {
    return Math.max((this.pumpStoppedAt ?? this.clock()) - startMs, 0) / 1000
  }

  private machineReading(status: GaggiMateStatus, atMs: number): void {
    if (this.weighsViaMachine && status.weight != null) this.ingest(status.weight, atMs)
    // With the pressure sensor connected, its (faster, group-head) readings make the curve.
    if (this.monitor?.isReady) return
    this.recordPressure(status.pressure ?? 0, status.temperature, status.flow, atMs)
  }

  private monitorReading(bar: number, atMs: number): void {
    // Without a machine connection, rising pressure means the pump started: start the shot timer.
    if (this.phase === 'armed' && !this.followsMachine && bar >= 1) this.begin(atMs)
    const status = this.machine?.isConnected ? this.machine.status : null
    this.recordPressure(bar, status?.temperature ?? null, status?.flow ?? null, atMs)
  }

  private recordPressure(bar: number, temperature: number | null, flow: number | null, atMs: number): void {
    if (this.phase !== 'brewing' || this.startMs == null || this.machineSamples.length >= MAX_SAMPLES) return
    // The analysis takes the end of the curve for the end of the shot: 0 bar after it would look like channeling.
    if (this.pumpStoppedAt != null) return
    const t = (atMs - this.startMs) / 1000
    if (t - this.lastMachineSampleT < 0.2) return
    this.lastMachineSampleT = t
    this.machineSamples.push({
      t: roundHalfAway(t * 100) / 100, p: roundHalfAway(bar * 100) / 100,
      c: temperature != null ? roundHalfAway(temperature * 10) / 10 : null, f: flow != null ? roundHalfAway(flow * 100) / 100 : null,
    })
  }

  startManually(): void {
    this.begin(this.clock())
  }

  finish(): void {
    if (this.phase !== 'brewing' || this.startMs == null) return
    // Nobody heard the pump stop: the cup knows best how long the shot was.
    if (this.machineLostAt != null && this.cupFilledAt != null) this.pumpStoppedAt = Math.max(this.machineLostAt, this.cupFilledAt)
    this.elapsed = this.shotTime(this.startMs)
    this.phase = 'finished'
    if (this.usesScale) {
      if (!this.weighsViaMachine) this.scale.brewFinished()
      // Never at zero: all it showed was the cup, so the brew counts as one without a scale.
      if (this.zeroConfirmed) this.appendSample((this.clock() - this.startMs) / 1000, this.weight, true)
      else this.usesScale = false
    }
    // Ending the brew by hand also stops the pump if the machine is still pulling the shot.
    if (this.followsMachine && this.machine && isBrewing(this.machine.status)) this.machine.stopShot()
    this.monitor?.shotFinished()
    this.publish()
  }

  /** Brew discarded mid-way: stop the machine's pump and the scale timer / demo simulation too. */
  discard(): void {
    this.onAutoFinish = null
    if (this.phase === 'dosing') this.scale.dosingFinished()
    if (this.usesScale && !this.weighsViaMachine && (this.phase === 'armed' || this.phase === 'brewing')) this.scale.brewFinished()
    if (this.isEspresso) {
      if (this.phase === 'brewing' && this.followsMachine && this.machine && isBrewing(this.machine.status)) this.machine.stopShot()
      this.machine?.cancelShot()
      this.monitor?.shotFinished()
    }
  }

  ingest(grams: number, atMs: number): void {
    if (!Number.isFinite(grams)) return
    this.weight = grams
    this.recent.push([atMs, grams])
    while (this.recent.length && atMs - this.recent[0][0] > 3_000) this.recent.shift()
    while (this.recent.length > MAX_RECENT_READINGS) this.recent.shift()
    this.flowRate = slope(this.recent, 1.2, atMs)

    if (this.phase === 'dosing') {
      const settled = stableWeight(this.recent, atMs)
      if (settled != null) this.settledDose = settled
      // One ping when the dose is reached, so you can stop adding beans without staring at the number.
      if (!this.dosePinged && doseStatus(grams, this.plannedDose) === 'onTarget') {
        this.dosePinged = true
        this.onCue('target')
      }
    } else if (this.phase === 'armed') {
      if (!this.usesScale || this.armMs == null) return
      // The pump starts the shot, so any weight before it is a cup put on after Ready.
      if (this.followsMachine && this.zeroConfirmed && grams >= 1) {
        this.zeroConfirmed = false
        this.retareSent = false
        this.armMs = atMs
      }
      if (!this.zeroConfirmed) {
        if (Math.abs(grams) < 1 && atMs - this.armMs > 250) {
          this.zeroConfirmed = true
        } else if (atMs - this.armMs > 3_000 && !this.retareSent) {
          if (this.weighsViaMachine) this.machine?.tareScale()
          else this.scale.tare()
          this.retareSent = true
        }
      } else if (grams >= this.settings().autoStartThreshold && !this.followsMachine) {
        // Backdate the start to when the weight first left zero.
        let onset = atMs
        for (let i = this.recent.length - 1; i >= 0; i--) {
          if (this.recent[i][1] > 0.3) onset = this.recent[i][0]
          else break
        }
        this.begin(onset)
      }
    } else if (this.phase === 'brewing' && this.startMs != null) {
      // Until the scale reads zero its weight is the cup, not the brew, and would stop the machine at once.
      if (this.usesScale && !this.zeroConfirmed) {
        if (Math.abs(grams) < 1) {
          this.zeroConfirmed = true
        } else {
          if (atMs - this.startMs > SHOT_TARE_WAIT && !this.retareSent) {
            if (this.weighsViaMachine) this.machine?.tareScale()
            else this.scale.tare()
            this.retareSent = true
          }
          return
        }
      }
      this.maxWeight = Math.max(this.maxWeight, grams)
      if (Math.abs(grams - this.changedWeight) >= 0.5) {
        this.changedWeight = grams
        this.weightChangedAt = atMs
      }
      this.appendSample((atMs - this.startMs) / 1000, grams, false)
      this.checkTargetPing()
      if (this.isEspresso) {
        this.checkShot(grams, (atMs - this.startMs) / 1000)
      }
    }
  }

  private checkShot(grams: number, t: number): void {
    const shot = this.shotMonitor
    if (!shot) return
    const action = shot.ingest(grams, this.flowRate, t)
    if (action === 'stop') {
      if (this.pumpStoppedAt != null) return
      if (this.followsMachine && this.machine?.canControl && isBrewing(this.machine.status)) {
        this.machine.stopShot()
      } else {
        this.stopRequested = true
      }
      this.fire('target')
    } else if (action === 'finish') {
      if (!this.followsMachine || this.machineLostAt != null) {
        this.onAutoFinish?.()
      }
    }
  }

  tick(): void {
    const now = this.clock()
    if (this.flash && now >= this.flashUntil) this.flash = null
    if (this.phase === 'brewing' && this.startMs != null) {
      if (this.machineLostAt != null && now - Math.max(this.machineLostAt, this.weightChangedAt) >= LOST_MACHINE_WAIT) {
        this.pumpStoppedAt = Math.max(this.machineLostAt, this.cupFilledAt ?? this.machineLostAt)
        this.machineLostAt = null
      } else if (this.stopRequested && !this.followsMachine && this.machineLostAt == null && this.pumpStoppedAt == null
        && (this.weight < this.maxWeight / 2 || now - this.weightChangedAt >= STOP_NOW_WAIT)) {
        // The cup was taken away, or stays short of the yield: it never settles near it, so the shot ends here.
        this.pumpStoppedAt = this.cupFilledAt ?? now
        this.elapsed = this.shotTime(this.startMs)
        this.onAutoFinish?.()
        return
      }
      this.elapsed = this.shotTime(this.startMs)
      const stopped = this.pumpStoppedAt
      if (this.elapsed >= LIMITS.maxBrewSeconds || (stopped != null && now - stopped >= LAST_DROPS_WAIT)) {
        this.onAutoFinish?.()
        return
      }
      this.checkStepStarts()
      this.checkStepPreview()
      this.checkCountdownTicks()
      this.checkFinishPing()
    }
    this.publish()
  }

  private begin(atMs: number): void {
    this.startMs = atMs
    this.elapsed = Math.max((this.clock() - atMs) / 1000, 0)
    this.phase = 'brewing'
    this.samples = [{ t: 0, w: 0 }]
    this.lastSampleT = 0
    this.machineSamples = []
    this.lastMachineSampleT = -1
    this.stopRequested = false
    this.pumpStoppedAt = null
    this.machineLostAt = null
    this.previewed.clear()
    this.changedWeight = 0
    this.weightChangedAt = 0
    if (this.isEspresso) {
      if (!this.zeroConfirmed) this.retareSent = false
      const s = this.settings()
      this.shotMonitor = this.usesScale
        ? new ShotMonitor(this.recipe.water, this.dose, s.shotStopLag, s.autoStopShot)
        : null
    } else {
      this.shotMonitor = null
    }
    if (this.usesScale && !this.weighsViaMachine) this.scale.brewStarted()
    // The first step at 0:00 is silent; just mark it as started.
    this.recipe.steps.forEach((step, index) => {
      if (step.time <= 0) this.startPinged.add(index)
    })
    const firstStep = this.recipe.steps.find((s) => s.time <= 0)
    if (firstStep) this.speak(StepAnnouncement.text(firstStep))
    this.publish()
  }

  private checkStepStarts(): void {
    this.recipe.steps.forEach((step, index) => {
      if (step.time > 0 && step.time <= this.elapsed && !this.startPinged.has(index)) {
        this.startPinged.add(index)
        // Don't replay cues that were missed (e.g. tab was in the background)
        if (this.elapsed - step.time < 2) {
          this.fire('nextStep')
          this.speak(StepAnnouncement.text(step))
        }
      }
    })
  }

  private checkStepPreview(): void {
    const s = this.settings()
    if (!s.voicePrompts || !s.voiceAnnounceAhead) return
    const next = this.nextStepIndex()
    if (next == null) return
    const remaining = this.timeToNextStep()
    if (remaining == null || this.previewed.has(next) || remaining > StepAnnouncement.LEAD_TIME) return
    this.previewed.add(next)
    const prevStart = this.currentStepIndex() != null ? this.recipe.steps[this.currentStepIndex()!].time : 0
    const gap = this.recipe.steps[next].time - prevStart
    if (remaining > StepAnnouncement.LEAD_TIME - 1 && gap >= StepAnnouncement.LEAD_TIME + 6) {
      this.speak(StepAnnouncement.preview(this.recipe.steps[next]))
    }
  }

  private speak(text: string): void {
    if (this.settings().voicePrompts) this.onSpeak?.(text)
  }

  private checkCountdownTicks(): void {
    const next = this.nextStepIndex()
    if (next == null) return
    const valve = this.settings().valveCountdown && valveChange(this.recipe, next) != null
    if (!this.settings().countdownTicks && !valve) return
    const remaining = this.timeToNextStep()
    if (remaining == null) return
    const second = Math.ceil(remaining)
    if (second >= 1 && second <= 3 && second !== this.lastTickSecond && remaining < second) {
      this.lastTickSecond = second
      if (second - remaining < 0.2) this.onCue('tick')
    }
  }

  private checkFinishPing(): void {
    if (this.finishPinged || !this.settings().finishPing || this.elapsed < this.recipe.targetTime) return
    this.finishPinged = true
    // Skip if a recipe step already chimes at this moment (e.g. "remove dripper")
    if (this.recipe.steps.some((s) => Math.abs(s.time - this.recipe.targetTime) < 1.5)) return
    if (this.elapsed - this.recipe.targetTime < 2) {
      this.fire('finish')
      this.speak(StepAnnouncement.FINISHED)
    }
  }

  private checkTargetPing(): void {
    const index = this.activePourIndex()
    if (index == null) return
    const target = this.recipe.steps[index].target
    if (target == null || this.targetPinged.has(index)) return
    if (this.weight >= target - this.pingLead()) {
      this.targetPinged.add(index)
      this.fire('target')
    }
  }

  private fire(cue: BrewCue): void {
    this.onCue(cue)
    this.flash = cue
    this.flashUntil = this.clock() + 800
  }

  private appendSample(t: number, grams: number, force: boolean): void {
    if (!force && t - this.lastSampleT < 0.1) return
    if (this.samples.length >= MAX_SAMPLES) return
    this.lastSampleT = t
    this.samples.push({ t: roundHalfAway(t * 100) / 100, w: roundHalfAway(grams * 10) / 10 })
  }

  // Derived state

  private currentStepIndex(): number | null {
    for (let i = this.recipe.steps.length - 1; i >= 0; i--) if (this.recipe.steps[i].time <= this.elapsed) return i
    return null
  }

  private nextStepIndex(): number | null {
    const index = this.recipe.steps.findIndex((s) => s.time > this.elapsed)
    return index >= 0 ? index : null
  }

  private timeToNextStep(): number | null {
    if (this.phase !== 'brewing') return null
    const next = this.nextStepIndex()
    return next == null ? null : this.recipe.steps[next].time - this.elapsed
  }

  private countdownProgress(): number {
    if (this.phase !== 'brewing') return 0
    const current = this.currentStepIndex()
    const next = this.nextStepIndex()
    const previous = current != null ? this.recipe.steps[current].time : 0
    const nextTime = next != null ? this.recipe.steps[next].time : this.recipe.targetTime
    const span = Math.max(nextTime - previous, 1)
    return Math.min(Math.max((this.elapsed - previous) / span, 0), 1)
  }

  /** The pour the user should be doing right now (allows starting up to 3 s early). */
  private activePourIndex(): number | null {
    if (!this.pourIndices.length) return null
    const t = this.phase === 'brewing' ? this.elapsed : 0
    let active: number | null = null
    for (const i of this.pourIndices) if (this.recipe.steps[i].time <= t) active = i
    const next = this.pourIndices.find((i) => this.recipe.steps[i].time > t)
    if (next != null && this.recipe.steps[next].time - t <= 3 && (active == null || this.targetPinged.has(active))) active = next
    return active ?? this.pourIndices[0]
  }

  private activePourBase(): number {
    const active = this.activePourIndex()
    if (active == null) return 0
    const position = this.pourIndices.indexOf(active)
    return position > 0 ? this.recipe.steps[this.pourIndices[position - 1]].target ?? 0 : 0
  }

  private overpour(): number | null {
    if (!this.usesScale) return null
    const active = this.activePourIndex()
    const target = active != null ? this.recipe.steps[active].target : null
    if (target == null) return null
    const over = this.weight - target
    return over > Math.max(2, target * 0.02) ? over : null
  }

  /** The current ping buffer in grams. */
  pingLead(): number {
    const s = this.settings()
    if (s.pingLeadMode === 'fixed') return Math.max(s.pingLeadGrams, 0)
    // Water in the air + scale latency + human reaction time ≈ flow × reaction time.
    return Math.min(Math.max(Math.max(this.flowRate, 0) * s.reactionTime + 1, 1.5), 10)
  }

  private snapshot(): BrewSnapshot {
    const active = this.activePourIndex()
    return {
      phase: this.phase,
      usesScale: this.usesScale,
      elapsed: this.elapsed,
      weight: this.weight,
      flowRate: this.flowRate,
      samples: this.samples.slice(),
      zeroConfirmed: this.zeroConfirmed,
      currentStepIndex: this.currentStepIndex(),
      nextStepIndex: this.nextStepIndex(),
      timeToNextStep: this.timeToNextStep(),
      countdownProgress: this.countdownProgress(),
      activeTarget: active != null ? this.recipe.steps[active].target ?? null : null,
      activePourBase: this.activePourBase(),
      activePourIndex: this.activePourIndex(),
      overpour: this.overpour(),
      pingLead: this.pingLead(),
      flash: this.flash,
      machineSamples: this.machineSamples.slice(),
      weighedDose: this.weighedDose,
      doseStatus: doseStatus(this.weight, this.plannedDose),
      firstDropsTime: this.firstDropsTime,
      liveRatio: this.liveRatio,
      stopRequested: this.stopRequested,
    }
  }

  private publish(): void {
    this.state.set(this.snapshot())
  }
}
