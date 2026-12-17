<script setup lang="ts">
import { computed, ref, watch } from 'vue'

import type { AppProfile, FlavorProfile } from '@/api/client'

import { appStoreReleases, type StoreIds, storeIdProblem, storeIdsOf } from '../stores/projectSettings'

const props = defineProps<{
  app: AppProfile
  flavor: FlavorProfile
  /** Whether the person may change it. */
  editable: boolean
  /** Whether a change is on its way to the engine. */
  busy: boolean
}>()

const emit = defineEmits<{ save: [ids: StoreIds] }>()

const ids = ref<StoreIds>(storeIdsOf(props.flavor))
// The engine's answer (a save, a rescan) is what the form shows next.
watch(
  () => props.flavor,
  (flavor) => {
    ids.value = storeIdsOf(flavor)
  },
)

/** The fields of the platforms the app has. */
const fields = computed(() =>
  [
    props.app.hasAndroid
      ? { key: 'firebaseAndroid' as const, label: 'Firebase Android app id', placeholder: '1:123456789012:android:abcdef' }
      : null,
    props.app.hasIos
      ? { key: 'firebaseIos' as const, label: 'Firebase iOS app id', placeholder: '1:123456789012:ios:abcdef' }
      : null,
    props.app.hasIos ? { key: 'appleAppId' as const, label: 'App Store Connect app id', placeholder: '1234567890' } : null,
  ].filter((field) => field !== null),
)

const problems = computed(() =>
  Object.fromEntries(fields.value.map((field) => [field.key, storeIdProblem(field.key, ids.value[field.key])])),
)
const changed = computed(() => JSON.stringify(ids.value) !== JSON.stringify(storeIdsOf(props.flavor)))
const valid = computed(() => Object.values(problems.value).every((problem) => problem === null))
</script>

<template>
  <form class="store-ids" :data-flavor="flavor.name" @submit.prevent="emit('save', ids)">
    <h3 class="xp-type-body-strong">
      {{ flavor.name }} <span v-if="flavor.prod" class="xp-type-label muted">production</span>
    </h3>
    <p v-if="fields.length === 0" class="muted">This app has no Android or iOS app to upload.</p>
    <label v-for="field in fields" :key="field.key" class="field">
      <span class="xp-type-label">{{ field.label }}</span>
      <input
        v-model="ids[field.key]"
        type="text"
        class="mono"
        :placeholder="field.placeholder"
        :disabled="!editable"
        :aria-invalid="problems[field.key] !== null"
        autocomplete="off"
        spellcheck="false"
      />
      <span v-if="problems[field.key]" class="xp-type-caption problem">{{ problems[field.key] }}</span>
    </label>
    <label v-if="app.hasIos" class="field">
      <span class="xp-type-label">When Apple approves a version</span>
      <select v-model="ids.appStoreRelease" :disabled="!editable" data-testid="app-store-release">
        <option v-for="choice in appStoreReleases" :key="choice.value" :value="choice.value">
          {{ choice.label }}
        </option>
      </select>
    </label>
    <div v-if="editable && fields.length > 0" class="actions">
      <button type="submit" :disabled="busy || !changed || !valid">Save</button>
    </div>
  </form>
</template>

<style scoped>
.store-ids {
  display: grid;
  gap: var(--xp-space-8);
  padding: var(--xp-space-12) 0;
  border-top: var(--xp-border-width-hairline) solid var(--xp-color-border-default);
}

.store-ids h3 {
  margin: 0;
}

.problem {
  color: var(--xp-color-status-negative-on-container);
}
</style>
