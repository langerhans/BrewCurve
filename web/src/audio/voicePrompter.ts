import { language, locale, setLanguage, tr, type Language } from '../domain/lang'
import { shownNote, type RecipeStep } from '../domain/recipe'

const voices = (): SpeechSynthesisVoice[] => (typeof window !== 'undefined' && window.speechSynthesis?.getVoices()) || []
const tag = (voice: SpeechSynthesisVoice): string => voice.lang.replace('_', '-').toLowerCase()

/** The language of the app, or English when the device has voices but none for it. */
function voiceLanguage(): Language {
  const all = voices()
  return !all.length || all.some((voice) => tag(voice).split('-')[0] === language()) ? language() : 'en'
}

/** Makes a text in the language it will be spoken in. */
function spoken(text: () => string): string {
  const app = language()
  setLanguage(voiceLanguage())
  try {
    return text()
  } finally {
    setLanguage(app)
  }
}

/** Whole sentences, because other languages order the words differently. `ahead`: said a few seconds before the step. */
function sentence(step: RecipeStep, ahead: boolean): string {
  const target = step.target != null ? { grams: StepAnnouncement.grams(step.target) } : null
  switch (step.kind) {
    case 'bloom':
      if (target) return tr(ahead ? 'Next, bloom to {grams}.' : 'Bloom to {grams}.', target)
      return tr(ahead ? 'Next, bloom.' : 'Bloom.')
    case 'pour':
      if (target) return tr(ahead ? 'Next, pour to {grams}.' : 'Pour to {grams}.', target)
      return tr(ahead ? 'Next, pour.' : 'Pour.')
    case 'extract':
      if (target) return tr(ahead ? 'Next, extract to {grams}.' : 'Extract to {grams}.', target)
      return tr(ahead ? 'Next, extract.' : 'Extract.')
    case 'swirl': return tr(ahead ? 'Next, swirl gently.' : 'Swirl gently.')
    case 'stir': return tr(ahead ? 'Next, stir.' : 'Stir.')
    case 'closeValve': return tr(ahead ? 'Next, close the valve.' : 'Close the valve.')
    case 'openValve': return tr(ahead ? 'Next, open the valve.' : 'Open the valve.')
    case 'remove': return tr(ahead ? 'Next, remove the dripper.' : 'Remove the dripper.')
    case 'preinfuse': return tr(ahead ? 'Next, pre-infusion.' : 'Pre-infusion.')
  }
}

/** What the voice prompts say during a brew, so you don't need to look at the screen while pouring. */
export const StepAnnouncement = {
  LEAD_TIME: 5.0,
  get FINISHED(): string { return spoken(() => tr('Brew time reached.')) },

  /** Spoken at the start of a step, e.g. "Pour to 150 grams." */
  text(step: RecipeStep): string {
    return spoken(() => [sentence(step, false), StepAnnouncement.spokenNote(step.note, shownNote(step))].filter(Boolean).join(' '))
  },

  /** Spoken a few seconds before a step, e.g. "Next, pour to 250 grams." */
  preview(step: RecipeStep): string {
    return spoken(() => sentence(step, true))
  },

  grams(value: number): string {
    const rounded = Math.round(value)
    return tr(rounded === 1 ? '{n} gram' : '{n} grams', { n: rounded })
  },

  /** Short notes are read out, long ones would run into the next step. `shown`: the note in the language that is spoken. */
  spokenNote(note?: string | null, shown = note): string | null {
    const trimmed = note?.trim()
    // An amount in a note is for the recipe's own dose: the sentence before it already says today's.
    if (trimmed && /\d\s?(g|gram(s|m)?|ml)\b/i.test(trimmed)) return null
    if (!trimmed || trimmed.length > 80) return null
    const said = shown?.trim() || trimmed
    return said.endsWith('.') || said.endsWith('!') ? said : `${said}.`
  },
}

/** Web Speech API speaker for step prompts. */
export class VoicePrompter {
  private lastSpoken: string | null = null

  constructor() {
    // Browsers load their voices when first asked, so they are known by the first brew.
    voices()
  }

  speak(text: string): void {
    if (typeof window === 'undefined' || !window.speechSynthesis) return
    if (this.lastSpoken === text) return
    this.lastSpoken = text
    try {
      window.speechSynthesis.cancel()
      const utterance = new SpeechSynthesisUtterance(text)
      const spokenIn = voiceLanguage()
      const wanted = spokenIn === language() ? locale() : spokenIn
      utterance.lang = voices().some((voice) => tag(voice) === wanted.toLowerCase()) ? wanted : spokenIn
      utterance.rate = 1.0
      utterance.pitch = 1.0
      window.speechSynthesis.speak(utterance)
    } catch {
      // ignore
    }
  }

  stop(): void {
    if (typeof window !== 'undefined' && window.speechSynthesis) {
      window.speechSynthesis.cancel()
    }
    this.lastSpoken = null
  }
}
