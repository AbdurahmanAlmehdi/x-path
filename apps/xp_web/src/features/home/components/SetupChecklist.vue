<script setup lang="ts">
import type { RouteLocationRaw } from 'vue-router'

import { useSessionStore } from '@/features/session/stores/session'
import { guideUrl } from '@/ui/guide'

import { type SetupStep, stepText } from '../setup'
import { useSetupStore } from '../stores/setup'

const session = useSessionStore()
const store = useSetupStore()

/** A button of a step: a page of the dashboard, or a page of the guide. */
interface StepLink {
  label: string
  to?: RouteLocationRaw
  href?: string
}

/** Where a step's buttons lead, for the person signed in. */
function linksOf(step: SetupStep): StepLink[] {
  const project = store.project
  switch (step.kind) {
    case 'gitHub':
      return session.can('administer') ? [{ label: 'Connect…', to: { name: 'settings' } }] : []
    case 'project':
      return session.can('develop') ? [{ label: 'Add…', to: { name: 'add-project' } }] : []
    case 'credentials':
      return project ? [{ label: 'Assign…', to: { name: 'credentials', query: { project: project.id } } }] : []
    case 'storeIds':
      return project ? [{ label: 'Set ids…', to: { name: 'project-settings', params: { id: project.id } } }] : []
    case 'runners':
      return [
        { label: 'Runners', to: { name: 'runners' } },
        { label: 'Runners guide', href: guideUrl('runners.md') },
      ]
    case 'firstBuild': {
      if (!project || !session.can('develop')) return []
      const dispatch = { name: 'dispatch', params: { id: project.id } }
      const smoke = store.smokeWorkflowId
      const hasAndroid = project.profile.apps.some((app) => app.hasAndroid)
      return smoke && hasAndroid
        ? [
            { label: 'Try an unsigned build', to: { ...dispatch, query: { workflow: smoke } } },
            { label: 'Dispatch…', to: dispatch },
          ]
        : [{ label: 'Dispatch…', to: dispatch }]
    }
  }
}
</script>

<template>
  <section v-if="store.visible" class="panel checklist" data-testid="setup">
    <header class="heading">
      <h2 class="xp-type-title">Get to a first build</h2>
      <span class="xp-type-caption muted">{{ store.doneCount }} of {{ store.steps.length }} done</span>
    </header>
    <p v-if="store.project" class="muted">For {{ store.project.fullName }}.</p>
    <ol class="steps">
      <li
        v-for="step in store.steps"
        :key="step.kind"
        class="step"
        :class="{ done: step.done, current: step === store.next }"
        :data-step="step.kind"
      >
        <span class="mark" :aria-label="step.done ? 'Done' : 'Not done'">{{ step.done ? '✓' : '' }}</span>
        <div class="what">
          <span :class="step === store.next ? 'xp-type-body-strong' : 'xp-type-body'">{{ stepText(step).title }}</span>
          <span v-if="!step.done && stepText(step).body" class="xp-type-caption muted">{{ stepText(step).body }}</span>
        </div>
        <div v-if="!step.done" class="links">
          <template v-for="(link, index) in linksOf(step)" :key="link.label">
            <a v-if="link.href" :href="link.href" target="_blank" rel="noopener" class="button">{{ link.label }}</a>
            <RouterLink
              v-else-if="link.to"
              :to="link.to"
              class="button"
              :class="{ primary: step === store.next && index === 0 }"
            >
              {{ link.label }}
            </RouterLink>
          </template>
        </div>
      </li>
    </ol>
  </section>
</template>

<style scoped>
.heading {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  gap: var(--xp-space-12);
}

.checklist > p {
  margin: 0 0 var(--xp-space-8);
}

.steps {
  list-style: none;
  margin: 0;
  padding: 0;
}

.step {
  display: flex;
  align-items: flex-start;
  gap: var(--xp-space-12);
  padding: var(--xp-space-8) 0;
  border-top: var(--xp-border-width-hairline) solid var(--xp-color-border-default);
}

.mark {
  flex: none;
  display: inline-grid;
  place-items: center;
  width: 18px;
  height: 18px;
  margin-top: 2px;
  border-radius: 50%;
  border: var(--xp-border-width-hairline) solid var(--xp-color-border-default);
  color: var(--xp-color-status-positive-on-container);
  font-size: 12px;
}

.done .mark {
  border-color: transparent;
  background: var(--xp-color-status-positive-container);
}

.done .what {
  color: var(--xp-color-text-secondary);
}

.what {
  display: grid;
  gap: var(--xp-space-2);
  flex: 1;
  min-width: 0;
}

.links {
  display: flex;
  flex-wrap: wrap;
  gap: var(--xp-space-8);
}
</style>
