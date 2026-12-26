import { IceFrame } from '../ui/iceFrame'
import { ChevronDown, CircleCheck, Hourglass, Snowflake, Leaf, Plus, Star, Trash2 } from 'lucide-react'
import { useState } from 'react'
import { activeSetup, goBack, navigate, repository, settings } from '../app'
import { useStore } from '../data/store'
import { REST_DAYS, ageShort, beanPhase, restText } from '../domain/beanAge'
import { formatDate, grams, mmss } from '../domain/format'
import { locale, num1, tr } from '../domain/lang'
import {
  PROCESS_METHODS, PROCESS_NAMES, ROAST_LEVELS, ROAST_NAMES, type Bean, brewScore, daysOffRoast, grindDisplay, newBean,
} from '../domain/models'
import { LIMITS, clamped, sanitized } from '../domain/validation'
import { BeanVerdictChips, BeanVerdictIcons, Card, Chip, EmptyState, Field, NumberInput, SectionHeader, Stars, TextInput, Toggle, TopBar } from '../ui/components'
import { SeasonTitle } from '../ui/season'
import { BeanBagArt, RemainingBar } from '../ui/art'

export function BeanList() {
  const data = useStore(repository.data)
  const beans = [...data.beans].sort((a, b) => b.createdAt - a.createdAt)
  const active = beans.filter((b) => !b.isArchived)
  const archived = beans.filter((b) => b.isArchived)
  const folded = useStore(settings).finishedFolded
  const tile = (bean: Bean) => {
    const days = daysOffRoast(bean)
    const rated = data.brews.filter((b) => b.beanId === bean.id && b.rating > 0).map(brewScore)
    const average = rated.length ? rated.reduce((sum, r) => sum + r, 0) / rated.length : null
    return (
      <div key={bean.id} className={`card clickable bean-tile ${bean.isArchived ? 'finished' : ''}`} role="button" tabIndex={0}
        onClick={() => navigate(`/bean/${bean.id}`)} onKeyDown={(e) => { if (e.key === 'Enter') navigate(`/bean/${bean.id}`) }}>
        <div className="picture">
          <BeanBagArt bean={bean} height={118} />
          {(bean.verdict === 'standout' || bean.buyAgain === 'yes' || bean.buyAgain === 'no') && <span className="pill verdict"><BeanVerdictIcons bean={bean} /></span>}
          {!bean.isArchived && bean.frozenAt != null && <span className="pill age"><Snowflake size={13} color="var(--sky)" />{tr('Frozen')}</span>}
          {!bean.isArchived && days != null && <span className="pill age" style={{ color: beanPhase(days) === 'old' ? 'var(--warn)' : undefined }}>{beanPhase(days) === 'resting' && <Hourglass size={13} color="var(--honey)" />}{ageShort(days)}</span>}
        </div>
        <div className="text">
          <div className="clamp2 name">{bean.name}</div>
          <div className="small muted ellipsis">{bean.roaster || bean.origin || ROAST_NAMES[bean.roastLevel]}</div>
          {bean.isArchived
            ? <div className="small muted row" style={{ gap: 5 }}><Star size={13} fill="var(--star)" color="var(--star)" />{average != null ? num1(average) : tr('Not rated')}</div>
            : <><div className="row small" style={{ fontWeight: 600 }}><span className="grow">{tr('{weight} left', { weight: grams(bean.remaining) })}</span><span className="muted">{ROAST_NAMES[bean.roastLevel]}</span></div><RemainingBar bean={bean} /></>}
        </div>
        {!bean.isArchived && bean.frozenAt != null && <IceFrame />}
      </div>
    )
  }
  return (
    <div className="screen with-tabs">
      <TopBar title={<h1><SeasonTitle>{tr('Beans')}</SeasonTitle></h1>} actions={<button className="icon-btn" aria-label={tr('Add beans')} onClick={() => navigate('/bean/new')}><Plus size={24} /></button>} />
      {beans.length === 0 ? (
        <EmptyState icon={Leaf} title={tr('The shelf is empty')} message={tr("Add the coffees you're brewing to track freshness, remaining weight and the best grind for each.")}
          action={<button className="btn tinted" onClick={() => navigate('/bean/new')}>{tr('Add beans')}</button>} />
      ) : (
        <div className="content">
          {active.length > 0 && <SectionHeader title={tr('On the shelf')} icon={Leaf} tint="var(--leaf)" trailing={String(active.length)} />}
          <div className="bean-grid">{active.map(tile)}</div>
          {archived.length > 0 && (
            <button className="fold" aria-expanded={!folded} onClick={() => settings.change((s) => ({ ...s, finishedFolded: !folded }))}>
              <CircleCheck size={17} color="var(--slate)" /><span>{tr('Finished')}</span><span className="muted">{archived.length}</span>
              <span className="grow" /><ChevronDown size={20} className={folded ? 'closed' : ''} />
            </button>
          )}
          {archived.length > 0 && !folded && <div className="bean-grid">{archived.map(tile)}</div>}
        </div>
      )}
    </div>
  )
}

/** Two weeks of rest after roasting: how far the beans are, and from when they taste best. */
function RestLine({ bean }: { bean: Bean }) {
  const days = daysOffRoast(bean)
  if (bean.roastDate == null || days == null) return null
  const resting = beanPhase(days) === 'resting'
  return (
    <div className="small" style={{ display: 'grid', gap: 6 }}>
      {resting && <>
        <div className="row" style={{ fontWeight: 600, gap: 6 }}><Hourglass size={14} color="var(--honey)" /><span className="grow">{tr('Resting')}</span><span className="tnum">{tr('{n} of {total} days', { n: days, total: REST_DAYS })}</span></div>
        <div className="progress" style={{ height: 7 }}><div className="fill" style={{ width: `${(days / REST_DAYS) * 100}%`, background: 'var(--honey)' }} /></div>
      </>}
      <div className="muted">{restText(days, new Date(bean.roastDate + REST_DAYS * 86_400_000).toLocaleDateString(locale(), { month: 'short', day: 'numeric' }))}</div>
    </div>
  )
}

/** Create or edit beans. Edits stay local until Save. */
export function BeanEditor({ beanId }: { beanId: string }) {
  const data = useStore(repository.data)
  const existing = data.beans.find((b) => b.id === beanId)
  const [opened] = useState(existing)
  const [draft, setDraft] = useState<Bean>(() => opened ?? newBean())
  const set = (patch: Partial<Bean>) => setDraft((d) => ({ ...d, ...patch }))
  const name = sanitized(draft.name, LIMITS.maxNameLength)
  const brews = data.brews.filter((b) => b.beanId === beanId).sort((a, b) => b.date - a.date)

  const save = () => {
    const bean: Bean = {
      ...draft,
      name,
      roaster: sanitized(draft.roaster, LIMITS.maxNameLength),
      origin: sanitized(draft.origin, LIMITS.maxNameLength),
      varietal: sanitized(draft.varietal, LIMITS.maxNameLength),
      tastingNotes: sanitized(draft.tastingNotes, LIMITS.maxLongText),
      notes: sanitized(draft.notes, LIMITS.maxLongText),
      roastDate: draft.roastDate != null ? Math.min(draft.roastDate, Date.now()) : null,
      bagWeight: clamped(draft.bagWeight, 0, LIMITS.maxBagWeight),
      remaining: clamped(draft.remaining, 0, LIMITS.maxBagWeight),
    }
    repository.upsertBean(bean, opened)
    if (!existing) activeSetup().patch({ beanId: bean.id })
    goBack('/beans')
  }

  const dateValue = draft.roastDate != null ? new Date(draft.roastDate).toISOString().slice(0, 10) : ''

  return (
    <div className="screen">
      <TopBar title={existing ? tr('Edit beans') : tr('New beans')} onBack={() => goBack('/beans')} actions={<>
        {existing && <button className="icon-btn" aria-label={tr('Delete')} onClick={() => {
          if (window.confirm(tr('Delete these beans? Brews keep their data but lose the link.'))) { repository.deleteBean(existing.id); goBack('/beans') }
        }}><Trash2 size={20} /></button>}
        <button className="link" style={{ padding: 8, opacity: name ? 1 : 0.4 }} disabled={!name} onClick={save}>{tr('Save')}</button>
      </>} />
      <div className="content">
        <SectionHeader title={tr('Coffee')} />
        <Card>
          <TextInput label={tr('Name (e.g. Ethiopia Guji)')} value={draft.name} onChange={(v) => set({ name: v })} />
          <TextInput label={tr('Roaster')} value={draft.roaster} onChange={(v) => set({ roaster: v })} />
          <TextInput label={tr('Origin')} value={draft.origin} onChange={(v) => set({ origin: v })} />
          <TextInput label={tr('Varietal')} value={draft.varietal} onChange={(v) => set({ varietal: v })} />
          <div className="small muted">{tr('Process')}</div>
          <div className="chips">{PROCESS_METHODS.map((p) => <Chip key={p} title={PROCESS_NAMES[p]} selected={draft.process === p} onClick={() => set({ process: p })} />)}</div>
        </Card>
        <SectionHeader title={tr('Roast')} />
        <Card>
          <div className="chips">{ROAST_LEVELS.map((r) => <Chip key={r} title={ROAST_NAMES[r]} selected={draft.roastLevel === r} onClick={() => set({ roastLevel: r })} />)}</div>
          <Field label={tr('Roasted on')}>
            <input className="input" type="date" value={dateValue} max={new Date().toISOString().slice(0, 10)}
              onChange={(e) => set({ roastDate: e.target.value ? Math.min(Date.parse(e.target.value), Date.now()) : null })} />
          </Field>
          {!draft.isArchived && <RestLine bean={draft} />}
          <Toggle label={tr('Frozen')} checked={draft.frozenAt != null} onChange={(v) => set({ frozenAt: v ? Date.now() : null })} />
          {draft.frozenAt != null && <div className="small muted">{tr("Frozen beans hardly age, so the roast date doesn't count.")}</div>}
          <div className="small muted">{tr("Roast level and age are used in the analysis. Light roasts need hotter water, beans that haven't rested extract unevenly, and old beans taste flat.")}</div>
        </Card>
        <SectionHeader title={tr('Bag')} />
        <Card>
          <div className="row">
            <Field label={tr('Bag weight g')}><NumberInput label={tr('Bag weight g')} value={draft.bagWeight} onChange={(v) => set({ bagWeight: v ?? 0 })} max={10_000} decimals={0} /></Field>
            <Field label={tr('Remaining g')}><NumberInput label={tr('Remaining g')} value={draft.remaining} onChange={(v) => set({ remaining: v ?? 0 })} max={10_000} decimals={0} /></Field>
          </div>
          <Toggle label={tr('Finished / archived')} checked={draft.isArchived} onChange={(v) => set({ isArchived: v })} />
        </Card>
        {existing && (
          <>
            <SectionHeader title={tr('Your verdict')} />
            <Card><BeanVerdictChips bean={draft} onChange={set} /></Card>
          </>
        )}
        <SectionHeader title={tr('Notes')} />
        <Card>
          <TextInput label={tr('Tasting notes from the roaster')} value={draft.tastingNotes} onChange={(v) => set({ tastingNotes: v })} max={2000} multiline />
          <TextInput label={tr('Your notes')} value={draft.notes} onChange={(v) => set({ notes: v })} max={2000} multiline />
        </Card>
        {existing && brews.length > 0 && (
          <>
            <SectionHeader title={tr('Grind log')} />
            <Card>
              {brews.map((brew) => (
                <div key={brew.id} className="row">
                  <div className="grow"><div style={{ fontWeight: 600 }}>{brew.recipeName}</div><div className="small muted">{formatDate(brew.date)} · {mmss(brew.totalTime)}</div></div>
                  <div style={{ textAlign: 'right' }}><div className="tnum">{grindDisplay(brew) || '–'}</div>{brew.rating > 0 && <Stars rating={brewScore(brew)} />}</div>
                </div>
              ))}
              <div className="small muted">{tr('Your brews of this bean, so you can see which grind worked best.')}</div>
            </Card>
          </>
        )}
      </div>
    </div>
  )
}
