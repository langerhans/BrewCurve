import { ArrowDownToLine, CircleCheck, Droplet, Gauge, Play, Scale, SkipForward, Square, TriangleAlert, X, type LucideIcon } from 'lucide-react'
import { useEffect, useRef } from 'react'
import { RESCALE_THRESHOLD, doseProgress, type DoseStatus } from '../brewing/dosing'
import { goBack, live, machine, navigate, pressure, repository, scale, settings, wakeLock, type BrewConfig } from '../app'
import type { BrewSession, BrewSnapshot } from '../brewing/brewSession'
import { useStore } from '../data/store'
import { grams, grams1, mmss, newId, scaleReadout } from '../domain/format'
import { num1, tr } from '../domain/lang'
import { formatGrind, machineReadsPressure, type Brew } from '../domain/models'
import { METHOD_NAMES, STEP_TITLES, isPour, isPourTime, pourStyle, startLights, shownNote, stepHeadline, type RecipeStep } from '../domain/recipe'
import { BrewerArt, METHOD_TINT } from '../ui/art'
import { POUR_LABELS, PourPattern, StartLights } from '../ui/pour'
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
    if (window.confirm(tr("GaggiMate didn't start the shot ({reasons}). Start anyway?", { reasons: machineState.startBlockedBy.join(', ') }))) machine.startShot(true)
    else machine.dismissStartWarning()
  }, [machineState.startBlockedBy])

  useEffect(() => {
    if (keepAwake) void wakeLock.request()
    return () => wakeLock.release()
  }, [keepAwake])

  // With long step names or many steps the strip is wider than the screen: keep the current step in view.
  const stripRef = useRef<HTMLDivElement>(null)
  useEffect(() => {
    const strip = stripRef.current
    const chip = strip?.children[snapshot.currentStepIndex ?? 0]
    if (!strip || !chip) return
    const box = strip.getBoundingClientRect()
    const at = chip.getBoundingClientRect()
    if (at.right > box.right) strip.scrollLeft += at.right - box.right
    else if (at.left < box.left) strip.scrollLeft += at.left - box.left
  }, [snapshot.currentStepIndex, snapshot.phase])

  const confirmClose = () => {
    if (snapshot.phase !== 'brewing' || window.confirm(tr('Discard this brew?'))) close()
  }

  const scaleLive = snapshot.usesScale && (scaleState.isDemo || scaleState.connection === 'connected')
  const late = snapshot.phase === 'brewing' && snapshot.elapsed >= session.recipe.targetTime
  const first = session.recipe.steps[0]
  const preparing = snapshot.phase === 'rinsing' || snapshot.phase === 'dosing' || snapshot.phase === 'preparing'

  return (
    <div className="live">
      <div className="row">
        <button className="icon-btn filled" aria-label={tr('Close')} onClick={confirmClose}><X size={22} /></button>
        <div className="grow" style={{ textAlign: 'center' }}>
          <div className="title">{session.recipe.name}</div>
          <div className="small muted">{grams1(snapshot.weighedDose ?? config.dose)} : {grams(session.recipe.water)} · {Math.round(config.waterTemp)} °C</div>
        </div>
        <span className="live-scale">
          <span className="row" style={{ justifyContent: 'center', gap: 4 }}>
            <span style={{ width: 8, height: 8, borderRadius: 4, background: scaleLive ? 'var(--good)' : 'var(--muted)' }} />
            <Scale size={16} />
          </span>
          {/* Until the pour the scale is only a side note; the timer and the big weight come with "Ready". */}
          {preparing && scaleLive && snapshot.phase !== 'dosing' && <span className="tiny muted tnum">{grams1(snapshot.weight)}</span>}
        </span>
      </div>

      {preparing ? <PrepareCard config={config} session={session} snapshot={snapshot} /> : espresso ? (
        <EspressoShotReadouts snapshot={snapshot} session={session} machineState={machineState} pressureState={pressureState} />
      ) : (
        <div className="readouts">
          <div>
            <div className="readout-label">{tr('TIME')}</div>
            <div className="readout">{mmss(snapshot.elapsed)}</div>
            <div className="small" style={{ color: late ? 'var(--warn)' : 'var(--muted)' }}>{tr('target {time}', { time: mmss(session.recipe.targetTime) })}</div>
          </div>
          <div style={{ textAlign: 'right' }}>
            <div className="readout-label">{tr('WEIGHT')}</div>
            {snapshot.usesScale ? (
              <>
                <div className="readout">{scaleReadout(Math.max(snapshot.weight, 0))}</div>
                <div className="small muted tnum">{num1(Math.max(snapshot.flowRate, 0))} g/s</div>
              </>
            ) : (
              <>
                <div className="readout">{snapshot.activeTarget != null ? `→${Math.trunc(snapshot.activeTarget)}` : '–'}</div>
                <div className="small muted">{tr('no scale')}</div>
              </>
            )}
          </div>
        </div>
      )}

      {snapshot.stopRequested && (
        <div style={{ background: 'var(--warn)', color: '#fff', padding: '12px 16px', borderRadius: 14, fontWeight: 700, textAlign: 'center', margin: '8px 0' }}>
          {tr('Stop now — target yield reached')}
        </div>
      )}

      {showMachine && !espresso && (
        <div className="row small tnum" style={{ fontWeight: 600, gap: 12 }}>
          <Gauge size={18} className="accent" />
          <span>{pressure.isReady ? `${num1(pressureState.pressure)} bar` : machineState.status.pressure != null ? `${num1(machineState.status.pressure)} bar` : '–'}</span>
          {machineState.connection === 'connected' && <>
            <span>{machineState.status.temperature != null ? `${num1(machineState.status.temperature)} °C` : '–'}</span>
            <span>{machineState.status.flow != null ? `${num1(machineState.status.flow)} ml/s` : '–'}</span>
          </>}
          <span className="grow" />
          <span className="tiny muted">{machineState.connection === 'connected' ? machine.displayName : pressure.displayName}</span>
        </div>
      )}

      {snapshot.phase === 'armed' && (
        <Card>
          <div className="row">
            {!espresso && first && isPour(first.kind) ? <PourPattern style={pourStyle(first)} size={60} /> : (
              <span style={{ position: 'relative', width: 56, height: 56, display: 'flex', alignItems: 'center', justifyContent: 'center' }}>
                <span className="pulse" style={{ position: 'absolute', inset: 0, borderRadius: 28, background: 'var(--accent-soft)' }} />
                <Droplet size={30} className="accent" fill="var(--accent)" />
              </span>
            )}
            <div>
              <div className="headline">{espresso ? (session.followsMachine ? tr('Start the shot') : tr('Ready for the shot')) : snapshot.usesScale ? tr('Start pouring') : tr('Ready when you are')}</div>
              {first && <div className="small muted">{stepHeadline(first)}{!espresso && isPour(first.kind) ? ` · ${pourStyle(first) === 'circular' ? tr('in circles') : tr('straight, in the middle')}` : ''}</div>}
              {snapshot.usesScale && <div className="small accent" style={{ fontWeight: 600 }}>{snapshot.zeroConfirmed ? (session.followsMachine ? tr('Timer starts with the pump') : tr('Timer starts automatically')) : tr('Taring…')}</div>}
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
        : espresso && <ShotPreparation />}

      {!(snapshot.phase === 'brewing' || snapshot.phase === 'finished') ? <RecipePlan steps={session.recipe.steps} dose={session.recipe.dose} recipeDose={config.recipeDose ?? 0} /> : <div className="steps-strip" ref={stripRef}>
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
        <div className="action-row"><ActionTile title={tr('Skip rinsing')} icon={SkipForward} onClick={() => session.rinseDone()} /></div>
        <button className="btn-primary" onClick={() => session.rinseDone()}><CircleCheck size={20} />{tr('Rinsed')}</button>
      </>}
      {snapshot.phase === 'dosing' && <>
        <div className="action-row">
          <ActionTile title={tr('Tare')} icon={ArrowDownToLine} tinted onClick={() => session.tareDose()} />
          <ActionTile title={tr('Skip weighing')} icon={SkipForward} onClick={() => session.skipDosing()} />
        </div>
        <button className="btn-primary" onClick={() => session.ready()}><CircleCheck size={20} />{tr('Ready')}</button>
      </>}
      {snapshot.phase === 'preparing' && session.canWeighBeans && snapshot.weighedDose == null && (
        <div className="action-row"><ActionTile title={tr('Weigh the beans')} icon={Scale} onClick={() => session.weighBeans()} /></div>
      )}
      {snapshot.phase === 'preparing' && <button className="btn-primary" onClick={() => session.ready()}><CircleCheck size={20} />{tr('Ready')}</button>}
      {snapshot.phase === 'armed' && (espresso
        ? <button className="btn-primary" onClick={() => session.startShot()}><Play size={20} />{session.followsMachine ? tr('Start shot on {machine}', { machine: machine.displayName }) : tr('Start shot')}</button>
        : snapshot.usesScale
          ? <div className="action-row"><ActionTile title={tr('Start timer manually')} icon={Play} onClick={() => session.startManually()} /></div>
          : <button className="btn-primary" onClick={() => session.startManually()}><Play size={20} />{tr('Start timer')}</button>)}
      {snapshot.phase === 'brewing' && (
        <button className="btn-primary green" onClick={() => finishRef.current()}><Square size={18} fill="#fff" />{espresso ? tr('Stop · shot done') : tr('Finish · drawdown done')}</button>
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
          <div className="readout-label">{tr('TIME')}</div>
          <div className="readout">{mmss(snapshot.elapsed)}</div>
          <div className="small" style={{ color: late ? 'var(--warn)' : 'var(--muted)' }}>
            {tr('target {time}', { time: mmss(session.recipe.targetTime) })}
          </div>
        </div>
        <div style={{ textAlign: 'right' }}>
          <div className="readout-label">{tr('WEIGHT')}</div>
          <div className="readout">{scaleReadout(Math.max(snapshot.weight, 0))}</div>
          <div className="small muted">{tr('of {weight}', { weight: grams(session.recipe.water) })}</div>
        </div>
      </div>

      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(80px, 1fr))', gap: 8 }}>
        <ShotTile label={tr('Ratio')} value={snapshot.liveRatio != null ? `1:${num1(snapshot.liveRatio)}` : '–'} />
        {snapshot.usesScale && (
          <ShotTile label={tr('Flow')} value={`${num1(Math.max(snapshot.flowRate, 0))} g/s`} />
        )}
        <ShotTile
          label={tr('Pressure')}
          value={livePressure != null ? `${num1(livePressure)} bar` : '–'}
          detail={peakPressure > 0 ? tr('peak {n}', { n: num1(peakPressure) }) : undefined}
        />
        {machineState.connection === 'connected' && liveTemp != null && (
          <ShotTile label={tr('Temp')} value={`${Math.round(liveTemp)} °C`} />
        )}
        <ShotTile
          label={tr('First drops')}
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
  // In the seconds before the next pour the scale already tracks its target: name that pour instead of the finished one.
  const upcoming = snapshot.activePourIndex != null && snapshot.activePourIndex > (snapshot.currentStepIndex ?? -1) ? snapshot.activePourIndex : null
  const index = upcoming ?? snapshot.currentStepIndex
  const current: RecipeStep | null = index != null ? recipe.steps[index] : null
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
  const lights = session.isEspresso ? { on: 0, go: false } : startLights(recipe, snapshot.elapsed)
  const reached = target != null && snapshot.weight >= target - snapshot.pingLead
  const pouring = !session.isEspresso && current != null && isPour(current.kind) && snapshot.phase === 'brewing'
    && (snapshot.usesScale ? !reached : isPourTime(recipe, snapshot.elapsed))
  return (
    <Card className="flash lit" style={{ ['--flash' as string]: flashColor }}>
      <StartLights {...lights} />
      <div className="row">
        <div className="grow" style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
          {upcoming != null && snapshot.timeToNextStep != null && <span className="tiny accent tnum" style={{ fontWeight: 700 }}>{tr('UP NEXT · IN {n} S', { n: Math.max(Math.ceil(snapshot.timeToNextStep), 0) })}</span>}
          {current && (
            <>
              <div className="row" style={{ gap: 6 }}><CurrentIcon size={22} /><span className="headline" style={{ fontSize: 20 }}>{stepHeadline(current)}</span></div>
              {current.valve && (
                <span className="badge" style={{ alignSelf: 'flex-start', color: current.valve === 'open' ? 'var(--good)' : 'var(--warn)',
                  background: current.valve === 'open' ? 'rgba(52,199,89,.16)' : 'rgba(255,149,0,.16)' }}>
                  {current.valve === 'open' ? tr('Valve open') : tr('Valve closed')}
                </span>
              )}
              {isAdjusted(recipe.dose, recipeDose) && isPour(current.kind) && <span className="badge" style={{ alignSelf: 'flex-start' }}>{tr('Adjusted to your {dose}', { dose: grams1(recipe.dose) })}</span>}
              {current.note && (
                <div className="recipe-note">
                  <div className="tiny muted">{isAdjusted(recipe.dose, recipeDose) ? tr('Recipe text, for {dose}', { dose: grams1(recipeDose) }) : tr('Recipe text')}</div>
                  <div className="small muted"><i>{shownNote(current)}</i></div>
                </div>
              )}
            </>
          )}
          {pouring && current && (
            <div className="row" style={{ gap: 10 }}>
              <PourPattern style={pourStyle(current)} />
              <div>
                <div className="small" style={{ fontWeight: 600 }}>{POUR_LABELS[pourStyle(current)]}</div>
                {snapshot.usesScale && target != null && <div className="small muted tnum">{tr('{n} g to go', { n: Math.trunc(target - snapshot.weight) })}</div>}
              </div>
            </div>
          )}
          {snapshot.usesScale && target != null && !pouring && (snapshot.overpour != null
            ? <span className="row small" style={{ color: 'var(--warn)', fontWeight: 600, gap: 4 }}><TriangleAlert size={16} />{tr('Over by {n} g', { n: Math.trunc(snapshot.overpour) })}</span>
            : reached
              ? <span className="row small" style={{ color: 'var(--good)', fontWeight: 600, gap: 4 }}><CircleCheck size={16} />{tr('Target reached, stop pouring')}</span>
              : <span className="small muted tnum">{tr('{n} g to go', { n: Math.trunc(target - snapshot.weight) })}</span>)}
        </div>
        <Carafe level={level} flow={snapshot.usesScale ? snapshot.flowRate : 0} color={color} splash={snapshot.flash === 'target'}
          countdown={lights.go ? 0 : lights.on} remaining={snapshot.timeToNextStep} overtime={next ? null : snapshot.elapsed - recipe.targetTime}
          label={next ? (isPour(next.kind) && next.target != null ? `→ ${Math.trunc(next.target)} g` : STEP_TITLES[next.kind]) : tr('Drawdown')} />
      </div>
    </Card>
  )
}

/** Fills with the current pour, with small waves; the countdown to the next step stands inside. Drops jump at the target. */
function Carafe({ level, flow, color, countdown, remaining, overtime, label, splash }:
  { level: number; countdown: number; flow: number; color: string; remaining: number | null; overtime: number | null; label: string; splash: boolean }) {
  const fill = Math.min(Math.max(level, 0), 1)
  const surface = 116 - fill * 104
  const over = remaining == null && overtime != null && overtime >= 0
  const time = remaining != null ? mmss(Math.ceil(remaining)) : overtime == null ? null : overtime >= 0 ? `+${mmss(overtime)}` : mmss(Math.ceil(-overtime))
  const height = 0.35 + Math.min(Math.max(flow, 0), 12) * 0.08
  return (
    <div className="carafe" role="img" aria-label={time ? tr('Next: {step}, {time}', { step: label, time }) : tr('Next: {step}', { step: label })}>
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
            {countdown > 0 ? <text key={countdown} className="count" x={56} y={82} fontSize={44}>{4 - countdown}</text>
              : time && <text className="tnum" x={56} y={80} fontSize={24} style={over && part === 'glass' ? { fill: 'var(--warn)' } : undefined}>{time}</text>}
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

/** Before the pour: the brewer to take, what to do with it now, and what goes in. */
function PrepareCard({ config, session, snapshot }: { config: BrewConfig; session: BrewSession; snapshot: BrewSnapshot }) {
  const espresso = session.isEspresso
  const method = config.brewer?.method ?? session.recipe.method
  const brewer = config.brewer?.name || (method === 'universal' ? null : METHOD_NAMES[method])
  const { phase } = snapshot
  const dose = snapshot.weighedDose ?? config.dose
  const grind = config.grindValue != null && config.grinder ? formatGrind(config.grinder.grinder, config.grindValue) : config.grindText
  const beansNext = phase === 'dosing' || (phase === 'rinsing' && settings.get().weighBeansFirst && scale.isReady)
  const stages = [...(settings.get().rinsePaper && !espresso ? [tr('Rinse')] : []), beansNext ? tr('Beans') : tr('Set up'), espresso ? tr('Shot') : tr('Pour')]
  const stage = phase === 'rinsing' ? 0 : stages.length - 2
  const facts: [string, string][] = [
    [tr('Coffee'), grams1(dose)], ...(grind ? [[tr('Grind'), grind] as [string, string]] : []),
    [tr('Water'), `${Math.round(config.waterTemp)} °C`], ...(espresso ? [[tr('Yield|short'), grams(session.recipe.water)] as [string, string]] : []),
  ]
  const title = phase === 'rinsing' ? tr('Rinse the paper')
    : phase === 'dosing' ? (espresso ? tr('Weigh the beans') : tr('Pour in the beans'))
      : espresso ? tr('Lock in the portafilter, cup on the scale') : snapshot.usesScale ? tr('Put it on the scale') : tr('Add the coffee')
  const hint = phase !== 'rinsing' ? preparingHint(session, snapshot.usesScale)
    : config.filter ? tr('Pour hot water through the {filter}, then discard it.', { filter: config.filter.name }) : tr('Pour hot water through the paper, then discard it.')
  return (
    <div className="prepare" style={{ ['--tint' as string]: METHOD_TINT[method] }}>
      <div className="stages" role="img" aria-label={tr('Step {n} of {total}: {step}', { n: stage + 1, total: stages.length, step: stages[stage] })}>
        {stages.map((name, index) => <span key={name} className={index < stage ? 'done' : index === stage ? 'now' : ''}>{name}</span>)}
      </div>
      <div className="row" style={{ gap: 16 }}>
        <BrewerArt key={phase} method={method} size={112} water level={phase === 'rinsing' ? 0.45 : 0} />
        <div className="grow">
          {brewer && <div className="brewer-name">{brewer}</div>}
          <div className="prepare-title">{title}</div>
          {phase === 'dosing' ? <DoseReadout weight={snapshot.weight} dose={session.plannedDose} status={snapshot.doseStatus} intoBrewer={!espresso} />
            : <div className="small muted">{hint}</div>}
        </div>
      </div>
      <div className="facts">
        {facts.map(([label, value]) => <div key={label}><span className="tiny muted">{label}</span><b className="tnum">{value}</b></div>)}
      </div>
    </div>
  )
}

function preparingHint(session: BrewSession, usesScale: boolean): string {
  if (session.isEspresso) {
    if (session.followsMachine) return tr('Ready tares. The timer starts and stops with the pump.')
    return usesScale ? tr('Ready tares, then start the shot. The timer starts with the first drops or when you tap Start.')
      : tr('No scale connected: tap Ready, then Start when you start the shot.')
  }
  return usesScale ? tr('With the coffee in, shaken level. Ready tares, and the timer starts with your pour.')
    : tr('Shake it level. No scale connected: tap Ready, then start the timer when you pour.')
}

function DoseReadout({ weight, dose, status, intoBrewer }: { weight: number; dose: number; status: DoseStatus; intoBrewer: boolean }) {
  const color = status === 'onTarget' ? 'var(--good)' : status === 'over' ? 'var(--warn)' : 'var(--accent)'
  // Not while the first beans fall in.
  const rescale = weight >= dose * 0.8 && Math.abs(weight - dose) >= RESCALE_THRESHOLD ? ` ${tr('Ready scales the recipe to {dose}.', { dose: grams1(weight) })}` : ''
  const hint = status === 'empty' ? (intoBrewer ? tr('The scale is at zero with the brewer on it.') : tr('Cup on the scale, tare, then add the beans.'))
    : status === 'under' ? tr('{n} g to go.', { n: num1(dose - weight) }) + rescale
      : status === 'onTarget' ? tr('On target. Tap Ready.')
        : tr('{n} g more than planned.', { n: num1(weight - dose) }) + rescale
  return (
    <>
      <div className="dose-readout tnum"><b style={{ color: status === 'onTarget' || status === 'over' ? color : undefined }}>{num1(weight)}</b><span className="muted">/ {grams1(dose)}</span></div>
      <div className="progress" aria-label={tr('Bean dose')}>
        <div className="fill" style={{ width: `${doseProgress(weight, dose) * 100}%`, background: color }} />
      </div>
      <div className="small muted tnum" style={{ marginTop: 6 }}>{hint}</div>
    </>
  )
}

/** The recipe's steps before the brew, one below the other; the rows share the height that is left on the screen. */
function RecipePlan({ steps, dose, recipeDose }: { steps: RecipeStep[]; dose: number; recipeDose: number }) {
  return (
    <>
    {isAdjusted(dose, recipeDose) && (
      <div className="small muted">{tr('Amounts adjusted to your {dose}. The small text under a step was written for {recipeDose}.', { dose: grams1(dose), recipeDose: grams1(recipeDose) })}</div>
    )}
    <div className="plan">
      {steps.map((step, index) => {
        const Icon = STEP_ICONS[step.kind]
        return (
          <div key={index} className="plan-row">
            <span className="plan-icon"><Icon size={18} /></span>
            <div className="grow">
              <div style={{ fontWeight: 600 }}>{stepHeadline(step)}</div>
              {step.note && <div className="small muted"><i>{shownNote(step)}</i></div>}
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

/** What an espresso needs besides the numbers on the card above. */
function ShotPreparation() {
  return (
    <Card>
      {[tr('Distribute (WDT) and tamp level'), tr('Flush the group head, lock in the portafilter')].map((text, i) => (
        <div className="row" key={i}>
          <span style={{ width: 22, height: 22, borderRadius: 11, background: 'var(--fill)', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', fontSize: 11, fontWeight: 700 }}>{i + 1}</span>
          <span>{text}</span>
        </div>
      ))}
    </Card>
  )
}
