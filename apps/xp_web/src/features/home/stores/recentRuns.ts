import { defineStore } from 'pinia'
import { ref } from 'vue'

import { api, dataOf, type Run } from '@/api/client'
import { useLoad } from '@/api/requests'
import { followEvents } from '@/api/sockets'
import { useWorkflowsStore } from '@/features/projects/stores/workflows'

/** How many runs the home page shows. */
export const recentRunsCount = 8

/** The newest runs of the engine, of every project, for the home page. */
export const useRecentRunsStore = defineStore('recentRuns', () => {
  const runs = ref<Run[]>([])
  const workflows = useWorkflowsStore()

  const { loaded, error, load } = useLoad(async () => {
    runs.value = (await dataOf(api.GET('/runs', { params: { query: { limit: recentRunsCount } } }))).runs
    void workflows.know(runs.value.map((run) => run.projectId))
  })

  /** Reads again when a run is dispatched or one of its jobs changes. Returns the function that stops. */
  function follow(): () => void {
    return followEvents((item) => {
      if (item.kind === 'resync' || item.event.type === 'run.dispatched' || item.event.type === 'job.state_changed') {
        void load()
      }
    })
  }

  return { runs, loaded, error, load, follow }
})
