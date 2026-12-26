import { useEffect, useState } from 'react'
import { SoundPlayer, WakeLock } from './audio/sound'
import { VoicePrompter } from './audio/voicePrompter'
import type { BrewCue, BrewSession } from './brewing/brewSession'
import { Repository } from './data/repository'
import { SettingsStore } from './data/settings'
import { BrewSetup } from './data/setup'
import { RecipeFeed } from './data/recipeFeed'
import { tr } from './domain/lang'
import type { Equipment } from './domain/models'
import type { BrewMethod, Recipe } from './domain/recipe'
import { MachineManager } from './machine/machineManager'
import { PressureMonitor } from './scale/pressure'
import { ScaleManager } from './scale/scaleManager'

/** Everything the brew needs, frozen when "Start brew" is pressed. */
export interface BrewConfig {
  recipe: Recipe
  /** The dose the recipe was written for; its notes still name those amounts. */
  recipeDose?: number
  dose: number
  waterTemp: number
  beanId: string | null
  brewer: Equipment | null
  grinder: Equipment | null
  filter: Equipment | null
  grindValue: number | null
  grindText: string
  water?: Equipment | null
  profileId?: string | null
  profileName?: string | null
}

// App-wide singletons (simple manual wiring).
export const settings = new SettingsStore()
export const repository = new Repository()
export const scale = new ScaleManager(settings.get().demoScale, (enabled) => settings.change((s) => ({ ...s, demoScale: enabled })))
export const machine = new MachineManager(settings.get().machineKind, settings.get().machineHost,
  (machineKind, machineHost) => settings.change((s) => ({ ...s, machineKind, machineHost })))
export const pressure = new PressureMonitor(settings.get().pressureEnabled, settings.get().pressureDemo,
  (pressureEnabled, pressureDemo) => settings.change((s) => ({ ...s, pressureEnabled, pressureDemo })))
export const sound = new SoundPlayer(() => settings.get())
export const voice = new VoicePrompter()
export const wakeLock = new WakeLock()
/** Built-in recipes, kept up to date by the online recipe list. */
export const recipeFeed = new RecipeFeed(() => settings.get().onlineRecipes)
export const presetRecipes = (): Recipe[] => recipeFeed.presets.get()
export const allRecipes = (): Recipe[] => [...repository.data.get().customRecipes, ...presetRecipes()]
export const setup = new BrewSetup(allRecipes, 'filter')
export const espressoSetup = new BrewSetup(allRecipes, 'espresso')
/** Extraction fields only for those who own a refractometer: switched on in Settings or the setup, or already used. */
export const showsRefractometer = (): boolean =>
  settings.get().refractometer ?? repository.data.get().brews.some((b) => b.tds != null)

export const activeSetup = (): BrewSetup => (settings.get().brewMode === 'espresso' ? espressoSetup : setup)
/** The setup for this method; the Brew tab switches to it. */
export function openSetup(method: BrewMethod | null | undefined): BrewSetup {
  settings.change((s) => ({ ...s, brewMode: method === 'espresso' ? 'espresso' : 'filter' }))
  return activeSetup()
}

/** The live brew survives re-renders and navigation because it lives here. */
export const live: { brew: { config: BrewConfig; session: BrewSession } | null } = { brew: null }

export const cue = (c: BrewCue): void => sound.cue(c)

// MARK: - Hash router

export interface Route {
  path: string
  segments: string[]
  query: URLSearchParams
}

function parseHash(): Route {
  const hash = window.location.hash.replace(/^#/, '') || '/brew'
  const [path, search = ''] = hash.split('?')
  return { path, segments: path.split('/').filter(Boolean), query: new URLSearchParams(search) }
}

/** History depth of the live screen, to return to it. */
let liveDepth = 0

/** Back (button or swipe) during a brew asks like X does. "Cancel" returns to the brew, which keeps running. */
function staysInBrew(next: Route): boolean {
  if (!live.brew) return false
  if (next.path === '/live') {
    liveDepth = historyState().depth
    return false
  }
  if (live.brew.session.phase === 'brewing' && !window.confirm(tr('Discard this brew?'))) {
    // Never go(0), which would reload the page.
    window.history.go(liveDepth - historyState().depth || -1)
    return true
  }
  live.brew.session.discard()
  live.brew = null
  return false
}

export function useRoute(): Route {
  const [route, setRoute] = useState(parseHash)
  useEffect(() => {
    const onChange = () => {
      const next = parseHash()
      if (!staysInBrew(next)) setRoute(next)
    }
    window.addEventListener('hashchange', onChange)
    return () => window.removeEventListener('hashchange', onChange)
  }, [])
  return route
}

/** Per history entry: how many in-app screens lie below it, and where the screen was scrolled. */
interface HistoryState { depth: number; scrollY: number }
const historyState = (): HistoryState => {
  const state = window.history.state as Partial<HistoryState> | null
  return { depth: typeof state?.depth === 'number' ? state.depth : 0, scrollY: typeof state?.scrollY === 'number' ? state.scrollY : 0 }
}
if (typeof window !== 'undefined' && 'scrollRestoration' in window.history) window.history.scrollRestoration = 'manual'

export function navigate(path: string, replace = false): void {
  const { depth } = historyState()
  if (replace) {
    window.history.replaceState({ depth, scrollY: 0 } satisfies HistoryState, '', `#${path}`)
  } else {
    // Remember the scroll position of the screen we leave, so Back returns to the same spot.
    window.history.replaceState({ depth, scrollY: window.scrollY } satisfies HistoryState, '')
    window.history.pushState({ depth: depth + 1, scrollY: 0 } satisfies HistoryState, '', `#${path}`)
  }
  window.dispatchEvent(new HashChangeEvent('hashchange'))
}

/** Back within the app; never leaves it (e.g. after opening a deep link), falls back to a tab instead. */
export function goBack(fallback = '/brew', steps = 1): void {
  if (historyState().depth >= steps) window.history.go(-steps)
  else navigate(fallback, true)
}

export const historyDepth = (): number => historyState().depth

/** Scroll position to show after a route change: top for new screens, the remembered spot after Back. */
export const restoredScrollY = (): number => historyState().scrollY
