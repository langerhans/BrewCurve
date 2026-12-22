import { ArrowDownToLine, CircleCheck, Droplet, Gauge, Play, Scale, SkipForward, Square, TriangleAlert, X, type LucideIcon } from 'lucide-react'
import { useEffect, useRef } from 'react'
import { RESCALE_THRESHOLD, doseProgress, type DoseStatus } from '../brewing/dosing'
import { goBack, live, machine, navigate, pressure, repository, scale, settings, wakeLock, type BrewConfig } from '../app'
import type { BrewSession, BrewSnapshot } from '../brewing/brewSession'
import { useStore } from '../data/store'
import { fmt1, grams, grams1, mmss, newId, scaleReadout } from '../domain/format'
import { formatGrind, machineReadsPressure, type Brew } from '../domain/models'
import { STEP_TITLES, isPour, stepHeadline, type Recipe, type RecipeStep } from '../domain/recipe'
import { BrewChart, MachineChart } from '../ui/chart'
import { Card, STEP_ICONS } from '../ui/components'

export function LiveBrew() {
  const active = live.brew
  useEffect(() => {
    if (!active) navigate('/brew', true)
  }, [active])
  if (!active) return null
  return <LiveBrewInner config={active.config} session={active.session} />
}

function LiveBrewInner({ config, session }: { config: BrewConfig; session: BrewSession }) {
  const snapshot = useStore(session.state)
  const scaleState = useStore(scale.state)
  const machineState = useStore(machine.state)
  const pressureState = useStore(pressure.state)
  const keepAwake = useStore(settings).keepAwake
  const espresso = session.isEspresso
  const showMachine = session.hasPressure || (espresso && machineState.connection === 'connected')

  const close = () => {
    session.discard()
    live.brew = null
    goBack()
  }

  const finishRef = useRef<() => void>(() => undefined)
  finishRef.current = () => {
    if (session.phase !== 'brewing') return
    session.finish()
    const brew: Brew = {
      id: newId(), date: Date.now(), recipeId: session.recipe.id, recipeName: session.recipe.name, recipe: session.recipe,
      dose: session.dose, targetWater: session.recipe.water, finalWeight: session.finalWeight, totalTime: session.elapsed,
      waterTemp: config.waterTemp, grindSetting: config.grindText, grindValue: config.grindValue, suggestedGrind: null,
      brewerId: config.brewer?.id ?? null, brewerName: config.brewer?.name ?? '',
      grinderId: config.grinder?.id ?? null, grinderName: config.grinder?.name ?? '', grinderSpec: config.grinder?.grinder ?? null,
      filterId: config.filter?.id ?? null, filterName: config.filter?.name ?? '', filterFlow: config.filter?.filterFlow ?? null,
      filterIdealRoast: config.filter?.idealRoast ?? null, beanId: config.beanId, usedScale: session.usesScale,
      rating: 0, feedback: [], notes: '', externalId: null,
      waterId: config.water?.id ?? null, waterName: config.water?.name ?? '',
      profileId: config.profileId ?? null, profileName: config.profileName ?? null,
    }
    repository.saveNewBrew(brew, session.usesScale ? session.recordedSamples() : [], session.recordedMachineSamples())
    live.brew = null
    navigate(`/brews/${brew.id}?new=1`, true)
  }

  useEffect(() => {
    session.onAutoFinish = () => finishRef.current()
    const unsubscribe = scale.onReading((grams, time) => session.ingest(grams, time))
    const detach = session.attach()
    const timer = setInterval(() => session.tick(), 50)
    session.prepare()
    return () => {
      unsubscribe()
      detach()
      clearInterval(timer)
    }
  }, [session])

  // GaggiMate refused to start because of a warning (e.g. low water): ask whether to start anyway.
  useEffect(() => {
    if (!machineState.startBlockedBy.length) return
    if (window.confirm(`GaggiMate didn't start the shot (${machineState.startBlockedBy.join(', ')}). Start anyway?`)) machine.startShot(true)
    else machine.dismissStartWarning()
  }, [machineState.startBlockedBy])

  useEffect(() => {
    if (keepAwake) void wakeLock.request()
    return () => wakeLock.release()
  }, [keepAwake])

  const confirmClose = () => {
    if (snapshot.phase !== 'brewing' || window.confirm('Discard this brew?')) close()
  }

  const scaleLive = snapshot.usesScale && (scaleState.isDemo || scaleState.connection === 'connected')
  const late = snapshot.phase === 'brewing' && snapshot.elapsed >= session.recipe.targetTime
  const first = session.recipe.steps[0]

  return (
    <div className="live">
      <div className="row">
        <button className="icon-btn filled" aria-label="Close" onClick={confirmClose}><X size={22} /></button>
        <div className="grow" style={{ textAlign: 'center' }}>
          <div className="title">{session.recipe.name}</div>
          <div className="small muted">{grams1(snapshot.weighedDose ?? config.dose)} : {grams(session.recipe.water)} · {Math.round(config.waterTemp)} °C</div>
        </div>
        <span className="row" style={{ width: 40, justifyContent: 'center', gap: 4 }}>
          <span style={{ width: 8, height: 8, borderRadius: 4, background: scaleLive ? 'var(--good)' : 'var(--muted)' }} />
          <Scale size={16} />
        </span>
      </div>

      {espresso ? (
        <EspressoShotReadouts snapshot={snapshot} session={session} machineState={machineState} pressureState={pressureState} />
      ) : (
        <div className="readouts">
          <div>
            <div className="readout-label">TIME</div>
            <div className="readout">{mmss(snapshot.elapsed)}</div>
            <div className="small" style={{ color: late ? 'var(--warn)' : 'var(--muted)' }}>target {mmss(session.recipe.targetTime)}</div>
          </div>
          <div style={{ textAlign: 'right' }}>
            <div className="readout-label">WEIGHT</div>
            {snapshot.usesScale ? (
              <>
                <div className="readout">{scaleReadout(snapshot.phase === 'preparing' || snapshot.phase === 'dosing' || snapshot.phase === 'rinsing' ? snapshot.weight : Math.max(snapshot.weight, 0))}</div>
                <div className="small muted tnum">{fmt1(Math.max(snapshot.flowRate, 0))} g/s</div>
              </>
            ) : (
              <>
                <div className="readout">{snapshot.activeTarget != null ? `→${Math.trunc(snapshot.activeTarget)}` : '–'}</div>
                <div className="small muted">no scale</div>
              </>
            )}
          </div>
        </div>
      )}

      {snapshot.stopRequested && (
        <div style={{ background: 'var(--warn)', color: '#fff', padding: '12px 16px', borderRadius: 14, fontWeight: 700, textAlign: 'center', margin: '8px 0' }}>
          Stop now — target yield reached
        </div>
      )}

      {showMachine && !espresso && (
        <div className="row small tnum" style={{ fontWeight: 600, gap: 12 }}>
          <Gauge size={18} className="accent" />
          <span>{pressure.isReady ? `${fmt1(pressureState.pressure)} bar` : machineState.status.pressure != null ? `${fmt1(machineState.status.pressure)} bar` : '–'}</span>
          {machineState.connection === 'connected' && <>
            <span>{machineState.status.temperature != null ? `${fmt1(machineState.status.temperature)} °C` : '–'}</span>
            <span>{machineState.status.flow != null ? `${fmt1(machineState.status.flow)} ml/s` : '–'}</span>
          </>}
          <span className="grow" />
          <span className="tiny muted">{machineState.connection === 'connected' ? machine.displayName : pressure.displayName}</span>
        </div>
      )}

      {snapshot.phase === 'rinsing' && (
        <Card>
          <div className="row">
            <Droplet size={32} className="accent" />
            <div>
              <div className="title">Rinse the paper</div>
              <div className="small muted">Pour hot water through the paper in the brewer to rinse out the paper taste and preheat it, then discard the water.</div>
            </div>
          </div>
        </Card>
      )}
      {snapshot.phase === 'dosing' && <DoseCard weight={snapshot.weight} dose={session.plannedDose} status={snapshot.doseStatus} />}
      {snapshot.phase === 'preparing' && (
        <Card>
          <div className="row">
            <Scale size={32} className="accent" />
            <div>
              <div className="title">{espresso ? 'Lock in the portafilter, cup on the scale' : 'Put the brewer with coffee on the scale'}</div>
              <div className="small muted">{preparingHint(session, snapshot.usesScale)}</div>
            </div>
          </div>
        </Card>
      )}
      {snapshot.phase === 'armed' && (
        <Card>
          <div className="row">
            <span style={{ position: 'relative', width: 56, height: 56, display: 'flex', alignItems: 'center', justifyContent: 'center' }}>
              <span className="pulse" style={{ position: 'absolute', inset: 0, borderRadius: 28, background: 'var(--accent-soft)' }} />
              <Droplet size={30} className="accent" fill="var(--accent)" />
            </span>
            <div>
              <div className="headline">{espresso ? (session.followsMachine ? 'Start the shot' : 'Ready for the shot') : snapshot.usesScale ? 'Start pouring' : 'Ready when you are'}</div>
              {first && <div className="small muted">{stepHeadline(first)}</div>}
              {snapshot.usesScale && <div className="small accent" style={{ fontWeight: 600 }}>{snapshot.zeroConfirmed ? (session.followsMachine ? 'Timer starts with the pump' : 'Timer starts automatically') : 'Taring…'}</div>}
            </div>
          </div>
        </Card>
      )}
      {(snapshot.phase === 'brewing' || snapshot.phase === 'finished') && <ActiveStep snapshot={snapshot} session={session} recipeDose={config.recipeDose ?? 0} />}

      {snapshot.phase === 'brewing' || snapshot.phase === 'finished'
        ? <>
          <BrewChart samples={snapshot.samples} recipe={session.recipe} currentTime={snapshot.elapsed} height={showMachine ? 120 : Math.min(Math.max(window.innerHeight - 510, 160), 340)} />
          {session.hasPressure && <MachineChart samples={snapshot.machineSamples} targetPressure={session.recipe.pressure} currentTime={snapshot.elapsed} height={90} />}
        </>
        : <Preparation config={config} recipe={session.recipe} dose={snapshot.weighedDose ?? config.dose} />}

      {!(snapshot.phase === 'brewing' || snapshot.phase === 'finished') ? <RecipePlan steps={session.recipe.steps} dose={session.recipe.dose} recipeDose={config.recipeDose ?? 0} /> : <div className="steps-strip">
        {session.recipe.steps.map((step, index) => {
          const brewing = snapshot.phase === 'brewing' || snapshot.phase === 'finished'
          const current = snapshot.currentStepIndex
          const done = brewing && current != null && index < current
          const isCurrent = brewing && current === index
          const Icon = done ? CircleCheck : STEP_ICONS[step.kind]
          return (
            <div key={index} className={`step-chip ${isCurrent ? 'current' : ''} ${done ? 'done' : ''}`}>
              <Icon size={18} color={done ? 'var(--good)' : isCurrent ? 'var(--accent)' : 'var(--muted)'} />
              <div>
                <div className="tiny muted tnum">{mmss(step.time)}</div>
                <div className="small" style={{ fontWeight: 600 }}>{isPour(step.kind) ? `${Math.trunc(step.target ?? 0)} g` : STEP_TITLES[step.kind]}</div>
              </div>
            </div>
          )
        })}
      </div>}

      {(snapshot.phase === 'brewing' || snapshot.phase === 'finished') && <div className="grow" />}
      {snapshot.phase === 'rinsing' && <>
        <div className="action-row"><ActionTile title="Skip rinsing" icon={SkipForward} onClick={() => session.rinseDone()} /></div>
        <button className="btn-primary" onClick={() => session.rinseDone()}><CircleCheck size={20} />Rinsed</button>
      </>}
      {snapshot.phase === 'dosing' && <>
        <div className="action-row">
          <ActionTile title="Tare" icon={ArrowDownToLine} tinted onClick={() => session.tareDose()} />
          <ActionTile title="Skip weighing" icon={SkipForward} onClick={() => session.skipDosing()} />
        </div>
        <button className="btn-primary" onClick={() => session.ready()}><CircleCheck size={20} />Ready</button>
      </>}
      {snapshot.phase === 'preparing' && session.canWeighBeans && snapshot.weighedDose == null && (
        <div className="action-row"><ActionTile title="Weigh the beans" icon={Scale} onClick={() => session.weighBeans()} /></div>
      )}
      {snapshot.phase === 'preparing' && <button className="btn-primary" onClick={() => session.ready()}><CircleCheck size={20} />Ready</button>}
      {snapshot.phase === 'armed' && (espresso
        ? <button className="btn-primary" onClick={() => session.startShot()}><Play size={20} />{session.followsMachine ? `Start shot on ${machine.displayName}` : 'Start shot'}</button>
        : snapshot.usesScale
          ? <div className="action-row"><ActionTile title="Start timer manually" icon={Play} onClick={() => session.startManually()} /></div>
          : <button className="btn-primary" onClick={() => session.startManually()}><Play size={20} />Start timer</button>)}
      {snapshot.phase === 'brewing' && (
        <button className="btn-primary green" onClick={() => finishRef.current()}><Square size={18} fill="#fff" />{espresso ? 'Stop · shot done' : 'Finish · drawdown done'}</button>
      )}
    </div>
  )
}

function EspressoShotReadouts({
  snapshot,
  session,
  machineState,
  pressureState,
}: {
  snapshot: BrewSnapshot
  session: BrewSession
  machineState: typeof machine.state['value']
  pressureState: typeof pressure.state['value']
}) {
  const late = snapshot.phase === 'brewing' && snapshot.elapsed >= session.recipe.targetTime
  const readsPressure = machineReadsPressure(machineState.kind, machineState.status)
  const livePressure = pressure.isReady
    ? pressureState.pressure
    : readsPressure && machineState.status.pressure != null
      ? machineState.status.pressure
      : null
  const peakPressure = Math.max(0, ...snapshot.machineSamples.map((s) => s.p ?? 0))
  const liveTemp = machineState.status.temperature

  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
      <div className="readouts">
        <div>
          <div className="readout-label">TIME</div>
          <div className="readout">{mmss(snapshot.elapsed)}</div>
          <div className="small" style={{ color: late ? 'var(--warn)' : 'var(--muted)' }}>
            target {mmss(session.recipe.targetTime)}
          </div>
        </div>
        <div style={{ textAlign: 'right' }}>
          <div className="readout-label">WEIGHT</div>
          <div className="readout">{scaleReadout(Math.max(snapshot.weight, 0))}</div>
          <div className="small muted">of {grams(session.recipe.water)}</div>
        </div>
      </div>

      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(80px, 1fr))', gap: 8 }}>
        <ShotTile label="Ratio" value={snapshot.liveRatio != null ? `1:${fmt1(snapshot.liveRatio)}` : '–'} />
        {snapshot.usesScale && (
          <ShotTile label="Flow" value={`${fmt1(Math.max(snapshot.flowRate, 0))} g/s`} />
        )}
        <ShotTile
          label="Pressure"
          value={livePressure != null ? `${fmt1(livePressure)} bar` : '–'}
          detail={peakPressure > 0 ? `peak ${fmt1(peakPressure)}` : undefined}
        />
        {machineState.connection === 'connected' && liveTemp != null && (
          <ShotTile label="Temp" value={`${Math.round(liveTemp)} °C`} />
        )}
        <ShotTile
          label="First drops"
          value={snapshot.firstDropsTime != null ? `${Math.round(snapshot.firstDropsTime)} s` : '–'}
        />
      </div>
    </div>
  )
}

function ShotTile({ label, value, detail }: { label: string; value: string; detail?: string }) {
  return (
    <div
      style={{
        background: 'var(--card)',
        padding: '8px 10px',
        borderRadius: 12,
        display: 'flex',
        flexDirection: 'column',
        gap: 2,
      }}
    >
      <div className="tiny muted">{label}</div>
      <div style={{ fontWeight: 600, fontSize: 15, fontVariantNumeric: 'tabular-nums' }}>{value}</div>
      {detail && <div className="tiny muted">{detail}</div>}
    </div>
  )
}

function ActiveStep({ snapshot, session, recipeDose }: { snapshot: BrewSnapshot; session: BrewSession; recipeDose: number }) {
  const recipe = session.recipe
  const current: RecipeStep | null = snapshot.currentStepIndex != null ? recipe.steps[snapshot.currentStepIndex] : null
  const next: RecipeStep | null = snapshot.nextStepIndex != null ? recipe.steps[snapshot.nextStepIndex] : null
  const flashColor = snapshot.flash === 'target' ? 'var(--good)' : snapshot.flash === 'nextStep' ? 'var(--accent)' : snapshot.flash === 'finish' ? 'var(--info)' : 'transparent'
  const target = snapshot.activeTarget
  const CurrentIcon = current ? STEP_ICONS[current.kind] : Droplet
  // How full the carafe is: the current pour on the scale. Without a scale, how far the brew is along.
  const level = !snapshot.usesScale ? snapshot.elapsed / Math.max(recipe.targetTime, 1)
    : target != null ? (snapshot.weight - snapshot.activePourBase) / Math.max(target - snapshot.activePourBase, 1)
      : snapshot.weight / Math.max(recipe.water, 1)
  const color = !snapshot.usesScale || target == null ? 'var(--accent)'
    : snapshot.overpour != null ? 'var(--warn)' : snapshot.weight >= target - snapshot.pingLead ? 'var(--good)' : 'var(--accent)'
  return (
    <Card className="flash" style={{ ['--flash' as string]: flashColor }}>
      <div className="row">
        <div className="grow" style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
          {current && (
            <>
              <div className="row" style={{ gap: 6 }}><CurrentIcon size={22} /><span className="headline" style={{ fontSize: 20 }}>{stepHeadline(current)}</span></div>
              {current.valve && (
                <span className="badge" style={{ alignSelf: 'flex-start', color: current.valve === 'open' ? 'var(--good)' : 'var(--warn)',
                  background: current.valve === 'open' ? 'rgba(52,199,89,.16)' : 'rgba(255,149,0,.16)' }}>
                  {current.valve === 'open' ? 'Valve open' : 'Valve closed'}
                </span>
              )}
              {isAdjusted(recipe.dose, recipeDose) && isPour(current.kind) && <span className="badge" style={{ alignSelf: 'flex-start' }}>Adjusted to your {grams1(recipe.dose)}</span>}
              {current.note && (
                <div className="recipe-note">
                  <div className="tiny muted">{isAdjusted(recipe.dose, recipeDose) ? `Recipe text, for ${grams1(recipeDose)}` : 'Recipe text'}</div>
                  <div className="small muted"><i>{current.note}</i></div>
                </div>
              )}
            </>
          )}
          {snapshot.usesScale && target != null && (
            <>
              {snapshot.overpour != null
                ? <span className="row small" style={{ color: 'var(--warn)', fontWeight: 600, gap: 4 }}><TriangleAlert size={16} />Over by {Math.trunc(snapshot.overpour)} g</span>
                : snapshot.weight >= target - snapshot.pingLead
                  ? <span className="row small" style={{ color: 'var(--good)', fontWeight: 600, gap: 4 }}><CircleCheck size={16} />Target reached, stop pouring</span>
                  : <span className="small muted tnum">{Math.trunc(target - snapshot.weight)} g to go</span>}
            </>
          )}
        </div>
        <Carafe level={level} flow={snapshot.usesScale ? snapshot.flowRate : 0} color={color} splash={snapshot.flash === 'target'}
          remaining={snapshot.timeToNextStep} overtime={next ? null : snapshot.elapsed - recipe.targetTime}
          label={next ? (isPour(next.kind) && next.target != null ? `→ ${Math.trunc(next.target)} g` : STEP_TITLES[next.kind]) : 'Drawdown'} />
      </div>
    </Card>
  )
}

/** Fills with the current pour, with small waves; the countdown to the next step stands inside. Drops jump at the target. */
function Carafe({ level, flow, color, remaining, overtime, label, splash }:
  { level: number; flow: number; color: string; remaining: number | null; overtime: number | null; label: string; splash: boolean }) {
  const fill = Math.min(Math.max(level, 0), 1)
  const surface = 116 - fill * 90
  const over = remaining == null && overtime != null && overtime >= 0
  const time = remaining != null ? mmss(Math.ceil(remaining)) : overtime == null ? null : overtime >= 0 ? `+${mmss(overtime)}` : mmss(Math.ceil(-overtime))
  const height = 0.35 + Math.min(Math.max(flow, 0), 12) * 0.08
  return (
    <div className="carafe" role="img" aria-label={`Next: ${label}${time ? `, ${time}` : ''}`}>
      <svg width={104} height={118} viewBox="0 0 112 126">
        <defs><clipPath id="carafe"><path d={CARAFE} /></clipPath></defs>
        <path d={CARAFE} fill="var(--fill)" />
        {fill > 0.005 && (
          <g clipPath="url(#carafe)" style={{ color }}>
            <g className="level" style={{ transform: `translateY(${surface}px)` }}>
              <g style={{ transform: `translateY(-3px) scaleY(${height})` }}><path className="wave back" d={WAVE} /></g>
              <g style={{ transform: `scaleY(${height})` }}><path className="wave" d={WAVE} /></g>
              <rect x={0} y={3} width={112} height={126} fill="currentColor" />
            </g>
          </g>
        )}
        <path d="M27 10h58" stroke={remaining != null && remaining <= 5 ? 'var(--warn)' : 'var(--muted)'} strokeWidth={5} strokeLinecap="round" />
        {/* Dark text on the glass, white text where the coffee stands. */}
        {([['glass', 0, surface], ['coffee', surface, 126 - surface]] as const).map(([part, y, height]) => (
          <g key={part} clipPath={`url(#${part})`} className={part} textAnchor="middle" fontWeight={700}>
            <clipPath id={part}><rect x={0} y={y} width={112} height={height} /></clipPath>
            {time && <text className="tnum" x={56} y={80} fontSize={24} style={over && part === 'glass' ? { fill: 'var(--warn)' } : undefined}>{time}</text>}
            <text x={56} y={97} fontSize={13}>{label}</text>
          </g>
        ))}
      </svg>
      {splash && <span className="splash" style={{ color }}>{SPLASH.map((x) => <i key={x} style={{ ['--x' as string]: `${x}px`, ['--y' as string]: `${-34 - ((x * x) % 37)}px` }} />)}</span>}
    </div>
  )
}

const CARAFE = 'M30 10h52l-4 24c14 10 22 26 22 44 0 24-12 38-22 38H34c-10 0-22-14-22-38 0-18 8-34 22-44z'
/** Two wavelengths wider than the carafe, so moving it by one looks endless. */
const WAVE = 'M-88 0q22-8 44 0t44 0 44 0 44 0 44 0 44 0V12H-88z'
const SPLASH = [-46, -30, -17, -5, 8, 21, 34, 48]

function preparingHint(session: BrewSession, usesScale: boolean): string {
  if (session.isEspresso) {
    if (session.followsMachine) return 'Press Ready to tare. BrewCurve follows the machine: the timer starts and stops with the pump.'
    return usesScale ? 'Press Ready to tare, then start the shot. The timer starts with the first drops or when you tap Start.'
      : 'No scale connected. Press Ready, then tap Start when you start the shot.'
  }
  return usesScale ? 'Press Ready to tare. The timer starts by itself when you start pouring.'
    : 'No scale connected. Press Ready, then start the timer when you pour.'
}

function DoseCard({ weight, dose, status }: { weight: number; dose: number; status: DoseStatus }) {
  const color = status === 'onTarget' ? 'var(--good)' : status === 'over' ? 'var(--warn)' : 'var(--accent)'
  const rescale = Math.abs(weight - dose) >= RESCALE_THRESHOLD ? ` Ready scales the recipe to ${grams1(weight)}.` : ''
  const hint = status === 'empty' ? 'Put a cup on the scale, tare and add the beans. Or tap Ready to brew without weighing.'
    : status === 'under' ? `${fmt1(dose - weight)} g to go.${rescale}`
      : status === 'onTarget' ? 'On target. Tap Ready.'
        : `${fmt1(weight - dose)} g more than planned.${rescale}`
  return (
    <Card>
      <div className="row">
        {status === 'onTarget' ? <CircleCheck size={32} color={color} /> : <Scale size={32} className="accent" />}
        <div>
          <div className="title">Weigh {grams1(dose)} of beans</div>
          <div className="small muted tnum">{hint}</div>
        </div>
      </div>
      <div className="progress" aria-label="Bean dose">
        <div className="fill" style={{ width: `${doseProgress(weight, dose) * 100}%`, background: color }} />
      </div>
    </Card>
  )
}

/** The recipe's steps before the brew, one below the other; the rows share the height that is left on the screen. */
function RecipePlan({ steps, dose, recipeDose }: { steps: RecipeStep[]; dose: number; recipeDose: number }) {
  return (
    <>
    {isAdjusted(dose, recipeDose) && (
      <div className="small muted">Amounts adjusted to your {grams1(dose)}. The small text under a step was written for {grams1(recipeDose)}.</div>
    )}
    <div className="plan">
      {steps.map((step, index) => {
        const Icon = STEP_ICONS[step.kind]
        return (
          <div key={index} className="plan-row">
            <span className="plan-icon"><Icon size={18} /></span>
            <div className="grow">
              <div style={{ fontWeight: 600 }}>{stepHeadline(step)}</div>
              {step.note && <div className="small muted"><i>{step.note}</i></div>}
            </div>
            <span className="tnum muted" style={{ fontWeight: 600 }}>{mmss(step.time)}</span>
          </div>
        )
      })}
    </div>
    </>
  )
}

/** Whether today's amounts differ from the ones the recipe (and its notes) was written with. */
function isAdjusted(dose: number, recipeDose: number): boolean {
  return recipeDose > 0 && Math.abs(dose - recipeDose) > 0.05
}

/** A big secondary action above the main button (Tare, Skip …). */
function ActionTile({ title, icon: Icon, tinted, onClick }: { title: string; icon: LucideIcon; tinted?: boolean; onClick: () => void }) {
  return <button className={`action-tile ${tinted ? 'tinted' : ''}`} onClick={onClick}><Icon size={24} />{title}</button>
}

function Preparation({ config, recipe, dose }: { config: BrewConfig; recipe: Recipe; dose: number }) {
  const grind = config.grindValue != null && config.grinder ? `, ground at ${formatGrind(config.grinder.grinder, config.grindValue)}`
    : config.grindText ? `, ground ${config.grindText}` : ''
  const items = recipe.method === 'espresso' ? [
    `Grind ${grams1(dose)} of coffee${grind}`,
    'Distribute (WDT) and tamp level',
    'Flush the group head, lock in the portafilter',
    `Brew at ${Math.round(config.waterTemp)} °C, stop at ${grams(recipe.water)}`,
  ] : [
    `Add ${grams1(dose)} of coffee${grind}`,
    'Shake or swirl to level the bed',
    `Water at ${Math.round(config.waterTemp)} °C`,
  ]
  return (
    <Card>
      {items.map((text, i) => (
        <div className="row" key={i}>
          <span style={{ width: 22, height: 22, borderRadius: 11, background: 'var(--fill)', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', fontSize: 11, fontWeight: 700 }}>{i + 1}</span>
          <span>{text}</span>
        </div>
      ))}
    </Card>
  )
}
