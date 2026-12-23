import { Coffee, Droplet, LayoutGrid, Search, SlidersHorizontal, Star, Timer, Trash2 } from 'lucide-react'
import { useEffect, useState } from 'react'
import { navigate, repository } from '../app'
import { useStore } from '../data/store'
import { mmss } from '../domain/format'
import { locale, num1, tr } from '../domain/lang'
import { type Bean, type Brew, type WeightSample, beanDisplayName, brewScore, grindDisplay, isReviewed } from '../domain/models'
import { journalSections, lastWeek } from '../domain/journal'
import { CapsuleSwitch, Card, EmptyState, FEEDBACK_ICONS, FEEDBACK_TINT, SectionHeader, Stars, TopBar } from '../ui/components'
import { BeanGlyph, BrewerTile, METHOD_TINT, SegmentBar, Sparkline } from '../ui/art'
import { beanWash } from '../ui/beanPicker'
import { ImportButton } from '../ui/files'
import { StatsScreen } from './Stats'

type Kind = 'all' | 'filter' | 'espresso'

export function Journal() {
  const data = useStore(repository.data)
  const [tab, setTab] = useState<'journal' | 'stats'>('journal')
  const [search, setSearch] = useState('')
  const [kind, setKind] = useState<Kind>('all')
  const beans = new Map(data.beans.map((b) => [b.id, b]))
  const brews = [...data.brews].sort((a, b) => b.date - a.date)
  const query = search.trim().toLowerCase()
  const ofKind = kind === 'all' ? brews : brews.filter((b) => (b.recipe?.method === 'espresso') === (kind === 'espresso'))
  const filtered = query
    ? ofKind.filter((brew) => {
        const bean = brew.beanId ? beans.get(brew.beanId) : undefined
        return [brew.recipeName, bean?.name, bean?.roaster, brew.notes].some((text) =>
          text?.toLowerCase().includes(query),
        )
      })
    : ofKind

  return (
    <div className="screen with-tabs">
      <TopBar
        title={
          <CapsuleSwitch
            options={[
              { id: 'journal', title: tr('Journal') },
              { id: 'stats', title: tr('Stats') },
            ]}
            selected={tab}
            onSelect={(id) => setTab(id as 'journal' | 'stats')}
          />
        }
        actions={<>
          {data.deletedBrews.length > 0 && <button className="icon-btn" aria-label={tr('Recently deleted')} title={tr('Recently deleted')} onClick={() => navigate('/deleted')}><Trash2 size={20} /></button>}
          <ImportButton className="icon-btn" label={tr('Import a Beanconqueror or BrewCurve backup')} />
        </>}
      />
      <div className="content">
        {tab === 'stats' ? (
          <StatsScreen />
        ) : brews.length === 0 ? (
          <EmptyState
            icon={Coffee}
            title={tr('No coffee here yet')}
            message={tr('Time for the first one. Every brew you finish is saved here with its pour curve, rating and suggestions.')}
            action={<ImportButton className="btn tinted" label={tr('Import from Beanconqueror')} />}
          />
        ) : (
          <>
            <div className="card search-bar">
              <Search size={18} className="muted" />
              <input
                className="input"
                style={{ border: 'none', background: 'transparent' }}
                aria-label={tr('Search')}
                placeholder={tr('Recipe, bean, roaster, notes')}
                value={search}
                onChange={(e) => setSearch(e.target.value.slice(0, 80))}
              />
            </div>
            <SegmentBar<Kind> label={tr('Brews')} selected={kind} onSelect={setKind} options={[
              { id: 'all', title: tr('All'), icon: <LayoutGrid size={20} /> },
              { id: 'filter', title: tr('Filter'), icon: <Droplet size={20} color="var(--sky)" />, tint: 'var(--sky)' },
              { id: 'espresso', title: tr('Espresso'), icon: <Coffee size={20} color="var(--mocha)" />, tint: 'var(--mocha)' },
            ]} />
            {!query && kind === 'all' && <LastWeek brews={brews} />}
            {filtered.length === 0 && <div className="muted" style={{ textAlign: 'center', padding: 24 }}>{tr('Nothing found.')}</div>}
            {journalSections(filtered).map((section) => (
              <div key={section.title} style={{ display: 'contents' }}>
                <SectionHeader title={section.title} trailing={String(section.brews.length)} />
                {section.brews.map((brew) => <BrewRow key={brew.id} brew={brew} bean={brew.beanId ? beans.get(brew.beanId) : undefined} />)}
              </div>
            ))}
          </>
        )}
      </div>
    </div>
  )
}

/** The last seven days as coffee beans, with the number of cups and their average rating. */
function LastWeek({ brews }: { brews: Brew[] }) {
  const days = lastWeek(brews.map((b) => b.date))
  const cups = days.reduce((sum, d) => sum + d.cups, 0)
  const scores = brews.filter((b) => b.date >= days[0].date && b.rating > 0).map(brewScore)
  return (
    <Card>
      <div className="row" style={{ alignItems: 'baseline', gap: 6 }}>
        <strong style={{ fontSize: 32 }} className="tnum">{cups}</strong>
        <span className="small muted grow">{tr(cups === 1 ? 'cup in 7 days' : 'cups in 7 days')}</span>
        {scores.length > 0 && <span className="row" style={{ gap: 4, fontWeight: 600 }}><Star size={16} fill="var(--star)" color="var(--star)" />{num1(scores.reduce((a, b) => a + b, 0) / scores.length)}</span>}
      </div>
      <div className="week">
        {days.map((day, i) => (
          <div key={day.date} style={{ ['--i' as string]: i }}>
            <span className="bean"><BeanGlyph filled={day.cups > 0} />{day.cups > 1 && <b>{day.cups}</b>}</span>
            <span className={i === 6 ? 'accent' : 'muted'}>{new Date(day.date).toLocaleDateString(locale(), { weekday: 'narrow' })}</span>
          </div>
        ))}
      </div>
    </Card>
  )
}

/** Curves read once per session, so scrolling back doesn't read them again. */
const curves = new Map<string, WeightSample[]>()

function BrewRow({ brew, bean }: { brew: Brew; bean?: Bean }) {
  const [samples, setSamples] = useState<WeightSample[]>(() => curves.get(brew.id) ?? [])
  useEffect(() => {
    if (curves.has(brew.id)) return
    let alive = true
    void repository.samples(brew.id).then((loaded) => {
      curves.set(brew.id, loaded)
      if (alive) setSamples(loaded)
    })
    return () => { alive = false }
  }, [brew.id])
  const method = brew.recipe?.method ?? 'universal'
  const taste = brew.feedback.includes('perfect') ? 'perfect' : brew.feedback[0]
  const TasteIcon = taste ? FEEDBACK_ICONS[taste] : null
  const grind = grindDisplay(brew)
  return (
    <Card onClick={() => navigate(`/brews/${brew.id}`)} className={bean ? 'bean-wash' : ''} style={bean && beanWash(bean)}>
      <div className="row" style={{ gap: 14 }}>
        <span style={{ position: 'relative', flexShrink: 0, lineHeight: 0 }}>
          <BrewerTile method={method} level={brew.rating > 0 ? brewScore(brew) / 5 : 0.5} />
          {TasteIcon && <span className="corner" style={{ color: FEEDBACK_TINT[taste] }}><TasteIcon size={13} /></span>}
        </span>
        <div className="grow">
          <div className="title ellipsis">{brew.recipeName}</div>
          <div className="small muted ellipsis">{bean ? beanDisplayName(bean) : tr('No beans')}</div>
          <div className="facts" style={{ marginTop: 3 }}>
            <span>{new Date(brew.date).toLocaleTimeString(locale(), { hour: '2-digit', minute: '2-digit' })}</span>
            <span><Timer size={12} color="var(--plum)" />{mmss(brew.totalTime)}</span>
            {grind && <span><SlidersHorizontal size={12} color="var(--slate)" />{grind}</span>}
          </div>
        </div>
        <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'flex-end', gap: 6 }}>
          {brew.rating > 0 && <Stars rating={brewScore(brew)} />}
          {!isReviewed(brew) && <span className="badge">{tr('Review')}</span>}
          <Sparkline samples={samples} tint={METHOD_TINT[method]} />
        </div>
        <button className="icon-btn" style={{ width: 28, marginRight: -8 }} aria-label={tr('Delete brew')} onClick={(e) => {
          e.stopPropagation()
          repository.deleteBrew(brew.id)
        }}><Trash2 size={16} className="muted" /></button>
      </div>
    </Card>
  )
}
