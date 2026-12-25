import { type Bean, type Brew, type Equipment, type MachineSample, type WeightSample, brewRatio, brewScore, daysOffRoast, formatGrind, isReviewed } from '../domain/models'
import { num, tr } from '../domain/lang'
import { Extraction } from '../domain/extraction'
import { PRESET_RECIPES } from '../domain/library'
import type { Recipe } from '../domain/recipe'
import { type AnalysisInput, type BrewAnalysis, type GrinderContext, analyze } from './analyzer'
import { despiked } from './weightCleanup'

// Port of BrewAnalysis+Brew.swift / GrindRecommender.kt.

/** Earlier brews of the same bean on the same grinder, newest first. */
export function relatedHistory(brew: Brew, brews: Brew[]): Brew[] {
  if (brew.beanId == null) return []
  return brews
    .filter((b) => b.id !== brew.id && b.beanId === brew.beanId && b.grinderId === brew.grinderId && b.date < brew.date)
    .sort((a, b) => b.date - a.date)
}

/** Days off roast at the time of brewing. */
export const brewDaysOffRoast = (brew: Brew, bean: Bean | null): number | null =>
  bean ? daysOffRoast(bean, brew.date) : null

export function analysisInput(brew: Brew, allBrews: Brew[], bean: Bean | null, samples: WeightSample[], machine: MachineSample[] = [],
  alternatives: Recipe[] = PRESET_RECIPES): AnalysisInput | null {
  if (!brew.recipe) return null
  const grinder: GrinderContext | null = brew.grinderSpec
    ? { name: brew.grinderName || tr('grinder'), spec: brew.grinderSpec, currentValue: brew.grindValue }
    : null
  return {
    recipe: brew.recipe, samples: despiked(samples), usedScale: brew.usedScale, totalTime: brew.totalTime, finalWeight: brew.finalWeight,
    dose: brew.dose, waterTemp: brew.waterTemp, roastLevel: bean?.roastLevel ?? null, daysOffRoast: brewDaysOffRoast(brew, bean),
    filterName: brew.filterName, filterFlow: brew.filterFlow, filterIdealRoast: brew.filterIdealRoast, grinder,
    feedback: brew.feedback,
    history: relatedHistory(brew, allBrews).map((b) => ({
      date: b.date, recipeId: b.recipeId, grindValue: b.grindValue, rating: brewScore(b), feedback: b.feedback, totalTime: b.totalTime,
      waterTemp: b.waterTemp, ratio: brewRatio(b),
    })),
    machine,
    alternatives,
    score: brewScore(brew),
    tasteScores: brew.tasteScores ?? {},
    process: bean?.process ?? null,
    extraction: brew.tds != null && brew.tds > 0
      ? Extraction.yield(brew.tds, brew.beverageWeight ?? Extraction.estimatedBeverage(brew.finalWeight, brew.dose, brew.recipe.method === 'espresso'), brew.dose) : null,
    tds: brew.tds || null,
    waterLogged: brew.waterId != null,
    elsewhere: allBrews
      .filter((b) => b.id !== brew.id && b.beanId !== brew.beanId && b.feedback.length > 0 && b.date < brew.date
        && (b.recipe?.method === 'espresso') === (brew.recipe?.method === 'espresso'))
      .sort((a, b) => b.date - a.date).slice(0, 8).map((b) => b.feedback),
  }
}

export function analyzeBrew(brew: Brew, allBrews: Brew[], bean: Bean | null, samples: WeightSample[], machine: MachineSample[] = [],
  alternatives: Recipe[] = PRESET_RECIPES): BrewAnalysis | null {
  const input = analysisInput(brew, allBrews, bean, samples, machine, alternatives)
  return input ? analyze(input) : null
}

/** The last brew of this bean with this recipe, when its review left something to improve. */
export function lastToImprove(beanId: string | null, recipeId: string, brews: Brew[]): Brew | null {
  if (beanId == null) return null
  const last = brews.filter((b) => b.beanId === beanId && b.recipeId === recipeId).reduce<Brew | null>((a, b) => (a == null || b.date > a.date ? b : a), null)
  return last && isReviewed(last) && !last.feedback.includes('perfect') ? last : null
}

export interface GrindRecommendation { value: number; reason: string }

/** Picks a starting grind for the next brew from your own history. */
export function recommendGrind(beanId: string | null, grinder: Equipment | null, recipeId: string, brews: Brew[]): GrindRecommendation | null {
  if (!grinder) return null
  const spec = grinder.grinder
  const sameGrinder = brews.filter((b) => b.grinderId === grinder.id && b.grindValue != null).sort((a, b) => b.date - a.date)

  // Reference brew → its grind. Reviewed with a suggestion → the suggestion. Otherwise → last grind.
  const fromPool = (pool: Brew[], scope: 'bean' | 'recipe'): GrindRecommendation | null => {
    const last = pool[0]
    if (!last || last.grindValue == null) return null
    if (last.feedback.includes('perfect') || last.rating >= 5) return { value: last.grindValue, reason: tr(`start-grind.reference-${scope}`) }
    if (last.suggestedGrind != null && last.suggestedGrind !== last.grindValue) {
      return { value: last.suggestedGrind, reason: tr(`start-grind.suggested-${scope}`, { from: formatGrind(spec, last.grindValue), to: formatGrind(spec, last.suggestedGrind) }) }
    }
    const best = pool.filter((b) => brewScore(b) >= 4).reduce<Brew | null>((top, b) => (top == null || brewScore(b) > brewScore(top) ? b : top), null)
    if (best?.grindValue != null) return { value: best.grindValue, reason: tr(`start-grind.best-${scope}`, { stars: num(String(brewScore(best))) }) }
    return { value: last.grindValue, reason: tr(`start-grind.last-${scope}`) }
  }

  if (beanId != null) {
    const sameBean = sameGrinder.filter((b) => b.beanId === beanId)
    const sameRecipe = sameBean.filter((b) => b.recipeId === recipeId)
    const result = fromPool(sameRecipe.length ? sameRecipe : sameBean, 'bean')
    if (result) return result
  }
  const result = fromPool(sameGrinder.filter((b) => b.recipeId === recipeId), 'recipe')
  if (result) return result
  const last = sameGrinder[0]
  return last?.grindValue != null ? { value: last.grindValue, reason: tr('start-grind.last-grinder') } : null
}
