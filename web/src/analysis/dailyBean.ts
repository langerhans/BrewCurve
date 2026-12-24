// Which bag on the shelf to open today, and why. Mirrors BrewCurve/Analysis/DailyBean.swift and
// android/app …/analysis/DailyBean.kt: same weights, same texts.
import { REST_DAYS, beanPhase } from '../domain/beanAge'
import { num1, tr } from '../domain/lang'
import { beanDisplayName, brewScore, daysOffRoast, type Bean, type Brew, type ProcessMethod } from '../domain/models'

export interface BeanPick { bean: Bean; reasons: string[] }

const DECAF = /decaf|entkoffein|koffeinfrei/i
const DAY = 86_400_000
/** Null for "other": there is no word for it. */
function processChange(process: ProcessMethod, n: number): string | null {
  switch (process) {
    case 'washed': return tr('A change after {n} washed coffees', { n })
    case 'natural': return tr('A change after {n} natural coffees', { n })
    case 'honey': return tr('A change after {n} honey coffees', { n })
    case 'anaerobic': return tr('A change after {n} anaerobic coffees', { n })
    default: return null
  }
}

const isEspresso = (brew: Brew): boolean => brew.recipe?.method === 'espresso'

/** The beans worth brewing now, the best first. Empty without a real choice (fewer than two bags with enough left).
 * Beans that still rest are never offered. */
export function dailyBeans(beans: Bean[], brews: Brew[], espresso: boolean, now: Date): BeanPick[] {
  const history = [...brews].sort((a, b) => b.date - a.date)
  const dose = history.find((b) => isEspresso(b) === espresso && b.dose > 0)?.dose ?? (espresso ? 18 : 15)
  const shelf = beans.filter((b) => !b.isArchived && b.remaining >= dose)
  if (shelf.length < 2) return []

  const beanOf = new Map(beans.map((b) => [b.id, b]))
  const recent = history.flatMap((b) => (b.beanId && beanOf.has(b.beanId) ? [beanOf.get(b.beanId)!] : []))
  const last = recent[0]
  const run = (same: (bean: Bean) => boolean) => { const end = recent.findIndex((b) => !same(b)); return end < 0 ? recent.length : end }
  const sameBean = last ? run((b) => b.id === last.id) : 0
  const sameProcess = last ? run((b) => b.process === last.process) : 0
  const hour = now.getHours(), weekend = now.getDay() === 0 || now.getDay() === 6

  return shelf.filter((bean) => { const days = daysOffRoast(bean, now.getTime()); return days == null || beanPhase(days) !== 'resting' }).map((bean) => {
    const reasons: { weight: number; text: string }[] = []
    let score = 0
    const add = (weight: number, text?: string) => { score += weight; if (text) reasons.push({ weight, text }) }

    const cups = history.filter((b) => b.beanId === bean.id)
    const decaf = DECAF.test(`${bean.name} ${bean.varietal} ${bean.tastingNotes} ${bean.notes}`)
    if (decaf && hour >= 17) add(60, tr('Decaf for the evening'))
    else if (decaf) add(-30)

    if (bean.remaining < dose * 2) add(45, tr('Enough for one last cup'))
    const days = daysOffRoast(bean, now.getTime())
    if (days != null) {
      if (beanPhase(days) === 'old') add(35, tr('Drink it soon, {n} days off roast', { n: days }))
      else if (days < REST_DAYS + 7) add(40, tr('Rested {n} days, ready now', { n: days }))
      else add(25, tr('In its prime, {n} days off roast', { n: days }))
    }

    if (cups.length === 0) add(weekend ? 45 : 30, tr(weekend ? 'Weekend, time to open a new one' : "You haven't tried it yet"))
    else {
      const ago = Math.floor((now.getTime() - cups[0].date) / DAY)
      if (ago >= 7) add(20, tr('You last had it {n} days ago', { n: ago }))
    }

    const change = last && sameProcess >= 3 && bean.process !== last.process ? processChange(last.process, sameProcess) : null
    if (last && bean.id === last.id) add(-40)
    else if (change) add(40, change)
    else if (last && sameBean >= 3) add(30, tr('A change after {n} cups of {bean}', { n: sameBean, bean: last.name }))

    const rated = cups.map(brewScore).filter((s) => s > 0)
    const average = rated.reduce((sum, s) => sum + s, 0) / Math.max(rated.length, 1)
    if (bean.verdict === 'standout' || (rated.length >= 2 && average >= 4.3)) {
      add(20, rated.length ? tr('One of your best, {n} stars', { n: num1(average) }) : tr('One of your best'))
    } else if (bean.buyAgain === 'no' || (rated.length >= 2 && average < 2.8)) add(-25)

    const here = cups.filter((b) => isEspresso(b) === espresso).length
    if (cups.length >= 2 && here === 0) add(-30)
    else if (here === 0 && bean.roastLevel === (espresso ? 'light' : 'dark')) add(-15)
    if (!weekend && hour >= 5 && hour < 10 && here >= 2 && average >= 3.5) add(12, tr('Dialed in, quick for the morning'))

    reasons.sort((a, b) => b.weight - a.weight)
    return { bean, score, reasons: reasons.slice(0, 2).map((r) => r.text) }
  })
    .filter((p) => p.score > 0 && p.reasons.length > 0)
    .sort((a, b) => b.score - a.score || beanDisplayName(a.bean).localeCompare(beanDisplayName(b.bean)))
    .map(({ bean, reasons }) => ({ bean, reasons }))
}

/** "2026-12-24#1": a pick stays taken or dismissed until the next cup or the next day. */
export function pickMoment(brews: Brew[], now: Date): string {
  const day = now.toDateString()
  return `${day}#${brews.filter((b) => new Date(b.date).toDateString() === day).length}`
}
