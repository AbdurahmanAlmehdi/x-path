<script setup lang="ts">
import { computed, onMounted } from 'vue'

import { approvalTitle } from '@/features/approvals/labels'
import { useApprovalsStore } from '@/features/approvals/stores/approvals'
import EngineHealth from '@/features/engine/components/EngineHealth.vue'
import { useProjectsStore } from '@/features/projects/stores/projects'
import { useWorkflowsStore } from '@/features/projects/stores/workflows'
import { useSessionStore } from '@/features/session/stores/session'
import { useFollowing } from '@/ui/following'
import { formatTime, timeAgo } from '@/ui/format'
import RunList from '@/ui/RunList.vue'

import SetupChecklist from '../components/SetupChecklist.vue'
import { useRecentRunsStore } from '../stores/recentRuns'
import { useSetupStore } from '../stores/setup'

const session = useSessionStore()
const setup = useSetupStore()
const recent = useRecentRunsStore()
const approvals = useApprovalsStore()
const projects = useProjectsStore()
const workflows = useWorkflowsStore()

onMounted(() => {
  void setup.load()
  void recent.load()
  void projects.load()
})
// The shell keeps the approvals up to date for its count.
useFollowing(setup.follow, recent.follow, projects.follow, workflows.follow)

const pending = computed(() => approvals.approvals.filter((approval) => approval.state === 'pending'))
</script>

<template>
  <section>
    <header class="page-header">
      <div>
        <h1 class="xp-type-headline">Welcome, {{ session.person?.name }}</h1>
        <p class="muted">Signed in as {{ session.person?.role }}.</p>
      </div>
    </header>

    <SetupChecklist />

    <section class="panel" data-testid="pending-approvals">
      <header class="heading">
        <h2 class="xp-type-title">Waiting for approval</h2>
        <RouterLink :to="{ name: 'approvals' }">All approvals</RouterLink>
      </header>
      <p v-if="pending.length === 0" class="muted">Nothing waits for an approval.</p>
      <ul v-else class="approvals">
        <li v-for="approval in pending" :key="approval.id">
          <RouterLink :to="{ name: 'approvals', params: { id: approval.id } }" class="approval">
            <span class="xp-type-body-strong">{{ approvalTitle(approval) }}</span>
            <span class="muted">{{ projects.nameOf(approval.projectId) }}</span>
            <time class="xp-type-caption muted" :datetime="approval.createdAt" :title="formatTime(approval.createdAt)">
              {{ timeAgo(approval.createdAt) }}
            </time>
          </RouterLink>
        </li>
      </ul>
    </section>

    <section class="panel" data-testid="recent-runs">
      <header class="heading">
        <h2 class="xp-type-title">Recent runs</h2>
        <RouterLink :to="{ name: 'runs' }">All runs</RouterLink>
      </header>
      <p v-if="recent.error" class="alert" role="alert">{{ recent.error }}</p>
      <p v-if="!recent.loaded" class="muted">Loading…</p>
      <RunList
        v-else
        :runs="recent.runs"
        :workflow-name="workflows.name"
        :project-name="(id) => projects.nameOf(id, { short: true })"
        empty="Nothing has run yet. Dispatch a workflow from a project to see its runs here."
      />
    </section>

    <EngineHealth />
  </section>
</template>

<style scoped>
.heading {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  gap: var(--xp-space-12);
}

.approvals {
  list-style: none;
  margin: 0;
  padding: 0;
}

.approval {
  display: flex;
  flex-wrap: wrap;
  align-items: baseline;
  gap: var(--xp-space-4) var(--xp-space-12);
  padding: var(--xp-space-6) 0;
  color: var(--xp-color-text-primary);
  text-decoration: none;
}

.approval:hover .xp-type-body-strong {
  text-decoration: underline;
}
</style>
