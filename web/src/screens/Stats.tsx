import { ArrowDownRight, ArrowRight, ArrowUpRight, Sparkles, BookOpen, ChartColumn, Coffee, Droplet, Leaf, Star } from 'lucide-react'
import { useMemo, useState } from 'react'
import { repository, showsRefractometer } from '../app'
import { BrewStats, type StatsGroup, type StatsPoint, type StatsSummary, type StatsTrend, type StatsWeek } from '../analysis/brewStats'
import { useStore } from '../data/store'
import { formatDate, mmss } from '../domain/format'
import { locale, num, num1, tr } from '../domain/lang'
import { CapsuleSwitch, Card, SectionHeader, Stat } from '../ui/components'

export function StatsScreen() {
  const data = useStore(repository.data)
  const [method, setMethod] = useState<'pourOver' | 'espresso'>('pourOver')
  const [rangeDays, setRangeDays] = useState<number>(90)

  const espresso = method === 'espresso'
  const beansMap = useMemo(() => new Map(data.beans.map((b) => [b.id, b.name])), [data.beans])

  const summary: StatsSummary = useMemo(() => {
    const entries = data.brews.map((b) => BrewStats.fromBrew(b, b.beanId ? beansMap.get(b.beanId) ?? '' : ''))
    const now = Date.now()
    const since = rangeDays > 0 ? now - rangeDays * 86_400_000 : null
    return BrewStats.summary(entries, espresso, since, now)
  }, [data.brews, espresso, rangeDays, beansMap])

  return (
    <div className="stats-screen">
      <div className="stats-filters">
        <CapsuleSwitch
          fullWidth
          options={[
            { id: 'pourOver', title: tr('Pour-over'), icon: Droplet },
            { id: 'espresso', title: tr('Espresso'), icon: Coffee },
          ]}
          selected={method}
          onChange={(m) => setMethod(m as 'pourOver' | 'espresso')}
        />
        <CapsuleSwitch
          fullWidth
          options={[
            { id: '30', title: tr('30 days') },
            { id: '90', title: tr('90 days') },
            { id: '0', title: tr('All') },
          ]}
          selected={String(rangeDays)}
          onChange={(r) => setRangeDays(Number(r))}
        />
      </div>

      <Card>
        <div className="stats">
          <Stat value={String(summary.brews)} label={espresso ? tr('Shots') : tr('Brews')} />
          <Stat value={summary.averageRating != null ? `${num1(summary.averageRating)}★` : '–'} label={tr('Avg rating')} />
          <TrendStat trend={summary.trend} />
        </div>
      </Card>

      <SectionHeader title={tr('Activity')} icon={ChartColumn} tint="var(--sky)" />
      <Card>
        {summary.brews === 0 ? <EmptyStats /> : <WeeklyBrewsChart weeks={summary.weeks} />}
      </Card>

      <SectionHeader title={tr('Rating')} icon={Star} tint="var(--honey)" />
      <Card>
        {summary.brews === 0 ? <EmptyStats /> : <RatingTrendChart weeks={summary.weeks} trend={summary.trend} />}
      </Card>

      <SectionHeader title={espresso ? tr('Shots') : tr('Brewing|stats')} icon={espresso ? Coffee : Droplet} tint={espresso ? 'var(--mocha)' : 'var(--sky)'} />
      <Card>
        {summary.brews === 0 ? (
          <EmptyStats />
        ) : espresso ? (
          <EspressoStatsSection summary={summary} />
        ) : (
          <PourOverStatsSection summary={summary} />
        )}
      </Card>

      <SectionHeader title={tr('Beans')} icon={Leaf} tint="var(--leaf)" />
      <Card>
        <GroupList groups={summary.beans} showsBest={true} />
      </Card>

      <SectionHeader title={tr('Recipes')} icon={BookOpen} tint="var(--lagoon)" />
      <Card>
        <GroupList groups={summary.recipes} showsBest={false} />
      </Card>
    </div>
  )
}

function TrendStat({ trend }: { trend: StatsTrend | null }) {
  if (!trend) return <Stat value="–" label={tr('Trend')} />
  const icon = trend === 'improving' ? ArrowUpRight : trend === 'steady' ? ArrowRight : ArrowDownRight
  const title = trend === 'improving' ? tr('Improving') : trend === 'steady' ? tr('Steady') : tr('Declining')
  return <Stat value={title} label={tr('Trend')} icon={icon} />
}

function PourOverStatsSection({ summary }: { summary: StatsSummary }) {
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
      <StatRow title={tr('Average time')} value={summary.averageTime != null ? mmss(summary.averageTime) : '–'} />
      <StatRow
        title={tr('Against the recipe')}
        value={summary.averageTimeDelta != null ? BrewStats.signedSeconds(summary.averageTimeDelta) : '–'}
      />
      <StatRow title={tr('Average ratio')} value={summary.averageRatio != null ? `1:${num1(summary.averageRatio)}` : '–'} />
      {(showsRefractometer() || summary.extractionCount > 0) && (<StatRow
          title={tr('Extraction')}
          value={summary.averageExtraction != null ? `${num1(summary.averageExtraction)} %` : '–'}
          detail={summary.extractionCount > 0 ? tr('{n} with TDS', { n: summary.extractionCount }) : tr('Log TDS to see it')}
        />)}
    </div>
  )
}

function EspressoStatsSection({ summary }: { summary: StatsSummary }) {
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
      <StatRow title={tr('Shot time')} value={summary.averageTime != null ? `${Math.round(summary.averageTime)} s` : '–'} />
      <StatRow title={tr('Ratio')} value={summary.averageRatio != null ? `1:${num1(summary.averageRatio)}` : '–'} />
      <StatRow
        title={tr('First drops')}
        value={summary.averageFirstDrops != null ? `${Math.round(summary.averageFirstDrops)} s` : '–'}
        detail={tr('{n} of {total} shots', { n: summary.firstDropsCount, total: summary.brews })}
      />
      <StatRow
        title={tr('Peak pressure')}
        value={summary.averagePeakPressure != null ? `${num1(summary.averagePeakPressure)} bar` : '–'}
        detail={tr('{n} of {total} shots', { n: summary.pressureCount, total: summary.brews })}
      />
      <StatRow
        title={tr('Signs of channeling')}
        value={tr(summary.channelingShots === 1 ? '{n} shot' : '{n} shots', { n: summary.channelingShots })}
        detail={tr('Sudden pressure drop or first drops under 3 s')}
      />
      {summary.points.length > 0 && (
        <>
          <div className="divider" />
          <ShotScatterChart points={summary.points} />
        </>
      )}
    </div>
  )
}

function StatRow({ title, value, detail }: { title: string; value: string; detail?: string }) {
  return (
    <div className="row" style={{ alignItems: 'baseline' }}>
      <div className="grow">
        <div style={{ fontSize: 14 }}>{title}</div>
        {detail && <div className="small muted">{detail}</div>}
      </div>
      <div style={{ fontWeight: 600, fontVariantNumeric: 'tabular-nums' }}>{value}</div>
    </div>
  )
}

const RANK_TINTS = ['var(--honey)', 'var(--rose)', 'var(--lagoon)', 'var(--sky)', 'var(--plum)', 'var(--leaf)']

function GroupList({ groups, showsBest }: { groups: StatsGroup[]; showsBest: boolean }) {
  if (groups.length === 0) return <EmptyStats />
  const most = Math.max(1, ...groups.map((g) => g.brews))
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
      {groups.slice(0, 10).map((g, i) => {
        const parts = [tr(g.brews === 1 ? '{n} brew' : '{n} brews', { n: g.brews })]
        if (showsBest) {
          if (g.bestRecipe) parts.push(tr('best: {recipe}', { recipe: g.bestRecipe }))
          if (g.bestGrind) parts.push(tr('grind {grind}', { grind: g.bestGrind }))
        }
        parts.push(tr('last {date}', { date: formatDate(g.lastBrewed) }))
        return (
          <div key={g.id || i} style={{ ['--tint' as string]: RANK_TINTS[i % RANK_TINTS.length] }}>
            <div className="row">
              <span className="rank">{i + 1}</span>
              <span className="grow" style={{ fontWeight: 600, fontSize: 14 }}>
                {g.name}
              </span>
              <span style={{ fontWeight: 600, fontVariantNumeric: 'tabular-nums' }}>
                {g.averageRating != null ? `${num1(g.averageRating)}★` : '–'}
              </span>
            </div>
            <div className="share"><i style={{ width: `${(g.brews / most) * 100}%` }} /></div>
            <div className="tiny muted">{parts.join(' · ')}</div>
          </div>
        )
      })}
    </div>
  )
}

function EmptyStats() {
  return <div className="small muted">{tr('No brews in this range yet.')}</div>
}

/** 12-week activity bar chart */
export function WeeklyBrewsChart({ weeks }: { weeks: StatsWeek[] }) {
  const [selectedIdx, setSelectedIdx] = useState<number | null>(null)
  const maxBrews = Math.max(1, ...weeks.map((w) => w.brews))
  const height = 120
  const width = 300
  const paddingLeft = 24
  const paddingRight = 12
  const paddingTop = 20
  const paddingBottom = 22
  const innerW = width - paddingLeft - paddingRight
  const innerH = height - paddingTop - paddingBottom
  const barWidth = (innerW / weeks.length) * 0.65
  const step = innerW / weeks.length

  const selectedWeek = selectedIdx != null ? weeks[selectedIdx] : null

  return (
    <div>
      {selectedWeek && (
        <div className="tiny muted" style={{ textAlign: 'center', marginBottom: 4, fontWeight: 600 }}>
          {formatDate(selectedWeek.start)}: {tr(selectedWeek.brews === 1 ? '{n} brew' : '{n} brews', { n: selectedWeek.brews })}
        </div>
      )}
      <svg viewBox={`0 0 ${width} ${height}`} style={{ width: '100%', height, display: 'block' }}>
        {/* Horizontal grid line */}
        <line x1={paddingLeft} x2={width - paddingRight} y1={paddingTop + innerH} y2={paddingTop + innerH} stroke="var(--fill)" strokeWidth={1} />
        {/* Bars */}
        {weeks.map((week, i) => {
          const barH = (week.brews / maxBrews) * innerH
          const x = paddingLeft + i * step + (step - barWidth) / 2
          const y = paddingTop + innerH - barH
          const isSelected = selectedIdx === i
          const faded = !isSelected && selectedIdx != null
          return (
            <g key={week.start} onClick={() => setSelectedIdx(selectedIdx === i ? null : i)} style={{ cursor: 'pointer' }}>
              <rect x={x} y={y} width={barWidth} height={Math.max(barH, 2)} rx={4} fill="var(--sky)" opacity={faded ? 0.35 : 1} className="bar" style={{ ['--i' as string]: i }} />
              {i % 3 === 0 && (
                <text x={x + barWidth / 2} y={height - 4} fontSize={9} fill="var(--muted)" textAnchor="middle">
                  {new Date(week.start).toLocaleDateString(locale(), { day: 'numeric', month: 'short' })}
                </text>
              )}
            </g>
          )
        })}
      </svg>
    </div>
  )
}

/** Weekly average rating trend chart */
export function RatingTrendChart({ weeks, trend }: { weeks: StatsWeek[]; trend: StatsTrend | null }) {
  const [selectedIdx, setSelectedIdx] = useState<number | null>(null)
  const ratedWeeks = useMemo(() => weeks.map((w, idx) => ({ ...w, origIdx: idx })).filter((w) => w.averageRating != null), [weeks])

  if (ratedWeeks.length < 3) {
    return <div className="small muted">{tr('Rate brews in 3 different weeks to see a trend.')}</div>
  }

  const height = 130
  const width = 300
  const paddingLeft = 24
  const paddingRight = 16
  const paddingTop = 16
  const paddingBottom = 22
  const innerW = width - paddingLeft - paddingRight
  const innerH = height - paddingTop - paddingBottom

  // Rating 1 to 5
  const getY = (rating: number) => paddingTop + innerH - ((rating - 1) / 4) * innerH
  const getX = (origIdx: number) => paddingLeft + (origIdx / (weeks.length - 1)) * innerW

  const points = ratedWeeks.map((w) => ({
    x: getX(w.origIdx),
    y: getY(w.averageRating ?? 0),
    rating: w.averageRating ?? 0,
    origIdx: w.origIdx,
    start: w.start,
  }))

  const pathD = points.map((p, i) => `${i === 0 ? 'M' : 'L'} ${p.x.toFixed(1)} ${p.y.toFixed(1)}`).join(' ')
  const selectedPoint = selectedIdx != null ? points.find((p) => p.origIdx === selectedIdx) : null

  return (
    <div>
      <div className="row" style={{ marginBottom: 6 }}>
        <Sparkles size={16} className="accent" />
        <span className="small muted" style={{ fontWeight: 600 }}>
          {trend === 'improving' ? tr('Rating is improving') : trend === 'steady' ? tr('Rating is steady') : tr('Rating is declining')}
        </span>
      </div>
      {selectedPoint && (
        <div className="tiny muted" style={{ textAlign: 'center', marginBottom: 4, fontWeight: 600 }}>
          {formatDate(selectedPoint.start)}: {num1(selectedPoint.rating)}★
        </div>
      )}
      <svg viewBox={`0 0 ${width} ${height}`} style={{ width: '100%', height, display: 'block' }}>
        {/* Y-axis grid lines (1, 3, 5) */}
        {[1, 3, 5].map((r) => {
          const y = getY(r)
          return (
            <g key={r}>
              <line x1={paddingLeft} x2={width - paddingRight} y1={y} y2={y} stroke="var(--fill)" strokeWidth={1} />
              <text x={paddingLeft - 6} y={y + 3} fontSize={9} fill="var(--muted)" textAnchor="end">
                {r}
              </text>
            </g>
          )
        })}
        {/* Line */}
        <path d={pathD} fill="none" stroke="var(--honey)" strokeWidth={2.5} pathLength={1} className="draw" strokeLinecap="round" strokeLinejoin="round" />
        {/* Points */}
        {points.map((p) => (
          <circle
            key={p.origIdx}
            cx={p.x}
            cy={p.y}
            r={selectedIdx === p.origIdx ? 6 : 4}
            fill="var(--honey)"
            stroke="#fff"
            strokeWidth={1.5}
            onClick={() => setSelectedIdx(selectedIdx === p.origIdx ? null : p.origIdx)}
            style={{ cursor: 'pointer' }}
          />
        ))}
        {/* X axis labels */}
        {weeks.map((week, i) => {
          if (i % 3 !== 0) return null
          const x = getX(i)
          return (
            <text key={week.start} x={x} y={height - 4} fontSize={9} fill="var(--muted)" textAnchor="middle">
              {new Date(week.start).toLocaleDateString(locale(), { day: 'numeric', month: 'short' })}
            </text>
          )
        })}
      </svg>
    </div>
  )
}

/** Scatter plot for espresso shots: time vs ratio, colored by rating */
export function ShotScatterChart({ points }: { points: StatsPoint[] }) {
  const [selectedIdx, setSelectedIdx] = useState<number | null>(null)
  if (points.length === 0) return null

  const height = 150
  const width = 300
  const paddingLeft = 32
  const paddingRight = 16
  const paddingTop = 16
  const paddingBottom = 24
  const innerW = width - paddingLeft - paddingRight
  const innerH = height - paddingTop - paddingBottom

  const times = points.map((p) => p.time)
  const ratios = points.map((p) => p.ratio)
  const minTime = Math.max(10, Math.floor(Math.min(...times) / 5) * 5)
  const maxTime = Math.max(45, Math.ceil(Math.max(...times) / 5) * 5)
  const minRatio = Math.max(1.0, Math.floor(Math.min(...ratios) * 2) / 2)
  const maxRatio = Math.max(3.0, Math.ceil(Math.max(...ratios) * 2) / 2)

  const getX = (t: number) => paddingLeft + ((t - minTime) / (maxTime - minTime || 1)) * innerW
  const getY = (r: number) => paddingTop + innerH - ((r - minRatio) / (maxRatio - minRatio || 1)) * innerH

  const colorFor = (rating: number) => {
    if (rating >= 5) return 'var(--good)'
    if (rating >= 4) return 'var(--accent)'
    if (rating >= 3) return 'var(--warn)'
    if (rating > 0) return 'var(--danger)'
    return 'var(--muted)'
  }

  const selected = selectedIdx != null ? points[selectedIdx] : null

  return (
    <div>
      <div className="small muted" style={{ fontWeight: 600, marginBottom: 4 }}>
        {tr('Shot time vs ratio (darker = higher rating)')}
      </div>
      {selected && (
        <div className="tiny muted" style={{ textAlign: 'center', marginBottom: 4 }}>
          {Math.round(selected.time)}s · 1:{num1(selected.ratio)} {selected.rating > 0 ? `· ${num(String(selected.rating))}★` : ''}
        </div>
      )}
      <svg viewBox={`0 0 ${width} ${height}`} style={{ width: '100%', height, display: 'block' }}>
        {/* Grid lines */}
        <line x1={paddingLeft} x2={width - paddingRight} y1={paddingTop + innerH} y2={paddingTop + innerH} stroke="var(--fill)" strokeWidth={1} />
        <line x1={paddingLeft} x2={paddingLeft} y1={paddingTop} y2={paddingTop + innerH} stroke="var(--fill)" strokeWidth={1} />
        {/* Y ticks (ratios) */}
        {[minRatio, (minRatio + maxRatio) / 2, maxRatio].map((r) => {
          const y = getY(r)
          return (
            <text key={r} x={paddingLeft - 4} y={y + 3} fontSize={9} fill="var(--muted)" textAnchor="end">
              1:{num1(r)}
            </text>
          )
        })}
        {/* X ticks (time) */}
        {[minTime, (minTime + maxTime) / 2, maxTime].map((t) => {
          const x = getX(t)
          return (
            <text key={t} x={x} y={height - 4} fontSize={9} fill="var(--muted)" textAnchor="middle">
              {Math.round(t)}s
            </text>
          )
        })}
        {/* Scatter dots */}
        {points.map((p, i) => (
          <circle
            key={i}
            cx={getX(p.time)}
            cy={getY(p.ratio)}
            r={selectedIdx === i ? 6 : 4}
            fill={colorFor(p.rating)}
            stroke="#fff"
            strokeWidth={1}
            onClick={() => setSelectedIdx(selectedIdx === i ? null : i)}
            style={{ cursor: 'pointer', opacity: selectedIdx == null || selectedIdx === i ? 0.9 : 0.4 }}
          />
        ))}
      </svg>
    </div>
  )
}
