#!/usr/bin/env bash
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CAPTURE_URL="${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL}"
CAPTURE_DIR="${CAPTURE_DIR:?Set CAPTURE_DIR to the evidence directory}"
export CAPTURE_URL CAPTURE_DIR
run() { /usr/bin/time -p "$@"; }
run mkdir -p "$CAPTURE_DIR"
run node --input-type=module - <<'NODE'
import { createRequire } from 'node:module'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
const runtime = join(process.env.HOME, '.local/share/omgithub-playwright')
const require = createRequire(join(runtime, 'package.json'))
const { chromium } = require('playwright')
const config = JSON.parse(readFileSync(join(runtime, process.platform === 'darwin' ? 'metal.json' : 'linux.json'), 'utf8'))
if (process.platform === 'linux') process.env.DISPLAY ||= ':' + readFileSync(join(runtime, 'display'), 'utf8').trim()
const target = process.env.CAPTURE_URL
const output = process.env.CAPTURE_DIR
let browser
let exitCode = 0
const infraError = error => Object.assign(error instanceof Error ? error : new Error(String(error)), { exitCode: 75 })
try {
  try {
    browser = await chromium.launch({ ...config.browser.launchOptions, timeout: 30000 })
  } catch (error) {
    throw infraError(error)
  }
  for (const [name, width, height] of [['desktop', 1440, 900], ['mobile', 390, 844]]) {
    let page
    try {
      page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: 1 })
      page.setDefaultTimeout(30000)
      const pageErrors = []
      page.on('pageerror', error => pageErrors.push(error.message))
      let response
      try {
        response = await page.goto(target, { waitUntil: 'load', timeout: 45000 })
      } catch (error) {
        throw infraError(error)
      }
      if (!response) throw infraError(new Error(`No navigation response from ${target}`))
      if (!response.ok()) {
        const status = response.status()
        throw Object.assign(new Error(`Preview returned HTTP ${status} for ${target}`), { exitCode: [408, 429, 500, 502, 503, 504].includes(status) ? 75 : 1 })
      }
      try {
        await page.locator('body').waitFor({ state: 'visible', timeout: 15000 })
        await page.locator('.brand').getByText('ARMS', { exact: false }).waitFor({ state: 'visible', timeout: 15000 })
        await page.waitForFunction(() => {
          const canvas = document.querySelector('canvas')
          return document.readyState === 'complete' && canvas && canvas.width > 0 && canvas.height > 0
        }, { timeout: 15000 })
        await page.waitForTimeout(1200)
      } catch (error) {
        throw Object.assign(new Error(`Rendered game did not become visible (${name}): ${error.message}`), { exitCode: 1 })
      }
      if (pageErrors.length) throw Object.assign(new Error(`Game script error (${name}): ${pageErrors.join('; ')}`), { exitCode: 1 })
      await page.screenshot({ path: join(output, `final-${name}.png`), fullPage: false, timeout: 30000 })
      console.log(`Captured ${name} ${width}x${height} from ${target}`)
    } catch (error) {
      if (error.exitCode === undefined) {
        const browserGone = !browser?.isConnected()
        error.exitCode = browserGone ? 75 : 1
      }
      throw error
    } finally {
      await page?.close().catch(() => {})
    }
  }
} catch (error) {
  console.error(error)
  exitCode = error.exitCode || 1
} finally {
  try { await browser?.close() } catch (error) { console.error(`Browser close failed: ${error.message}`); exitCode ||= 75 }
}
process.exitCode = exitCode
NODE
