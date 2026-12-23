import { ageText } from './beanAge'
import { newId, roundHalfAway } from './format'
import type { BrewMethod, Recipe } from './recipe'
import type { Season } from './season'

// Port of Models.swift / Models.kt.

export type RoastLevel = 'light' | 'mediumLight' | 'medium' | 'mediumDark' | 'dark'
export const ROAST_LEVELS: RoastLevel[] = ['light', 'mediumLight', 'medium', 'mediumDark', 'dark']
export const ROAST_NAMES: Record<RoastLevel, string> = {
  light: 'Light',
  mediumLight: 'Medium-light',
  medium: 'Medium',
  mediumDark: 'Medium-dark',
  dark: 'Dark',
}
/** 0 = lightest, 4 = darkest */
export const roastIndex = (level: RoastLevel): number => ROAST_LEVELS.indexOf(level)

export type ProcessMethod = 'washed' | 'natural' | 'honey' | 'anaerobic' | 'other'
export const PROCESS_METHODS: ProcessMethod[] = ['washed', 'natural', 'honey', 'anaerobic', 'other']
export const PROCESS_NAMES: Record<ProcessMethod, string> = {
  washed: 'Washed', natural: 'Natural', honey: 'Honey', anaerobic: 'Anaerobic', other: 'Other',
}

export type EquipmentType = 'brewer' | 'grinder' | 'kettle' | 'filter' | 'scale' | 'water'
export const EQUIPMENT_TYPES: EquipmentType[] = ['brewer', 'grinder', 'kettle', 'filter', 'scale', 'water']
export const EQUIPMENT_NAMES: Record<EquipmentType, string> = {
  brewer: 'Brewers', grinder: 'Grinders', kettle: 'Kettles', filter: 'Filters', scale: 'Scales', water: 'Water',
}

/** How fast water passes through a filter paper. This has a big effect on drawdown time. */
export type FilterFlow = 'fast' | 'medium' | 'slow'
export const FILTER_FLOWS: FilterFlow[] = ['fast', 'medium', 'slow']
export const FLOW_NAMES: Record<FilterFlow, string> = { fast: 'Fast', medium: 'Medium', slow: 'Slow' }

export type PaperShape = 'cone' | 'flat' | 'chemex'

export type GrindUnit = 'clicks' | 'numbers' | 'dial' | 'microns'
export const GRIND_UNITS: GrindUnit[] = ['clicks', 'numbers', 'dial', 'microns']
export const GRIND_UNIT_NAMES: Record<GrindUnit, string> = { clicks: 'Clicks', numbers: 'Numbers', dial: 'Dial', microns: 'Microns' }
const GRIND_SUFFIX: Record<GrindUnit, string> = { clicks: 'clicks', numbers: '', dial: '', microns: 'µm' }
export const grindSuffix = (unit: GrindUnit): string => GRIND_SUFFIX[unit]

/** A grinder's adjustment scale, so suggestions can be concrete ("try 22 clicks"). */
export interface GrinderSpec {
  unit: GrindUnit
  /** Smallest increment, e.g. 1 click or 0.1 on a dial. */
  step: number
  /** What a sensible small adjustment is for this grinder. */
  adjustStep: number
  /** Most grinders get finer as the number goes down. */
  finerIsLower: boolean
  /** Typical pour-over range, e.g. "20–30 clicks" (informational). */
  rangeNote: string
  /** Default medium-fine starting value, e.g. 24 clicks for Comandante C40. */
  defaultGrind?: number | null
  /** Microns per step, for grind conversion. */
  micronsPerStep?: number | null
}

export const defaultGrinderSpec = (): GrinderSpec => ({ unit: 'clicks', step: 1, adjustStep: 2, finerIsLower: true, rangeNote: '' })

export function defaultStartingValue(spec: GrinderSpec): number {
  if (spec.defaultGrind != null) return spec.defaultGrind
  const match = spec.rangeNote.match(/([0-9]+(?:\.[0-9]+)?)[–-]([0-9]+(?:\.[0-9]+)?)/)
  if (match) {
    const low = parseFloat(match[1])
    const high = parseFloat(match[2])
    if (!isNaN(low) && !isNaN(high) && high >= low) {
      const mid = (low + high) / 2
      return roundHalfAway(mid / spec.step) * spec.step
    }
  }
  switch (spec.unit) {
    case 'clicks': return 20
    case 'numbers': return spec.step < 1 ? 6 : 15
    case 'dial': return 5
    case 'microns': return 600
  }
}

const decimalsFor = (spec: GrinderSpec): number => (spec.step < 1 ? (spec.step < 0.1 ? 2 : 1) : 0)

export function formatGrind(spec: GrinderSpec, value: number): string {
  const number = value.toFixed(decimalsFor(spec))
  const suffix = grindSuffix(spec.unit)
  return suffix ? `${number} ${suffix}` : number
}

export function formatGrindDelta(spec: GrinderSpec, delta: number): string {
  const number = Math.abs(delta).toFixed(decimalsFor(spec))
  switch (spec.unit) {
    case 'clicks': return `${number} click${Math.abs(delta) === 1 ? '' : 's'}`
    case 'microns': return `${number} µm`
    default: return number
  }
}

/** Moves a value by adjustment steps toward finer or coarser, snapped to the grinder's step. */
export function adjustGrind(spec: GrinderSpec, value: number, coarser: boolean, multiplier = 1): number {
  const delta = spec.adjustStep * multiplier
  const signed = coarser === spec.finerIsLower ? delta : -delta
  const snapped = roundHalfAway((value + signed) / spec.step) * spec.step
  return Math.max(0, snapped)
}

export interface WeightSample {
  /** Seconds since brew start. */
  t: number
  /** Grams on the scale. */
  w: number
}

export type TasteFeedback = 'perfect' | 'sour' | 'bitter' | 'weak' | 'strong' | 'astringent' | 'flat'
export const TASTE_FEEDBACK: TasteFeedback[] = ['perfect', 'sour', 'bitter', 'weak', 'strong', 'astringent', 'flat']
export const FEEDBACK_INFO: Record<TasteFeedback, { title: string; subtitle: string }> = {
  perfect: { title: 'Got the best out of it', subtitle: 'Nothing left to change: these settings become your reference' },
  sour: { title: 'Too sour', subtitle: 'Sharp, salty, thin, short finish' },
  bitter: { title: 'Too bitter', subtitle: 'Harsh, burnt, lingering bitterness' },
  weak: { title: 'Too weak', subtitle: 'Watery, lacking flavour' },
  strong: { title: 'Too strong', subtitle: 'Heavy, intense, muddy' },
  astringent: { title: 'Dry / astringent', subtitle: 'Drying, rough, mouth-puckering' },
  flat: { title: 'Flat / dull', subtitle: 'Lifeless, hollow, no sparkle' },
}

/** What can be scored one by one, by how strongly it came through (1–5). */
export type TasteAspect = 'aroma' | 'sweetness' | 'acidity' | 'body' | 'aftertaste'
export const TASTE_ASPECTS: TasteAspect[] = ['aroma', 'sweetness', 'acidity', 'body', 'aftertaste']
export const ASPECT_NAMES: Record<TasteAspect, string> = {
  aroma: 'Aroma', sweetness: 'Sweetness', acidity: 'Acidity', body: 'Body', aftertaste: 'Aftertaste',
}

/** How good the coffee itself is. A well brewed cup can still be nothing special. */
export type BeanVerdict = 'standout' | 'solid' | 'ordinary'
export const BEAN_VERDICTS: BeanVerdict[] = ['standout', 'solid', 'ordinary']
export const VERDICT_NAMES: Record<BeanVerdict, string> = { standout: 'Standout', solid: 'Solid', ordinary: 'Nothing special' }
export type BuyAgain = 'yes' | 'maybe' | 'no'
export const BUY_AGAIN: BuyAgain[] = ['yes', 'maybe', 'no']
export const BUY_AGAIN_NAMES: Record<BuyAgain, string> = { yes: 'Buy again', maybe: 'Maybe', no: 'Not again' }

export interface Bean {
  id: string
  name: string
  roaster: string
  origin: string
  varietal: string
  process: ProcessMethod
  roastLevel: RoastLevel
  /** Epoch millis. */
  roastDate: number | null
  tastingNotes: string
  notes: string
  bagWeight: number
  remaining: number
  isArchived: boolean
  /** In the freezer since then: the roast date no longer counts. */
  frozenAt?: number | null
  /** What you think of the coffee itself, whatever single cups were like. */
  verdict?: BeanVerdict | null
  buyAgain?: BuyAgain | null
  createdAt: number
  /** Where an imported bean came from, e.g. "beanconqueror:<uuid>". */
  externalId?: string | null
}

export const newBean = (fields: Partial<Bean> = {}): Bean => ({
  id: newId(), name: '', roaster: '', origin: '', varietal: '', process: 'washed', roastLevel: 'light', roastDate: null,
  tastingNotes: '', notes: '', bagWeight: 250, remaining: 250, isArchived: false, createdAt: Date.now(), ...fields,
})

export const beanDisplayName = (bean: Bean): string => (bean.roaster ? `${bean.name} · ${bean.roaster}` : bean.name)

type Aging = Pick<Bean, 'roastDate' | 'frozenAt'>

/** Null without a roast date, and once the beans are in the freezer: they hardly age there. */
export const daysOffRoast = ({ roastDate, frozenAt }: Aging, now = Date.now()): number | null =>
  roastDate == null || (frozenAt != null && now >= frozenAt) ? null : Math.floor((now - roastDate) / 86_400_000)

/** "Frozen", "Ready in 9 days" or "16 d off roast"; null without a roast date. */
export function beanAgeText(bean: Aging): string | null {
  const days = daysOffRoast(bean)
  return bean.frozenAt != null ? 'Frozen' : days != null ? ageText(days) : null
}

export interface WaterProfile {
  id: string
  name: string
  hardness: number
  alkalinity: number
  magnesiumShare?: number
  notes?: string
}

export interface Equipment {
  id: string
  name: string
  type: EquipmentType
  notes: string
  /** Brewers only. */
  method: BrewMethod | null
  /** Filters only: flow speed of the paper. */
  filterFlow: FilterFlow | null
  /** Filters only: roast level the paper is designed for (e.g. CAFEC roast-specific papers). */
  idealRoast: RoastLevel | null
  /** Grinders only: adjustment scale. */
  grinder: GrinderSpec
  /** Water gear only: water minerals profile. */
  waterProfile?: WaterProfile | null
  createdAt: number
  /** Where imported gear came from, e.g. "beanconqueror:<uuid>". */
  externalId?: string | null
}

export function equipmentSubtitle(item: Equipment): string {
  switch (item.type) {
    case 'filter':
      return [item.filterFlow && `${item.filterFlow[0].toUpperCase()}${item.filterFlow.slice(1)} flow`,
        item.idealRoast && `for ${ROAST_NAMES[item.idealRoast].toLowerCase()} roasts`].filter(Boolean).join(' · ')
    case 'grinder':
      return `Adjust in steps of ${formatGrindDelta(item.grinder, item.grinder.adjustStep)}` +
        (item.grinder.rangeNote ? ` · pour-over ${item.grinder.rangeNote}` : '')
    case 'brewer': {
      const names: Record<string, string> = { v60: 'V60', switch: 'Hario Switch', kalita: 'Flat bottom', universal: 'Any pour-over', espresso: 'Espresso' }
      return item.method ? names[item.method] : ''
    }
    default:
      return item.notes
  }
}

export interface Brew {
  id: string
  date: number
  recipeId: string
  recipeName: string
  /** Snapshot of the (scaled) recipe used. */
  recipe: Recipe | null
  dose: number
  targetWater: number
  finalWeight: number
  totalTime: number
  waterTemp: number
  /** Free-text grind (used when no grinder is selected). */
  grindSetting: string
  /** Numeric grind on the selected grinder's scale. */
  grindValue: number | null
  /** Grind suggested by the analysis after reviewing. Pre-filled next time. */
  suggestedGrind: number | null
  brewerId: string | null
  brewerName: string
  grinderId: string | null
  grinderName: string
  grinderSpec: GrinderSpec | null
  filterId: string | null
  filterName: string
  filterFlow: FilterFlow | null
  filterIdealRoast: RoastLevel | null
  beanId: string | null
  usedScale: boolean
  /** Whole stars (rounded down), 0 = not rated. Read and write the rating with `brewScore` and `withScore`. */
  rating: number
  /** The same rating in half stars; missing for brews rated before half stars existed. */
  stars?: number | null
  tasteScores?: Partial<Record<TasteAspect, number>> | null
  feedback: TasteFeedback[]
  notes: string
  /** Refractometer reading: total dissolved solids (%). */
  tds?: number | null
  /** Actual weight of liquid in the cup (g) when weighed, else null. */
  drinkWeight?: number | null
  /** Water profile (gear of type water), optional. */
  waterId?: string | null
  waterName?: string | null
  /** Espresso profile used (machine profile ID or slug). */
  profileId?: string | null
  profileName?: string | null
  /** Where an imported brew came from, e.g. "beanconqueror:<uuid>". Prevents duplicates on re-import. */
  externalId: string | null
}

/** Espresso: one reading from the machine or pressure sensor during a shot (stored per brew, like the weight curve). */
export interface MachineSample {
  /** Seconds since the shot started. */
  t: number
  /** Pressure in bar. */
  p: number
  /** Brew temperature in °C. */
  c?: number | null
  /** Pump flow in ml/s. */
  f?: number | null
}

export const brewRatio = (brew: Brew): number => (brew.dose > 0 ? brew.finalWeight / brew.dose : 0)
export const isReviewed = (brew: Brew): boolean => brew.rating > 0 || brew.feedback.length > 0 || Object.keys(brew.tasteScores ?? {}).length > 0

/** Whole stars for an exact rating: 4.5 → 4, and 0.5 → 1 so it still counts as rated. */
export const wholeStars = (stars: number): number => (stars > 0 ? Math.max(Math.floor(stars), 1) : 0)
export const snappedStars = (value: number): number => (value > 0 ? Math.min(Math.max(Math.round(value * 10) / 10, 0.5), 5) : 0)
/** The exact rating (tenths), 0 = not rated. Whole stars win when both don't belong together. */
export const brewScore = (brew: Pick<Brew, 'rating' | 'stars'>): number =>
  (brew.stars != null && brew.stars > 0 && wholeStars(brew.stars) === brew.rating ? brew.stars : brew.rating)
export const withScore = (brew: Brew, score: number): Brew => {
  const stars = snappedStars(score)
  return { ...brew, rating: wholeStars(stars), stars: stars || null }
}
export function scoreWord(score: number): string {
  if (score < 0.5) return 'Tap or slide to rate'
  if (score < 1.5) return 'Not for me'
  if (score < 2.5) return 'Below average'
  if (score < 3.5) return 'Decent'
  if (score < 4.5) return 'Good'
  return score < 5 ? 'Great' : 'Outstanding'
}
export const grindDisplay = (brew: Brew): string =>
  brew.grindValue != null ? formatGrind(brew.grinderSpec ?? defaultGrinderSpec(), brew.grindValue) : brew.grindSetting

/** Everything the app stores (weight curves are stored separately, one record per brew). */
/** A brew in "Recently deleted" (domain/trash.ts). */
export interface DeletedBrew {
  brew: Brew
  deletedAt: number
  /** Its coffee went back into the bag. */
  putBack: boolean
}

export interface AppData {
  version: number
  beans: Bean[]
  equipment: Equipment[]
  brews: Brew[]
  customRecipes: Recipe[]
  deletedBrews: DeletedBrew[]
}

export const emptyAppData = (): AppData => ({ version: 1, beans: [], equipment: [], brews: [], customRecipes: [], deletedBrews: [] })

export type MachineKind = 'none' | 'gaggimate' | 'decent' | 'laMarzocco' | 'demo'
export const MACHINE_KINDS: MachineKind[] = ['none', 'gaggimate', 'decent', 'laMarzocco', 'demo']

export const MACHINE_TITLES: Record<MachineKind, string> = {
  none: 'None',
  gaggimate: 'GaggiMate',
  decent: 'Decent DE1',
  laMarzocco: 'La Marzocco',
  demo: 'Demo machine',
}

export type MachineCapability = 'profiles' | 'temperatureNudge' | 'machineScale' | 'startStop' | 'power'

export const MACHINE_CAPABILITIES: Record<MachineKind, Set<MachineCapability>> = {
  none: new Set(),
  gaggimate: new Set(['profiles', 'temperatureNudge', 'machineScale', 'startStop']),
  demo: new Set(['profiles', 'temperatureNudge', 'machineScale', 'startStop']),
  decent: new Set(['startStop']),
  laMarzocco: new Set(['power', 'temperatureNudge']),
}

export function suggestMachineKind(brewerName: string): MachineKind | null {
  const lower = brewerName.toLowerCase()
  if (lower.includes('gaggimate')) return 'gaggimate'
  if (lower.includes('decent')) return 'decent'
  if (lower.includes('marzocco')) return 'laMarzocco'
  return null
}

export type MachineMode = 'standby' | 'brew' | 'steam' | 'water' | 'grind'

export interface MachineProfileSummary {
  id: string
  label: string
  name?: string
  author?: string
  notes?: string
  isSelected: boolean
  isFavorite: boolean
  isBrewCurves: boolean
  recipe: Recipe | null
}

export interface MachineStatus {
  connected: boolean
  online: boolean
  temperature: number | null
  targetTemperature: number | null
  pressure: number | null
  targetPressure: number | null
  flow: number | null
  weight: number | null
  mode: number | null
  profile: string | null
  hasPressure: boolean | null
  processActive: boolean
  processKind: string | null
  processLabel: string | null
  processIsUtility: boolean
  scaleConnected: boolean
  systemState: string | null
  systemMessage: string | null
  capabilities: MachineCapability[]
  deviceKind?: MachineKind
  deviceName?: string
  profiles?: MachineProfileSummary[]
  selectedProfileId?: string | null
}

export const emptyMachineStatus = (): MachineStatus => ({
  connected: false,
  online: false,
  temperature: null,
  targetTemperature: null,
  pressure: null,
  targetPressure: null,
  flow: null,
  weight: null,
  mode: null,
  profile: null,
  hasPressure: null,
  processActive: false,
  processKind: null,
  processLabel: null,
  processIsUtility: false,
  scaleConnected: false,
  systemState: null,
  systemMessage: null,
  capabilities: [],
  deviceKind: 'none',
})

export function machineReadsPressure(kind: MachineKind, status: { hasPressure?: boolean | null }): boolean {
  return kind !== 'none' && kind !== 'laMarzocco' && status.hasPressure !== false
}

export function machineCanControl(kind: MachineKind, isConnected: boolean): boolean {
  return MACHINE_CAPABILITIES[kind].has('startStop') && isConnected
}

export type PingLeadMode = 'auto' | 'fixed'

/** How the brew cues sound. */
export const SOUND_THEMES = ['chime', 'marimba', 'bowl', 'soft', 'digital'] as const
export type SoundTheme = (typeof SOUND_THEMES)[number]
export const SOUND_THEME_NAMES: Record<SoundTheme, string> = {
  chime: 'Chime', marimba: 'Marimba', bowl: 'Singing bowl', soft: 'Soft', digital: 'Digital',
}

export interface AppSettings {
  autoStartThreshold: number
  pingLeadMode: PingLeadMode
  pingLeadGrams: number
  reactionTime: number
  soundEnabled: boolean
  hapticsEnabled: boolean
  soundVolume: number
  soundTheme: SoundTheme
  silentModeSound: boolean
  countdownTicks: boolean
  /** With a scale, a brew starts by weighing the beans (can be skipped). */
  weighBeansFirst: boolean
  /** Show "rinse the paper" in the preparation steps (pour-over). */
  rinsePaper: boolean
  finishPing: boolean
  keepAwake: boolean
  onboardingDone: boolean
  setupBannerDismissed: boolean
  quickWeighAutoStart: boolean
  chartShowsFlow: boolean
  demoScale: boolean
  /** Download new and updated recipes every few hours. */
  onlineRecipes: boolean
  machineKind: MachineKind
  machineHost: string
  pressureEnabled: boolean
  pressureDemo: boolean
  brewMode: 'filter' | 'espresso'
  /** Shows the TDS fields. null: never chosen, then only when a brew already has a reading (`showsRefractometer`). */
  refractometer: boolean | null
  /** The finished beans are folded away. */
  finishedFolded: boolean
  /** The festive look (domain/season.ts): all of it, then its parts. */
  seasonal: boolean
  seasonTheme: Season | 'auto'
  seasonHats: boolean
  seasonFalling: boolean
  seasonTaps: boolean
  /** Suggests a bag for today on the Brew tab (domain/dailyBean.ts). */
  dailyBean: boolean
  /** `pickMoment` of the suggestion that was taken or dismissed. */
  dailyBeanDone: string
  autoStopShot: boolean
  shotStopLag: number
  voicePrompts: boolean
  voiceAnnounceAhead: boolean
  valveCountdown: boolean
  decentDeviceId: string
  laMarzoccoUser: string
  laMarzoccoPassword: string
  laMarzoccoSerial: string
}

export const DEFAULT_SETTINGS: AppSettings = {
  autoStartThreshold: 1.5,
  pingLeadMode: 'auto',
  pingLeadGrams: 3,
  reactionTime: 0.6,
  soundEnabled: true,
  hapticsEnabled: true,
  soundVolume: 0.8,
  soundTheme: 'chime',
  silentModeSound: true,
  countdownTicks: false,
  weighBeansFirst: true,
  rinsePaper: true,
  finishPing: true,
  keepAwake: true,
  onboardingDone: false,
  setupBannerDismissed: false,
  quickWeighAutoStart: true,
  chartShowsFlow: true,
  demoScale: false,
  onlineRecipes: true,
  machineKind: 'none',
  machineHost: 'gaggimate.local',
  pressureEnabled: false,
  pressureDemo: false,
  brewMode: 'filter',
  refractometer: null,
  finishedFolded: false,
  seasonal: true,
  seasonTheme: 'auto',
  seasonHats: true,
  seasonFalling: true,
  seasonTaps: true,
  dailyBean: true,
  dailyBeanDone: '',
  autoStopShot: true,
  shotStopLag: 1.0,
  voicePrompts: false,
  voiceAnnounceAhead: true,
  valveCountdown: true,
  decentDeviceId: '',
  laMarzoccoUser: '',
  laMarzoccoPassword: '',
  laMarzoccoSerial: '',
}
