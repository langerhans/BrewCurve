import { CircleCheck, Copy, Droplet, Heart, LayoutGrid, Lightbulb, ListOrdered, Pencil, Plus, Scale, Share2, SlidersHorizontal, Thermometer, Timer, Trash2 } from 'lucide-react'
import { useState } from 'react'
import { activeSetup, allRecipes, goBack, navigate, openSetup, recipeFeed, repository, settings } from '../app'
import { useStore } from '../data/store'
import { grams, mmss, newId } from '../domain/format'
import { tr } from '../domain/lang'
import { blankRecipe } from '../domain/library'
import { encodeRecipes, recipeFileName } from '../import/recipeFile'
import { ImportButton, shareOrDownload } from '../ui/files'
import {
  BREW_METHODS, METHOD_NAMES, STEP_KINDS, STEP_TITLES, isPour, pourStyle, ratioText, shownNote, shownSummary, shownTasteNotes, shownText, stepHeadline, type BrewMethod, type Recipe, type RecipeStep,
} from '../domain/recipe'
import { validatedRecipe } from '../domain/validation'
import { Card, Chip, Field, NumberInput, STEP_ICONS, SectionHeader, Stat, Stepper, TasteBars, TextInput, TopBar } from '../ui/components'
import { SeasonTitle } from '../ui/season'
import { BrewerArt, BrewerTile, IconTile, METHOD_SHORT, METHOD_TINT, STEP_TINT, SegmentBar } from '../ui/art'

function RecipeSections({ custom, onPick, selectedId, filterMethod = 'all' }: { custom: Recipe[]; onPick: (r: Recipe) => void; selectedId?: string; filterMethod?: BrewMethod | 'all' }) {
  const presets = useStore(recipeFeed.presets)
  const filteredCustom = filterMethod === 'all' ? custom : custom.filter((r) => r.method === filterMethod)
  const methods = filterMethod === 'all' ? BREW_METHODS : [filterMethod]

  return (
    <>
      {filteredCustom.length > 0 && <SectionHeader title={tr('My recipes')} icon={Heart} tint="var(--rose)" trailing={String(filteredCustom.length)} />}
      {filteredCustom.map((r) => <RecipeRow key={'c' + r.id} recipe={r} onClick={() => onPick(r)} selected={r.id === selectedId} />)}
      {methods.map((method) => {
        const recipes = presets.filter((r) => r.method === method)
        if (!recipes.length) return null
        return (
          <div key={method} style={{ display: 'contents' }}>
            <SectionHeader title={METHOD_NAMES[method]} trailing={String(recipes.length)} />
            {recipes.map((r) => <RecipeRow key={r.id} recipe={r} onClick={() => onPick(r)} selected={r.id === selectedId} />)}
          </div>
        )
      })}
    </>
  )
}

function RecipeRow({ recipe, onClick, selected }: { recipe: Recipe; onClick: () => void; selected?: boolean }) {
  return (
    <Card onClick={onClick}>
      <div className="row top" style={{ gap: 14 }}>
        <BrewerTile method={recipe.method} size={64} />
        <div className="grow">
          <div className="row"><span className="title grow">{recipe.name}</span>{selected && <CircleCheck size={20} className="accent" />}</div>
          {recipe.author && <div className="small muted">{recipe.author}</div>}
          {recipe.tasteNotes && <div className="small muted clamp2" style={{ marginTop: 3 }}>{shownTasteNotes(recipe)}</div>}
          <div className="facts" style={{ marginTop: 7 }}>
            <span><Scale size={13} color="var(--honey)" />{grams(recipe.dose)}</span>
            <span><Droplet size={13} color="var(--sky)" />{grams(recipe.water)}</span>
            <span><Thermometer size={13} color="var(--coral)" />{Math.round(recipe.temperature)}°</span>
            <span><Timer size={13} color="var(--plum)" />{mmss(recipe.targetTime)}</span>
          </div>
        </div>
      </div>
    </Card>
  )
}

function MethodFilter({ selected, onSelect }: { selected: BrewMethod | 'all'; onSelect: (method: BrewMethod | 'all') => void }) {
  return (
    <SegmentBar<BrewMethod | 'all'> label={tr('Brewer')} selected={selected} onSelect={(id) => onSelect(id === selected ? 'all' : id)}
      options={[{ id: 'all', title: tr('All'), icon: <LayoutGrid size={22} /> },
        ...BREW_METHODS.map((m) => ({ id: m, title: METHOD_SHORT[m], icon: <BrewerArt method={m} size={26} />, tint: METHOD_TINT[m] }))]} />
  )
}

export function RecipeList() {
  const data = useStore(repository.data)
  const [filterMethod, setFilterMethod] = useState<BrewMethod | 'all'>('all')

  return (
    <div className="screen with-tabs">
      <TopBar title={<h1><SeasonTitle>{tr('Recipes')}</SeasonTitle></h1>} actions={<>
        <ImportButton className="icon-btn" label={tr('Import recipes or a backup')} />
        {data.customRecipes.length > 0 && (
          <button className="icon-btn" aria-label={tr('Share my recipes')}
            onClick={() => void shareOrDownload(recipeFileName(data.customRecipes), encodeRecipes(data.customRecipes))}><Share2 size={20} /></button>
        )}
        <button className="icon-btn" aria-label={tr('New recipe')} onClick={() => navigate('/recipe-edit/new')}><Plus size={24} /></button>
      </>} />
      <div className="content">
        <MethodFilter selected={filterMethod} onSelect={setFilterMethod} />
        <RecipeSections custom={data.customRecipes} filterMethod={filterMethod} onPick={(r) => navigate(`/recipe/${encodeURIComponent(r.id)}`)} />
      </div>
    </div>
  )
}

export function RecipePicker() {
  const data = useStore(repository.data)
  const s = useStore(activeSetup().state)
  const isEsp = settings.get().brewMode === 'espresso'
  const [filterMethod, setFilterMethod] = useState<BrewMethod | 'all'>(isEsp ? 'espresso' : 'all')

  return (
    <div className="screen">
      <TopBar title={tr('Choose recipe')} onBack={() => goBack()} />
      <div className="content">
        <MethodFilter selected={filterMethod} onSelect={setFilterMethod} />
        <RecipeSections
          custom={data.customRecipes}
          filterMethod={filterMethod}
          selectedId={s.recipe.id}
          onPick={(r) => {
            openSetup(r.method).select(r)
            goBack()
          }}
        />
      </div>
    </div>
  )
}

export function RecipeDetail({ recipeId }: { recipeId: string }) {
  useStore(repository.data)
  const recipe = allRecipes().find((r) => r.id === decodeURIComponent(recipeId))
  if (!recipe) return <div className="screen"><TopBar title={tr('Recipe')} onBack={() => goBack('/recipes')} /></div>
  const isCustom = recipe.isCustom === true
  const id = encodeURIComponent(recipe.id)
  return (
    <div className="screen">
      <TopBar title={recipe.name} onBack={() => goBack('/recipes')} actions={<>
        {isCustom && <button className="icon-btn" aria-label={tr('Edit')} onClick={() => navigate(`/recipe-edit/${id}`)}><Pencil size={20} /></button>}
        <button className="icon-btn" aria-label={tr('Duplicate and edit')} onClick={() => navigate(`/recipe-edit/${id}?dup=1`)}><Copy size={20} /></button>
        <button className="icon-btn" aria-label={tr('Share as file')} onClick={() => void shareOrDownload(recipeFileName([recipe]), encodeRecipes([recipe]))}><Share2 size={20} /></button>
        {isCustom && <button className="icon-btn" aria-label={tr('Delete')} onClick={() => {
          if (window.confirm(tr('Delete this recipe?'))) { repository.deleteRecipe(recipe.id); goBack('/recipes') }
        }}><Trash2 size={20} /></button>}
      </>} />
      <div className="content">
        <div className="card hero" style={{ ['--tint' as string]: METHOD_TINT[recipe.method] }}>
          <BrewerArt method={recipe.method} level={0.85} size={116} />
          <div className="grow">
            <span className="badge tinted">{METHOD_NAMES[recipe.method]}</span>
            <div style={{ fontWeight: 600, marginTop: 8 }}>{recipe.author}</div>
            {recipe.summary && <div className="small muted" style={{ marginTop: 4 }}>{shownSummary(recipe)}</div>}
          </div>
        </div>
        <SectionHeader title={tr('How it should taste')} icon={Heart} tint="var(--rose)" />
        <Card>{recipe.tasteNotes && <div>{shownTasteNotes(recipe)}</div>}<TasteBars profile={recipe.taste} /></Card>
        <SectionHeader title={tr('Parameters')} icon={Scale} tint="var(--honey)" />
        <Card>
          <div className="stats"><Stat value={grams(recipe.dose)} label={tr('Coffee')} /><Stat value={grams(recipe.water)} label={tr('Water')} /><Stat value={ratioText(recipe)} label={tr('Ratio')} /></div>
          <div className="stats"><Stat value={`${Math.round(recipe.temperature)} °C`} label={tr('Temp')} /><Stat value={mmss(recipe.targetTime)} label={tr('Total time')} />
            <Stat value={`${Math.trunc(recipe.flowMin)}–${Math.trunc(recipe.flowMax)}`} label={tr('Pour g/s')} /></div>
          <div className="divider" />
          <div className="row small"><SlidersHorizontal size={16} />{shownText(recipe.grind)}</div>
        </Card>
        <SectionHeader title={tr('Steps')} icon={ListOrdered} tint="var(--plum)" />
        <Card>
          {recipe.steps.map((step, i) => {
            const Icon = STEP_ICONS[step.kind]
            return (
              <div key={i} className="row top timeline" style={{ ['--tint' as string]: STEP_TINT[step.kind] }}>
                <IconTile icon={Icon} tint={STEP_TINT[step.kind]} size={34} />
                <div className="grow" style={{ paddingTop: step.note ? 0 : 7 }}><div style={{ fontWeight: 600 }}>{stepHeadline(step)}</div>{step.note && <div className="small muted">{shownNote(step)}</div>}</div>
                <strong className="tnum" style={{ color: 'var(--tint)', paddingTop: 7 }}>{mmss(step.time)}</strong>
              </div>
            )
          })}
        </Card>
        {recipe.tips.length > 0 && (
          <>
            <SectionHeader title={tr('Tips')} icon={Lightbulb} tint="var(--honey)" />
            <Card>{recipe.tips.map((tip) => <div key={tip} className="row top small"><Lightbulb size={18} className="accent" style={{ flexShrink: 0 }} />{shownText(tip)}</div>)}</Card>
          </>
        )}
      </div>
      <div className="bottom-action">
        <button className="btn-primary" onClick={() => { openSetup(recipe.method).select(recipe); navigate('/brew', true) }}><Droplet size={20} />{tr('Brew this')}</button>
      </div>
    </div>
  )
}

export function RecipeEditor({ recipeId, duplicate }: { recipeId: string; duplicate: boolean }) {
  const [base] = useState(() => allRecipes().find((r) => r.id === decodeURIComponent(recipeId)))
  const [draft, setDraft] = useState<Recipe>(() => {
    if (!base) return blankRecipe()
    if (duplicate) return { ...base, id: 'custom-' + newId(), name: base.isCustom ? tr('{name} copy', { name: base.name }) : tr('My {name}', { name: base.name }), isCustom: true }
    return base
  })
  const set = (patch: Partial<Recipe>) => setDraft((d) => ({ ...d, ...patch }))
  const setStep = (index: number, patch: Partial<RecipeStep>) =>
    setDraft((d) => ({ ...d, steps: d.steps.map((s, i) => (i === index ? { ...s, ...patch } : s)) }))

  const save = () => {
    repository.upsertRecipe(validatedRecipe({ ...draft, isCustom: true }), base)
    goBack('/recipes')
  }

  return (
    <div className="screen">
      <TopBar title={recipeId === 'new' || duplicate ? tr('New recipe') : tr('Edit recipe')} onBack={() => goBack('/recipes')}
        actions={<button className="link" style={{ padding: 8 }} onClick={save}>{tr('Save')}</button>} />
      <div className="content">
        <SectionHeader title={tr('Recipe')} />
        <Card>
          <TextInput label={tr('Name')} value={draft.name} onChange={(name) => set({ name })} />
          <TextInput label={tr('Author')} value={draft.author} onChange={(author) => set({ author })} />
          <div className="chips">{BREW_METHODS.map((m: BrewMethod) => <Chip key={m} title={METHOD_NAMES[m]} selected={draft.method === m} onClick={() => set({ method: m })} />)}</div>
        </Card>
        <SectionHeader title={tr('Parameters')} />
        <Card>
          <div className="row">
            <Field label={tr('Coffee g')}><NumberInput label={tr('Coffee g')} value={draft.dose} onChange={(v) => v != null && set({ dose: v })} min={1} max={150} /></Field>
            <Field label={tr('Water g')}><NumberInput label={tr('Water g')} value={draft.water} onChange={(v) => v != null && set({ water: v })} min={10} max={3000} decimals={0} /></Field>
            <Field label={tr('Temp °C')}><NumberInput label={tr('Temp °C')} value={draft.temperature} onChange={(v) => v != null && set({ temperature: v })} max={100} decimals={0} /></Field>
          </div>
          <Stepper label={tr('Total time')} value={mmss(draft.targetTime)} onMinus={() => set({ targetTime: Math.max(30, draft.targetTime - 5) })}
            onPlus={() => set({ targetTime: Math.min(1200, draft.targetTime + 5) })} />
          <div className="row">
            <Field label={tr('Min pour g/s')}><NumberInput label={tr('Min pour g/s')} value={draft.flowMin} onChange={(v) => v != null && set({ flowMin: v })} min={0.5} max={30} /></Field>
            <Field label={tr('Max pour g/s')}><NumberInput label={tr('Max pour g/s')} value={draft.flowMax} onChange={(v) => v != null && set({ flowMax: v })} min={1} max={40} /></Field>
          </div>
          <TextInput label={tr('Grind description')} value={draft.grind} onChange={(grind) => set({ grind })} max={200} />
        </Card>
        <SectionHeader title={tr('Steps')} />
        <Card>
          {draft.steps.map((step, i) => (
            <div key={i} style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
              {i > 0 && <div className="divider" />}
              <div className="row">
                <select className="input" style={{ width: 'auto', flex: 1 }} aria-label={tr('Step action')} value={step.kind}
                  onChange={(e) => setStep(i, { kind: e.target.value as RecipeStep['kind'] })}>
                  {STEP_KINDS.map((k) => <option key={k} value={k}>{STEP_TITLES[k]}</option>)}
                </select>
                <button className="icon-btn" aria-label={tr('Delete step')} onClick={() => set({ steps: draft.steps.filter((_, j) => j !== i) })}><Trash2 size={18} /></button>
              </div>
              <Stepper label={tr('Starts at')} value={mmss(step.time)} onMinus={() => setStep(i, { time: Math.max(0, step.time - 5) })}
                onPlus={() => setStep(i, { time: Math.min(1200, step.time + 5) })} />
              {isPour(step.kind) && (
                <Field label={tr('Pour to (g total)')}><NumberInput label={tr('Pour to')} value={step.target ?? 0} onChange={(v) => setStep(i, { target: v ?? 0 })} max={3000} decimals={0} /></Field>
              )}
              {isPour(step.kind) && draft.method === 'switch' && (
                <div className="chips">
                  <Chip title={tr('Valve –')} selected={!step.valve} onClick={() => setStep(i, { valve: null })} />
                  <Chip title={tr('Open|valve')} selected={step.valve === 'open'} onClick={() => setStep(i, { valve: 'open' })} />
                  <Chip title={tr('Closed|valve')} selected={step.valve === 'closed'} onClick={() => setStep(i, { valve: 'closed' })} />
                </div>
              )}
              {(step.kind === 'bloom' || step.kind === 'pour') && draft.method !== 'espresso' && (
                <div className="chips">
                  <Chip title={pourStyle({ ...step, pour: null }) === 'circular' ? tr('Auto (circles)') : tr('Auto (center)')} selected={!step.pour} onClick={() => setStep(i, { pour: null })} />
                  <Chip title={tr('In circles')} selected={step.pour === 'circular'} onClick={() => setStep(i, { pour: 'circular' })} />
                  <Chip title={tr('Straight')} selected={step.pour === 'straight'} onClick={() => setStep(i, { pour: 'straight' })} />
                </div>
              )}
              <TextInput label={tr('Note (optional)')} value={step.note ?? ''} onChange={(note) => setStep(i, { note })} max={200} />
            </div>
          ))}
          <button className="btn" disabled={draft.steps.length >= 30} onClick={() => {
            const last = draft.steps[draft.steps.length - 1]
            const lastTarget = [...draft.steps].reverse().find((s) => isPour(s.kind))?.target ?? 0
            set({ steps: [...draft.steps, { kind: 'pour', time: (last?.time ?? -30) + 30, target: Math.min(lastTarget + 50, draft.water) }] })
          }}><Plus size={16} />{tr('Add step')}</button>
          <div className="small muted">{tr('Pour targets are cumulative scale weights. BrewCurve pings a little before each target and chimes when each step starts.')}</div>
        </Card>
        <SectionHeader title={tr('How it should taste')} icon={Heart} tint="var(--rose)" />
        <Card>
          <TextInput label={tr('Taste description')} value={draft.tasteNotes} onChange={(tasteNotes) => set({ tasteNotes })} max={2000} multiline />
          {([['acidity', tr('Acidity')], ['sweetness', tr('Sweetness')], ['body', tr('Body')], ['clarity', tr('Clarity')]] as const).map(([key, label]) => (
            <Stepper key={key} label={label} value={String(draft.taste[key])}
              onMinus={() => set({ taste: { ...draft.taste, [key]: Math.max(1, draft.taste[key] - 1) } })}
              onPlus={() => set({ taste: { ...draft.taste, [key]: Math.min(5, draft.taste[key] + 1) } })} />
          ))}
          <TextInput label={tr('Summary')} value={draft.summary} onChange={(summary) => set({ summary })} max={2000} multiline />
        </Card>
      </div>
    </div>
  )
}
