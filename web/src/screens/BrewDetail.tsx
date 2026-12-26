import {
  BadgeCheck, CheckCircle2, ChevronDown, Coffee, Droplet, FileText, Pencil, PlusCircle, RotateCcw, Sparkles, Thermometer, Timer, SlidersHorizontal, TriangleAlert, Wrench,
} from 'lucide-react'
import { useEffect, useState } from 'react'
import { allRecipes, goBack, navigate, openSetup, presetRecipes, repository, showsRefractometer } from '../app'
import { weightDelta, type BrewAnalysis } from '../analysis/analyzer'
import { analyzeBrew } from '../analysis/recommender'
import { useStore } from '../data/store'
import { Extraction } from '../domain/extraction'
import { formatDate, grams, grams1, mmss, roundHalfAway } from '../domain/format'
import { num1, tr } from '../domain/lang'
import {
  ASPECT_NAMES, FEEDBACK_INFO, TASTE_ASPECTS, TASTE_FEEDBACK, type Bean, type Brew, type MachineSample, type TasteAspect, type TasteFeedback, type WeightSample,
  brewRatio, brewScore, formatGrind, grindDisplay, withScore,
} from '../domain/models'
import { METHOD_NAMES } from '../domain/recipe'
import { sanitized } from '../domain/validation'
import { BrewChart, MachineChart } from '../ui/chart'
import {
  BeanVerdictChips, Card, Chip, FEEDBACK_ICONS, FEEDBACK_TINT, FINDING_STYLE, NumberInput, SectionHeader, AspectRow, StarRating, Stat, TopBar,
} from '../ui/components'
import { BeanPicker } from '../ui/beanPicker'
import { ExtractionChart, strengthWord } from './Tools'

/** Post-brew review (rating, taste, analysis, suggestions). Also the journal detail screen. */
export function BrewDetail({ brewId, isNew }: { brewId: string; isNew: boolean }) {
  const data = useStore(repository.data)
  const brew = data.brews.find((b) => b.id === brewId)
  const [samples, setSamples] = useState<WeightSample[]>(() => repository.peekSamples(brewId) ?? [])
  const [machineSamples, setMachineSamples] = useState<MachineSample[]>([])

  useEffect(() => {
    void repository.samples(brewId).then(setSamples)
    void repository.machineSamples(brewId).then(setMachineSamples)
  }, [brewId])
  useEffect(() => {
    if (!brew) navigate('/journal', true)
  }, [brew])

  const bean = brew ? data.beans.find((b) => b.id === brew.beanId) ?? null : null
  const analysis = brew ? analyzeBrew(brew, data.brews, bean, samples, machineSamples, presetRecipes()) : null
  const espresso = brew?.recipe?.method === 'espresso'
  const next = analysis?.suggestions.find((s) => s.grindTarget != null || s.waterTemp != null)

  // Remember the grind the analysis suggests, so the next brew of this bean starts there.
  useEffect(() => {
    if (brew && analysis && brew.suggestedGrind !== analysis.suggestedGrind) {
      repository.updateBrew(brew.id, (b) => ({ ...b, suggestedGrind: analysis.suggestedGrind }))
    }
  }, [brew, analysis?.suggestedGrind]) // eslint-disable-line react-hooks/exhaustive-deps

  if (!brew) return null

  return (
    <div className="screen">
      <TopBar title={isNew ? tr('How was it?') : brew.recipeName} onBack={isNew ? undefined : () => goBack('/journal')}
        actions={isNew ? <button className="link" style={{ padding: 8 }} onClick={() => navigate('/journal', true)}>{tr('Save')}</button>
          : <button className="icon-btn" aria-label={tr('Edit')} onClick={() => navigate(`/brew-edit/${brew.id}`)}><Pencil size={20} /></button>} />
      <div className="content">
        <Card>
          <div className="row top">
            <div className="grow">
              <div className="title" style={{ fontSize: 20 }}>{brew.recipeName}</div>
              <div className="small muted">{formatDate(brew.date, true)}</div>
            </div>
            {brew.recipe && <span className="badge">{METHOD_NAMES[brew.recipe.method]}</span>}
          </div>
          <div className="stats">
            <Stat value={mmss(brew.totalTime)} label={tr('Time')} icon={Timer} />
            <Stat value={grams(brew.finalWeight)} label={espresso ? tr('Yield|short') : tr('Water')} icon={Droplet} />
            <Stat value={`1:${num1(brewRatio(brew))}`} label={tr('Ratio')} />
            <Stat value={grindDisplay(brew) || '–'} label={tr('Grind')} icon={SlidersHorizontal} />
          </div>
        </Card>

        <Rating brew={brew} bean={bean} />

        {brew.usedScale && brew.recipe && samples.length > 0 && (
          <>
            <SectionHeader title={tr('Pour curve')} />
            <Card><BrewChart samples={samples} recipe={brew.recipe} height={230} showFlowRange /></Card>
          </>
        )}
        {machineSamples.length > 0 && (
          <>
            <SectionHeader title={tr('Pressure & flow')} />
            <Card><MachineChart samples={machineSamples} targetPressure={brew.recipe?.pressure} height={160} /></Card>
          </>
        )}

        {analysis && <Suggestions brew={brew} analysis={analysis} />}
        {analysis && <Findings analysis={analysis} />}
        {analysis && analysis.pours.length > 0 && <Pours analysis={analysis} />}
        {(showsRefractometer() || brew.tds != null) && <BrewExtractionCard brew={brew} espresso={espresso} />}
        <Details brew={brew} />

        {!isNew && (
          <button className="btn tinted" style={{ justifyContent: 'center', padding: 14 }} onClick={() => brewAgain(brew, next?.waterTemp ?? null)}>
            <RotateCcw size={18} />
            {(brew.suggestedGrind != null && brew.suggestedGrind !== brew.grindValue) || next?.waterTemp != null ? tr('Brew again with suggestions') : tr('Brew again')}
          </button>
        )}
      </div>
    </div>
  )
}

/** How this cup was, and what you think of the coffee itself. Kept apart: a cup can be the best this bean gives. */
function Rating({ brew, bean }: { brew: Brew; bean: Bean | null }) {
  const scores = brew.tasteScores ?? {}
  const [details, setDetails] = useState(Object.keys(scores).length > 0)
  const score = brewScore(brew)
  const best = brew.feedback.includes('perfect')
  const toggle = (item: TasteFeedback) => {
    // On or off is decided by what you see: saving repeats the change on the stored brew.
    const on = !brew.feedback.includes(item)
    repository.updateBrew(brew.id, (b) => withFeedback(b, item, on))
  }
  const setAspect = (aspect: TasteAspect, value: number) => repository.updateBrew(brew.id, (b) => {
    const next = { ...b.tasteScores }
    if (!value) delete next[aspect]
    else next[aspect] = value
    return { ...b, tasteScores: Object.keys(next).length ? next : null }
  })
  return (
    <>
      <SectionHeader title={tr('This cup')} />
      <Card>
        <StarRating rating={score} onChange={(value) => repository.updateBrew(brew.id, (b) => withScore(b, value))} />
        <button className={`best-button ${best ? 'selected' : ''}`} aria-pressed={best} onClick={() => toggle('perfect')}>
          <BadgeCheck size={24} />
          <span><strong>{FEEDBACK_INFO.perfect.title}</strong><span className="small muted">{FEEDBACK_INFO.perfect.subtitle}</span></span>
        </button>
        <div className="chips">
          {TASTE_FEEDBACK.filter((item) => item !== 'perfect').map((item) => (
            <Chip key={item} title={FEEDBACK_INFO[item].title} icon={FEEDBACK_ICONS[item]} tint={FEEDBACK_TINT[item]} selected={brew.feedback.includes(item)} onClick={() => toggle(item)} />
          ))}
        </div>
        {brew.feedback.length === 1 && !best && <div className="small muted">{FEEDBACK_INFO[brew.feedback[0]].subtitle}</div>}
        <div className="divider" />
        <button className="link row" aria-expanded={details} onClick={() => setDetails(!details)}>
          <span className="grow" style={{ textAlign: 'left' }}>{tr('Rate in detail')}</span>
          <ChevronDown size={18} style={{ transform: details ? 'rotate(180deg)' : undefined }} />
        </button>
        {details && (
          <div className="aspects">
            {TASTE_ASPECTS.map((aspect) => (
              <AspectRow key={aspect} name={ASPECT_NAMES[aspect]} value={scores[aspect] ?? 0} onChange={(value) => setAspect(aspect, value)} />
            ))}
            <div className="small muted wide">{tr('1 = barely there, 5 = very strong. Slide for the values in between. Tap the same value again to clear it.')}</div>
          </div>
        )}
      </Card>
      {bean && (
        <>
          <SectionHeader title={tr('The coffee')} />
          <Card>
            <div className="title">{bean.name}</div>
            <BeanVerdictChips bean={bean} onChange={(patch) => repository.upsertBean({ ...bean, ...patch }, bean)} />
          </Card>
        </>
      )}
    </>
  )
}

function BrewExtractionCard({ brew, espresso }: { brew: Brew; espresso: boolean }) {
  const effectiveBeverage = brew.beverageWeight ?? Extraction.estimatedBeverage(brew.finalWeight, brew.dose, espresso)
  const reading = brew.tds != null && brew.tds > 0
    ? Extraction.evaluate(brew.tds, effectiveBeverage, brew.dose, espresso)
    : null

  return (
    <>
      <SectionHeader title={tr('Extraction')} />
      <Card>
        <div className="row">
          <span className="grow muted">{tr('TDS (%)')}</span>
          <NumberInput
            label={tr('TDS')}
            value={brew.tds ?? null}
            onChange={(v) => repository.updateBrew(brew.id, (b) => ({ ...b, tds: v }))}
            max={30}
            decimals={2}
            placeholder={espresso ? tr('e.g. 9.5') : tr('e.g. 1.35')}
            style={{ width: 100, textAlign: 'right' }}
          />
        </div>
        <div className="row">
          <span className="grow muted">{espresso ? tr('Shot weight (g)') : tr('Drink weight (g)')}</span>
          <NumberInput
            label={tr('Drink weight')}
            value={brew.beverageWeight ?? null}
            onChange={(v) => repository.updateBrew(brew.id, (b) => ({ ...b, beverageWeight: v }))}
            max={2000}
            decimals={1}
            placeholder={`≈ ${Math.round(effectiveBeverage)}`}
            style={{ width: 100, textAlign: 'right' }}
          />
        </div>
        {reading ? (
          <>
            <div className="divider" />
            <div className="row">
              <span className="grow muted">{tr('Extraction yield')}</span>
              <span style={{ fontWeight: 600, fontSize: 16 }}>{num1(reading.yield)} %</span>
            </div>
            <div className="row">
              <span className="grow muted">{tr('Strength')}</span>
              <span style={{ fontWeight: 600 }}>{num1(reading.tds)} % TDS · {strengthWord(reading.strength)}</span>
            </div>
            <div className="row" style={{ color: reading.verdict === 'ideal' ? 'var(--good)' : 'var(--warn)' }}>
              {reading.verdict === 'ideal' ? <CheckCircle2 size={18} /> : <TriangleAlert size={18} />}
              <span style={{ fontWeight: 600 }}>{reading.verdict === 'ideal' ? tr('Ideal extraction') : reading.verdict === 'under' ? tr('Under-extracted') : tr('Over-extracted')}</span>
            </div>
            <div className="small muted">{reading.advice}</div>
            <div className="divider" />
            <ExtractionChart readings={[reading]} espresso={espresso} height={180} />
          </>
        ) : (
          <div className="small muted">
            {tr('Have a refractometer? Enter the TDS to see the extraction yield and whether your brew was under- or over-extracted.')}
          </div>
        )}
      </Card>
    </>
  )
}

function withFeedback(brew: Brew, item: TasteFeedback, on: boolean): Brew {
  let set = new Set(brew.feedback)
  if (!on) set.delete(item)
  else if (item === 'perfect') set = new Set(['perfect'])
  else {
    set.delete('perfect')
    set.add(item)
    if (item === 'weak') set.delete('strong')
    if (item === 'strong') set.delete('weak')
  }
  return { ...brew, feedback: [...set] }
}

function brewAgain(brew: Brew, waterTemp: number | null): void {
  const equipment = repository.data.get().equipment
  const exists = (id: string | null) => id != null && equipment.some((e) => e.id === id)
  const setup = openSetup(brew.recipe?.method)
  if (brew.recipe) {
    setup.select(allRecipes().find((r) => r.id === brew.recipeId) ?? brew.recipe)
    setup.patch({ dose: brew.dose, waterTemp: waterTemp ?? brew.waterTemp })
  }
  setup.patch({ beanId: brew.beanId, grindText: brew.grindSetting })
  if (exists(brew.brewerId)) setup.patch({ brewerId: brew.brewerId })
  if (exists(brew.filterId)) setup.patch({ filterId: brew.filterId })
  if (exists(brew.grinderId)) setup.patch({ grinderId: brew.grinderId })
  setup.pinGrind(brew.suggestedGrind ?? brew.grindValue)
  navigate('/brew', true)
}

function Suggestions({ brew, analysis }: { brew: Brew; analysis: BrewAnalysis }) {
  const [showAll, setShowAll] = useState(false)
  const visible = showAll ? analysis.suggestions : analysis.suggestions.slice(0, 3)
  if (!analysis.suggestions.length) return null
  const next = analysis.suggestedGrind
  return (
    <>
      <SectionHeader title={tr('Suggestions for next time')} />
      <Card>
        {visible.map((s, i) => (
          <div key={i} className="row top">
            <Sparkles size={20} className="accent" style={{ flexShrink: 0, marginTop: 2 }} />
            <div className="grow">
              {i === 0 && analysis.suggestions.length > 1 && <div className="tiny accent" style={{ fontWeight: 600 }}>{tr('Change this first')}</div>}
              <div style={{ fontWeight: 600 }}>{s.title}</div>
              <div className="small muted">{s.detail}</div>
              {s.evidence.length > 0 && <div className="tiny muted" style={{ marginTop: 2 }}>{tr('Why: {reasons}', { reasons: s.evidence.join(' · ') })}</div>}
            </div>
          </div>
        ))}
        {analysis.suggestions.length > 3 && (
          <button className="link" onClick={() => setShowAll(!showAll)}>{showAll ? tr('Show less') : tr('Show {n} more', { n: analysis.suggestions.length - 3 })}</button>
        )}
        {analysis.suggestions.length > 1 && <div className="tiny muted">{tr('One change at a time shows you what helped. The others can wait for the next cup.')}</div>}
        {next != null && brew.grinderSpec && brew.feedback.length > 0 && (
          <div className="row small accent" style={{ gap: 6 }}>
            <Sparkles size={16} />{tr(brew.beanId ? 'Next time BrewCurve will pre-fill {grind} for this bean.' : 'Next time BrewCurve will pre-fill {grind} for this recipe.',
              { grind: formatGrind(brew.grinderSpec, next) })}
          </div>
        )}
      </Card>
    </>
  )
}

function Findings({ analysis }: { analysis: BrewAnalysis }) {
  const [showAll, setShowAll] = useState(false)
  const visible = showAll ? analysis.findings : analysis.findings.slice(0, 5)
  return (
    <>
      <SectionHeader title={tr('Brew data')} />
      <Card>
        {visible.map((f, i) => {
          const { icon: Icon, color } = FINDING_STYLE[f.level]
          return (
            <div key={i} className="row top">
              <Icon size={20} color={color} style={{ flexShrink: 0 }} />
              <div><div style={{ fontWeight: 600, fontSize: 15 }}>{f.title}</div><div className="small muted">{f.detail}</div></div>
            </div>
          )
        })}
        {analysis.findings.length > 5 && (
          <button className="link" onClick={() => setShowAll(!showAll)}>{showAll ? tr('Show less') : tr('Show all {n}', { n: analysis.findings.length })}</button>
        )}
      </Card>
    </>
  )
}

function Pours({ analysis }: { analysis: BrewAnalysis }) {
  return (
    <>
      <SectionHeader title={tr('Pours')} />
      <Card>
        <div className="grid4">
          <span className="head">#</span><span className="head">{tr('Plan')}</span><span className="head">{tr('Actual')}</span><span className="head">{tr('Flow')}</span>
          {analysis.pours.map((p) => {
            const off = Math.abs(weightDelta(p) ?? 0) > Math.max(3, p.target * 0.04)
            return [
              <strong key={`n${p.stepIndex}`}>{p.step.kind === 'bloom' ? 'B' : p.number}</strong>,
              <span key={`p${p.stepIndex}`} className="tnum">{mmss(p.step.time)} → {Math.trunc(p.target)} g</span>,
              p.actualStart != null
                ? <span key={`a${p.stepIndex}`} className="tnum" style={{ color: off ? 'var(--warn)' : undefined }}>{mmss(p.actualStart)} → {roundHalfAway(p.reached ?? 0)} g</span>
                : <span key={`a${p.stepIndex}`} className="muted">{tr('not detected')}</span>,
              <span key={`f${p.stepIndex}`} className="tnum">{p.averageFlow != null ? num1(p.averageFlow) : '–'}</span>,
            ]
          })}
        </div>
      </Card>
    </>
  )
}

function Details({ brew }: { brew: Brew }) {
  const data = useStore(repository.data)
  const [notes, setNotes] = useState(brew.notes)
  // The field keeps what is typed; notes changed in another open copy of the app replace it.
  useEffect(() => setNotes((typed) => (sanitized(typed, 2_000) === brew.notes ? typed : brew.notes)), [brew.notes])
  const beans = data.beans.filter((b) => !b.isArchived || b.id === brew.beanId)
  return (
    <>
      <SectionHeader title={tr('Details')} />
      <Card>
        <div className="row">
          <div className="grow">
            <BeanPicker beans={beans} value={brew.beanId} onChange={(id) => repository.assignBean(brew.id, id)} />
          </div>
          <button className="icon-btn accent" aria-label={tr('Add beans')} onClick={() => navigate('/bean/new')}><PlusCircle size={22} /></button>
        </div>
        <div className="divider" />
        {brew.grinderSpec ? (
          <div className="row">
            <Wrench size={18} className="muted" />
            <span className="grow muted">{brew.grinderName}</span>
            <NumberInput label={tr('Grind')} value={brew.grindValue} onChange={(v) => repository.updateBrew(brew.id, (b) => ({ ...b, grindValue: v }))}
              max={10_000} decimals={brew.grinderSpec.step < 1 ? 2 : 0} style={{ width: 100, textAlign: 'right' }} />
          </div>
        ) : (
          <input className="input" aria-label={tr('Grind')} placeholder={tr('Grind')} value={brew.grindSetting}
            onChange={(e) => repository.updateBrew(brew.id, (b) => ({ ...b, grindSetting: e.target.value.slice(0, 80) }))} />
        )}
        <div className="divider" />
        <DetailRow icon={Coffee} label={tr('Brewer')} value={brew.brewerName} />
        {(brew.recipe?.method !== 'espresso' || brew.filterName) && <DetailRow icon={FileText} label={tr('Filter')} value={brew.filterName} />}
        {brew.waterName && <DetailRow icon={Droplet} label={tr('Water')} value={brew.waterName} />}
        {brew.profileName && <DetailRow icon={SlidersHorizontal} label={tr('Profile')} value={brew.profileName} />}
        <DetailRow icon={Droplet} label={tr('Dose')} value={grams1(brew.dose)} />
        <DetailRow icon={Thermometer} label={tr('Water temp')} value={`${Math.round(brew.waterTemp)} °C`} />
        <textarea className="input" aria-label={tr('Notes')} placeholder={tr('Notes: aroma, flavours, what you changed…')} value={notes}
          onChange={(e) => {
            setNotes(e.target.value.slice(0, 2_000))
            repository.updateBrew(brew.id, (b) => ({ ...b, notes: sanitized(e.target.value, 2_000) }))
          }} />
      </Card>
    </>
  )
}

function DetailRow({ icon: Icon, label, value }: { icon: typeof Coffee; label: string; value: string }) {
  return (
    <div className="row">
      <Icon size={18} className="muted" />
      <span className="grow muted">{label}</span>
      <span>{value || '–'}</span>
    </div>
  )
}
