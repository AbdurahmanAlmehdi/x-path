import { flushPromises, type VueWrapper } from '@vue/test-utils'
import { createPinia, setActivePinia } from 'pinia'
import { afterEach, beforeEach, describe, expect, it } from 'vitest'

import { openApp } from '@/testing/app'
import { type Answer, errorBody, meOf, stubEngine } from '@/testing/fetch'
import { approvalOf, planOf, projectOf, runOf, workflowSummaryOf } from '@/testing/fixtures'
import { stubSockets } from '@/testing/sockets'
import { eventually } from '@/testing/wait'

describe('HomeView', () => {
  let app: VueWrapper | undefined

  beforeEach(() => {
    setActivePinia(createPinia())
    stubSockets()
  })
  afterEach(() => app?.unmount())

  function engine(role: 'viewer' | 'developer' | 'admin' = 'admin', routes: Record<string, Answer> = {}) {
    const permissions = {
      viewer: [],
      developer: ['develop'],
      admin: ['develop', 'decide_approval', 'release', 'administer'],
    } as const
    return stubEngine({
      'GET /me': { status: 200, body: meOf(role, [...permissions[role]]) },
      'GET /approvals': {
        status: 200,
        body: { approvals: [approvalOf(), approvalOf({ id: 'apr_2', state: 'approved' })] },
      },
      'GET /github-token': { status: 200, body: { stored: false } },
      'GET /projects': { status: 200, body: { projects: [projectOf()] } },
      'GET /projects/prj_1/credentials': { status: 200, body: { credentials: [] } },
      'GET /projects/prj_1/runs': { status: 200, body: { runs: [] } },
      'GET /releases': { status: 200, body: { releases: [] } },
      'GET /projects/prj_1/workflows': {
        status: 200,
        body: { workflows: [workflowSummaryOf(), workflowSummaryOf({ id: 'wf_smoke', name: 'smoke-build', title: 'Smoke build' })] },
      },
      'POST /projects/prj_1/workflows/wf_1/dispatch': {
        status: 200,
        body: planOf({
          stages: [
            {
              name: 'build',
              gates: [],
              jobs: [{ name: 'a', capabilities: ['android'], engineOnly: false, local: false, waitReason: 'No runner has android.' }],
            },
          ],
        }),
      },
      'GET /runs': { status: 200, body: { runs: [runOf()] } },
      'GET /doctor': {
        status: 200,
        body: {
          checks: [
            { name: 'android', state: 'missing', detail: 'No Android SDK', fix: 'Install the Android SDK' },
            { name: 'secrets', state: 'ok' },
            { name: 'ssh', state: 'skipped' },
          ],
        },
      },
      'GET /status': { status: 200, body: { token: meOf().token, secretsLocked: false } },
      ...routes,
    })
  }

  async function open() {
    ;({ app } = await openApp('/'))
    await eventually(() => expect(app!.find('[data-testid="setup"]').exists()).toBe(true))
    await flushPromises()
    return app!
  }

  function step(view: VueWrapper, kind: string) {
    return view.find(`[data-step="${kind}"]`)
  }

  it('leads an admin through the setup, step by step', async () => {
    engine()
    const view = await open()

    expect(view.find('main h1').text()).toBe('Welcome, Sam')
    const setup = view.find('[data-testid="setup"]')
    expect(setup.text()).toContain('1 of 6 done')
    expect(setup.text()).toContain('For acme/app.')
    expect(step(view, 'project').classes()).toContain('done')
    expect(step(view, 'gitHub').classes()).toContain('current')
    expect(step(view, 'gitHub').find('a.button.primary').attributes('href')).toBe('/settings')
    expect(step(view, 'credentials').text()).toContain('dev has none yet.')
    expect(step(view, 'credentials').find('a').attributes('href')).toBe('/credentials?project=prj_1')
    expect(step(view, 'storeIds').find('a').attributes('href')).toBe('/projects/prj_1/settings')
    expect(step(view, 'runners').text()).toContain('No runner has android.')
    const runnerLinks = step(view, 'runners').findAll('a')
    expect(runnerLinks[0]!.attributes('href')).toBe('/runners')
    expect(runnerLinks[1]!.attributes('href')).toMatch(/docs\/guide\/runners\.md$/)
    expect(runnerLinks[1]!.attributes('target')).toBe('_blank')
    const build = step(view, 'firstBuild').findAll('a')
    expect(build.map((link) => link.text())).toEqual(['Try an unsigned build', 'Dispatch…'])
    expect(build[0]!.attributes('href')).toBe('/projects/prj_1/dispatch?workflow=wf_smoke')
  })

  it('offers a viewer no button to change anything', async () => {
    engine('viewer', { 'GET /projects': { status: 200, body: { projects: [] } } })
    const view = await open()

    expect(step(view, 'gitHub').find('a').exists()).toBe(false)
    expect(step(view, 'project').find('a').exists()).toBe(false)
    expect(step(view, 'firstBuild').find('a').exists()).toBe(false)
  })

  it('offers a developer the project to add, and only Dispatch for a project without Android', async () => {
    engine('developer', { 'GET /projects': { status: 200, body: { projects: [] } } })
    let view = await open()
    expect(step(view, 'gitHub').find('a').exists()).toBe(false)
    expect(step(view, 'project').find('a').attributes('href')).toBe('/projects/add')
    expect(step(view, 'credentials').find('a').exists()).toBe(false)
    expect(step(view, 'storeIds').find('a').exists()).toBe(false)
    app?.unmount()

    setActivePinia(createPinia())
    const project = projectOf()
    project.profile.apps[0]!.hasAndroid = false
    engine('developer', { 'GET /projects': { status: 200, body: { projects: [project] } } })
    view = await open()
    expect(step(view, 'firstBuild').findAll('a').map((link) => link.text())).toEqual(['Dispatch…'])
  })

  it('shows what waits for an approval, and the recent runs', async () => {
    engine()
    const view = await open()

    const pending = view.find('[data-testid="pending-approvals"]')
    const links = pending.findAll('a.approval')
    expect(links).toHaveLength(1)
    expect(links[0]!.attributes('href')).toBe('/approvals/apr_1')
    expect(links[0]!.text()).toContain('acme/app')
    expect(pending.find('a[href="/approvals"]').text()).toBe('All approvals')
    await eventually(() => expect(view.find('[data-testid="recent-runs"] a.run').text()).toContain('Dev build'))
    expect(view.find('[data-testid="recent-runs"] a.run').text()).toContain('app')
  })

  it('says when nothing waits or has run, and when the runs could not be read', async () => {
    engine('admin', {
      'GET /approvals': { status: 200, body: { approvals: [] } },
      'GET /runs': { status: 500, body: errorBody('internal', 'Broken.') },
    })
    const view = await open()

    expect(view.find('[data-testid="pending-approvals"]').text()).toContain('Nothing waits for an approval.')
    await eventually(() => expect(view.find('[data-testid="recent-runs"] [role="alert"]').text()).toBe('Broken.'))
    app?.unmount()

    setActivePinia(createPinia())
    engine('admin', { 'GET /runs': { status: 200, body: { runs: [] } } })
    const empty = await open()
    await eventually(() => expect(empty.find('[data-testid="recent-runs"]').text()).toContain('Nothing has run yet.'))
  })

  it('shows the engine health, and checks again', async () => {
    const seen = engine()
    const view = await open()

    const health = view.find('[data-testid="engine-health"]')
    await eventually(() => expect(health.find('[data-check="android"]').exists()).toBe(true))
    expect(health.find('[data-check="android"]').text()).toContain('Missing')
    expect(health.find('[data-check="android"]').text()).toContain('Install the Android SDK')
    expect(health.find('[data-check="secrets"]').text()).toContain('OK')
    expect(health.find('[data-check="ssh"]').text()).toContain('Skipped')
    expect(health.find('[data-testid="healthy"]').exists()).toBe(false)

    seen.length = 0
    await health.find('button').trigger('click')
    await flushPromises()
    expect(seen.map((request) => request.path).sort()).toEqual(['/doctor', '/status'])
  })

  it('says when nothing is missing, when the secrets are out of reach, or when the engine could not check', async () => {
    engine('admin', {
      'GET /doctor': { status: 200, body: { checks: [{ name: 'secrets', state: 'ok' }] } },
    })
    let view = await open()
    await eventually(() => expect(view.find('[data-testid="healthy"]').text()).toBe('Nothing is missing.'))
    app?.unmount()

    setActivePinia(createPinia())
    engine('admin', { 'GET /status': { status: 200, body: { token: meOf().token, secretsLocked: true } } })
    view = await open()
    await eventually(() => expect(view.find('[data-testid="secrets-locked"]').exists()).toBe(true))
    app?.unmount()

    setActivePinia(createPinia())
    engine('admin', { 'GET /doctor': { status: 500, body: errorBody('internal', 'No doctor.') } })
    view = await open()
    await eventually(() =>
      expect(view.find('[data-testid="engine-health"] [role="alert"]').text()).toBe('No doctor.'),
    )
  })

  it('hides the checklist once the project has a release', async () => {
    engine('admin', { 'GET /releases': { status: 200, body: { releases: [{ id: 'rel_1' }] } } })
    ;({ app } = await openApp('/'))
    await eventually(() => expect(app!.find('[data-testid="engine-health"]').exists()).toBe(true))
    await flushPromises()
    expect(app.find('[data-testid="setup"]').exists()).toBe(false)
  })
})
