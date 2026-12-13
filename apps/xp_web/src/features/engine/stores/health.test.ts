import { createPinia, setActivePinia } from 'pinia'
import { beforeEach, describe, expect, it } from 'vitest'

import { errorBody, meOf, stubEngine } from '@/testing/fetch'

import { useEngineHealthStore } from './health'

const status = (secretsLocked: boolean) => ({ token: meOf().token, secretsLocked })

describe('useEngineHealthStore', () => {
  beforeEach(() => setActivePinia(createPinia()))

  it('reads the doctor and the status', async () => {
    stubEngine({
      'GET /doctor': {
        status: 200,
        body: {
          checks: [
            { name: 'android', state: 'ok', detail: 'Android SDK 35' },
            { name: 'secrets', state: 'ok' },
          ],
        },
      },
      'GET /status': { status: 200, body: status(false) },
    })
    const store = useEngineHealthStore()

    await store.check()

    expect(store.loaded).toBe(true)
    expect(store.checks).toHaveLength(2)
    expect(store.healthy).toBe(true)
  })

  it('knows what is missing, and secrets it cannot reach', async () => {
    stubEngine({
      'GET /doctor': {
        status: 200,
        body: { checks: [{ name: 'ios-sign', state: 'missing', fix: 'Install Xcode' }, { name: 'ssh', state: 'skipped' }] },
      },
      'GET /status': { status: 200, body: status(true) },
    })
    const store = useEngineHealthStore()

    await store.check()

    expect(store.missing.map((check) => check.name)).toEqual(['ios-sign'])
    expect(store.secretsLocked).toBe(true)
    expect(store.healthy).toBe(false)
  })

  it('says why the engine could not check itself, and checks once at a time', async () => {
    const seen = stubEngine({
      'GET /doctor': { status: 403, body: errorBody('forbidden', 'Not for this token.') },
      'GET /status': { status: 200, body: status(false) },
    })
    const store = useEngineHealthStore()

    const first = store.check()
    await store.check()
    await first

    expect(store.error).toBe('Not for this token.')
    expect(store.loaded).toBe(true)
    expect(store.checking).toBe(false)
    expect(seen.filter((request) => request.path === '/doctor')).toHaveLength(1)
  })
})
