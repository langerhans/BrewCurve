import { describe, it, expect } from 'vitest'
import { readFileSync } from 'fs'

const read = (file: string) => JSON.parse(readFileSync(new URL(`../../${file}`, import.meta.url), 'utf8'))

// Cloudflare builds from the repository root or from web/, so both configurations have to work.
describe('deployment configuration', () => {
  it('the root package.json hands the build over to web', () => {
    expect(read('package.json').scripts.build).toContain('npm --prefix web ci')
    expect(read('package.json').scripts.build).toContain('npm --prefix web run build')
  })

  // Cloudflare Workers Builds deploys non-production branches with `wrangler preview`, which needs a `previews` block.
  it.each([['wrangler.json', './web/dist'], ['web/wrangler.json', './dist']])('%s serves the build and allows branch previews', (file, directory) => {
    expect(read(file).assets.directory).toBe(directory)
    expect(read(file).previews).toBeTypeOf('object')
  })
})
