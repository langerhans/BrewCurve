# Languages

The app speaks English and German. It starts in English; the language is picked at the top of Settings.

All words are in [`Shared/lang`](../Shared/lang), one file per language, read by all three apps: `Lang.swift`, `Lang.kt` and
`web/src/domain/lang.ts`. The three work the same way.

## The files

- Everything except `app`: longer texts by name, such as the brew tips. `tips.temp-down.title` is the `title` of `temp-down` in
  `tips`. `en.json` has the English text, every other file has the same names.
- `app`: labels, buttons and other short texts. The key is the English text itself, so `en.json` needs no entry and the code stays
  readable: `tr("Save")`. An English text without a translation is shown in English.
- `format.decimal`: the decimal separator.
- `{name}` is a value the app fills in. Keep it as it is; it can stand anywhere in the sentence.
- Where one English text needs two translations, name the case after a `|`: `"Light|roast"`. English shows the part before it.

Which tip is shown, and with which numbers, is not in these files: see [brew-tips.md](brew-tips.md).

## In the code

- `tr("Save")`, `tr("Go from {from} to {to}", …)`: never put sentences together from parts, other languages order them differently.
- `num1(x)` for a number people read (15.7 or 15,7). Not for files, exports, machines or text fields that are read back.
- One and many are two texts: `tr(n == 1 ? "{n} click" : "{n} clicks", …)`.
- Dates in the language of the app, not of the device: `Lang.locale` (Swift), `appLocale()` (Kotlin), `locale()` (web).
- Write the text inside `tr(…)`, not in a variable: `web/tests/lang.test.ts` reads the code of all three apps and lists what has no German.
- A text in a constant or enum is translated when it is read (a computed property), because the language can change while the app runs.
- Ids, stored values and what is sent to devices stay as they are. Only what is shown is translated, when it is shown.

## Adding a language

1. Copy `de.json` to, say, `fr.json` and translate the values.
2. Add the language to the lists in `Lang.swift`, `Lang.kt` and `lang.ts`, and to `web/tests/lang.test.ts`.
3. Run `cd web && npx vitest run tests/lang.test.ts`. It finds missing texts and changed placeholders.
