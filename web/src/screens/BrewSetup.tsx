import {
  ArrowLeftRight, Bluetooth, ChevronRight, Circle, CircleCheck, Coffee, Droplet, FileText, Gauge, Leaf, Minus, MoonStar, Plus, PlusCircle, Scale, Settings, Shuffle, SlidersHorizontal, Sparkles, Sun, Sunrise, Sunset, Thermometer, Timer, Wrench, X,
} from 'lucide-react'
import { useEffect, useState } from 'react'
import { cue, espressoSetup, live, machine, navigate, pressure, repository, scale, settings, setup, voice } from '../app'
import { analyzeBrew, lastToImprove, recommendGrind, type GrindRecommendation } from '../analysis/recommender'
import { BrewSession } from '../brewing/brewSession'
import { ShotMonitor } from '../brewing/shotMonitor'
import { useStore } from '../data/store'
import { grams, grams1, roundHalfAway } from '../domain/format'
import { num1, tr } from '../domain/lang'
import { GrindConverter } from '../domain/grindConverter'
import {
  type Equipment, type GrinderSpec, beanAgeText, beanDisplayName, equipmentSubtitle, formatGrind, grindSuffix, ROAST_NAMES, machineReadsPressure, shownRange, type WeightSample } from '../domain/models'
import { METHOD_NAMES, ratioText, shownTasteNotes, shownText } from '../domain/recipe'
import { CONNECTION_LABELS, bluetoothSupported, insecureAddress } from '../scale/scaleManager'
import { CapsuleSwitch, Card, IconCircle, NumberInput, SectionHeader, SelectRow, Sheet, Stat, Stepper, TasteBars, Toggle, TopBar } from '../ui/components'
import { BrewerArt, IconTile, METHOD_TINT, BeanBagArt, RemainingBar } from '../ui/art'
import { BeanPicker, beanWash } from '../ui/beanPicker'
import { SeasonFalling, SeasonTitle, SnowOnTop, useSeason, useToday } from '../ui/season'
import { dailyBeans, pickMoment } from '../analysis/dailyBean'
import { seasonWish } from '../domain/season'
import { MachineCard, MachineProfilesSheet } from './Machine'
import { grindUnitWord } from './Tools'

export function BrewSetupScreen() {
  const data = useStore(repository.data)
  const appSettings = useStore(settings)
  const isEspressoMode = appSettings.brewMode === 'espresso'
  const curSetup = isEspressoMode ? espressoSetup : setup
  const s = useStore(curSetup.state)
  const scaleState = useStore(scale.state)
  const machineState = useStore(machine.state)
  const [showScale, setShowScale] = useState(false)
  const [showProfiles, setShowProfiles] = useState(false)

  const ready = scaleState.isDemo || scaleState.connection === 'connected'

  const beans = data.beans.filter((b) => !b.isArchived).sort((a, b) => b.createdAt - a.createdAt)
  const byType = (type: Equipment['type']) => data.equipment.filter((e) => e.type === type).sort((a, b) => a.name.localeCompare(b.name))

  const brewers = byType('brewer').filter((e) => (e.method === 'espresso') === isEspressoMode)
  const grinders = byType('grinder')
  const filters = byType('filter')
  const waters = byType('water')

  const grinder = grinders.find((g) => g.id === s.grinderId) ?? null
  const bean = beans.find((b) => b.id === s.beanId) ?? null
  const filter = filters.find((f) => f.id === s.filterId) ?? null
  const recommendation = recommendGrind(s.beanId, grinder, s.recipe.id, data.brews)
  const recipe = curSetup.scaledRecipe

  const grinderSpec = grinder?.grinder ? GrindConverter.calibrated(grinder.grinder, grinder.name) : null
  const grindHint = grinderSpec ? GrindConverter.hint(s.recipe.grind, grinderSpec) : null
  const recipeGrindHint = grindHint ? tr('Recipe {grind} on your grinder', { grind: grindHint }) : null

  const ids = (items: Equipment[]) => items.map((e) => e.id).join(',')
  useEffect(() => curSetup.reconcileGear('brewer', brewers.map((e) => e.id)), [ids(brewers)]) // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => curSetup.reconcileGear('grinder', grinders.map((e) => e.id), grinders, data.brews), [ids(grinders)]) // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => curSetup.reconcileGear('filter', filters.map((e) => e.id)), [ids(filters)]) // eslint-disable-line react-hooks/exhaustive-deps

  // Apply history-based grind recommendation
  const recommendationKey = `${s.beanId}|${s.grinderId}|${s.recipe.id}`
  useEffect(() => {
    if (curSetup.lastRecommendationContext !== recommendationKey || curSetup.value.grindValue == null) {
      curSetup.lastRecommendationContext = recommendationKey
      if (!curSetup.isGrindPinned && recommendation) curSetup.patch({ grindValue: recommendation.value })
    }
  }, [recommendationKey, recommendation?.value]) // eslint-disable-line react-hooks/exhaustive-deps

  const startBrew = () => {
    const config = {
      recipe,
      recipeDose: s.recipe.dose,
      dose: s.dose,
      waterTemp: s.waterTemp,
      beanId: bean?.id ?? null,
      brewer: brewers.find((b) => b.id === s.brewerId) ?? null,
      grinder,
      filter: isEspressoMode ? null : filter,
      grindValue: grinder ? s.grindValue : null,
      grindText: s.grindText,
      water: waters.find((w) => w.id === s.waterId) ?? null,
      profileId: isEspressoMode && machineState.status.profile ? machineState.status.profile : null,
      profileName: isEspressoMode && machineState.status.profile ? machineState.status.profile : null,
    }
    live.brew = {
      config,
      session: new BrewSession(
        config.recipe,
        scale,
        () => settings.get(),
        cue,
        undefined,
        machine,
        pressure,
        (phrase) => voice.speak(phrase),
      ),
    }
    navigate('/live')
  }

  const machineTemp = machineState.connection === 'connected' && machineState.status.targetTemperature != null && machineState.status.targetTemperature >= 70
    ? machineState.status.targetTemperature
    : null
  const targetPressure = ShotMonitor.targetPressure(recipe.pressure, machineState.connection === 'connected' ? machineState.status.targetPressure : null)

  return (
    <div className="screen with-tabs">
      <SeasonFalling />
      <TopBar
        title={
          <CapsuleSwitch
            options={[
              { id: 'filter', title: tr('Filter'), icon: Droplet },
              { id: 'espresso', title: tr('Espresso'), icon: Coffee },
            ]}
            selected={appSettings.brewMode}
            onSelect={(id) => {
              settings.change((s) => ({ ...s, brewMode: id as 'filter' | 'espresso' }))
            }}
          />
        }
        actions={<>
          <button className="icon-btn" aria-label={tr('Quick weigh')} onClick={() => navigate('/weigh')}><Scale size={22} /></button>
          <button className="icon-btn" aria-label={tr('Settings')} onClick={() => navigate('/settings')}><Settings size={22} /></button>
        </>}
      />
      <div className="content">
        <Greeting cups={data.brews.filter((b) => new Date(b.date).toDateString() === new Date().toDateString()).length} />
        {appSettings.dailyBean && (
          <DailyBeanCard key={appSettings.brewMode} selected={s.beanId} espresso={isEspressoMode} onPick={(beanId) => curSetup.patch({ beanId })} />
        )}
        {data.equipment.length === 0 && !appSettings.setupBannerDismissed && (
          <Card>
            <div className="row top">
              <Sparkles className="accent" size={26} />
              <div className="grow">
                <div className="title">{tr('Set up your gear')}</div>
                <div className="small muted">{tr('Add your brewer, filter and grinder in about a minute so tips can be precise.')}</div>
                <button className="btn tinted" style={{ marginTop: 8 }} onClick={() => navigate('/onboarding')}>{tr('Start setup')}</button>
              </div>
              <button className="icon-btn" aria-label={tr('Dismiss')} onClick={() => settings.change((x) => ({ ...x, setupBannerDismissed: true }))}><X size={18} /></button>
            </div>
          </Card>
        )}

        {isEspressoMode ? (
          <DeviceStrip onOpenScale={() => setShowScale(true)} onOpenSettings={() => navigate('/settings')} />
        ) : (
          <ScaleCard onClick={() => setShowScale(true)} />
        )}

        <Card onClick={() => navigate('/recipe-picker')} className="recipe-hero" style={{ ['--tint' as string]: METHOD_TINT[s.recipe.method] }}>
          <div className="row" style={{ gap: 14 }}>
            <BrewerArt key={s.recipe.method} method={s.recipe.method} level={0.7} size={84} />
            <div className="grow">
              <span className="badge tinted">{METHOD_NAMES[s.recipe.method]}</span>
              <div className="headline" style={{ marginTop: 5 }}>{s.recipe.name}</div>
              <div className="muted small">{s.recipe.author}</div>
            </div>
          </div>
          <div className="muted small">{shownTasteNotes(s.recipe)}</div>
          <TasteBars profile={s.recipe.taste} />
          <span className="link">{tr('Change recipe')} <ChevronRight size={16} /></span>
        </Card>

        {isEspressoMode ? (
          <Card>
            <div className="stats">
              <Stat value={grams1(s.dose)} label={tr('Dose')} />
              <Stat value={grams(recipe.water)} label={tr('Yield|short')} />
              <Stat value={ratioText(recipe)} label={tr('Ratio')} />
              <Stat value={`${Math.round(machineTemp ?? s.waterTemp)}°`} label={tr('Temp')} icon={Thermometer} />
            </div>
            <div className="divider" />
            <Stepper
              label={tr('Coffee dose')}
              value={grams1(s.dose)}
              icon={Scale}
              onMinus={() => curSetup.patch({ dose: Math.max(5, s.dose - 0.5) })}
              onPlus={() => curSetup.patch({ dose: Math.min(30, s.dose + 0.5) })}
            />
            {machineState.connection === 'connected' ? (
              <div style={{ display: 'flex', flexDirection: 'column', gap: 6, margin: '6px 0' }}>
                <div className="row">
                  <span className="muted row" style={{ gap: 6 }}><Thermometer size={16} />{tr('Temperature')}</span>
                  <span className="grow" />
                  <span style={{ fontWeight: 600 }}>{machineTemp != null ? `${Math.round(machineTemp)} °C` : '–'}</span>
                </div>
                <div className="row">
                  <span className="muted row" style={{ gap: 6 }}><Gauge size={16} />{tr('Pressure')}</span>
                  <span className="grow" />
                  <span style={{ fontWeight: 600 }}>{targetPressure != null ? `${num1(targetPressure)} bar` : '–'}</span>
                </div>
                <div className="row" onClick={() => setShowProfiles(true)} style={{ cursor: 'pointer' }}>
                  <span className="muted row" style={{ gap: 6 }}><SlidersHorizontal size={16} />{tr('Profile')}</span>
                  <span className="grow" />
                  <span className="row" style={{ fontWeight: 600, gap: 4 }}>
                    {machineState.status.profile ?? '–'}
                    <ChevronRight size={16} className="muted" />
                  </span>
                </div>
                <div className="tiny muted" style={{ textAlign: 'right' }}>{tr('from {machine}', { machine: machine.displayName })}</div>
              </div>
            ) : (
              <Stepper
                label={tr('Brew temperature')}
                value={`${Math.round(s.waterTemp)} °C`}
                icon={Thermometer}
                onMinus={() => curSetup.patch({ waterTemp: Math.max(70, s.waterTemp - 1) })}
                onPlus={() => curSetup.patch({ waterTemp: Math.min(100, s.waterTemp + 1) })}
              />
            )}
            <div className="row small muted"><SlidersHorizontal size={16} /><span>{tr('Grind')}</span><span className="grow" style={{ textAlign: 'right' }}>{shownText(s.recipe.grind)}</span></div>
          </Card>
        ) : (
          <Card>
            <div className="stats">
              <Stat value={grams1(s.dose)} label={tr('Coffee')} />
              <Stat value={grams(recipe.water)} label={tr('Water')} />
              <Stat value={ratioText(recipe)} label={tr('Ratio')} />
              <Stat value={`${Math.round(s.waterTemp)}°`} label={tr('Temp')} icon={Thermometer} />
            </div>
            <div className="divider" />
            <Stepper label={tr('Coffee dose')} value={grams1(s.dose)} icon={Scale}
              onMinus={() => curSetup.patch({ dose: Math.max(5, s.dose - 0.5) })} onPlus={() => curSetup.patch({ dose: Math.min(60, s.dose + 0.5) })} />
            <Stepper label={tr('Water temperature')} value={`${Math.round(s.waterTemp)} °C`} icon={Thermometer}
              onMinus={() => curSetup.patch({ waterTemp: Math.max(70, s.waterTemp - 1) })} onPlus={() => curSetup.patch({ waterTemp: Math.min(100, s.waterTemp + 1) })} />
            <div className="row small muted"><SlidersHorizontal size={16} /><span>{tr('Grind')}</span><span className="grow" style={{ textAlign: 'right' }}>{shownText(s.recipe.grind)}</span></div>
          </Card>
        )}

        {isEspressoMode && <MachineCard recipe={recipe} dose={s.dose} temperature={s.waterTemp} />}

        <SectionHeader title={tr('Coffee')} icon={Leaf} tint="var(--leaf)" />
        <Card>
          <div className="row">
            <div className="grow">
              <BeanPicker beans={beans} value={s.beanId} onChange={(id) => curSetup.patch({ beanId: id })} suggestFor={isEspressoMode ? 'espresso' : 'filter'} />
            </div>
            <button className="icon-btn accent" aria-label={tr('Add beans')} onClick={() => navigate('/bean/new')}><PlusCircle size={24} /></button>
          </div>
          {bean && (
            <div className="row bean-facts bean-wash" style={{ ...beanWash(bean), gap: 14 }}>
              <span className="bean-thumb"><BeanBagArt bean={bean} height={64} /></span>
              <div className="grow">
                <div className="small muted" style={{ marginBottom: 7 }}>{[ROAST_NAMES[bean.roastLevel], beanAgeText(bean), tr('{weight} left', { weight: grams(bean.remaining) })].filter(Boolean).join(' · ')}</div>
                <RemainingBar bean={bean} />
              </div>
            </div>
          )}
          {bean && <LastTip beanId={bean.id} recipeId={s.recipe.id} temp={s.waterTemp} onTemp={(waterTemp) => curSetup.patch({ waterTemp })} />}
          {!bean && <div className="small muted">{tr('Optional. You can also add the beans after brewing.')}</div>}
        </Card>

        <SectionHeader title={tr('Gear & grind')} icon={SlidersHorizontal} tint="var(--slate)" />
        <Card>
          <GearRow label={isEspressoMode ? tr('Machine') : tr('Brewer')} addLabel={isEspressoMode ? tr('Add machine') : tr('Add brewer')} icon={Coffee} items={brewers} value={s.brewerId} onChange={(id) => curSetup.patch({ brewerId: id })} />
          <div className="divider" />
          {!isEspressoMode && <>
            <GearRow label={tr('Filter')} addLabel={tr('Add filter')} icon={FileText} items={filters} value={s.filterId} onChange={(id) => curSetup.patch({ filterId: id })} />
            {filter && equipmentSubtitle(filter) && <div className="small muted" style={{ textAlign: 'right' }}>{equipmentSubtitle(filter)}</div>}
            <div className="divider" />
          </>}
          <GearRow label={tr('Grinder')} addLabel={tr('Add grinder')} icon={Wrench} items={grinders} value={s.grinderId}
            onChange={(id) => curSetup.selectGrinder(id, grinders.find((g) => g.id === id) ?? null, data.brews)} />
          <GrindInput spec={grinder?.grinder ?? null} value={s.grindValue} onValue={(v) => curSetup.setGrind(v)}
            text={s.grindText} onText={(t) => curSetup.patch({ grindText: t })} recommendation={recommendation} />
          {recipeGrindHint && (
            <div className="small muted row" style={{ gap: 6, marginTop: 4 }}>
              <ArrowLeftRight size={14} className="accent" />
              <span>{recipeGrindHint}</span>
            </div>
          )}
          {waters.length > 0 && (
            <>
              <div className="divider" />
              <GearRow label={tr('Water')} addLabel={tr('Add water')} icon={Droplet} items={waters} value={s.waterId} onChange={(id) => curSetup.patch({ waterId: id })} />
            </>
          )}
        </Card>

        <SectionHeader title={tr('Before you brew')} icon={CircleCheck} tint="var(--good)" />
        <Card>
          <StepCheck label={tr('Weigh the beans')} detail={ready ? tr('On the scale, before the brewer goes on') : tr('With a scale connected')}
            checked={appSettings.weighBeansFirst} onChange={(v) => settings.change((x) => ({ ...x, weighBeansFirst: v }))} />
          {!isEspressoMode && (
            <StepCheck label={tr('Rinse the paper')} detail={tr('With hot water, then discard it')}
              checked={appSettings.rinsePaper} onChange={(v) => settings.change((x) => ({ ...x, rinsePaper: v }))} />
          )}
        </Card>
      </div>
      <div className="bottom-action">
        <button className="btn-primary" onClick={startBrew}>
          <SnowOnTop />
          {isEspressoMode ? <Coffee size={20} /> : ready ? <Scale size={20} /> : <Timer size={20} />}
          {isEspressoMode ? tr('Pull shot') : ready ? tr('Start brew') : tr('Start brew (timer only)')}
        </button>
      </div>
      {showScale && <ScaleSheet onClose={() => setShowScale(false)} />}
      {showProfiles && <MachineProfilesSheet onClose={() => setShowProfiles(false)} />}
    </div>
  )
}

/** The time of day and today's cups. */
function Greeting({ cups }: { cups: number }) {
  const hour = new Date().getHours()
  const season = useSeason()
  const picked = useStore(settings).seasonTheme !== 'auto'
  const today = useToday()
  const wish = season && seasonWish(season, picked ? null : today)
  const [title, Icon, tint] = hour >= 5 && hour < 11 ? [tr('Good morning'), Sunrise, 'var(--honey)'] as const
    : hour >= 11 && hour < 17 ? [tr('Good afternoon'), Sun, 'var(--honey)'] as const
      : hour >= 17 && hour < 22 ? [tr('Good evening'), Sunset, 'var(--rose)'] as const : [tr('Still up?'), MoonStar, 'var(--plum)'] as const
  return (
    <div className="row" style={{ padding: '2px 4px' }}>
      <div className="grow">
        <h2 className="big-title"><SeasonTitle>{wish ?? title}</SeasonTitle></h2>
        <div className="small muted">{cups === 0 ? tr('Ready for the first cup of the day?') : cups === 1 ? tr('One cup down today. Another?') : tr('{n} cups today. Going strong.', { n: cups })}</div>
      </div>
      <span className="float"><IconTile icon={Icon} tint={tint} size={48} /></span>
    </div>
  )
}

/** Suggests a bag for today and says why: ready to drink, a change, almost empty … Gone once taken or dismissed. */
function DailyBeanCard({ selected, espresso, onPick }: { selected: string | null; espresso: boolean; onPick: (beanId: string) => void }) {
  const data = useStore(repository.data)
  const done = useStore(settings).dailyBeanDone
  const [index, setIndex] = useState(0)
  const now = new Date()
  const moment = pickMoment(data.brews, now)
  const picks = dailyBeans(data.beans, data.brews, espresso, now).slice(0, 5)
  // The best one is chosen already: nothing to suggest.
  if (done === moment || !picks.length || (index === 0 && picks[0].bean.id === selected)) return null
  const { bean, reasons } = picks[index % picks.length]
  const finish = () => settings.change((x) => ({ ...x, dailyBeanDone: moment }))
  return (
    <div className="card bean-wash" style={beanWash(bean)}>
      <div className="daily-bean">
        <div className="art"><BeanBagArt bean={bean} height={56} /></div>
        <div className="grow">
          <div className="small muted">{tr('For today')}</div>
          <div className="title ellipsis">{beanDisplayName(bean)}</div>
          <div className="small muted">{reasons.join('. ')}.</div>
        </div>
        <button className="icon-btn" aria-label={tr('No suggestion now')} onClick={finish} style={{ alignSelf: 'flex-start' }}><X size={18} /></button>
      </div>
      <div className="row" style={{ marginTop: 10, gap: 8 }}>
        <button className="btn tinted grow" onClick={() => { onPick(bean.id); finish() }}><Leaf size={17} /> {tr('Use these beans')}</button>
        {picks.length > 1 && <button className="btn" onClick={() => setIndex(index + 1)}><Shuffle size={17} /> {tr('Another')}</button>}
      </div>
    </div>
  )
}

function DeviceStrip({ onOpenScale, onOpenSettings }: { onOpenScale: () => void; onOpenSettings: () => void }) {
  const scaleState = useStore(scale.state)
  const machineState = useStore(machine.state)
  const sensorState = useStore(pressure.state)
  const scaleReady = scaleState.isDemo || scaleState.connection === 'connected'
  const machineConnected = machineState.connection === 'connected'
  const readsPressure = machineReadsPressure(machineState.kind, machineState.status)

  const machineVal = machineConnected
    ? (machineState.status.temperature != null ? `${Math.round(machineState.status.temperature)} °C` : tr('Connected'))
    : machineState.kind === 'none' ? tr('Set up|machine') : machineState.connection === 'connecting' ? tr('Connecting') : tr('Offline')

  const pressureVal = readsPressure
    ? (machineConnected && machineState.status.pressure != null ? `${num1(machineState.status.pressure)} bar` : '–')
    : pressure.isReady ? `${num1(sensorState.pressure)} bar` : (sensorState.enabled ? CONNECTION_LABELS[sensorState.connection] : tr('Off'))

  return (
    <div className="device-strip">
      <button className="device-tile" onClick={onOpenScale}>
        <div className="row" style={{ gap: 4 }}>
          <Scale size={14} className={scaleReady ? 'accent' : 'muted'} />
          <span style={{ width: 6, height: 6, borderRadius: 3, background: scaleReady ? 'var(--good)' : 'var(--muted)' }} />
        </div>
        <div className="tiny muted">{tr('Scale')}</div>
        <div style={{ fontWeight: 600, fontSize: 13 }}>{scaleReady ? grams1(scaleState.weight) : tr('Connect')}</div>
      </button>

      <button className="device-tile" onClick={onOpenSettings}>
        <div className="row" style={{ gap: 4 }}>
          <Coffee size={14} className={machineConnected ? 'accent' : 'muted'} />
          <span style={{ width: 6, height: 6, borderRadius: 3, background: machineConnected ? 'var(--good)' : 'var(--muted)' }} />
        </div>
        <div className="tiny muted">{machineState.kind === 'none' ? tr('Machine') : machine.displayName}</div>
        <div style={{ fontWeight: 600, fontSize: 13 }}>{machineVal}</div>
      </button>

      <button className="device-tile" onClick={onOpenSettings}>
        <div className="row" style={{ gap: 4 }}>
          <Gauge size={14} className={readsPressure && machineConnected ? 'accent' : pressure.isReady ? 'accent' : 'muted'} />
          <span style={{ width: 6, height: 6, borderRadius: 3, background: (readsPressure ? machineConnected : pressure.isReady) ? 'var(--good)' : 'var(--muted)' }} />
        </div>
        <div className="tiny muted">{tr('Pressure')}</div>
        <div style={{ fontWeight: 600, fontSize: 13 }}>{pressureVal}</div>
      </button>
    </div>
  )
}

function GearRow({ label, addLabel, icon, items, value, onChange }: { label: string; addLabel: string; icon: typeof Coffee; items: Equipment[]; value: string | null; onChange: (id: string | null) => void }) {
  if (!items.length) {
    const Icon = icon
    return (
      <div className="row">
        <span className="muted row"><Icon size={18} />{label}</span>
        <span className="grow" />
        <button className="link" onClick={() => navigate('/presets')}>{addLabel}</button>
      </div>
    )
  }
  return <SelectRow label={label} icon={icon} options={items.map((e) => ({ id: e.id, name: e.name }))} value={value} onChange={onChange} />
}

export function GrindInput({ spec, value, onValue, text, onText, recommendation }:
  { spec: GrinderSpec | null; value: number | null; onValue: (v: number | null) => void; text: string; onText: (t: string) => void; recommendation: GrindRecommendation | null }) {
  if (!spec) {
    return (
      <>
        <input className="input" aria-label={tr('Grind setting')} placeholder={tr('Grind setting (e.g. medium-fine)')} value={text} onChange={(e) => onText(e.target.value.slice(0, 80))} />
        <div className="small muted">{tr('Add your grinder in Gear to track exact settings and get click-by-click suggestions.')}</div>
      </>
    )
  }
  const step = (coarser: boolean) => {
    const base = value ?? recommendation?.value ?? 0
    const delta = coarser === spec.finerIsLower ? spec.step : -spec.step
    onValue(Math.max(0, roundHalfAway((base + delta) / spec.step) * spec.step))
  }
  return (
    <>
      <div className="grind">
        <button className="step-btn" onClick={() => step(false)}><span className="circle"><Minus size={22} /></span>{tr('Finer')}</button>
        <div className="center">
          <NumberInput label={tr('Grind setting')} value={value} onChange={onValue} max={10_000} decimals={spec.step < 1 ? 2 : 0} className="" placeholder="–" />
          <span className="small muted">{grindSuffix(spec.unit) || grindUnitWord(spec.unit)}</span>
        </div>
        <button className="step-btn" onClick={() => step(true)}><span className="circle"><Plus size={22} /></span>{tr('Coarser')}</button>
      </div>
      {recommendation && recommendation.value !== value && (
        <button className="recommend" onClick={() => onValue(recommendation.value)}>
          <Sparkles size={18} className="accent" />
          <span><strong>{tr('Use {grind}', { grind: formatGrind(spec, recommendation.value) })}</strong><br /><span className="small muted">{recommendation.reason}</span></span>
        </button>
      )}
      {recommendation && recommendation.value === value && <div className="small muted">✓ {recommendation.reason}</div>}
      {spec.rangeNote && <div className="tiny muted" style={{ textAlign: 'center' }}>{tr('Typical pour-over range: {range}', { range: shownRange(spec) })}</div>}
    </>
  )
}

/** What the review of the last cup asked for, when it wasn't the grind (that one is filled in already). */
function LastTip({ beanId, recipeId, temp, onTemp }: { beanId: string; recipeId: string; temp: number; onTemp: (temp: number) => void }) {
  const data = useStore(repository.data)
  const [samples, setSamples] = useState<WeightSample[]>([])
  const brew = lastToImprove(beanId, recipeId, data.brews)
  useEffect(() => {
    if (brew) void repository.samples(brew.id).then(setSamples)
  }, [brew?.id]) // eslint-disable-line react-hooks/exhaustive-deps
  const tip = brew ? analyzeBrew(brew, data.brews, data.beans.find((b) => b.id === beanId) ?? null, samples)?.suggestions[0] : null
  if (!tip || tip.grindTarget != null) return null
  const text = <><Sparkles size={18} className="accent" style={{ flexShrink: 0 }} /><span><strong>{tip.title}</strong><br /><span className="small muted">{tr('From your last cup of this bean')}</span></span></>
  return tip.waterTemp != null && tip.waterTemp !== temp
    ? <button className="recommend" style={{ marginTop: 10 }} onClick={() => onTemp(tip.waterTemp!)}>{text}</button>
    : <div className="recommend" style={{ marginTop: 10 }}>{text}</div>
}

export function ScaleCard({ onClick }: { onClick: () => void }) {
  const st = useStore(scale.state)
  const ready = st.isDemo || st.connection === 'connected'
  const color = ready ? 'var(--good)' : st.connection === 'connecting' ? 'var(--warn)' : 'var(--muted)'
  const subtitle = st.isDemo ? tr('Simulated pours. Turn off in Settings.')
    : st.connection === 'connected' ? (st.battery != null ? tr('Connected · {n}% battery', { n: st.battery }) : tr('Connected'))
      : st.connection === 'unsupported'
        ? (insecureAddress() ? tr('Bluetooth needs an https:// address (or localhost)') : tr('Bluetooth not available here (iPhone: use the Bluefy browser)'))
        : st.connection === 'idle' ? tr('Tap to connect your scale, or brew with the timer only') : CONNECTION_LABELS[st.connection]
  return (
    <Card onClick={onClick}>
      <div className="row">
        <IconCircle icon={Scale} color={color} size={42} />
        <div className="grow">
          <div className="title">{ready ? (st.isDemo ? tr('Demo scale') : st.name ?? tr('Connected scale')) : tr('No scale connected')}</div>
          <div className="small muted">{subtitle}</div>
        </div>
        {ready ? <span className="title tnum" style={{ fontSize: 20 }}>{grams1(st.weight)}</span> : <span className="link">{tr('Connect')}</span>}
      </div>
    </Card>
  )
}

/** `**words**` in a text become bold, so every language can put them where they belong. */
const bold = (text: string) => text.split('**').map((part, i) => (i % 2 ? <strong key={i}>{part}</strong> : part))

export function ScaleSheet({ onClose }: { onClose: () => void }) {
  const st = useStore(scale.state)
  return (
    <Sheet onClose={onClose}>
      <div className="title" style={{ fontSize: 20 }}>{tr('Scale')}</div>
      <div className="row"><Bluetooth size={18} className="accent" /><span className="grow">{st.isDemo ? tr('Demo scale active') : CONNECTION_LABELS[st.connection]}</span></div>
      {st.connection === 'connected' && !st.isDemo && (
        <>
          <div className="row"><span className="grow muted">{tr('Scale')}</span>{st.name}</div>
          {st.battery != null && <div className="row"><span className="grow muted">{tr('Battery')}</span>{st.battery}%</div>}
          <div className="row"><span className="grow muted">{tr('Weight')}</span><span className="tnum">{grams1(st.weight)}</span></div>
          {st.rejectedPackets > 0 && <div className="row"><span className="grow muted">{tr('Ignored invalid packets')}</span>{st.rejectedPackets}</div>}
          <div className="row">
            <button className="btn tinted" style={{ minHeight: 48, padding: '0 22px' }} onClick={() => scale.tare()}>{tr('Tare')}</button>
            <button className="btn danger" onClick={() => void scale.disconnect()}>{tr('Disconnect')}</button>
          </div>
        </>
      )}
      {!st.isDemo && st.connection !== 'connected' && (
        bluetoothSupported() ? (
          <>
            <button className="btn-primary" onClick={() => void scale.connect()} disabled={st.connection === 'connecting'}>
              <Bluetooth size={20} />{st.connection === 'connecting' ? tr('Connecting…') : tr('Search for scale')}
            </button>
            {st.error && <div className="small" style={{ color: 'var(--danger)' }}>{st.error}</div>}
            <div className="small muted">{tr("Turn on your Bluetooth scale (BOOKOO Themis Mini, Timemore Dot), tap Search and pick it in the browser's list.")}</div>
          </>
        ) : insecureAddress() ? (
          <div className="notice">
            {bold(tr('Bluetooth only works on secure addresses: **https://…** or **http://localhost**. This page was opened over plain http (e.g. from another device in your Wi-Fi). Use the https version, or open BrewCurve via localhost on the computer that runs it. Until then you can brew with the timer or the demo scale.'))}
          </div>
        ) : (
          <div className="notice">
            {bold(tr("This browser can't use Bluetooth. On iPhone, open BrewCurve in the free **Bluefy** browser from the App Store. On Android and computers, use Chrome or Edge. Until then you can brew with the timer or the demo scale."))}
          </div>
        )
      )}
      <div className="divider" />
      <Toggle label={tr('Demo scale')} detail={tr('Simulates pours that follow the recipe, to try BrewCurve without a scale.')} checked={st.isDemo} onChange={(v) => scale.setDemo(v)} />
    </Sheet>
  )
}

function StepCheck({ label, detail, checked, onChange }: { label: string; detail: string; checked: boolean; onChange: (checked: boolean) => void }) {
  return (
    <button className="row" role="checkbox" aria-checked={checked} onClick={() => onChange(!checked)}
      style={{ width: '100%', background: 'none', border: 'none', padding: '6px 0', textAlign: 'left', color: 'inherit', cursor: 'pointer' }}>
      {checked ? <CircleCheck size={22} className="accent" /> : <Circle size={22} color="var(--muted)" />}
      <span>
        <div style={{ fontWeight: 600 }}>{label}</div>
        <div className="small muted">{detail}</div>
      </span>
    </button>
  )
}
