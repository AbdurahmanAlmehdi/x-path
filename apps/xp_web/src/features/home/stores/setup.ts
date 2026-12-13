import { defineStore } from 'pinia'
import { computed, ref } from 'vue'

import { api, dataOf, type Credential, type DispatchPlan, type Project } from '@/api/client'
import { followEvents } from '@/api/sockets'
import { coalesced } from '@/app/coalesce'
import { useSessionStore } from '@/features/session/stores/session'

import { setupSteps } from '../setup'

/** The event types that may move a step of the checklist. */
const concerning = ['project.', 'credential.', 'run.', 'runner.', 'release.']

/**
 * The setup checklist of the home page (U5a), for the engine's first
 * project: GitHub, the project, its credentials and store ids, a runner and
 * a first build, each read from the engine and kept up to date by its
 * events. It hides once every step is done or the project has a release.
 */
export const useSetupStore = defineStore('setup', () => {
  const loaded = ref(false)
  const project = ref<Project | null>(null)
  const gitHubConnected = ref(false)
  const credentials = ref<Credential[]>([])
  const hasRun = ref(false)
  /** Whether the project has a release; `null` until the releases arrive. */
  const hasRelease = ref<boolean | null>(null)
  const waitReasons = ref<string[]>([])
  /** The built-in `smoke-build` of the project, for "Try an unsigned build". */
  const smokeWorkflowId = ref<string | null>(null)

  const steps = computed(() =>
    setupSteps({
      project: project.value,
      gitHubConnected: gitHubConnected.value,
      credentials: credentials.value,
      hasRun: hasRun.value,
      waitReasons: waitReasons.value,
    }),
  )
  const doneCount = computed(() => steps.value.filter((step) => step.done).length)
  /** The first step not done: its button leads. */
  const next = computed(() => steps.value.find((step) => !step.done) ?? null)
  const visible = computed(
    () => loaded.value && (project.value === null || hasRelease.value === false) && next.value !== null,
  )

  async function readGitHub(): Promise<boolean> {
    try {
      const token = await dataOf(api.GET('/github-token'))
      return token.stored && token.status === 'verified'
    } catch {
      return false
    }
  }

  /**
   * The built-in smoke build of [projectId], and why the jobs of its dev
   * build would wait for a runner, from the engine's dry run (UX-01). A
   * dry run is a dispatch, so it needs `develop`: a viewer gets no runner
   * step.
   */
  async function readBuilds(projectId: string): Promise<{ smoke: string | null; reasons: string[] }> {
    try {
      const { workflows } = await dataOf(
        api.GET('/projects/{id}/workflows', { params: { path: { id: projectId } } }),
      )
      const idOf = (name: string) =>
        workflows.find((workflow) => workflow.builtin && workflow.name === name)?.id ?? null
      const devBuild = idOf('dev-build')
      if (devBuild === null || !useSessionStore().can('develop')) return { smoke: idOf('smoke-build'), reasons: [] }
      const plan = await dataOf(
        api.POST('/projects/{id}/workflows/{workflowId}/dispatch', {
          params: { path: { id: projectId, workflowId: devBuild }, query: { dryRun: true } },
          body: {},
        }),
      )
      const reasons = new Set(
        (plan as DispatchPlan).stages.flatMap((stage) =>
          stage.jobs.flatMap((job) => (job.waitReason ? [job.waitReason] : [])),
        ),
      )
      return { smoke: idOf('smoke-build'), reasons: [...reasons] }
    } catch {
      return { smoke: null, reasons: [] }
    }
  }

  async function readProject(id: string) {
    const params = { params: { path: { id } } }
    const [read, runs, releases, builds] = await Promise.all([
      dataOf(api.GET('/projects/{id}/credentials', params)).catch(() => ({ credentials: [] })),
      dataOf(api.GET('/projects/{id}/runs', { params: { path: { id }, query: { limit: 1 } } })).catch(() => ({
        runs: [],
      })),
      dataOf(api.GET('/releases', { params: { query: { project: id } } })).catch(() => null),
      readBuilds(id),
    ])
    credentials.value = read.credentials
    hasRun.value = runs.runs.length > 0
    hasRelease.value = releases === null ? null : releases.releases.length > 0
    smokeWorkflowId.value = builds.smoke
    waitReasons.value = builds.reasons
  }

  /** Reads where the setup stands. */
  const load = coalesced(async () => {
    const [connected, projects] = await Promise.all([
      readGitHub(),
      dataOf(api.GET('/projects')).catch(() => null),
    ])
    gitHubConnected.value = connected
    // The engine lists projects oldest first: the checklist is for the first.
    project.value = projects?.projects[0] ?? null
    if (project.value) {
      await readProject(project.value.id)
    } else {
      credentials.value = []
      hasRun.value = false
      hasRelease.value = null
      waitReasons.value = []
      smokeWorkflowId.value = null
    }
    loaded.value = projects !== null
  })

  /** Reads again when something a step depends on changes. Returns the function that stops. */
  function follow(): () => void {
    return followEvents((item) => {
      if (item.kind === 'resync' || concerning.some((prefix) => item.event.type.startsWith(prefix))) void load()
    })
  }

  return {
    loaded,
    project,
    gitHubConnected,
    credentials,
    hasRun,
    hasRelease,
    waitReasons,
    smokeWorkflowId,
    steps,
    doneCount,
    next,
    visible,
    load,
    follow,
  }
})
