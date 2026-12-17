import { expect, type Page, test } from '@playwright/test'

import { fixtureRepository, signInCode } from './engine'

// The engine's first admin, as admin.spec.ts says.
const owner = 'Owner'

// A first run that needs no toolchain: a checkout, then a command that succeeds.
const helloWorkflow = `schema: 1
name: Hello
stages:
  - name: only
    jobs:
      hello:
        name: hello
        steps:
          - kind: git.checkout
          - kind: command
            with:
              executable: sh
              arguments: [-c, 'echo hello']
`

/** Calls the API as the browser's session does: with the cookie, the Origin and the CSRF header. */
async function call(page: Page, method: string, path: string, body?: unknown) {
  return page.evaluate(
    async ([method, path, body]) => {
      const response = await fetch(`/api/v1${path}`, {
        method,
        headers: { 'content-type': 'application/json', 'x-xpath-csrf': '1' },
        body: body === undefined ? undefined : JSON.stringify(body),
      })
      const text = await response.text()
      return { status: response.status, body: text === '' ? null : JSON.parse(text) }
    },
    [method, path, body] as const,
  )
}

/**
 * Why the built-in dev build of [projectId] would leave out the Firebase upload of `dev` for
 * Android, from its dry run; `null` when it plans the upload.
 */
async function devUploadLeftOut(page: Page, projectId: string): Promise<string | null> {
  const { body } = await call(page, 'GET', `/projects/${projectId}/workflows`)
  const devBuild = body.workflows.find(
    (workflow: { builtin: boolean; name: string }) => workflow.builtin && workflow.name === 'dev-build',
  )
  const plan = await call(page, 'POST', `/projects/${projectId}/workflows/${devBuild.id}/dispatch?dryRun=true`, {
    flavors: ['dev'],
    platforms: ['android'],
  })
  expect(plan.status, JSON.stringify(plan.body)).toBe(200)
  const skipped = plan.body.skipped.find((job: { name: string }) => job.name === 'Upload dev for android')
  return skipped ? (skipped.reason as string) : null
}

test('an admin sets a project up from the browser alone', async ({ page }) => {
  test.setTimeout(90_000)
  let projectId = ''

  await test.step('the home page shows the engine health and the recent runs', async () => {
    await page.goto(`/sign-in#code=${signInCode(owner)}`)
    await expect(page.getByRole('heading', { name: `Welcome, ${owner}` })).toBeVisible()
    const health = page.getByTestId('engine-health')
    await expect(health.getByRole('heading', { name: 'Engine health' })).toBeVisible()
    await expect(health.locator('[data-check]').first()).toBeVisible()
    await expect(page.getByTestId('recent-runs')).toBeVisible()
    await expect(page.getByTestId('pending-approvals')).toBeVisible()
  })

  await test.step('the admin adds the fixture app from a folder of the engine machine', async () => {
    await page.goto('/projects/add')
    await page.getByLabel("A folder on the engine's machine").check()
    await page.getByRole('textbox', { name: 'Folder' }).fill(fixtureRepository('setup'))
    await page.getByRole('button', { name: 'Add and scan' }).click()
    await page.getByRole('button', { name: 'Done' }).click()
    await expect(page.getByRole('heading', { name: 'build_app' })).toBeVisible()
    await expect(page).toHaveURL(/\/projects\/prj_[0-9a-f]+$/)
    projectId = page.url().split('/').at(-1)!
  })

  await test.step('a first run goes green, followed in the browser', async () => {
    const workflow = await call(page, 'POST', `/projects/${projectId}/workflows`, { name: 'hello', yaml: helloWorkflow })
    expect(workflow.status).toBe(201)
    await page.getByRole('link', { name: 'Dispatch…' }).click()
    await page.getByLabel('Workflow').selectOption(workflow.body.id)
    await page.getByRole('checkbox', { name: 'Android' }).check()
    await page.getByRole('checkbox', { name: 'iOS' }).uncheck()
    await page.getByRole('checkbox', { name: 'dev' }).check()
    await page.getByRole('checkbox', { name: 'prod' }).uncheck()
    await page.getByTestId('dispatch').click()
    await expect(page).toHaveURL(/\/runs\/run_[0-9a-f]+$/)
    await expect(page.locator('h1 + .badge')).toHaveText('Succeeded', { timeout: 60_000 })
    await page.goto(`/projects/${projectId}`)
  })

  await test.step('the store ids set in the settings are what the next dev build uploads to', async () => {
    expect(await devUploadLeftOut(page, projectId)).toBe('no Firebase app id for dev')

    await page.getByRole('main').getByRole('link', { name: 'Settings' }).click()
    await expect(page.getByRole('heading', { name: 'Project settings' })).toBeVisible()
    const dev = page.locator('form[data-flavor="dev"]')
    await dev.getByLabel('Firebase Android app id').fill('1:123456789012:android:abcdef')
    await dev.getByRole('button', { name: 'Save', exact: true }).click()
    await expect(page.getByTestId('saved')).toContainText('The next dispatch uploads to these apps.')

    // The dev build now uploads to that id with no input: all it lacks is the Firebase service
    // account, which the fixture flavor has none of.
    expect(await devUploadLeftOut(page, projectId)).toContain('has no firebase_sa credential assigned')
    await page.reload()
    await expect(page.locator('form[data-flavor="dev"]').getByLabel('Firebase Android app id')).toHaveValue(
      '1:123456789012:android:abcdef',
    )
  })

  await test.step('the admin saves the base branch and turns a gate off after confirming', async () => {
    await page.getByLabel('Base branch').fill('release')
    await page.locator('form.branch').getByRole('button', { name: 'Save' }).click()
    await expect(page.getByTestId('saved')).toHaveText('Saved.')

    const push = page.getByTestId('gates').getByLabel('push', { exact: true })
    await expect(push).toBeChecked()
    await push.click()
    const dialog = page.getByRole('dialog', { name: 'Turn the push gate off?' })
    await dialog.getByRole('button', { name: 'Turn off' }).click()
    await expect(dialog).toHaveCount(0)
    await expect(push).not.toBeChecked()

    await page.reload()
    await expect(page.getByLabel('Base branch')).toHaveValue('release')
    await expect(page.getByTestId('gates').getByLabel('push', { exact: true })).not.toBeChecked()
    const gates = await call(page, 'GET', `/projects/${projectId}/gates`)
    expect(gates.body.gates.push).toBe(false)

    await page.getByTestId('gates').getByLabel('push', { exact: true }).click()
    await expect(page.getByTestId('gates').getByLabel('push', { exact: true })).toBeChecked()
  })

  await test.step('the pair dialog shows the runner image for a container', async () => {
    await page.goto('/runners')
    await page.getByRole('button', { name: 'Pair runner…' }).click()
    const dialog = page.getByRole('dialog', { name: 'Pair a runner' })
    await dialog.getByLabel('Name').fill(`setup-runner-${Date.now()}`)
    await dialog.getByRole('button', { name: 'Create pairing token' }).click()
    await dialog.getByLabel('Docker').check()
    await expect(dialog.locator('.setup code').nth(1)).toContainText(
      'ghcr.io/abdurahmanalmehdi/xpath-runner runner pair --engine',
    )
    await dialog.getByRole('button', { name: 'Done' }).click()
  })

  await test.step('a project that ran cannot be removed, and the dialog says why', async () => {
    await page.goto(`/projects/${projectId}/settings`)
    await page.getByRole('button', { name: 'Remove…' }).click()
    const dialog = page.getByRole('dialog', { name: /^Remove / })
    await dialog.getByRole('button', { name: 'Remove', exact: true }).click()
    await expect(dialog.getByRole('alert')).toBeVisible()
    await dialog.getByRole('button', { name: 'Keep' }).click()
    expect((await call(page, 'GET', `/projects/${projectId}`)).status).toBe(200)
  })
})
