import { blankRecipe } from '../src/domain/library'
import type { Recipe } from '../src/domain/recipe'
import type { ScaleCommands } from '../src/scale/scaleManager'

/** In-memory Web Storage (Node has no persistent localStorage by default). Use with vi.stubGlobal('localStorage', …). */
export function memoryStorage(): Storage {
  const map = new Map<string, string>()
  return {
    get length() { return map.size },
    clear: () => map.clear(),
    getItem: (key) => map.get(key) ?? null,
    key: (index) => [...map.keys()][index] ?? null,
    removeItem: (key) => { map.delete(key) },
    setItem: (key, value) => { map.set(key, String(value)) },
  }
}

/** A scale that only writes down what the brew session asks of it. */
export class FakeScale implements ScaleCommands {
  commands: string[] = []
  constructor(public isReady = true) {}
  tare() { this.commands.push('tare') }
  prepareForBrew() { this.commands.push('prepare') }
  prepareForDosing() { this.commands.push('dose') }
  dosingFinished() { this.commands.push('doseDone') }
  brewStarted() { this.commands.push('start') }
  brewFinished() { this.commands.push('stop') }
}

/** A recipe of which only the named fields matter to the test. */
export const testRecipe = (fields: Partial<Recipe>): Recipe => ({ ...blankRecipe(), ...fields })
