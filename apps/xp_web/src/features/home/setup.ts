import type { AppProfile, Credential, FlavorProfile, Project } from '@/api/client'

/** The steps from a new engine to a first green build (U5a), in order, as the Mac app's checklist. */
export type SetupStepKind = 'gitHub' | 'project' | 'credentials' | 'storeIds' | 'runners' | 'firstBuild'

/** The flavor a step is about: the first one still missing what it needs. */
export interface SetupTarget {
  app: string
  appName: string
  flavor: string
}

/** One step of the checklist. */
export interface SetupStep {
  kind: SetupStepKind
  done: boolean
  /** For `credentials` and `storeIds`: the first flavor still missing them. */
  target?: SetupTarget
  /** For `runners`: why no runner can run a build. */
  reasons?: string[]
}

/** What the checklist reads from the engine. */
export interface SetupFacts {
  /** The project the checklist is for, or `null` on an engine with none yet. */
  project: Project | null
  /** Whether the engine has a GitHub token GitHub accepts. */
  gitHubConnected: boolean
  /** The credentials the flavors of [project] use. */
  credentials: Credential[]
  /** Whether [project] has a run. */
  hasRun: boolean
  /** Why the jobs of a dev build would wait for a runner; empty when one can run them all. */
  waitReasons: string[]
}

function firstFlavor(
  project: Project,
  missing: (app: AppProfile, flavor: FlavorProfile) => boolean,
): SetupTarget | undefined {
  for (const app of project.profile.apps) {
    for (const flavor of app.flavors) {
      if (missing(app, flavor)) return { app: app.path, appName: app.name, flavor: flavor.name }
    }
  }
  return undefined
}

/**
 * The steps, in order. The GitHub step is for GitHub projects (and for an
 * engine with no project yet), never for one on another host; the runners
 * step only shows when no runner can run a dev build.
 */
export function setupSteps(facts: SetupFacts): SetupStep[] {
  const { project } = facts
  const withoutCredentials =
    project &&
    firstFlavor(
      project,
      (app, flavor) =>
        !facts.credentials.some((credential) => credential.app === app.path && credential.flavor === flavor.name),
    )
  const withoutStoreIds =
    project &&
    firstFlavor(
      project,
      (app, flavor) =>
        (app.hasAndroid && !flavor.firebaseAppId?.android) || (app.hasIos && !flavor.appleAppId),
    )
  const steps: SetupStep[] = []
  if (project === null || project.host === 'github.com') {
    steps.push({ kind: 'gitHub', done: facts.gitHubConnected })
  }
  steps.push(
    { kind: 'project', done: project !== null },
    { kind: 'credentials', done: project !== null && !withoutCredentials, target: withoutCredentials ?? undefined },
    { kind: 'storeIds', done: project !== null && !withoutStoreIds, target: withoutStoreIds ?? undefined },
  )
  if (facts.waitReasons.length > 0) steps.push({ kind: 'runners', done: false, reasons: facts.waitReasons })
  steps.push({ kind: 'firstBuild', done: facts.hasRun })
  return steps
}

/** What each step is called, and what it says while it is not done. */
export function stepText(step: SetupStep): { title: string; body?: string } {
  switch (step.kind) {
    case 'gitHub':
      return {
        title: 'Connect GitHub',
        body: 'The engine reads and releases projects on GitHub with a token. A project on another git host needs none.',
      }
    case 'project':
      return {
        title: 'Add a project',
        body: "A Flutter app's repository. The engine scans it for apps and flavors.",
      }
    case 'credentials':
      return {
        title: 'Add credentials',
        body: step.target
          ? `Every flavor needs the keys that sign and upload it. ${step.target.flavor} has none yet.`
          : undefined,
      }
    case 'storeIds':
      return {
        title: 'Set the store ids',
        body: step.target
          ? `A build is uploaded to the app id its flavor has in Firebase or App Store Connect. ${step.target.flavor} is missing one.`
          : undefined,
      }
    case 'runners':
      return { title: 'Find a machine for the builds', body: step.reasons?.join(' ') }
    case 'firstBuild':
      return {
        title: 'Run a first build',
        body: 'An unsigned build needs no credential or store id: it shows the project builds before signing is set up.',
      }
  }
}
