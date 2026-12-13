import { flushPromises } from '@vue/test-utils'
import { createPinia, setActivePinia } from 'pinia'
import { afterEach, beforeEach, describe, expect, it } from 'vitest'

import { stubEngine } from '@/testing/fetch'
import { runOf, workflowSummaryOf } from '@/testing/fixtures'
import { openEventFeed, stubSockets } from '@/testing/sockets'

import { recentRunsCount, useRecentRunsStore } from './recentRuns'

describe('useRecentRunsStore', () => {
  const stops: Array<() => void> = []

  beforeEach(() => {
    setActivePinia(createPinia())
    stubSockets()
  })
  afterEach(() => stops.splice(0).forEach((stop) => stop()))

  it('reads the newest runs and the names of their workflows', async () => {
    const seen = stubEngine({
      'GET /runs': { status: 200, body: { runs: [runOf()] } },
      'GET /projects/prj_1/workflows': { status: 200, body: { workflows: [workflowSummaryOf()] } },
    })
    const store = useRecentRunsStore()

    await store.load()
    await flushPromises()

    expect(store.runs).toHaveLength(1)
    expect(seen[0]?.search).toBe(`?limit=${recentRunsCount}`)
    expect(seen.map((request) => request.path)).toContain('/projects/prj_1/workflows')
  })

  it('reads again when a run is dispatched, a job changes, or on a resync', async () => {
    const seen = stubEngine({ 'GET /runs': { status: 200, body: { runs: [] } } })
    const store = useRecentRunsStore()
    stops.push(store.follow())
    const feed = openEventFeed()

    feed.send('run.dispatched', {})
    await flushPromises()
    feed.send('job.state_changed', {})
    await flushPromises()
    feed.send('job.step_changed', {})
    await flushPromises()
    feed.resync()
    await flushPromises()

    expect(seen.filter((request) => request.path === '/runs')).toHaveLength(3)
  })
})
