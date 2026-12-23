# How the brew tips work

"What to try next" comes from one table, [`Shared/advice.json`](../Shared/advice.json), which all three apps read. It works
like a very small neural network with one layer, except that its weights were set by hand from brewing knowledge and can be
read and changed by anyone. No AI, no internet, about 200 multiplications per brew.

```
what you tasted, time, drawdown, pours, bloom,         52 signals        × weights         tips with points,
temperature, ratio, roast, age, paper, TDS,      →     0 … 1       →     (about 230)   →   best first
pressure, your other brews
```

## 1. Signals

Every measurement becomes a number from 0 (nothing special) to 1 (clearly off), with 0.5 where it starts to stand out. A
brew that ran 25 s long therefore counts more than one that ran 16 s long, instead of both just being "too long".

- **Taste**: the words you tapped. Without words, "Rate in detail" counts (a lot of acidity without sweetness reads as sour).
  Only few stars: the app asks what you tasted, and the tips stay general.
- **The brew**: time, drawdown, pour rate, pour times, bloom, temperature, ratio. Espresso: pressure, sudden drops, first
  drops, the machine's temperature.
- **The coffee and gear**: roast level, process, days off roast (beans rest for two weeks: the signal "fresh" fades out until day 14,
  "stale" starts at about six weeks), paper, a chosen water, measured TDS and extraction.
- **What you learned before**: if grinding finer brought this bean more stars, "finer" gets a push (the same for coarser,
  hotter, cooler, more and less water). Only brews with the same recipe count. If your other beans had the same problem
  lately, the cause is probably the water, or a grinder that needs cleaning.

The list with a description of each is in the file under `signals`.

## 2. Weights

```json
{ "tip": "grind-finer", "key": "grind", "weights": { "sour -timeLong -uneven": 72, "sour timeShort -uneven": 26, … } }
```

A weight counts as much as all its signals are on together; a minus in front means "not". The points of a tip are the sum
of its weights. Negative weights hold a tip back. Tips are shown from 35 points (`show`) and capped at 100. Tips with the
same `key` exclude each other, for example finer and coarser: only the better one is shown.

## 3. Words and numbers

The words are in [`Shared/lang`](../Shared/lang), one file per language ([languages.md](languages.md)). The analyzers
(`BrewAnalyzer`, `EspressoAnalyzer`) pick the text of a tip and fill in its numbers. "Why" lists the signals behind it that are at
0.5 or more. The new grind is, in this order:

1. where this bean had its best cup, if that is in the right direction,
2. the middle between two brews that were off in opposite ways (24 sour, 18 bitter → 21),
3. as many steps as this bean's own brew times say ("2 clicks make about 9 s with this bean"),
4. one step of your grinder: two when the time was far off, half a step when the cup already had 4.3 stars or more.

**One change at a time.** Only the first tip that changes a setting is taken over by "Brew again with suggestions": the
grind or the water temperature. That way the next cup tells whether it helped, and the app can learn from it. The Brew tab
shows the first tip of the last cup below the bean.

## Changing it

Change the weights in `Shared/advice.json` or the words in `Shared/lang`, then run

```bash
cd web && UPDATE_CASES=1 npx vitest run tests/advice.test.ts
```

This writes the new tips for the 143 sample brews to [`scripts/advice-cases.json`](../scripts/advice-cases.json), so the
diff shows what your change does. The tests of the iOS app (`AdviceTests.swift`) and the Android app (`AdviceTest.kt`)
check that they give the same tips, word for word. A new signal or tip has to be added to all three:
`AdviceNet.swift`, `AdviceNet.kt` and `advice.ts`, and the two analyzers next to each. A tip without numbers needs no code,
only its words.
