import { describe, expect, it } from 'vitest'

import { flavorCredentialOf, projectOf } from '@/testing/fixtures'

import { type SetupFacts, setupSteps, stepText } from './setup'

const none: SetupFacts = { project: null, gitHubConnected: false, credentials: [], hasRun: false, waitReasons: [] }

function storeIdsDone() {
  const project = projectOf()
  for (const flavor of project.profile.apps[0]!.flavors) {
    flavor.appleAppId = '42'
    flavor.firebaseAppId = { android: '1:2:android:ab' }
  }
  return project
}

describe('setupSteps', () => {
  it('starts with GitHub and a project on an engine with none', () => {
    expect(setupSteps(none).map((step) => [step.kind, step.done])).toEqual([
      ['gitHub', false],
      ['project', false],
      ['credentials', false],
      ['storeIds', false],
      ['firstBuild', false],
    ])
  })

  it('names the first flavor missing credentials or store ids', () => {
    const steps = setupSteps({
      ...none,
      project: projectOf(),
      gitHubConnected: true,
      credentials: [flavorCredentialOf({ flavor: 'dev' })],
    })

    expect(steps.find((step) => step.kind === 'gitHub')?.done).toBe(true)
    expect(steps.find((step) => step.kind === 'credentials')).toEqual({
      kind: 'credentials',
      done: false,
      target: { app: '.', appName: 'app', flavor: 'prod' },
    })
    expect(steps.find((step) => step.kind === 'storeIds')?.target?.flavor).toBe('dev')
  })

  it('is done for a project with every credential and store id and a run', () => {
    const steps = setupSteps({
      ...none,
      project: storeIdsDone(),
      gitHubConnected: true,
      credentials: [flavorCredentialOf({ flavor: 'dev' }), flavorCredentialOf({ flavor: 'prod' })],
      hasRun: true,
    })

    expect(steps.every((step) => step.done)).toBe(true)
    expect(steps.find((step) => step.kind === 'storeIds')?.target).toBeUndefined()
  })

  it('asks only for the store ids of the platforms an app has', () => {
    const project = projectOf()
    project.profile.apps[0]!.hasIos = false
    for (const flavor of project.profile.apps[0]!.flavors) flavor.firebaseAppId = { android: '1:2:android:ab' }

    expect(setupSteps({ ...none, project }).find((step) => step.kind === 'storeIds')?.done).toBe(true)
  })

  it('leaves GitHub out for a project on another host, and adds runners when a build would wait', () => {
    const steps = setupSteps({
      ...none,
      project: projectOf({ host: 'bitbucket.org' }),
      waitReasons: ['No runner has android.'],
    })

    expect(steps.map((step) => step.kind)).toEqual(['project', 'credentials', 'storeIds', 'runners', 'firstBuild'])
    expect(steps.find((step) => step.kind === 'runners')).toEqual({
      kind: 'runners',
      done: false,
      reasons: ['No runner has android.'],
    })
  })
})

describe('stepText', () => {
  it('says what each step is, and what it waits for', () => {
    const target = { app: '.', appName: 'app', flavor: 'prod' }
    expect(stepText({ kind: 'gitHub', done: false }).title).toBe('Connect GitHub')
    expect(stepText({ kind: 'project', done: false }).title).toBe('Add a project')
    expect(stepText({ kind: 'credentials', done: false, target }).body).toContain('prod has none yet.')
    expect(stepText({ kind: 'credentials', done: true }).body).toBeUndefined()
    expect(stepText({ kind: 'storeIds', done: false, target }).body).toContain('prod is missing one.')
    expect(stepText({ kind: 'storeIds', done: true }).body).toBeUndefined()
    expect(stepText({ kind: 'runners', done: false, reasons: ['A.', 'B.'] }).body).toBe('A. B.')
    expect(stepText({ kind: 'firstBuild', done: false }).title).toBe('Run a first build')
  })
})
