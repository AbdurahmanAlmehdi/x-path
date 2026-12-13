<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'

import type { AppProfile, GateAction } from '@/api/client'
import { gateAction } from '@/features/approvals/labels'
import { useSessionStore } from '@/features/session/stores/session'
import Dialog from '@/ui/Dialog.vue'
import { useFollowing } from '@/ui/following'

import StoreIdsForm from '../components/StoreIdsForm.vue'
import { gateActions, type StoreIds, useProjectSettingsStore } from '../stores/projectSettings'

const route = useRoute()
const router = useRouter()
const session = useSessionStore()
const store = useProjectSettingsStore()

const projectId = computed(() => String(route.params.id))
const branch = ref('')

watch(projectId, (id) => void store.open(id), { immediate: true })
watch(
  () => store.project?.defaultBaseBranch,
  (current) => {
    branch.value = current ?? ''
  },
  { immediate: true },
)
useFollowing(store.follow)

/** The gate whose turning off is being confirmed. */
const turningOff = ref<GateAction | null>(null)
const removing = ref(false)

const canDevelop = computed(() => session.can('develop'))

async function saveIds(app: AppProfile, flavor: string, ids: StoreIds) {
  await store.saveStoreIds(app, flavor, ids)
}

/** A box shows what the engine has: back as it was when the engine refused. */
async function toggled(box: HTMLInputElement, change: (on: boolean) => Promise<boolean>) {
  const on = box.checked
  if (!(await change(on))) box.checked = !on
}

function toggleGate(action: GateAction, event: Event) {
  const box = event.target as HTMLInputElement
  if (box.checked) {
    void toggled(box, (on) => store.setGate(action, on))
    return
  }
  // The box stays on until the gate is off on the engine.
  box.checked = true
  turningOff.value = action
}

function toggleIosLinux(app: AppProfile, event: Event) {
  void toggled(event.target as HTMLInputElement, (on) => store.setIosLinux(app, on))
}

async function turnOff(action: GateAction) {
  if (await store.setGate(action, false)) turningOff.value = null
}

async function remove() {
  if (await store.remove()) await router.replace({ name: 'projects' })
}

function closeDialogs() {
  turningOff.value = null
  removing.value = false
  store.dismiss()
}

/** The apps with an iOS app: their iOS builds may go to Linux runners. */
const iosApps = computed(() => store.project?.profile.apps.filter((app) => app.hasIos) ?? [])
</script>

<template>
  <section>
    <p v-if="store.missing" class="notice">This project is no longer on the engine.</p>
    <p v-if="store.error" class="alert" role="alert">{{ store.error }}</p>
    <template v-if="store.project">
      <header class="page-header">
        <div>
          <p class="muted">
            <RouterLink :to="{ name: 'project', params: { id: store.project.id } }">{{ store.project.fullName }}</RouterLink>
          </p>
          <h1 class="xp-type-headline">Project settings</h1>
        </div>
      </header>
      <p v-if="store.saveError && !turningOff && !removing" class="alert" role="alert">{{ store.saveError }}</p>
      <p v-if="store.saved && store.saved !== 'remove'" class="notice" role="status" data-testid="saved">
        {{ store.saved === 'storeIds' ? 'Saved. The next dispatch uploads to these apps.' : 'Saved.' }}
      </p>

      <section class="panel">
        <h2 class="xp-type-title">Repository</h2>
        <dl class="facts">
          <dt>Git host</dt>
          <dd>{{ store.project.host }}</dd>
          <dt>Remote</dt>
          <dd class="mono">{{ store.project.remote }}</dd>
        </dl>
        <form class="form branch" @submit.prevent="store.saveBaseBranch(branch)">
          <label class="field">
            <span class="xp-type-label">Base branch</span>
            <input v-model="branch" type="text" class="mono" :disabled="!canDevelop" spellcheck="false" autocomplete="off" />
          </label>
          <div v-if="canDevelop" class="actions">
            <button
              type="submit"
              :disabled="store.busy !== null || branch.trim() === '' || branch.trim() === store.project.defaultBaseBranch"
            >
              Save
            </button>
          </div>
        </form>
      </section>

      <section class="panel" data-testid="store-ids">
        <h2 class="xp-type-title">Store ids</h2>
        <p class="muted">
          The built-in workflows upload each flavor's builds to these apps when a dispatch names none. The scan fills in
          the Firebase ids its files name.
        </p>
        <p v-if="store.project.profile.apps.length === 0" class="muted">No Flutter app found.</p>
        <section v-for="app in store.project.profile.apps" :key="app.path" class="app">
          <h3 v-if="store.project.profile.apps.length > 1" class="xp-type-body-strong">{{ app.name }} ({{ app.path }})</h3>
          <StoreIdsForm
            v-for="flavor in app.flavors"
            :key="`${app.path}/${flavor.name}`"
            :app="app"
            :flavor="flavor"
            :editable="canDevelop"
            :busy="store.busy !== null"
            @save="saveIds(app, flavor.name, $event)"
          />
        </section>
      </section>

      <section v-if="iosApps.length > 0" class="panel" data-testid="ios-linux">
        <h2 class="xp-type-title">iOS builds on Linux</h2>
        <p class="muted">
          Linux runners can build some iOS apps. Turning it off sends every iOS job of the app to a Mac.
        </p>
        <div v-for="app in iosApps" :key="app.path" class="ios-app">
          <label class="choice">
            <input
              type="checkbox"
              :checked="app.iosLinux !== false"
              :disabled="!canDevelop || store.busy !== null"
              @change="toggleIosLinux(app, $event)"
            />
            Linux runners may build {{ app.name }} for iOS
          </label>
          <ul v-if="app.iosLinuxLimits?.length" class="muted limits">
            <li v-for="limit in app.iosLinuxLimits" :key="limit">{{ limit }}</li>
          </ul>
        </div>
      </section>

      <section class="panel" data-testid="gates">
        <h2 class="xp-type-title">Gates</h2>
        <p class="muted">
          These actions wait for an approval before they happen. Agents can never turn a gate off; only an admin can.
        </p>
        <p v-if="!store.gates" class="muted">Loading…</p>
        <ul v-else class="gates">
          <li v-for="action in gateActions" :key="action">
            <label class="choice">
              <input
                type="checkbox"
                :checked="store.gates[action]"
                :disabled="
                  store.busy !== null ||
                    !session.can('release') ||
                    (store.gates[action] && !session.can('administer'))
                "
                @change="toggleGate(action, $event)"
              />
              {{ gateAction(action) }}
            </label>
          </li>
        </ul>
      </section>

      <section v-if="session.can('administer')" class="panel">
        <h2 class="xp-type-title">Remove the project</h2>
        <p class="muted">
          The engine forgets the project, its workflows and runs. The repository and the stores are not touched.
        </p>
        <div class="actions">
          <button type="button" class="danger" @click="removing = true">Remove…</button>
        </div>
      </section>
    </template>
    <p v-else-if="!store.missing && !store.error" class="muted">Loading…</p>

    <Dialog v-if="turningOff" :title="`Turn the ${gateAction(turningOff)} gate off?`" @close="closeDialogs">
      <p>Every {{ gateAction(turningOff) }} of this project then happens without asking anyone.</p>
      <p class="muted">Jobs that wait for a {{ gateAction(turningOff) }} approval go on at once, without review.</p>
      <p v-if="store.saveError" class="alert" role="alert">{{ store.saveError }}</p>
      <template #footer>
        <button type="button" @click="closeDialogs">Keep the gate</button>
        <button type="button" class="danger" :disabled="store.busy !== null" @click="turnOff(turningOff)">
          Turn off
        </button>
      </template>
    </Dialog>

    <Dialog v-if="removing && store.project" :title="`Remove ${store.project.fullName}?`" @close="closeDialogs">
      <p>Its workflows, runs and releases go from this engine. Credentials stay.</p>
      <p v-if="store.saveError" class="alert" role="alert">{{ store.saveError }}</p>
      <template #footer>
        <button type="button" @click="closeDialogs">Keep</button>
        <button type="button" class="danger" :disabled="store.busy !== null" @click="remove">Remove</button>
      </template>
    </Dialog>
  </section>
</template>

<style scoped>
.branch {
  margin-top: var(--xp-space-12);
}

.app h3 {
  margin: var(--xp-space-12) 0 0;
}

.gates {
  list-style: none;
  margin: 0;
  padding: 0;
  display: grid;
  gap: var(--xp-space-6);
}

.choice {
  display: inline-flex;
  align-items: center;
  gap: var(--xp-space-8);
}

.ios-app + .ios-app {
  margin-top: var(--xp-space-8);
}

.limits {
  margin: var(--xp-space-4) 0 0;
}
</style>
