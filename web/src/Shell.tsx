import { BookOpen, Droplet, Leaf, List, Wrench } from 'lucide-react'
import { useEffect, useLayoutEffect, useRef, useState, useSyncExternalStore } from 'react'
import { espressoSetup, historyDepth, machine, navigate, recipeFeed, repository, restoredScrollY, settings, setup, useRoute } from './app'
import { requestPersistentStorage } from './data/db'
import { tr } from './domain/lang'
import { BeanEditor, BeanList } from './screens/Beans'
import { BrewDetail } from './screens/BrewDetail'
import { BrewEditor } from './screens/BrewEditor'
import { BrewSetupScreen } from './screens/BrewSetup'
import { EquipmentEditor, GearScreen, PresetPicker, SettingsScreen } from './screens/Gear'
import { Journal } from './screens/Journal'
import { LiveBrew } from './screens/LiveBrew'
import { Onboarding } from './screens/Onboarding'
import { QuickWeigh } from './screens/QuickWeigh'
import { RecipeDetail, RecipeEditor, RecipeList, RecipePicker } from './screens/Recipes'
import { ExtractionCalculatorScreen, GrindConverterScreen, WaterCalculatorScreen } from './screens/Tools'
import { LoadError, SaveNotice } from './ui/storage'
import { RecentlyDeleted, UndoBar } from './ui/trash'

const TABS = [
  { path: '/brew', get label() { return tr('Brew') }, icon: Droplet },
  { path: '/recipes', get label() { return tr('Recipes') }, icon: BookOpen },
  { path: '/journal', get label() { return tr('Journal') }, icon: List },
  { path: '/beans', get label() { return tr('Beans') }, icon: Leaf },
  { path: '/gear', get label() { return tr('Gear') }, icon: Wrench },
]

/** Route switch + tab bar. (Not called App.tsx: it would clash with app.ts on case-insensitive file systems.) */
export function Shell() {
  const [loaded, setLoaded] = useState(false)
  const [loadError, setLoadError] = useState<string | null>(null)
  const route = useRoute()
  const language = useSyncExternalStore(settings.subscribe, () => settings.get().language)

  const load = () => {
    setLoadError(null)
    repository.load().then(() => {
      setup.restore()
      espressoSetup.restore()
      setLoaded(true)
      void requestPersistentStorage()
      if (!settings.get().onboardingDone && !window.location.hash.startsWith('#/onboarding')) navigate('/onboarding', true)
      machine.start()
      void recipeFeed.syncIfNeeded()
    }, (error: unknown) => setLoadError(error instanceof Error && error.message ? error.message : String(error)))
  }

  useEffect(() => {
    load()
    // Check the online recipe list again when the app comes back to the foreground (at most every 6 hours).
    const onVisible = () => { if (document.visibilityState === 'visible') void recipeFeed.syncIfNeeded() }
    document.addEventListener('visibilitychange', onVisible)
    return () => document.removeEventListener('visibilitychange', onVisible)
  }, [])

  // Each screen starts at the top; Back returns to where you were.
  useLayoutEffect(() => {
    window.scrollTo(0, restoredScrollY())
  }, [route, loaded])

  // Tabs come in from their side, a deeper screen from the right and Back from the left.
  const position = historyDepth() * 10 + TABS.findIndex((t) => t.path === route.path)
  const last = useRef({ path: route.path, position, direction: 'none' })
  if (last.current.path !== route.path) {
    last.current = { path: route.path, position, direction: position >= last.current.position ? 'forward' : 'back' }
  }

  if (!loaded) return <div className="app" key={language}>{loadError != null && <LoadError message={loadError} onRetry={load} />}</div>

  const [first, second] = route.segments
  const isTab = TABS.some((t) => t.path === route.path)
  let screen
  switch (first) {
    case 'onboarding': screen = <Onboarding />; break
    case 'recipes': screen = <RecipeList />; break
    case 'journal': screen = <Journal />; break
    case 'deleted': screen = <RecentlyDeleted />; break
    case 'beans': screen = <BeanList />; break
    case 'gear': screen = <GearScreen />; break
    case 'weigh': screen = <QuickWeigh />; break
    case 'live': screen = <LiveBrew />; break
    case 'recipe-picker': screen = <RecipePicker />; break
    case 'presets': screen = <PresetPicker />; break
    case 'settings': screen = <SettingsScreen />; break
    case 'brews': screen = <BrewDetail key={second} brewId={second ?? ''} isNew={route.query.get('new') === '1'} />; break
    case 'brew-edit': screen = <BrewEditor key={second} brewId={second ?? ''} />; break
    case 'recipe': screen = <RecipeDetail key={second} recipeId={second ?? ''} />; break
    case 'recipe-edit': screen = <RecipeEditor key={second} recipeId={second ?? 'new'} duplicate={route.query.get('dup') === '1'} />; break
    case 'bean': screen = <BeanEditor key={second} beanId={second ?? 'new'} />; break
    case 'equipment': screen = <EquipmentEditor key={second} itemId={second ?? 'new'} />; break
    case 'tools': {
      if (second === 'water') screen = <WaterCalculatorScreen />
      else if (second === 'grind') screen = <GrindConverterScreen />
      else screen = <ExtractionCalculatorScreen />
      break
    }
    default: screen = <BrewSetupScreen />
  }

  // Another language builds every screen again. A running brew isn't touched: it lives in app.ts.
  return (
    <div className="app" key={language}>
      <SaveNotice />
      <div key={route.path} className={`page ${last.current.direction}`}>{screen}</div>
      <UndoBar />
      {isTab && (
        <nav className="tabbar" aria-label={tr('Main|navigation')}>
          {TABS.map((tab) => {
            const Icon = tab.icon
            return (
              <button key={tab.path} className={route.path === tab.path ? 'active' : ''} onClick={() => navigate(tab.path, true)}
                aria-current={route.path === tab.path ? 'page' : undefined}>
                <Icon size={22} fill={route.path === tab.path ? 'currentColor' : 'none'} fillOpacity={0.25} />
                {tab.label}
              </button>
            )
          })}
        </nav>
      )}
    </div>
  )
}
