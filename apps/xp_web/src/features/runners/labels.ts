import type { PairingToken, Runner } from '@/api/client'
import type { StatusLabel } from '@/ui/format'

/**
 * What a runner is doing, as the Mac app says it: online and idle, busy,
 * draining before an update, lost mid-job (offline with jobs), offline,
 * revoked.
 */
export function runnerStatus(runner: Runner): StatusLabel {
  switch (runner.status) {
    case 'online':
      return runner.jobIds.length === 0
        ? { label: 'Online · idle', tone: 'positive' }
        : { label: `Online · busy ${runner.jobIds.length}/${runner.slots}`, tone: 'info' }
    case 'draining':
      return { label: 'Draining', tone: 'attention' }
    case 'offline':
      return runner.jobIds.length > 0
        ? { label: 'Lost mid-job', tone: 'negative' }
        : { label: 'Offline', tone: 'neutral' }
    case 'revoked':
      return { label: 'Revoked', tone: 'neutral' }
  }
}

/** What the machine said about itself: `macos · arm64 · xp 1.0.0 · 12 cores`. */
export function runnerMachine(runner: Runner): string {
  return [
    runner.os,
    runner.arch,
    runner.version ? `xp ${runner.version}` : undefined,
    runner.cores ? `${runner.cores} cores` : undefined,
  ]
    .filter(Boolean)
    .join(' · ')
}

const loopbackHosts = ['localhost', '127.0.0.1', '[::1]']

/** The command a new runner machine runs to pair, and whether it only works on the engine's machine. */
export interface PairingCommand {
  text: string
  /** No runner URL is set, and the page reaches the engine on loopback. */
  onlyHere: boolean
}

/**
 * The pairing command of [token]: the runner URL it carries, else
 * [runnerUrl] (one set since), else [origin], where this page reaches the
 * engine.
 */
export function pairingCommand(token: PairingToken, origin: string, runnerUrl?: string): PairingCommand {
  const engine = token.engineUrl ?? runnerUrl ?? origin.replace(/\/+$/, '')
  return {
    text: `xp runner pair --engine ${engine} --token ${token.token}`,
    onlyHere:
      token.engineUrl === undefined &&
      runnerUrl === undefined &&
      loopbackHosts.includes(new URL(origin).hostname),
  }
}

/** The kinds of machine the pair dialog has the steps of. */
export type RunnerPlatform = 'linux' | 'macos' | 'docker'

/** The kinds of machine, in the order the pair dialog offers them, with what it calls them. */
export const runnerPlatforms: Array<{ value: RunnerPlatform; label: string }> = [
  { value: 'linux', label: 'Linux' },
  { value: 'macos', label: 'macOS' },
  { value: 'docker', label: 'Docker' },
]

/** One step of a runner's setup: what it does, and the command that does it. */
export interface RunnerSetupStep {
  label: string
  command: string
}

/** The script that installs `xp` (docs/guide/runners.md). */
export const installScript = 'https://xpath.abdurahman.ly/install'

/** The runner image, for Android and Flutter builds on amd64 (docs/guide/runners.md). */
export const runnerImage = 'ghcr.io/abdurahmanalmehdi/xpath-runner'

/**
 * The commands that make a machine of [platform] a runner of the engine
 * [pairing] names, in order: install `xp` (on Linux with what Android and
 * Flutter jobs need), pair, keep it running, and see what it offers. The
 * image has `xp` in it: its volume keeps the pairing.
 */
export function runnerSetup(platform: RunnerPlatform, pairing: Pick<PairingCommand, 'text'>): RunnerSetupStep[] {
  if (platform === 'docker') {
    const run = `docker run --rm -v xpath-runner:/data ${runnerImage}`
    return [
      { label: 'Make a volume for what the runner keeps', command: 'docker volume create xpath-runner' },
      {
        label: 'Pair it',
        command: `docker run --rm -it -v xpath-runner:/data ${runnerImage} ${pairing.text.replace(/^xp /, '')}`,
      },
      { label: 'See what it offers', command: `${run} runner doctor` },
      {
        label: 'Keep it running',
        command: `docker run -d --name xpath-runner --restart on-failure -v xpath-runner:/data ${runnerImage}`,
      },
    ]
  }
  const install =
    platform === 'linux'
      ? `curl -fsSL ${installScript} | sh -s -- --runner --with-android`
      : `curl -fsSL ${installScript} | sh`
  return [
    { label: platform === 'linux' ? 'Install xp, a JDK and the Android SDK' : 'Install xp', command: install },
    { label: 'Pair it', command: pairing.text },
    { label: 'Keep it running', command: 'xp runner install-service' },
    { label: 'See what it offers', command: 'xp runner doctor' },
  ]
}
