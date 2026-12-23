# BOOKOO scale protocol (as BrewCurve uses it)

Service `0FFE`. Weight notifications come on `FF11` (20 bytes: ms timer, sign, grams×100, flow×100, battery …), commands go
to `FF12` (6 bytes). Source: [BOOKOO's protocol document](https://github.com/BooKooCode/OpenSource/blob/main/bookoo_mini_scale/protocols.md).

- **Timer commands:** the documented XOR checksum fits the tare command, but not the timer commands used in practice (for
  example by Beanconqueror). BrewCurve sends only those fixed, field-tested byte sequences. Don't "correct" them.
- **Incoming data:** the checksum is enforced only after a short learning phase has shown that the firmware follows the document.

Code: `BrewCurve/Scale/BookooProtocol.swift`, `android/app/src/main/java/com/brewlog/app/scale/BookooProtocol.kt`,
`web/src/scale/bookoo.ts`.
