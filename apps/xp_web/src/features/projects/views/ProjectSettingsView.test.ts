import { flushPromises, type VueWrapper } from '@vue/test-utils'
import { createPinia, setActivePinia } from 'pinia'
import { afterEach, beforeEach, describe, expect, it } from 'vitest'

import type { Project } from '@/api/client'
import { openApp } from '@/testing/app'
import { type Answer, errorBody, meOf, type SeenRequest, stubEngine } from '@/testing/fetch'
import { projectOf } from '@/testing/fixtures'
import { stubSockets } from '@/testing/sockets'
import { eventually } from '@/testing/wait'

import { gateActions } from '../stores/projectSettings'

const allOn = Object.fromEntries(gateActions.map((action) => [action, true]))

type Role = 'viewer' | 'developer' | 'releaser' | 'admin'
const permissionsOf: Record<Role, Parameters<typeof meOf>[1]> = {
  viewer: [],
  developer: ['develop'],
  releaser: ['develop', 'decide_approval', 'release'],
  admin: ['develop', 'decide_approval', 'release', 'administer'],
}

describe('ProjectSettingsView', () => {
  let app: VueWrapper | undefined

  beforeEach(() => {
    setActivePinia(createPinia())
    stubSockets()
  })
  afterEach(() => app?.unmount())

  function engine(
    role: Role = 'admin',
    routes: Record<string, Answer | ((request: SeenRequest) => Answer)> = {},
    project: Project = projectOf(),
  ) {
    return stubEngine({
      'GET /me': { status: 200, body: meOf(role, permissionsOf[role]) },
      'GET /approvals': { status: 200, body: { approvals: [] } },
      'GET /projects': { status: 200, body: { projects: [project] } },
      'GET /projects/prj_1': { status: 200, body: project },
      'GET /projects/prj_1/gates': { status: 200, body: { gates: allOn } },
      'PATCH /projects/prj_1': ({ body }) => ({
        status: 200,
        body: { ...project, defaultBaseBranch: (body as { defaultBaseBranch?: string }).defaultBaseBranch ?? 'main' },
      }),
      'PUT /projects/prj_1/gates': ({ body }) => ({ status: 200, body: { gates: (body as { gates: object }).gates } }),
      'DELETE /projects/prj_1': { status: 204 },
      ...routes,
    })
  }

  async function open(path = '/projects/prj_1/settings') {
    ;({ app } = await openApp(path))
    await eventually(() => expect(app!.find('[data-testid="gates"] input').exists()).toBe(true))
    return app!
  }

  function box(view: VueWrapper, label: string) {
    const choice = view.findAll('label.choice').find((each) => each.text() === label)
    if (!choice) throw new Error(`No box ${label}.`)
    return choice.find('input')
  }

  it('saves the base branch', async () => {
    const seen = engine()
    const view = await open()

    expect(view.find('main h1').text()).toBe('Project settings')
    expect(view.find('.facts').text()).toContain('github.com')
    const input = view.find('form.branch input')
    expect((input.element as HTMLInputElement).value).toBe('main')
    await input.setValue('release')
    await view.find('form.branch').trigger('submit')
    await flushPromises()

    expect(seen.find((request) => request.method === 'PATCH')?.body).toEqual({ defaultBaseBranch: 'release' })
    expect(view.find('[data-testid="saved"]').text()).toBe('Saved.')
  })

  it('saves the store ids of a flavor, once they look right', async () => {
    const seen = engine()
    const view = await open()

    const form = view.find('form[data-flavor="dev"]')
    expect(form.findAll('input')).toHaveLength(3)
    const [android, , apple] = form.findAll('input')
    const save = form.find('button')
    expect(save.attributes('disabled')).toBeDefined()

    await apple!.setValue('com.acme')
    expect(form.text()).toContain('It looks like 1234567890.')
    expect(save.attributes('disabled')).toBeDefined()

    await apple!.setValue('1234567890')
    await android!.setValue('1:123:android:abc')
    await form.find('[data-testid="app-store-release"]').setValue('phased')
    await form.trigger('submit')
    await flushPromises()

    expect(seen.find((request) => request.method === 'PATCH')?.body).toEqual({
      apps: [
        {
          path: '.',
          flavors: [
            {
              name: 'dev',
              appleAppId: '1234567890',
              appStoreRelease: 'phased',
              firebaseAppId: { android: '1:123:android:abc', ios: '' },
            },
          ],
        },
      ],
    })
    expect(view.find('[data-testid="saved"]').text()).toContain('The next dispatch uploads to these apps.')
  })

  it('names the app when there are several, and says when one has no platform', async () => {
    const project = projectOf()
    const [first] = project.profile.apps
    project.profile.apps = [first!, { ...first!, name: 'admin', path: 'admin', hasAndroid: false, hasIos: false }]
    engine('admin', {}, project)
    const view = await open()

    expect(view.find('[data-testid="store-ids"]').text()).toContain('admin (admin)')
    expect(view.find('[data-testid="store-ids"]').text()).toContain('This app has no Android or iOS app to upload.')
  })

  it('turns Linux iOS builds off, and back when the engine refuses', async () => {
    const project = projectOf()
    project.profile.apps[0]!.iosLinuxLimits = ['A plugin builds with CocoaPods.']
    const seen = engine('admin', {}, project)
    const view = await open()

    const linux = box(view, 'Linux runners may build app for iOS')
    expect(view.find('[data-testid="ios-linux"]').text()).toContain('A plugin builds with CocoaPods.')
    await linux.setValue(false)
    await flushPromises()
    expect(seen.find((request) => request.method === 'PATCH')?.body).toEqual({
      apps: [{ path: '.', iosLinux: false }],
    })

    app?.unmount()
    setActivePinia(createPinia())
    engine('admin', { 'PATCH /projects/prj_1': { status: 500, body: errorBody('internal', 'Broken.') } })
    const again = await open()
    const refused = box(again, 'Linux runners may build app for iOS')
    await refused.setValue(false)
    await flushPromises()
    expect((refused.element as HTMLInputElement).checked).toBe(true)
    expect(again.find('[role="alert"]').text()).toBe('Broken.')
  })

  it('has no Linux iOS switch for a project without iOS', async () => {
    const project = projectOf()
    project.profile.apps[0]!.hasIos = false
    engine('admin', {}, project)
    const view = await open()

    expect(view.find('[data-testid="ios-linux"]').exists()).toBe(false)
  })

  it('turns a gate off after asking, and keeps it when the admin changes their mind', async () => {
    const seen = engine()
    const view = await open()

    const push = box(view, 'push')
    await push.setValue(false)
    expect((push.element as HTMLInputElement).checked).toBe(true)
    const dialog = view.find('[role="dialog"]')
    expect(dialog.attributes('aria-label')).toBe('Turn the push gate off?')
    await dialog.findAll('button').find((button) => button.text() === 'Keep the gate')!.trigger('click')
    expect(view.find('[role="dialog"]').exists()).toBe(false)
    expect(seen.some((request) => request.method === 'PUT')).toBe(false)

    await push.setValue(false)
    await view.find('[role="dialog"] button.danger').trigger('click')
    await flushPromises()

    expect(seen.find((request) => request.method === 'PUT')?.body).toEqual({ gates: { ...allOn, push: false } })
    expect(view.find('[role="dialog"]').exists()).toBe(false)
    expect((box(view, 'push').element as HTMLInputElement).checked).toBe(false)
  })

  it('turns a gate back on at once', async () => {
    const seen = engine('releaser', {
      'GET /projects/prj_1/gates': { status: 200, body: { gates: { ...allOn, merge: false } } },
    })
    const view = await open()

    const merge = box(view, 'merge')
    expect(merge.attributes('disabled')).toBeUndefined()
    // A releaser may turn gates on, never off.
    expect(box(view, 'push').attributes('disabled')).toBeDefined()
    await merge.setValue(true)
    await flushPromises()

    expect(seen.find((request) => request.method === 'PUT')?.body).toEqual({ gates: allOn })
    expect(view.find('[role="dialog"]').exists()).toBe(false)
  })

  it('says why a gate stayed on', async () => {
    engine('admin', {
      'PUT /projects/prj_1/gates': { status: 403, body: errorBody('forbidden', 'Only an admin turns a gate off.') },
    })
    const view = await open()

    await box(view, 'merge').setValue(false)
    await view.find('[role="dialog"] button.danger').trigger('click')
    await flushPromises()

    expect(view.find('[role="dialog"] [role="alert"]').text()).toBe('Only an admin turns a gate off.')
  })

  it('removes the project after asking, then lists the projects', async () => {
    const seen = engine()
    const view = await open()

    await view.findAll('button').find((button) => button.text() === 'Remove…')!.trigger('click')
    expect(view.find('[role="dialog"]').attributes('aria-label')).toBe('Remove acme/app?')
    await view.find('[role="dialog"] button.danger').trigger('click')
    await eventually(() => expect(view.find('main h1').text()).toBe('Projects'))

    expect(seen.some((request) => request.method === 'DELETE')).toBe(true)
  })

  it('says why a project stayed', async () => {
    engine('admin', {
      'DELETE /projects/prj_1': { status: 409, body: errorBody('conflict', 'It has releases.') },
    })
    const view = await open()

    await view.findAll('button').find((button) => button.text() === 'Remove…')!.trigger('click')
    await view.find('[role="dialog"] button.danger').trigger('click')
    await flushPromises()

    expect(view.find('[role="dialog"] [role="alert"]').text()).toBe('It has releases.')
    await view.findAll('[role="dialog"] button').find((button) => button.text() === 'Keep')!.trigger('click')
    expect(view.find('[role="alert"]').exists()).toBe(false)
  })

  it('shows a viewer the settings without changing anything', async () => {
    engine('viewer')
    const view = await open()

    expect(view.find('form.branch input').attributes('disabled')).toBeDefined()
    expect(view.find('form.branch button').exists()).toBe(false)
    expect(view.find('form[data-flavor="dev"] button').exists()).toBe(false)
    expect(box(view, 'push').attributes('disabled')).toBeDefined()
    expect(view.text()).not.toContain('Remove the project')
  })

  it('says when the project is gone, or could not be read', async () => {
    engine('admin', { 'GET /projects/prj_1': { status: 404, body: errorBody('not_found', 'No.') } })
    ;({ app } = await openApp('/projects/prj_1/settings'))
    await eventually(() => expect(app!.text()).toContain('This project is no longer on the engine.'))
    app.unmount()

    setActivePinia(createPinia())
    engine('admin', { 'GET /projects/prj_1': { status: 500, body: errorBody('internal', 'Broken.') } })
    ;({ app } = await openApp('/projects/prj_1/settings'))
    await eventually(() => expect(app!.find('[role="alert"]').text()).toBe('Broken.'))
  })

  it('is linked from the project page', async () => {
    engine()
    ;({ app } = await openApp('/projects/prj_1'))
    await eventually(() =>
      expect(app!.find('a[href="/projects/prj_1/settings"]').text()).toBe('Settings'),
    )
  })
})
