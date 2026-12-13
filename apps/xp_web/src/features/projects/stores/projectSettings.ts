import { defineStore } from 'pinia'
import { ref } from 'vue'

import {
  api,
  ApiFailure,
  dataOf,
  doneOf,
  failureMessage,
  type AppProfile,
  type FlavorEdit,
  type FlavorProfile,
  type GateAction,
  type ProfileEdits,
  type Project,
} from '@/api/client'
import { useCommand } from '@/api/requests'
import { followEvents, payloadValue } from '@/api/sockets'
import { coalesced } from '@/app/coalesce'

/** The gates (D-13), in the order the page lists them. */
export const gateActions: GateAction[] = [
  'prod_release',
  'prod_patch',
  'store_submission',
  'push',
  'merge',
  'rollout',
  'delete',
]


/**
 * How an App Store version goes live once Apple approves it; empty leaves it
 * as App Store Connect has it.
 */
export type AppStoreRelease = NonNullable<FlavorEdit['appStoreRelease']>

/** The choices of [AppStoreRelease], as the settings show them. */
export const appStoreReleases: { value: AppStoreRelease; label: string }[] = [
  { value: '', label: 'As App Store Connect has it' },
  { value: 'manual', label: 'I release it by hand' },
  { value: 'automatic', label: 'Release it to everyone' },
  { value: 'phased', label: 'Release it over 7 days (phased)' },
]

/** The store ids of a flavor as the form edits them; empty is none. */
export interface StoreIds {
  appleAppId: string
  firebaseAndroid: string
  firebaseIos: string
  appStoreRelease: AppStoreRelease
}

/** The ids the form takes as text. */
export type StoreIdField = Exclude<keyof StoreIds, 'appStoreRelease'>

/** The store ids [flavor] has now. */
export function storeIdsOf(flavor: FlavorProfile): StoreIds {
  return {
    appleAppId: flavor.appleAppId ?? '',
    firebaseAndroid: flavor.firebaseAppId?.android ?? '',
    firebaseIos: flavor.firebaseAppId?.ios ?? '',
    appStoreRelease: flavor.appStoreRelease ?? '',
  }
}

const patterns: Record<StoreIdField, { pattern: RegExp; example: string }> = {
  appleAppId: { pattern: /^[0-9]*$/, example: '1234567890' },
  firebaseAndroid: { pattern: /^$|^[0-9]+:[0-9]+:android:[0-9a-f]+$/, example: '1:123456789012:android:abcdef' },
  firebaseIos: { pattern: /^$|^[0-9]+:[0-9]+:ios:[0-9a-f]+$/, example: '1:123456789012:ios:abcdef' },
}

/** Why [value] is not a store id of [field], or `null` when it is one (or empty). */
export function storeIdProblem(field: StoreIdField, value: string): string | null {
  const { pattern, example } = patterns[field]
  return pattern.test(value.trim()) ? null : `It looks like ${example}.`
}

/**
 * The edit that gives [flavor] of [app] the store ids [ids]: only the ids of
 * the platforms the app has, an empty one removing it.
 */
export function storeIdsEdit(app: AppProfile, flavor: string, ids: StoreIds): ProfileEdits {
  const edit: FlavorEdit = { name: flavor }
  const firebase: NonNullable<FlavorEdit['firebaseAppId']> = {}
  if (app.hasAndroid) firebase.android = ids.firebaseAndroid.trim()
  if (app.hasIos) {
    firebase.ios = ids.firebaseIos.trim()
    edit.appleAppId = ids.appleAppId.trim()
    edit.appStoreRelease = ids.appStoreRelease
  }
  if (Object.keys(firebase).length > 0) edit.firebaseAppId = firebase
  return { apps: [{ path: app.path, flavors: [edit] }] }
}

/** What the settings page saves, each on its own. */
export type SettingsSection = 'baseBranch' | 'storeIds' | 'iosLinux' | 'gates' | 'remove'

/**
 * Project settings (U6d): the base branch, the store ids of each flavor
 * (U2a), whether Linux runners may build iOS (ADR 0014), the gates (D-13)
 * and removing the project. The edits are kept by the engine apart from
 * the scan, so a rescan never undoes them.
 */
export const useProjectSettingsStore = defineStore('projectSettings', () => {
  const id = ref<string | null>(null)
  const project = ref<Project | null>(null)
  /** Whether each action waits for an approval, once read. */
  const gates = ref<Record<GateAction, boolean> | null>(null)
  /** Whether the engine has no such project (any more). */
  const missing = ref(false)
  /** Why the project could not be read. */
  const error = ref<string | null>(null)
  /** The section on its way to the engine ([busy]), and why the engine refused the last one ([error]). */
  const command = useCommand<SettingsSection | null>(null)
  /** The section the engine took last, for a word that it did. */
  const saved = ref<SettingsSection | null>(null)

  async function loadProject(projectId: string) {
    try {
      const found = await dataOf(api.GET('/projects/{id}', { params: { path: { id: projectId } } }))
      if (id.value !== projectId) return
      project.value = found
      missing.value = false
      error.value = null
    } catch (failure) {
      if (id.value !== projectId) return
      missing.value = failure instanceof ApiFailure && failure.status === 404
      error.value = missing.value ? null : failureMessage(failure)
    }
  }

  async function loadGates(projectId: string) {
    try {
      const read = await dataOf(api.GET('/projects/{id}/gates', { params: { path: { id: projectId } } }))
      if (id.value === projectId) gates.value = read.gates as Record<GateAction, boolean>
    } catch {
      // The project's own answer says what is wrong.
    }
  }

  const refresh = coalesced(() =>
    id.value ? Promise.all([loadProject(id.value), loadGates(id.value)]).then(() => {}) : Promise.resolve(),
  )

  /** Shows the settings of [projectId]. */
  async function open(projectId: string): Promise<void> {
    if (id.value !== projectId) {
      id.value = projectId
      project.value = null
      gates.value = null
      missing.value = false
      error.value = null
      saved.value = null
      command.dismiss()
    }
    await Promise.all([loadProject(projectId), loadGates(projectId)])
  }

  /** Reads again when the project is edited, scanned or its gates change. Returns the function that stops. */
  function follow(): () => void {
    return followEvents((item) => {
      if (item.kind === 'event') {
        if (!item.event.type.startsWith('project.')) return
        if (payloadValue(item.event, 'projectId') !== id.value) return
      }
      void refresh()
    })
  }

  /** Sends [section] with [send]; `true` when the engine took it. */
  async function save(section: SettingsSection, send: (projectId: string) => Promise<void>): Promise<boolean> {
    const projectId = id.value
    if (!projectId || command.busy.value !== null) return false
    saved.value = null
    const done = await command.run(section, async () => {
      await send(projectId)
      return true
    })
    if (done) saved.value = section
    return done ?? false
  }

  function edit(projectId: string, body: ProfileEdits) {
    return dataOf(api.PATCH('/projects/{id}', { params: { path: { id: projectId } }, body })).then(
      (edited) => {
        if (id.value === projectId) project.value = edited
      },
    )
  }

  /** Releases are based on [branch] from now on. */
  function saveBaseBranch(branch: string): Promise<boolean> {
    return save('baseBranch', (projectId) => edit(projectId, { defaultBaseBranch: branch.trim() }))
  }

  /** Gives [flavor] of [app] the store ids [ids]; the built-in workflows upload to them. */
  function saveStoreIds(app: AppProfile, flavor: string, ids: StoreIds): Promise<boolean> {
    return save('storeIds', (projectId) => edit(projectId, storeIdsEdit(app, flavor, ids)))
  }

  /** Whether Linux runners may build the iOS app of [app] (ADR 0014). */
  function setIosLinux(app: AppProfile, allowed: boolean): Promise<boolean> {
    return save('iosLinux', (projectId) => edit(projectId, { apps: [{ path: app.path, iosLinux: allowed }] }))
  }

  /** Whether [action] waits for an approval. Turning one off takes an admin. */
  function setGate(action: GateAction, on: boolean): Promise<boolean> {
    return save('gates', async (projectId) => {
      const read = await dataOf(
        api.PUT('/projects/{id}/gates', {
          params: { path: { id: projectId } },
          body: { gates: { ...gates.value, [action]: on } },
        }),
      )
      if (id.value === projectId) gates.value = read.gates as Record<GateAction, boolean>
    })
  }

  /** Removes the project from the engine; the repository and the stores are not touched. */
  function remove(): Promise<boolean> {
    return save('remove', (projectId) =>
      doneOf(api.DELETE('/projects/{id}', { params: { path: { id: projectId } } })),
    )
  }

  return {
    id,
    project,
    gates,
    missing,
    error,
    busy: command.busy,
    saveError: command.error,
    saved,
    open,
    follow,
    saveBaseBranch,
    saveStoreIds,
    setIosLinux,
    setGate,
    remove,
    dismiss: command.dismiss,
  }
})
