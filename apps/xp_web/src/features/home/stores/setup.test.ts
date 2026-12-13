import { flushPromises } from '@vue/test-utils'
import { createPinia, setActivePinia } from 'pinia'
import { afterEach, beforeEach, describe, expect, it } from 'vitest'

import type { Me } from '@/api/client'
import { useSessionStore } from '@/features/session/stores/session'
import { type Answer, meOf, type SeenRequest, stubEngine } from '@/testing/fetch'
import {
  flavorCredentialOf,
  planOf,
  projectOf,
  releaseOf,
  runOf,
  workflowSummaryOf,
} from '@/testing/fixtures'
import { openEventFeed, stubSockets } from '@/testing/sockets'

import { useSetupStore } from './setup'

/** Signs in a person of [role] with [permissions]. */
function signIn(...role: Parameters<typeof meOf>) {
  useSessionStore().me = meOf(...role) as Me
}

describe('useSetupStore', () => {
  const stops: Array<() => void> = []

  beforeEach(() => {
    setActivePinia(createPinia())
    stubSockets()
    signIn('developer', ['develop'])
  })
  afterEach(() => stops.splice(0).forEach((stop) => stop()))

  function engine(routes: Record<string, Answer | ((request: SeenRequest) => Answer)> = {}) {
    return stubEngine({
      'GET /github-token': { status: 200, body: { stored: true, status: 'verified', login: 'sam' } },
      'GET /projects': { status: 200, body: { projects: [projectOf()] } },
      'GET /projects/prj_1/credentials': { status: 200, body: { credentials: [flavorCredentialOf()] } },
      'GET /projects/prj_1/runs': { status: 200, body: { runs: [] } },
      'GET /releases': { status: 200, body: { releases: [] } },
      'GET /projects/prj_1/workflows': {
        status: 200,
        body: {
          workflows: [
            workflowSummaryOf(),
            workflowSummaryOf({ id: 'wf_smoke', name: 'smoke-build' }),
            workflowSummaryOf({ id: 'wf_own', name: 'dev-build', builtin: false }),
          ],
        },
      },
      'POST /projects/prj_1/workflows/wf_1/dispatch': {
        status: 200,
        body: planOf({
          stages: [
            {
              name: 'build',
              gates: [],
              jobs: [
                { name: 'a', capabilities: ['android'], engineOnly: false, local: false, waitReason: 'No runner has android.' },
                { name: 'b', capabilities: ['android'], engineOnly: false, local: false, waitReason: 'No runner has android.' },
                { name: 'c', capabilities: [], engineOnly: true, local: true },
              ],
            },
          ],
        }),
      },
      ...routes,
    })
  }

  it('reads where the setup of the first project stands', async () => {
    const seen = engine()
    const store = useSetupStore()

    await store.load()

    expect(store.loaded).toBe(true)
    expect(store.project?.id).toBe('prj_1')
    expect(store.gitHubConnected).toBe(true)
    expect(store.hasRelease).toBe(false)
    expect(store.smokeWorkflowId).toBe('wf_smoke')
    expect(store.waitReasons).toEqual(['No runner has android.'])
    expect(store.visible).toBe(true)
    expect(store.next?.kind).toBe('credentials')
    expect(store.doneCount).toBe(2)
    const dryRun = seen.find((request) => request.method === 'POST')
    expect(dryRun?.search).toBe('?dryRun=true')
    expect(dryRun?.body).toEqual({})
    expect(seen.find((request) => request.path === '/projects/prj_1/runs')?.search).toBe('?limit=1')
    expect(seen.find((request) => request.path === '/releases')?.search).toBe('?project=prj_1')
  })

  it('hides for a project that has a release, or once every step is done', async () => {
    engine({ 'GET /releases': { status: 200, body: { releases: [releaseOf()] } } })
    const store = useSetupStore()
    await store.load()
    expect(store.visible).toBe(false)

    const done = projectOf({ host: 'bitbucket.org' })
    for (const flavor of done.profile.apps[0]!.flavors) {
      flavor.appleAppId = '42'
      flavor.firebaseAppId = { android: '1:2:android:ab' }
    }
    engine({
      'GET /projects': { status: 200, body: { projects: [done] } },
      'GET /projects/prj_1/credentials': {
        status: 200,
        body: { credentials: [flavorCredentialOf(), flavorCredentialOf({ flavor: 'prod' })] },
      },
      'GET /projects/prj_1/runs': { status: 200, body: { runs: [runOf()] } },
      'POST /projects/prj_1/workflows/wf_1/dispatch': { status: 200, body: planOf() },
    })
    await store.load()
    expect(store.next).toBeNull()
    expect(store.visible).toBe(false)
  })

  it('shows for an engine with no project, and forgets the last project', async () => {
    engine()
    const store = useSetupStore()
    await store.load()
    expect(store.project).not.toBeNull()

    engine({
      'GET /projects': { status: 200, body: { projects: [] } },
      'GET /github-token': { status: 200, body: { stored: false } },
    })
    await store.load()

    expect(store.project).toBeNull()
    expect(store.gitHubConnected).toBe(false)
    expect(store.credentials).toEqual([])
    expect(store.hasRelease).toBeNull()
    expect(store.smokeWorkflowId).toBeNull()
    expect(store.waitReasons).toEqual([])
    expect(store.visible).toBe(true)
    expect(store.next?.kind).toBe('gitHub')
  })

  it('takes a failed read as a step not done, and stays hidden when the projects could not be read', async () => {
    engine({
      'GET /github-token': { status: 500 },
      'GET /projects/prj_1/credentials': { status: 500 },
      'GET /projects/prj_1/runs': { status: 500 },
      'GET /releases': { status: 500 },
      'GET /projects/prj_1/workflows': { status: 500 },
    })
    const store = useSetupStore()
    await store.load()

    expect(store.gitHubConnected).toBe(false)
    expect(store.credentials).toEqual([])
    expect(store.hasRun).toBe(false)
    expect(store.hasRelease).toBeNull()
    expect(store.smokeWorkflowId).toBeNull()
    expect(store.visible).toBe(false)

    setActivePinia(createPinia())
    engine({ 'GET /projects': { status: 500 } })
    const again = useSetupStore()
    await again.load()
    expect(again.loaded).toBe(false)
    expect(again.visible).toBe(false)
  })

  it('makes no dry run for a viewer, or without a built-in dev build', async () => {
    const seen = engine()
    signIn('viewer', [])
    const store = useSetupStore()
    await store.load()

    expect(seen.some((request) => request.method === 'POST')).toBe(false)
    expect(store.smokeWorkflowId).toBe('wf_smoke')
    expect(store.waitReasons).toEqual([])

    signIn('developer', ['develop'])
    seen.length = 0
    engine({ 'GET /projects/prj_1/workflows': { status: 200, body: { workflows: [] } } })
    await store.load()
    expect(store.smokeWorkflowId).toBeNull()
  })

  it('reads again when a step may have moved, or on a resync', async () => {
    const seen = engine()
    const store = useSetupStore()
    await store.load()
    stops.push(store.follow())
    const feed = openEventFeed()

    seen.length = 0
    feed.send('approval.requested', {})
    await flushPromises()
    expect(seen).toHaveLength(0)

    feed.send('credential.assigned', { projectId: 'prj_1' })
    await flushPromises()
    expect(seen.some((request) => request.path === '/projects/prj_1/credentials')).toBe(true)

    seen.length = 0
    feed.resync()
    await flushPromises()
    expect(seen.some((request) => request.path === '/projects')).toBe(true)
  })
})
