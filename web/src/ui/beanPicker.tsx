import { Check, ChevronsUpDown, Hourglass, Snowflake, Leaf, Search, Sparkles } from 'lucide-react'
import { type CSSProperties, useState } from 'react'
import { dailyBeans } from '../analysis/dailyBean'
import { repository, settings } from '../app'
import { useStore } from '../data/store'
import { beanPhase } from '../domain/beanAge'
import { grams } from '../domain/format'
import { tr } from '../domain/lang'
import { type Bean, ROAST_NAMES, beanAgeText, daysOffRoast } from '../domain/models'
import { BeanBagArt, IconTile, RemainingBar, beanTint } from './art'
import { Sheet, iconTint } from './components'

/** The bag's color for `.bean-wash`: a stripe at the edge and a light wash. */
export const beanWash = (bean: Bean): CSSProperties => ({ ['--bean' as string]: beanTint(bean) })

/** "Beans", with the chosen coffee and its roaster. A tap opens the shelf. */
export function BeanPicker({ beans, value, onChange, suggestFor }:
  { beans: Bean[]; value: string | null; onChange: (id: string | null) => void; suggestFor?: 'filter' | 'espresso' }) {
  const [open, setOpen] = useState(false)
  const bean = beans.find((b) => b.id === value)
  return (
    <div className="select-row">
      <span className="label"><IconTile icon={Leaf} tint={iconTint(Leaf)} />{tr('Beans')}</span>
      <button className="bean-choice" aria-haspopup="dialog" aria-label={tr('Beans: {name}', { name: bean?.name ?? tr('None') })} onClick={() => setOpen(true)}>
        <span>
          <span className="ellipsis accent">{bean?.name ?? tr('None')}</span>
          {bean?.roaster && <span className="ellipsis small muted">{bean.roaster}</span>}
        </span>
        <ChevronsUpDown size={15} className="accent" />
      </button>
      {open && <BeanSheet beans={beans} value={value} suggestFor={suggestFor} onClose={() => setOpen(false)}
        onChange={(id) => { onChange(id); setOpen(false) }} />}
    </div>
  )
}

function BeanSheet({ beans, value, onChange, onClose, suggestFor }:
  { beans: Bean[]; value: string | null; onChange: (id: string | null) => void; onClose: () => void; suggestFor?: 'filter' | 'espresso' }) {
  const data = useStore(repository.data)
  const suggests = useStore(settings).dailyBean
  const [search, setSearch] = useState('')
  const picks = suggests && suggestFor ? dailyBeans(beans, data.brews, suggestFor === 'espresso', new Date()) : []
  const lastUsed = new Map<string, number>()
  for (const brew of data.brews) if (brew.beanId) lastUsed.set(brew.beanId, Math.max(brew.date, lastUsed.get(brew.beanId) ?? 0))
  const query = search.trim().toLowerCase()
  // The coffee brewed last first; never brewed ones by when they were added.
  const sorted = beans
    .filter((b) => !query || `${b.name} ${b.roaster} ${b.origin}`.toLowerCase().includes(query))
    .sort((a, b) => (lastUsed.get(b.id) ?? b.createdAt) - (lastUsed.get(a.id) ?? a.createdAt))
  const today = query ? undefined : picks[0]?.bean
  const resting = (bean: Bean) => { const days = daysOffRoast(bean); return days != null && beanPhase(days) === 'resting' }
  const ready = sorted.filter((b) => b.id !== today?.id && !resting(b))
  // What is ready next comes first.
  const waiting = sorted.filter(resting).sort((a, b) => daysOffRoast(b)! - daysOffRoast(a)!)
  const heading = (text: string) => <div className="small muted" style={{ fontWeight: 600 }}>{text}</div>
  const row = (bean: Bean) => {
    const reasons = picks.find((p) => p.bean.id === bean.id)?.reasons
    return (
      <button key={bean.id} className="bean-option bean-wash" style={beanWash(bean)} aria-pressed={bean.id === value} onClick={() => onChange(bean.id)}>
        <span className="bean-thumb"><BeanBagArt bean={bean} height={64} /></span>
        <span className="grow">
          <span className="clamp2" style={{ fontWeight: 700 }}>{bean.name}</span>
          <span className="small muted ellipsis" style={{ display: 'block' }}>{[bean.roaster || bean.origin, ROAST_NAMES[bean.roastLevel]].filter(Boolean).join(' · ')}</span>
          <span className="small muted" style={{ display: 'block', margin: '2px 0 6px' }}>{resting(bean) && <Hourglass size={12} color="var(--honey)" style={{ marginRight: 4, verticalAlign: -1 }} />}{bean.frozenAt != null && <Snowflake size={12} color="var(--sky)" style={{ marginRight: 4, verticalAlign: -1 }} />}{[beanAgeText(bean), tr('{amount} left', { amount: grams(bean.remaining) })].filter(Boolean).join(' · ')}</span>
          <RemainingBar bean={bean} />
          {reasons && <span className="small row" style={{ gap: 5, marginTop: 7, alignItems: 'flex-start' }}><Sparkles size={14} color="var(--bean)" style={{ flexShrink: 0, marginTop: 1 }} />{reasons.join('. ')}</span>}
        </span>
        {bean.id === value && <span className="chosen"><Check size={15} strokeWidth={3} /></span>}
      </button>
    )
  }
  return (
    <Sheet onClose={onClose}>
      <div className="headline" style={{ textAlign: 'center' }}>{tr('Choose beans')}</div>
      {beans.length > 8 && (
        <div className="row"><Search size={18} className="muted" />
          <input className="input" aria-label={tr('Search beans')} placeholder={tr('Name, roaster, origin')} value={search} onChange={(e) => setSearch(e.target.value.slice(0, 80))} /></div>
      )}
      {beans.length === 0 && <div className="muted" style={{ textAlign: 'center', padding: 16 }}>{tr('The shelf is empty. Add your coffee with the plus next to Beans.')}</div>}
      {today && <>{heading(tr('For today'))}{row(today)}</>}
      {ready.length > 0 && (today || waiting.length > 0) && heading(tr('On the shelf'))}
      {ready.map(row)}
      {waiting.length > 0 && heading(tr('Still resting'))}
      {waiting.map(row)}
      {value && !query && <button className="link" style={{ padding: 10 }} onClick={() => onChange(null)}>{tr('Brew without beans')}</button>}
    </Sheet>
  )
}
