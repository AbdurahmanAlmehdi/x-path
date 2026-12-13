<script setup lang="ts">
import { useSessionStore } from '@/features/session/stores/session'
import { formatSize, formatTime } from '@/ui/format'

import { downloadUrl, useArtifactsStore } from '../stores/artifacts'

const session = useSessionStore()
const store = useArtifactsStore()
</script>

<template>
  <div>
    <p v-if="store.error" class="alert" role="alert">{{ store.error }}</p>
    <p v-if="store.pinError" class="alert" role="alert">{{ store.pinError }}</p>
    <p v-if="!store.loaded" class="muted">Loading…</p>
    <p v-else-if="store.artifacts.length === 0 && !store.error" class="muted">This job stored no file.</p>
    <div v-else-if="store.artifacts.length > 0" class="table-wrap">
      <table>
        <thead>
          <tr>
            <th scope="col">File</th>
            <th scope="col">Kind</th>
            <th scope="col">Size</th>
            <th scope="col">SHA-256</th>
            <th scope="col"><span class="visually-hidden">Actions</span></th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="artifact in store.artifacts" :key="artifact.id" :data-artifact="artifact.id">
            <td>
              <span class="mono">{{ artifact.name }}</span>
              <span v-if="artifact.pinned" class="xp-type-label muted pinned">pinned</span>
              <br />
              <time class="xp-type-caption muted" :datetime="artifact.createdAt">{{ formatTime(artifact.createdAt) }}</time>
            </td>
            <td class="mono">{{ artifact.kind }}</td>
            <td>{{ formatSize(artifact.size) }}</td>
            <td class="mono" :title="artifact.sha256">{{ artifact.sha256.slice(0, 12) }}…</td>
            <td class="row-actions">
              <a :href="downloadUrl(artifact)" :download="artifact.name" class="button">Download</a>
              <button
                v-if="session.can('develop')"
                type="button"
                :disabled="store.pinningId !== null"
                @click="store.setPinned(artifact, !artifact.pinned)"
              >
                {{ artifact.pinned ? 'Unpin' : 'Pin' }}
              </button>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    <p v-if="store.artifacts.length > 0" class="muted note">
      A pinned file is kept when the engine frees up space.
    </p>
  </div>
</template>

<style scoped>
.pinned {
  margin-left: var(--xp-space-6);
}

.row-actions {
  display: flex;
  justify-content: flex-end;
  gap: var(--xp-space-8);
  white-space: nowrap;
}

.note {
  margin: var(--xp-space-6) 0 0;
}

.visually-hidden {
  position: absolute;
  width: 1px;
  height: 1px;
  overflow: hidden;
  clip-path: inset(50%);
}
</style>
