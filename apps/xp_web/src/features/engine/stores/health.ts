import { defineStore } from 'pinia'
import { computed, ref } from 'vue'

import { api, dataOf, failureMessage, type EngineCheck } from '@/api/client'

/**
 * The engine's health: what `GET /doctor` finds on the machine it runs on
 * (its runner's capabilities, its secrets, its GitHub token, credentials
 * refused at their last check, SSH to other git hosts), and whether it
 * could reach its secrets (`GET /status`). The doctor's checks take a
 * moment, so it is read when asked.
 */
export const useEngineHealthStore = defineStore('engineHealth', () => {
  const checks = ref<EngineCheck[]>([])
  const secretsLocked = ref(false)
  const loaded = ref(false)
  const checking = ref(false)
  const error = ref<string | null>(null)

  /** The checks that found something missing. */
  const missing = computed(() => checks.value.filter((check) => check.state === 'missing'))
  /** Whether nothing is missing and the secrets are reachable. */
  const healthy = computed(() => loaded.value && !secretsLocked.value && missing.value.length === 0)

  /** Asks the engine to check itself. */
  async function check(): Promise<void> {
    if (checking.value) return
    checking.value = true
    try {
      const [doctor, status] = await Promise.all([dataOf(api.GET('/doctor')), dataOf(api.GET('/status'))])
      checks.value = doctor.checks
      secretsLocked.value = status.secretsLocked
      error.value = null
    } catch (failure) {
      error.value = failureMessage(failure)
    } finally {
      checking.value = false
      loaded.value = true
    }
  }

  return { checks, secretsLocked, loaded, checking, error, missing, healthy, check }
})
