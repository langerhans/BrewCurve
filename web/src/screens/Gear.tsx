import { CalendarDays,
  ArrowLeftRight, CircleCheck, CirclePlus, Coffee, Download, Droplet, Droplets, FileText, Flame, LayoutGrid, Scale, Search, Settings, SlidersHorizontal, Sparkles, Trash2,
  type LucideIcon,
} from 'lucide-react'
import { useState } from 'react'
import { cue, goBack, navigate, recipeFeed, repository, scale, settings, showsRefractometer } from '../app'
import { useStore } from '../data/store'
import { formatDate } from '../domain/format'
import { LANGUAGE_NAMES, num1, tr, type Language } from '../domain/lang'
import { ALL_PRESETS, makeEquipment } from '../domain/library'
import {
  EQUIPMENT_NAMES, EQUIPMENT_TYPES, FILTER_FLOWS, FLOW_NAMES, GRIND_UNITS, GRIND_UNIT_NAMES, ROAST_LEVELS, ROAST_NAMES,
  type Equipment, type EquipmentType, defaultGrinderSpec, equipmentSubtitle, formatGrindDelta, shownNotes, shownRange,
  SOUND_THEMES, SOUND_THEME_NAMES,
} from '../domain/models'
import { BREW_METHODS, METHOD_NAMES } from '../domain/recipe'
import { LIMITS, clamped, sanitized } from '../domain/validation'
import { newId } from '../domain/format'
import { CONNECTION_LABELS } from '../scale/scaleManager'
import { SelectRow, Card, Chip, Field, NumberInput, SectionHeader, Stepper, TextInput, Toggle, TopBar } from '../ui/components'
import { SeasonTitle } from '../ui/season'
import { SEASONS, SEASON_LOOK, type Season } from '../domain/season'
import { ImportButton, backupFileName, shareOrDownload } from '../ui/files'
import { ScaleSheet } from './BrewSetup'
import { EspressoSettings } from './Machine'

export const EQUIPMENT_ICONS: Record<EquipmentType, LucideIcon> = {
  brewer: Coffee, grinder: SlidersHorizontal, kettle: Flame, filter: FileText, scale: Scale, water: Droplet,
}

export function GearScreen() {
  const data = useStore(repository.data)

  const filterBrewers = data.equipment.filter((e) => e.type === 'brewer' && e.method !== 'espresso').sort((a, b) => a.name.localeCompare(b.name))
  const espressoMachines = data.equipment.filter((e) => e.type === 'brewer' && e.method === 'espresso').sort((a, b) => a.name.localeCompare(b.name))
  const grinders = data.equipment.filter((e) => e.type === 'grinder').sort((a, b) => a.name.localeCompare(b.name))
  const filters = data.equipment.filter((e) => e.type === 'filter').sort((a, b) => a.name.localeCompare(b.name))
  const waters = data.equipment.filter((e) => e.type === 'water').sort((a, b) => a.name.localeCompare(b.name))
  const others = data.equipment.filter((e) => e.type !== 'brewer' && e.type !== 'grinder' && e.type !== 'filter' && e.type !== 'water').sort((a, b) => a.name.localeCompare(b.name))

  const renderSection = (title: string, items: Equipment[], Icon: LucideIcon) => {
    if (!items.length) return null
    return (
      <div key={title} style={{ display: 'contents' }}>
        <SectionHeader title={title} />
        {items.map((item) => (
          <Card key={item.id} onClick={() => navigate(`/equipment/${item.id}`)}>
            <div className="row">
              <Icon size={20} className="accent" />
              <div className="grow">
                <div style={{ fontWeight: 500 }}>{item.name}</div>
                {equipmentSubtitle(item) && <div className="small muted">{equipmentSubtitle(item)}</div>}
              </div>
            </div>
          </Card>
        ))}
      </div>
    )
  }

  return (
    <div className="screen with-tabs">
      <TopBar title={<h1><SeasonTitle>{tr('Gear')}</SeasonTitle></h1>} />
      <div className="content">
        <Card>
          <button className="row" onClick={() => navigate('/onboarding')}><Sparkles size={20} className="accent" /><span style={{ fontWeight: 500 }}>{tr('Setup assistant')}</span></button>
          <div className="divider" />
          <button className="row" onClick={() => navigate('/settings')}><Settings size={20} className="accent" /><span style={{ fontWeight: 500 }}>{tr('Settings & backup')}</span></button>
        </Card>

        {renderSection(tr('Brewers'), filterBrewers, Coffee)}
        {renderSection(tr('Espresso machines'), espressoMachines, Coffee)}
        {renderSection(tr('Grinders'), grinders, SlidersHorizontal)}
        {renderSection(tr('Filters'), filters, FileText)}
        {renderSection(tr('Water profiles'), waters, Droplet)}
        {others.length > 0 && renderSection(tr('Other gear'), others, Scale)}

        <SectionHeader title={tr('Tools')} />
        <Card>
          {showsRefractometer() && <><button className="row" onClick={() => navigate('/tools/extraction')}>
            <Droplet size={20} className="accent" />
            <div className="grow" style={{ textAlign: 'left' }}>
              <div style={{ fontWeight: 500 }}>{tr('Extraction calculator')}</div>
              <div className="small muted">{tr('TDS & extraction yield on the SCA control chart')}</div>
            </div>
          </button>
          <div className="divider" /></>}
          <button className="row" onClick={() => navigate('/tools/water')}>
            <Droplets size={20} className="accent" />
            <div className="grow" style={{ textAlign: 'left' }}>
              <div style={{ fontWeight: 500 }}>{tr('Water recipes')}</div>
              <div className="small muted">{tr('GH & KH remineralization with dry salts or concentrates')}</div>
            </div>
          </button>
          <div className="divider" />
          <button className="row" onClick={() => navigate('/tools/grind')}>
            <ArrowLeftRight size={20} className="accent" />
            <div className="grow" style={{ textAlign: 'left' }}>
              <div style={{ fontWeight: 500 }}>{tr('Grind converter')}</div>
              <div className="small muted">{tr('Translate grind clicks and numbers across grinders')}</div>
            </div>
          </button>
        </Card>

        <Card>
          <button className="row" onClick={() => navigate('/presets')}><LayoutGrid size={20} className="accent" /><span style={{ fontWeight: 500 }}>{tr('Add from presets')}</span></button>
          <div className="divider" />
          <button className="row" onClick={() => navigate('/equipment/new')}><CirclePlus size={20} className="accent" /><span style={{ fontWeight: 500 }}>{tr('Add custom gear')}</span></button>
        </Card>
        <div className="small muted">{tr("Your grinder's scale (clicks, numbers, dial) lets BrewCurve suggest exact grind changes. Filter flow speed and roast suitability are used in the analysis.")}</div>
      </div>
    </div>
  )
}

export function PresetPicker() {
  const data = useStore(repository.data)
  const [search, setSearch] = useState('')
  const order: EquipmentType[] = ['brewer', 'filter', 'grinder', 'kettle', 'scale', 'water']
  return (
    <div className="screen">
      <TopBar title={tr('Add gear')} onBack={() => goBack('/gear')} actions={<button className="link" style={{ padding: 8 }} onClick={() => goBack('/gear')}>{tr('Done')}</button>} />
      <div className="content">
        <div className="card search-bar">
          <Search size={18} className="muted" />
          <input className="input" style={{ border: 'none', background: 'transparent' }} aria-label={tr('Search')} placeholder={tr('Search')} value={search} onChange={(e) => setSearch(e.target.value.slice(0, 60))} />
        </div>
        {order.map((type) => {
          const presets = ALL_PRESETS.filter((p) => p.type === type && p.name.toLowerCase().includes(search.trim().toLowerCase()))
          if (!presets.length) return null
          return (
            <div key={type} style={{ display: 'contents' }}>
              <SectionHeader title={EQUIPMENT_NAMES[type]} />
              {presets.map((preset) => {
                const added = data.equipment.some((e) => e.name === preset.name)
                const steps = preset.grinder && tr('Steps of {step}', { step: formatGrindDelta(preset.grinder, preset.grinder.adjustStep) })
                const detail = preset.notes ? shownNotes(preset) : [steps, preset.grinder && shownRange(preset.grinder)].filter(Boolean).join(' · ')
                return (
                  <Card key={preset.name} onClick={() => { if (!added) repository.upsertEquipment(makeEquipment(preset)) }}>
                    <div className="row">
                      <div className="grow"><div style={{ fontWeight: 500 }}>{preset.name}</div>{detail && <div className="small muted">{detail}</div>}</div>
                      {added ? <CircleCheck size={22} color="var(--good)" aria-label={tr('Added')} /> : <CirclePlus size={22} className="accent" aria-label={tr('Add')} />}
                    </div>
                  </Card>
                )
              })}
            </div>
          )
        })}
      </div>
    </div>
  )
}

/** Create or edit gear, including grinder scales and filter properties. */
export function EquipmentEditor({ itemId }: { itemId: string }) {
  const data = useStore(repository.data)
  const existing = data.equipment.find((e) => e.id === itemId)
  const [opened] = useState(existing)
  const [draft, setDraft] = useState<Equipment>(() => opened ?? {
    id: newId(), name: '', type: 'grinder', notes: '', method: 'v60', filterFlow: 'medium', idealRoast: null, grinder: defaultGrinderSpec(), createdAt: Date.now(),
  })
  const set = (patch: Partial<Equipment>) => setDraft((d) => ({ ...d, ...patch }))
  const setGrinder = (patch: Partial<Equipment['grinder']>) => setDraft((d) => ({ ...d, grinder: { ...d.grinder, ...patch } }))
  const name = sanitized(draft.name, LIMITS.maxNameLength)

  const save = () => {
    const step = clamped(draft.grinder.step, 0.01, 100)
    repository.upsertEquipment({
      ...draft,
      name,
      notes: sanitized(draft.notes, LIMITS.maxLongText),
      grinder: { ...draft.grinder, step, adjustStep: Math.max(clamped(draft.grinder.adjustStep, 0.01, 100), step), rangeNote: sanitized(draft.grinder.rangeNote, LIMITS.maxShortText) },
    }, opened)
    goBack('/gear')
  }

  return (
    <div className="screen">
      <TopBar title={existing ? tr('Edit gear') : tr('New gear')} onBack={() => goBack('/gear')} actions={<>
        {existing && <button className="icon-btn" aria-label={tr('Delete')} onClick={() => {
          if (window.confirm(tr('Delete {name}?', { name: existing.name }))) { repository.deleteEquipment(existing.id); goBack('/gear') }
        }}><Trash2 size={20} /></button>}
        <button className="link" style={{ padding: 8, opacity: name ? 1 : 0.4 }} disabled={!name} onClick={save}>{tr('Save')}</button>
      </>} />
      <div className="content">
        <Card>
          <TextInput label={tr('Name')} value={draft.name} onChange={(v) => set({ name: v })} />
          {!existing && (
            <div className="chips">
              {EQUIPMENT_TYPES.map((t) => <Chip key={t} title={EQUIPMENT_NAMES[t]} icon={EQUIPMENT_ICONS[t]} selected={draft.type === t} onClick={() => set({ type: t })} />)}
            </div>
          )}
        </Card>
        {draft.type === 'brewer' && (
          <>
            <SectionHeader title={tr('Brewer')} />
            <Card><div className="chips">{BREW_METHODS.map((m) => <Chip key={m} title={METHOD_NAMES[m]} selected={draft.method === m} onClick={() => set({ method: m })} />)}</div></Card>
          </>
        )}
        {draft.type === 'filter' && (
          <>
            <SectionHeader title={tr('Filter paper')} />
            <Card>
              <div className="small muted">{tr('Flow speed')}</div>
              <div className="chips">{FILTER_FLOWS.map((f) => <Chip key={f} title={FLOW_NAMES[f]} selected={draft.filterFlow === f} onClick={() => set({ filterFlow: f })} />)}</div>
              <div className="small muted">{tr('Designed for')}</div>
              <div className="chips">
                <Chip title={tr('Any roast')} selected={draft.idealRoast == null} onClick={() => set({ idealRoast: null })} />
                {ROAST_LEVELS.map((r) => <Chip key={r} title={ROAST_NAMES[r]} selected={draft.idealRoast === r} onClick={() => set({ idealRoast: r })} />)}
              </div>
              <div className="small muted">{tr('Faster papers shorten drawdown (less extraction). Slower papers lengthen it. Used in the brew analysis.')}</div>
            </Card>
          </>
        )}
        {draft.type === 'grinder' && (
          <>
            <SectionHeader title={tr('Grind scale')} />
            <Card>
              <div className="chips">{GRIND_UNITS.map((u) => <Chip key={u} title={GRIND_UNIT_NAMES[u]} selected={draft.grinder.unit === u} onClick={() => setGrinder({ unit: u })} />)}</div>
              <div className="row">
                <Field label={tr('Smallest step')}><NumberInput label={tr('Smallest step')} value={draft.grinder.step} onChange={(v) => setGrinder({ step: v ?? 1 })} min={0.01} max={100} decimals={2} /></Field>
                <Field label={tr('Typical adjustment')}><NumberInput label={tr('Typical adjustment')} value={draft.grinder.adjustStep} onChange={(v) => setGrinder({ adjustStep: v ?? 2 })} min={0.01} max={100} decimals={2} /></Field>
              </div>
              <Toggle label={tr('Lower number = finer')} checked={draft.grinder.finerIsLower} onChange={(v) => setGrinder({ finerIsLower: v })} />
              <TextInput label={tr('Pour-over range (e.g. 20–30 clicks)')} value={draft.grinder.rangeNote} onChange={(v) => setGrinder({ rangeNote: v })} max={200} />
              <div className="small muted">{tr('Example: with a typical adjustment of 2, BrewCurve suggests going from 24 to 22 clicks when your brew tastes sour and ran fast.')}</div>
            </Card>
          </>
        )}
        <SectionHeader title={tr('Notes')} />
        <Card><TextInput label={tr('Notes')} value={draft.notes} onChange={(v) => set({ notes: v })} max={2000} multiline /></Card>
      </div>
    </div>
  )
}

export function SettingsScreen() {
  const s = useStore(settings)
  const scaleState = useStore(scale.state)
  const [showScale, setShowScale] = useState(false)
  const [message, setMessage] = useState<string | null>(null)
  const feed = useStore(recipeFeed.status)
  const change = (patch: Partial<typeof s>) => settings.change((x) => ({ ...x, ...patch }))

  const exportBackup = async () => {
    try {
      await shareOrDownload(backupFileName(), await repository.exportBackup())
      setMessage(tr('Backup saved.'))
    } catch (error) {
      setMessage(tr('Backup failed: {error}', { error: error instanceof Error ? error.message : String(error) }))
    }
  }

  return (
    <div className="screen">
      <TopBar title={tr('Settings')} onBack={() => goBack('/gear')} />
      <div className="content">
        <SectionHeader title={tr('Language')} />
        <Card>
          <div className="chips">
            {(Object.keys(LANGUAGE_NAMES) as Language[]).map((id) => (
              <Chip key={id} title={LANGUAGE_NAMES[id]} selected={s.language === id} onClick={() => change({ language: id })} />
            ))}
          </div>
        </Card>

        <SectionHeader title={tr('Scale')} />
        <Card>
          <button className="row" onClick={() => setShowScale(true)}>
            <span style={{ textAlign: "left", flex: "1 1 50%" }}>{tr('Bluetooth scale')} <span className="small muted" style={{ display: "block" }}>BOOKOO, Timemore, Decent</span></span>
            <span className="muted small" style={{ textAlign: "right", flex: "0 1 auto", maxWidth: "50%" }}>{scaleState.isDemo ? tr('Demo') : CONNECTION_LABELS[scaleState.connection]}</span>
          </button>
          <Toggle label={tr('Demo scale (simulated pours)')} checked={scaleState.isDemo} onChange={(v) => scale.setDemo(v)} />
        </Card>

        <EspressoSettings />

        <SectionHeader title={tr('Espresso shot control')} />
        <Card>
          <Toggle
            label={tr('Auto-stop at target yield')}
            checked={s.autoStopShot}
            onChange={(v) => change({ autoStopShot: v })}
            detail={tr('Sends a stop command to supported machines (GaggiMate, Decent) when predicted yield is reached.')}
          />
          {s.autoStopShot && (
            <Stepper
              label={tr('Stop lead time')}
              value={`${num1(s.shotStopLag)} s`}
              onMinus={() => change({ shotStopLag: Math.max(0, s.shotStopLag - 0.1) })}
              onPlus={() => change({ shotStopLag: Math.min(2.0, s.shotStopLag + 0.1) })}
            />
          )}
        </Card>

        <SectionHeader title={tr('Brew assistant')} />
        <Card>
          <div>{tr('Auto-start at {n} g', { n: num1(s.autoStartThreshold) })}</div>
          <input className="range" type="range" min={0.5} max={5} step={0.5} value={s.autoStartThreshold} onChange={(e) => change({ autoStartThreshold: Number(e.target.value) })} />
          <div className="small muted">{tr('Ping buffer')}</div>
          <div className="chips">
            <Chip title={tr('Automatic (flow based)')} selected={s.pingLeadMode === 'auto'} onClick={() => change({ pingLeadMode: 'auto' })} />
            <Chip title={tr('Fixed grams')} selected={s.pingLeadMode === 'fixed'} onClick={() => change({ pingLeadMode: 'fixed' })} />
          </div>
          {s.pingLeadMode === 'fixed' ? (
            <Stepper label={tr('Ping before target')} value={`${Math.round(s.pingLeadGrams)} g`}
              onMinus={() => change({ pingLeadGrams: Math.max(0, s.pingLeadGrams - 1) })} onPlus={() => change({ pingLeadGrams: Math.min(15, s.pingLeadGrams + 1) })} />
          ) : (
            <>
              <div>{tr('Reaction time {n} s', { n: num1(s.reactionTime) })}</div>
              <input className="range" type="range" min={0.2} max={1.5} step={0.1} value={s.reactionTime} onChange={(e) => change({ reactionTime: Number(e.target.value) })} />
            </>
          )}
          <Toggle label={tr('3-2-1 ticks before each step')} checked={s.countdownTicks} onChange={(v) => change({ countdownTicks: v })} />
          <Toggle label={tr('Suggest beans for today')} detail={tr('On the Brew tab: ready to drink, a change, almost empty')} checked={s.dailyBean} onChange={(v) => change({ dailyBean: v })} />
          <Toggle label={tr('Weigh the beans first')} checked={s.weighBeansFirst} onChange={(v) => change({ weighBeansFirst: v })} />
          <Toggle label={tr('Rinse the paper')} checked={s.rinsePaper} onChange={(v) => change({ rinsePaper: v })} />
          <Toggle label={tr('Chime at target brew time')} checked={s.finishPing} onChange={(v) => change({ finishPing: v })} />
          <Toggle label={tr('I have a refractometer')} detail={tr('Shows the TDS fields, extraction and its calculator')} checked={showsRefractometer()} onChange={(v) => change({ refractometer: v })} />
          <Toggle label={tr('Keep screen on while brewing')} checked={s.keepAwake} onChange={(v) => change({ keepAwake: v })} />
          <div className="small muted">{tr('Automatic buffer = your pour rate × reaction time + 1 g, so you hear the ping early enough to stop right on target. Increase the reaction time if you often overpour. With a scale connected, a brew starts by weighing the beans (you can skip it).')}</div>
        </Card>

        <SectionHeader title={tr('Seasonal look')} />
        <Card>
          <Toggle label={tr('Seasonal look')} checked={s.seasonal} onChange={(v) => change({ seasonal: v })}
            detail={tr('Dresses the app up for the time of year and its feasts, by date. Never while you brew.')} />
          {s.seasonal && (
            <>
              <Toggle label={tr('Hats on the titles')} checked={s.seasonHats} onChange={(v) => change({ seasonHats: v })} />
              <Toggle label={tr('Snow, leaves and petals')} checked={s.seasonFalling} onChange={(v) => change({ seasonFalling: v })} detail={tr('On the Brew tab')} />
              <Toggle label={tr('Surprise when you tap a title')} checked={s.seasonTaps} onChange={(v) => change({ seasonTaps: v })} detail={tr('Five quick taps for more')} />
              <SelectRow label={tr('Show')} icon={CalendarDays} noneLabel={tr('By date')} value={s.seasonTheme === 'auto' ? null : s.seasonTheme}
                options={SEASONS.map((id) => ({ id, name: SEASON_LOOK[id].title }))} onChange={(id) => change({ seasonTheme: (id as Season | null) ?? 'auto' })} />
              <div className="small muted">{s.seasonTheme === 'auto' ? tr('Changes by itself, Easter and carnival included.')
                : tr('Stays on {season} until you choose By date. It normally shows {when}.', { season: SEASON_LOOK[s.seasonTheme].title, when: SEASON_LOOK[s.seasonTheme].when })}</div>
            </>
          )}
        </Card>

        <SectionHeader title={tr('Voice prompts')} />
        <Card>
          <Toggle
            label={tr('Spoken step announcements')}
            checked={s.voicePrompts}
            onChange={(v) => change({ voicePrompts: v })}
            detail={tr("Reads aloud step instructions and pour targets so you don't need to look at the screen.")}
          />
          {s.voicePrompts && (
            <>
              <Toggle
                label={tr('Preview next step 5 s ahead')}
                checked={s.voiceAnnounceAhead}
                onChange={(v) => change({ voiceAnnounceAhead: v })}
              />
              <Toggle
                label={tr('Countdown before valve changes')}
                checked={s.valveCountdown}
                onChange={(v) => change({ valveCountdown: v })}
                detail={tr("Speaks '3, 2, 1, open valve' for immersion drippers.")}
              />
            </>
          )}
        </Card>

        <SectionHeader title={tr('Sound & vibration')} />
        <Card>
          <Toggle label={tr('Sounds')} checked={s.soundEnabled} onChange={(v) => change({ soundEnabled: v })} />
          {s.soundEnabled && (
            <>
              <div>{tr('Sound')}</div>
              <div className="chips">
                {SOUND_THEMES.map((t) => (
                  <Chip key={t} title={SOUND_THEME_NAMES[t]} selected={s.soundTheme === t} onClick={() => { change({ soundTheme: t }); cue('nextStep') }} />
                ))}
              </div>
              <div>{tr('Volume')}</div>
              <input className="range" type="range" min={0.1} max={1} step={0.05} value={s.soundVolume} onChange={(e) => change({ soundVolume: Number(e.target.value) })} />
              <Toggle label={tr('Play in silent mode (iPhone)')} checked={s.silentModeSound} onChange={(v) => change({ silentModeSound: v })} />
            </>
          )}
          <Toggle label={tr('Vibration (Android)')} checked={s.hapticsEnabled} onChange={(v) => change({ hapticsEnabled: v })} />
          <div className="row">
            <button className="btn" onClick={() => cue('target')}>{tr('Target')}</button>
            <button className="btn" onClick={() => cue('nextStep')}>{tr('Next step')}</button>
            <button className="btn" onClick={() => cue('finish')}>{tr('Finish')}</button>
          </div>
        </Card>

        <SectionHeader title={tr('Recipes')} />
        <Card>
          <Toggle label={tr('Online recipe updates')} checked={s.onlineRecipes} onChange={(v) => change({ onlineRecipes: v })}
            detail={tr('BrewCurve checks for new and updated recipes every few hours. Your own recipes are never changed.')} />
          {s.onlineRecipes && (
            <>
              <div className="row"><span className="grow">{tr('Last checked')}</span><span className="muted">{feed.lastSync ? formatDate(feed.lastSync, true) : tr('Never')}</span></div>
              <button className="btn" disabled={feed.syncing} onClick={() => void recipeFeed.syncIfNeeded(true)}>{feed.syncing ? tr('Checking…') : tr('Check now')}</button>
              {feed.error && <div className="small muted">{feed.error}</div>}
            </>
          )}
        </Card>

        <SectionHeader title={tr('Backup & import')} />
        <Card>
          <div className="small muted">{tr("Your data lives only in this browser. Save a backup now and then. The backup works in the iOS and Android app too, so you can move your journal between devices. Importing adds what's new and never deletes anything.")}</div>
          <div className="row">
            <button className="btn tinted" onClick={() => void exportBackup()}><Download size={16} />{tr('Export backup')}</button>
            <ImportButton className="btn" label={tr('Import')} />
          </div>
          <div className="small muted">{tr('Import also reads recipe files and Beanconqueror backups (.zip or .json).')}</div>
          {message && <div className="small accent">{message}</div>}
        </Card>

        <SectionHeader title={tr('About')} />
        <Card>
          <div className="row"><span className="grow">{tr('Version')}</span> <span className="muted">{__APP_VERSION__}</span></div>
          <div className="small muted">{tr('BrewCurve has no account, no analytics and no server. The only network access is downloading the public recipe list (can be turned off) and, if you set one up, your espresso machine in your Wi-Fi. Everything else stays in this browser on this device.')}</div>
        </Card>
      </div>
      {showScale && <ScaleSheet onClose={() => setShowScale(false)} />}
    </div>
  )
}
