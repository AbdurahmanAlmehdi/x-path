import { describe, expect, it } from 'vitest'

import { guideUrl } from './guide'

describe('guideUrl', () => {
  it('links a page of the guide, at an anchor when given', () => {
    expect(guideUrl('runners.md')).toBe('https://github.com/AbdurahmanAlmehdi/x-path/blob/main/docs/guide/runners.md')
    expect(guideUrl('runners.md', 'the-runner-image')).toMatch(/runners\.md#the-runner-image$/)
  })
})
