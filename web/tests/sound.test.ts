import { afterEach, expect, it, vi } from 'vitest'
import { SoundPlayer } from '../src/audio/sound'
import { DEFAULT_SETTINGS } from '../src/domain/models'

afterEach(() => vi.unstubAllGlobals())

it('sounds come back after iPhone interrupted them', () => {
  const contexts: FakeContext[] = []
  class FakeContext {
    state = 'running'
    resume = vi.fn(async () => { this.state = 'running' })
    constructor() { contexts.push(this) }
  }
  vi.stubGlobal('window', { AudioContext: FakeContext })
  const sound = new SoundPlayer(() => DEFAULT_SETTINGS)
  sound.unlock()
  expect(contexts[0].resume).not.toHaveBeenCalled()
  for (const state of ['interrupted', 'suspended']) {
    contexts[0].state = state
    sound.unlock()
    expect(contexts[0].state).toBe('running')
  }
  expect(contexts).toHaveLength(1)
})

it('coming back to the app resumes sounds, but only a tap may start them', () => {
  const Context = vi.fn()
  vi.stubGlobal('window', { AudioContext: Context })
  new SoundPlayer(() => DEFAULT_SETTINGS).resume()
  expect(Context).not.toHaveBeenCalled()
})
