import { roundHalfAway } from '../domain/format'
import type { WeightSample } from '../domain/models'

// Cleans up the scale's weight curve: knocks on the scale and the final weight of a brew.
// 1:1 port of WeightCleanup.kt (shared by iOS and Android).

/** Half the width of the median window in seconds: knocks that show for up to about 0.7 s disappear. */
const SPIKE_WINDOW = 0.75
/** How long a weight must stay to count as the brew's peak, in seconds. */
const HOLD_WINDOW = 3

/**
 * Each reading replaced by the median of the readings within 0.75 s on either side (at least two neighbours each
 * side): a knock disappears even when the scale sends several readings of it; a real step (a pour) stays.
 */
export function despiked(samples: WeightSample[]): WeightSample[] {
  if (samples.length < 5) return samples
  const last = samples.length - 1
  let lo = 0
  let hi = 0
  return samples.map(({ t }, i) => {
    while (lo < i - 2 && samples[lo].t < t - SPIKE_WINDOW) lo++
    while (hi < last && (hi < i + 2 || samples[hi + 1].t <= t + SPIKE_WINDOW)) hi++
    const window = samples.slice(lo, hi + 1).map((s) => s.w).sort((a, b) => a - b)
    return { t, w: window[Math.floor(window.length / 2)] }
  })
}

/**
 * The weight a brew ended with: the value the scale stayed on longest near the end, not the maximum or the last
 * reading, so neither a knock nor lifting the dripper afterwards counts. Null without a usable curve.
 */
export function settledFinalWeight(samples: WeightSample[]): number | null {
  const cleaned = despiked(samples)
  const rawPeak = Math.max(0, ...cleaned.map((s) => s.w))
  if (rawPeak <= 0) return null
  const peak = heldPeak(cleaned) || rawPeak
  // Seconds and weight × seconds per 0.5 g.
  const buckets = new Map<number, { time: number; weighted: number }>()
  cleaned.forEach(({ t, w }, i) => {
    if (w < peak * 0.95 || w > peak * 1.05) return
    // How long the scale showed this reading: until the next one (capped, in case of a pause in the data).
    const duration = i + 1 < cleaned.length ? Math.min(Math.max(cleaned[i + 1].t - t, 0), 5) : 0
    const key = roundHalfAway(w * 2) / 2
    const bucket = buckets.get(key) ?? { time: 0, weighted: 0 }
    buckets.set(key, { time: bucket.time + duration, weighted: bucket.weighted + w * duration })
  })
  const [, best] = [...buckets].reduce((a, b) => (b[1].time > a[1].time || (b[1].time === a[1].time && b[0] > a[0]) ? b : a),
    [0, { time: 0, weighted: 0 }] as [number, { time: number; weighted: number }])
  return roundHalfAway((best.time > 0 ? best.weighted / best.time : peak) * 10) / 10
}

/** The highest weight the scale stayed on for 3 s (or until the recording ends): a bump drops again before that. */
function heldPeak(samples: WeightSample[]): number {
  let best = 0
  let hi = 0
  for (let i = 0; i < samples.length; i++) {
    hi = Math.max(hi, i)
    while (hi + 1 < samples.length && samples[hi + 1].t <= samples[i].t + HOLD_WINDOW) hi++
    let low = Infinity
    for (let j = i; j <= hi; j++) low = Math.min(low, samples[j].w)
    best = Math.max(best, low)
  }
  return best
}
