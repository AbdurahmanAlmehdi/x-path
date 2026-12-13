import { defineStore } from 'pinia'
import { ref } from 'vue'

import { api, apiBase, dataOf, failureMessage, type Artifact } from '@/api/client'
import { useCommand } from '@/api/requests'
import { followEvents, payloadValue } from '@/api/sockets'
import { coalesced } from '@/app/coalesce'

/**
 * Where the browser downloads [artifact]: the engine streams it with its
 * size, its SHA-256 and its file name, on the session cookie as any `GET`.
 */
export function downloadUrl(artifact: Pick<Artifact, 'id'>): string {
  return `${apiBase}/artifacts/${encodeURIComponent(artifact.id)}/download`
}

/**
 * The files the job page's job produced (its builds and manifest), and
 * pinning one, so the engine keeps it when it frees up space.
 */
export const useArtifactsStore = defineStore('artifacts', () => {
  const jobId = ref<string | null>(null)
  const artifacts = ref<Artifact[]>([])
  const loaded = ref(false)
  /** Why the artifacts could not be read. */
  const error = ref<string | null>(null)
  /** The artifact being pinned or unpinned ([busy]), and why the engine refused the last ([error]). */
  const pinning = useCommand<string | null>(null)

  async function load(job: string) {
    try {
      const read = await dataOf(api.GET('/jobs/{id}/artifacts', { params: { path: { id: job } } }))
      if (jobId.value !== job) return
      artifacts.value = read.artifacts
      error.value = null
    } catch (failure) {
      if (jobId.value === job) error.value = failureMessage(failure)
    } finally {
      if (jobId.value === job) loaded.value = true
    }
  }

  const refresh = coalesced(() => (jobId.value ? load(jobId.value) : Promise.resolve()))

  /** Shows the artifacts of [job]. */
  async function open(job: string): Promise<void> {
    if (jobId.value !== job) {
      jobId.value = job
      artifacts.value = []
      loaded.value = false
      error.value = null
      pinning.dismiss()
    }
    await load(job)
  }

  /** Reads again when the job changes state: a finished build has stored its files. */
  function follow(): () => void {
    return followEvents((item) => {
      if (item.kind === 'event') {
        if (item.event.type !== 'job.state_changed') return
        if (payloadValue(item.event, 'jobId') !== jobId.value) return
      }
      void refresh()
    })
  }

  /** Pins [artifact] ([pinned]) or unpins it; `false` when the engine refused. */
  async function setPinned(artifact: Artifact, pinned: boolean): Promise<boolean> {
    if (pinning.busy.value !== null) return false
    const params = { params: { path: { id: artifact.id } } }
    const done = await pinning.run(artifact.id, async () => {
      const changed = await dataOf(
        pinned ? api.POST('/artifacts/{id}/pin', params) : api.POST('/artifacts/{id}/unpin', params),
      )
      artifacts.value = artifacts.value.map((each) => (each.id === changed.id ? changed : each))
      return true
    })
    return done ?? false
  }

  return {
    jobId,
    artifacts,
    loaded,
    error,
    pinningId: pinning.busy,
    pinError: pinning.error,
    open,
    follow,
    setPinned,
  }
})
