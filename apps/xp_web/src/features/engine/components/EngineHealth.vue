<script setup lang="ts">
import { onMounted } from 'vue'

import type { EngineCheck } from '@/api/client'
import Badge from '@/ui/Badge.vue'
import type { StatusLabel } from '@/ui/format'

import { useEngineHealthStore } from '../stores/health'

const store = useEngineHealthStore()

onMounted(() => {
  if (!store.loaded) void store.check()
})

const states: Record<EngineCheck['state'], StatusLabel> = {
  ok: { label: 'OK', tone: 'positive' },
  missing: { label: 'Missing', tone: 'caution' },
  skipped: { label: 'Skipped', tone: 'neutral' },
}
</script>

<template>
  <section class="panel" data-testid="engine-health">
    <header class="heading">
      <h2 class="xp-type-title">Engine health</h2>
      <button type="button" :disabled="store.checking" @click="store.check()">
        {{ store.checking ? 'Checking…' : 'Check again' }}
      </button>
    </header>
    <p v-if="store.error" class="alert" role="alert">{{ store.error }}</p>
    <p v-if="!store.loaded" class="muted">Checking the engine…</p>
    <template v-else-if="!store.error">
      <p v-if="store.secretsLocked" class="alert" data-testid="secrets-locked">
        The engine could not reach its secrets at its last try: jobs that sign or upload fail until it can.
      </p>
      <p v-if="store.healthy" class="muted" data-testid="healthy">Nothing is missing.</p>
      <ul class="checks">
        <li v-for="check in store.checks" :key="check.name" class="check" :data-check="check.name">
          <Badge :status="states[check.state]" />
          <div class="what">
            <span class="xp-type-body-strong">{{ check.name }}</span>
            <span v-if="check.detail" class="xp-type-caption muted">{{ check.detail }}</span>
            <span v-if="check.state === 'missing' && check.fix" class="xp-type-caption fix">{{ check.fix }}</span>
          </div>
        </li>
      </ul>
    </template>
  </section>
</template>

<style scoped>
.heading {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: var(--xp-space-12);
}

.checks {
  list-style: none;
  margin: 0;
  padding: 0;
}

.check {
  display: flex;
  align-items: flex-start;
  gap: var(--xp-space-12);
  padding: var(--xp-space-6) 0;
}

.what {
  display: grid;
  gap: var(--xp-space-2);
  min-width: 0;
}

.fix {
  color: var(--xp-color-text-primary);
}
</style>
