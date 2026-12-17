import { flushPromises } from '@vue/test-utils'
import { createPinia, setActivePinia } from 'pinia'
import { afterEach, beforeEach, describe, expect, it } from 'vitest'

import type { AppProfile } from '@/api/client'
import { errorBody, stubEngine } from '@/testing/fetch'
import { projectOf } from '@/testing/fixtures'
import { openEventFeed, stubSockets } from '@/testing/sockets'

import {
  gateActions,
  type StoreIds,
  storeIdProblem,
  storeIdsEdit,
  storeIdsOf,
  useProjectSettingsStore,
} from './projectSettings'

const allOn = Object.fromEntries(gateActions.map((action) => [action, true]))

function appOf(overrides: Partial<AppProfile> = {}): AppProfile {
  return { ...projectOf().profile.apps[0]!, ...overrides }
}

describe('store ids', () => {
  it('reads the ids a flavor has, empty for the missing ones', () => {
    const [dev] = appOf().flavors
    expect(storeIdsOf(dev!)).toEqual({ appleAppId: '', firebaseAndroid: '', firebaseIos: '', appStoreRelease: '' })
    expect(
      storeIdsOf({
        ...dev!,
        appleAppId: '42',
        firebaseAppId: { android: '1:2:android:ab', ios: '1:2:ios:cd' },
        appStoreRelease: 'phased',
      }),
    ).toEqual({ appleAppId: '42', firebaseAndroid: '1:2:android:ab', firebaseIos: '1:2:ios:cd', appStoreRelease: 'phased' })
  })

  it('edits only the platforms the app has, trimmed', () => {
    const ids: StoreIds = { appleAppId: ' 42 ', firebaseAndroid: '1:2:android:ab ', firebaseIos: '', appStoreRelease: 'manual' }

    expect(storeIdsEdit(appOf(), 'dev', ids)).toEqual({
      apps: [
        {
          path: '.',
          flavors: [
            {
              name: 'dev',
              appleAppId: '42',
              appStoreRelease: 'manual',
              firebaseAppId: { android: '1:2:android:ab', ios: '' },
            },
          ],
        },
      ],
    })
    expect(storeIdsEdit(appOf({ hasIos: false }), 'dev', ids).apps![0]!.flavors).toEqual([
      { name: 'dev', firebaseAppId: { android: '1:2:android:ab' } },
    ])
    expect(storeIdsEdit(appOf({ hasIos: false, hasAndroid: false }), 'dev', ids).apps![0]!.flavors).toEqual([
      { name: 'dev' },
    ])
  })

  it('says what an id looks like when it is not one', () => {
    expect(storeIdProblem('appleAppId', '')).toBeNull()
    expect(storeIdProblem('appleAppId', '1234')).toBeNull()
    expect(storeIdProblem('appleAppId', 'com.acme')).toBe('It looks like 1234567890.')
    expect(storeIdProblem('firebaseAndroid', '1:2:android:ab')).toBeNull()
    expect(storeIdProblem('firebaseAndroid', '1:2:ios:ab')).toBe('It looks like 1:123456789012:android:abcdef.')
    expect(storeIdProblem('firebaseIos', ' 1:2:ios:ab ')).toBeNull()
    expect(storeIdProblem('firebaseIos', 'nope')).toContain(':ios:')
  })

})

describe('useProjectSettingsStore', () => {
  const stops: Array<() => void> = []

  beforeEach(() => {
    setActivePinia(createPinia())
    stubSockets()
  })
  afterEach(() => stops.splice(0).forEach((stop) => stop()))

  function engine(routes = {}) {
    return stubEngine({
      'GET /projects/prj_1': { status: 200, body: projectOf() },
      'GET /projects/prj_1/gates': { status: 200, body: { gates: allOn } },
      'PATCH /projects/prj_1': ({ body }) => ({
        status: 200,
        body: projectOf({ defaultBaseBranch: (body as { defaultBaseBranch?: string }).defaultBaseBranch ?? 'main' }),
      }),
      'PUT /projects/prj_1/gates': ({ body }) => ({ status: 200, body: { gates: (body as { gates: object }).gates } }),
      'DELETE /projects/prj_1': { status: 204 },
      'GET /projects/prj_2': { status: 404, body: errorBody('not_found', 'No project.') },
      'GET /projects/prj_3': { status: 500, body: errorBody('internal', 'Broken.') },
      'GET /projects/prj_3/gates': { status: 500 },
      ...routes,
    })
  }

  it('reads the project and its gates', async () => {
    engine()
    const store = useProjectSettingsStore()

    await store.open('prj_1')

    expect(store.project?.fullName).toBe('acme/app')
    expect(store.gates?.prod_release).toBe(true)
  })

  it('knows a project that is gone, and says why one could not be read', async () => {
    engine()
    const store = useProjectSettingsStore()

    await store.open('prj_2')
    expect(store.missing).toBe(true)
    expect(store.error).toBeNull()

    await store.open('prj_3')
    expect(store.missing).toBe(false)
    expect(store.error).toBe('Broken.')
    expect(store.gates).toBeNull()
  })

  it('drops an answer for a project it no longer shows', async () => {
    engine()
    const store = useProjectSettingsStore()

    const first = store.open('prj_3')
    await store.open('prj_1')
    await first

    expect(store.error).toBeNull()
    expect(store.project?.id).toBe('prj_1')
    expect(store.gates).not.toBeNull()
  })

  it('saves the base branch, store ids and the Linux iOS switch as profile edits', async () => {
    const seen = engine()
    const store = useProjectSettingsStore()
    await store.open('prj_1')
    const app = store.project!.profile.apps[0]!

    expect(await store.saveBaseBranch(' release ')).toBe(true)
    expect(store.project?.defaultBaseBranch).toBe('release')
    expect(store.saved).toBe('baseBranch')

    expect(
      await store.saveStoreIds(app, 'dev', { appleAppId: '42', firebaseAndroid: '', firebaseIos: '', appStoreRelease: '' }),
    ).toBe(true)
    expect(store.saved).toBe('storeIds')

    expect(await store.setIosLinux(app, false)).toBe(true)

    const edits = seen.filter((request) => request.method === 'PATCH').map((request) => request.body)
    expect(edits).toEqual([
      { defaultBaseBranch: 'release' },
      {
        apps: [
          {
            path: '.',
            flavors: [{ name: 'dev', appleAppId: '42', appStoreRelease: '', firebaseAppId: { android: '', ios: '' } }],
          },
        ],
      },
      { apps: [{ path: '.', iosLinux: false }] },
    ])
  })

  it('turns a gate off with every other gate as it was', async () => {
    const seen = engine()
    const store = useProjectSettingsStore()
    await store.open('prj_1')

    expect(await store.setGate('push', false)).toBe(true)

    expect(store.gates?.push).toBe(false)
    expect(seen.find((request) => request.method === 'PUT')?.body).toEqual({ gates: { ...allOn, push: false } })
  })

  it('says why the engine refused a change, and forgets it on dismiss', async () => {
    engine({
      'PUT /projects/prj_1/gates': { status: 403, body: errorBody('forbidden', 'Only an admin turns a gate off.') },
    })
    const store = useProjectSettingsStore()
    await store.open('prj_1')

    expect(await store.setGate('merge', false)).toBe(false)

    expect(store.saveError).toBe('Only an admin turns a gate off.')
    expect(store.saved).toBeNull()
    expect(store.gates?.merge).toBe(true)
    store.dismiss()
    expect(store.saveError).toBeNull()
  })

  it('removes the project', async () => {
    const seen = engine()
    const store = useProjectSettingsStore()
    await store.open('prj_1')

    expect(await store.remove()).toBe(true)

    expect(seen.at(-1)).toMatchObject({ method: 'DELETE', path: '/projects/prj_1' })
  })

  it('sends nothing without a project, or while a change is on its way', async () => {
    const seen = engine()
    const store = useProjectSettingsStore()
    expect(await store.remove()).toBe(false)
    await store.open('prj_1')
    seen.length = 0

    const first = store.saveBaseBranch('dev')
    expect(await store.remove()).toBe(false)
    await first

    expect(seen.map((request) => request.method)).toEqual(['PATCH'])
  })

  it('drops an edit answered for a project it no longer shows', async () => {
    engine({ 'GET /projects/prj_4': { status: 200, body: projectOf({ id: 'prj_4' }) } })
    const store = useProjectSettingsStore()
    await store.open('prj_1')

    const editing = store.saveBaseBranch('release')
    const gating = store.setGate('push', false)
    await store.open('prj_4')
    await Promise.all([editing, gating])

    expect(store.project?.id).toBe('prj_4')
    expect(store.gates).toBeNull()
  })

  it('reads again when its project changes, or on a resync', async () => {
    const seen = engine()
    const store = useProjectSettingsStore()
    await store.open('prj_1')
    seen.length = 0
    stops.push(store.follow())
    const feed = openEventFeed()

    feed.send('project.gates_changed', { projectId: 'prj_1' })
    feed.send('project.edited', { projectId: 'prj_9' })
    feed.send('run.dispatched', { projectId: 'prj_1' })
    await flushPromises()
    expect(seen.map((request) => request.path).sort()).toEqual(['/projects/prj_1', '/projects/prj_1/gates'])

    seen.length = 0
    feed.resync()
    await flushPromises()
    expect(seen).toHaveLength(2)
  })
})
