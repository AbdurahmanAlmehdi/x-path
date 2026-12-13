import { flushPromises } from '@vue/test-utils'
import { createPinia, setActivePinia } from 'pinia'
import { afterEach, beforeEach, describe, expect, it } from 'vitest'

import { errorBody, stubEngine } from '@/testing/fetch'
import { artifactOf } from '@/testing/fixtures'
import { openEventFeed, stubSockets } from '@/testing/sockets'

import { downloadUrl, useArtifactsStore } from './artifacts'

describe('downloadUrl', () => {
  it('is the engine download of the artifact', () => {
    expect(downloadUrl({ id: 'art_1' })).toBe('/api/v1/artifacts/art_1/download')
  })
})

describe('useArtifactsStore', () => {
  const stops: Array<() => void> = []

  beforeEach(() => {
    setActivePinia(createPinia())
    stubSockets()
  })
  afterEach(() => stops.splice(0).forEach((stop) => stop()))

  function engine(routes = {}) {
    return stubEngine({
      'GET /jobs/job_2/artifacts': { status: 200, body: { artifacts: [artifactOf(), artifactOf({ id: 'art_2', kind: 'manifest' })] } },
      'GET /jobs/job_3/artifacts': { status: 500, body: errorBody('internal', 'Broken.') },
      'POST /artifacts/art_1/pin': { status: 200, body: artifactOf({ pinned: true }) },
      'POST /artifacts/art_1/unpin': { status: 200, body: artifactOf({ pinned: false }) },
      ...routes,
    })
  }

  it('lists the files of a job', async () => {
    engine()
    const store = useArtifactsStore()

    await store.open('job_2')

    expect(store.loaded).toBe(true)
    expect(store.artifacts.map((artifact) => artifact.id)).toEqual(['art_1', 'art_2'])
  })

  it('says why the files could not be read, and drops an answer for another job', async () => {
    engine()
    const store = useArtifactsStore()

    await store.open('job_3')
    expect(store.error).toBe('Broken.')

    const first = store.open('job_3')
    await store.open('job_2')
    await first
    expect(store.error).toBeNull()
    expect(store.artifacts).toHaveLength(2)
  })

  it('keeps what it shows when the same job opens again', async () => {
    engine()
    const store = useArtifactsStore()
    await store.open('job_2')

    const again = store.open('job_2')
    expect(store.artifacts).toHaveLength(2)
    await again
  })

  it('pins and unpins an artifact', async () => {
    const seen = engine()
    const store = useArtifactsStore()
    await store.open('job_2')

    expect(await store.setPinned(store.artifacts[0]!, true)).toBe(true)
    expect(store.artifacts[0]!.pinned).toBe(true)
    expect(store.artifacts[1]!.pinned).toBe(false)

    expect(await store.setPinned(store.artifacts[0]!, false)).toBe(true)
    expect(store.artifacts[0]!.pinned).toBe(false)
    expect(seen.filter((request) => request.method === 'POST').map((request) => request.path)).toEqual([
      '/artifacts/art_1/pin',
      '/artifacts/art_1/unpin',
    ])
  })

  it('says why a pin was refused, and sends one at a time', async () => {
    engine({ 'POST /artifacts/art_1/pin': { status: 403, body: errorBody('forbidden', 'A viewer cannot pin an artifact.') } })
    const store = useArtifactsStore()
    await store.open('job_2')

    const first = store.setPinned(store.artifacts[0]!, true)
    expect(await store.setPinned(store.artifacts[1]!, true)).toBe(false)
    expect(await first).toBe(false)

    expect(store.pinError).toBe('A viewer cannot pin an artifact.')
    expect(store.pinningId).toBeNull()
  })

  it('reads again when its job changes state, or on a resync', async () => {
    const seen = engine()
    const store = useArtifactsStore()
    await store.open('job_2')
    seen.length = 0
    stops.push(store.follow())
    const feed = openEventFeed()

    feed.send('job.state_changed', { jobId: 'job_2' })
    feed.send('job.state_changed', { jobId: 'job_9' })
    feed.send('job.step_changed', { jobId: 'job_2' })
    await flushPromises()
    expect(seen.map((request) => request.path)).toEqual(['/jobs/job_2/artifacts'])

    seen.length = 0
    feed.resync()
    await flushPromises()
    expect(seen).toHaveLength(1)
  })

  it('reads nothing on a resync before a job opens', async () => {
    const seen = engine()
    const store = useArtifactsStore()
    stops.push(store.follow())
    openEventFeed().resync()
    await flushPromises()
    expect(seen).toHaveLength(0)
  })
})
