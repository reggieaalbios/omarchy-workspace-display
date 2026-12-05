const test = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const vm = require('node:vm')

const source = fs.readFileSync(path.join(__dirname, '..', 'Workspaces.qml'), 'utf8')
const scope = 'app-workspace-display-test.scope'

function harness() {
  const files = {}
  const launchProcessGroup = {
    path: '',
    reload() {},
    get loaded() { return this.path in files },
    text() { return files[this.path] || '' }
  }
  const windows = []
  const enforced = []
  const root = {
    launchScope: scope,
    launchBeforeAddresses: {},
    launchSeenAddresses: {},
    launchDesktopAddresses: {},
    windowAddress: window => window.address,
    windowMatchesApp: (window, appId) => window.appId === appId,
    enforceDesktopAddresses: addresses => enforced.push(Object.keys(addresses))
  }
  const context = vm.createContext({
    root, launchProcessGroup, Hyprland: { toplevels: { values: windows } },
    launchEnforceTimer: { restart() {}, stop() {} }
  })
  for (const name of ['windowBelongsToScope', 'findNewLaunchWindow',
    'rememberDesktopLaunchWindow', 'reassertDesktopLaunchWindows']) {
    const [body] = source.match(new RegExp(`^  function ${name}\\([^\\n]+\\n[\\s\\S]*?^  }`, 'm'))
    root[name] = vm.runInContext(`(${body})`, context)
  }

  function addWindow(pid, unit, appId) {
    const window = { address: `0x${pid}`, appId, lastIpcObject: { pid } }
    if (unit) files[`/proc/${pid}/cgroup`] = `0::/user.slice/app-graphical.slice/${unit}\n`
    windows.push(window)
    return window
  }

  return { root, addWindow, enforced }
}

const desktop = { launcherType: 'desktop', appId: 'editor' }
const command = { launcherType: 'command', command: 'editor' }

test('leaves a lone unrelated window alone for desktop entries and custom commands', () => {
  const { root, addWindow } = harness()
  addWindow(30, `other-${scope}`, 'editor')
  assert.equal(root.findNewLaunchWindow(desktop), null)
  assert.equal(root.findNewLaunchWindow(command), null)
})

test('recognizes a generic window class created by the launch alongside unrelated windows', () => {
  const { root, addWindow } = harness()
  addWindow(30, 'unrelated.scope', 'editor')
  addWindow(31, '', 'editor')
  const launched = addWindow(32, scope, 'generic-terminal')
  assert.equal(root.findNewLaunchWindow(desktop), launched)
  assert.equal(root.findNewLaunchWindow(command), launched)
})

test('prefers the expected app inside the scope and skips existing and previously claimed windows', () => {
  const { root, addWindow } = harness()
  const existing = addWindow(30, scope, 'editor')
  const claimed = addWindow(31, scope, 'editor')
  const generic = addWindow(32, scope, 'generic-terminal')
  const launched = addWindow(33, scope, 'editor')
  root.launchBeforeAddresses[existing.address] = true
  root.launchSeenAddresses[claimed.address] = true
  assert.equal(root.findNewLaunchWindow(desktop), launched)
  assert.equal(root.findNewLaunchWindow(command), null)
  root.launchSeenAddresses[launched.address] = true
  assert.equal(root.findNewLaunchWindow(desktop), generic)
  assert.equal(root.findNewLaunchWindow(command), generic)
})

test('rechecks each claimed window against its own launch before enforcing tiled state again', () => {
  const { root, addWindow, enforced } = harness()
  const first = addWindow(30, scope, 'editor')
  root.rememberDesktopLaunchWindow({ launcher: desktop }, first.address)
  root.launchScope = 'second.scope'
  const second = addWindow(31, root.launchScope, 'editor')
  root.rememberDesktopLaunchWindow({ launcher: desktop }, second.address)
  root.reassertDesktopLaunchWindows()

  first.lastIpcObject.pid = 999
  root.reassertDesktopLaunchWindows()
  assert.deepEqual(enforced, [[first.address, second.address], [second.address]])
})
