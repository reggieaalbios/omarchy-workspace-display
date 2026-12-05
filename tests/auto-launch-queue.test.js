const test = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const { execFileSync } = require('node:child_process')
const vm = require('node:vm')
const queue = require('../AutoLaunchQueue.js')
const model = require('../LayoutModel.js')
const source = fs.readFileSync(path.join(__dirname, '..', 'Workspaces.qml'), 'utf8')

function preset(id) { return { id, name: id } }

test('snapshots configured workspaces in numeric order and preserves gaps', () => {
  const metadata = {
    10: { autoLaunchTemplateId: 'ten', templates: [preset('ten')] },
    2: { autoLaunchTemplateId: 'two', templates: [preset('two')] },
    6: { autoLaunchTemplateId: 'six', templates: [preset('six')] }
  }
  assert.deepEqual(queue.snapshot(metadata), [
    { workspaceId: 2, templateId: 'two' },
    { workspaceId: 6, templateId: 'six' },
    { workspaceId: 10, templateId: 'ten' }
  ])
})

test('snapshot ignores dangling selections and is independent of later edits', () => {
  const metadata = {
    1: { autoLaunchTemplateId: 'gone', templates: [preset('kept')] },
    3: { autoLaunchTemplateId: 'three', templates: [preset('three')] }
  }
  const result = queue.snapshot(metadata)
  metadata[3].autoLaunchTemplateId = ''
  assert.deepEqual(result, [{ workspaceId: 3, templateId: 'three' }])
})

test('appends a valid Scratchpad layout after numeric workspaces', () => {
  const metadata = {
    8: { autoLaunchTemplateId: 'eight', templates: [preset('eight')] },
    2: { autoLaunchTemplateId: 'two', templates: [preset('two')] }
  }
  const scratchpad = { autoLaunchTemplateId: 'tools', templates: [preset('tools')] }
  assert.deepEqual(queue.snapshot(metadata, scratchpad), [
    { workspaceId: 2, templateId: 'two' },
    { workspaceId: 8, templateId: 'eight' },
    { workspaceId: 'special:scratchpad', templateId: 'tools', targetKind: 'scratchpad', label: 'Scratchpad' }
  ])
})

test('supports top-level Scratchpad metadata and ignores dangling layouts', () => {
  const metadata = {
    3: { autoLaunchTemplateId: 'three', templates: [preset('three')] },
    scratchpad: { autoLaunchTemplateId: 'gone', templates: [preset('kept')] }
  }
  assert.deepEqual(queue.snapshot(metadata), [{ workspaceId: 3, templateId: 'three' }])
  assert.equal(queue.targetLabel({ workspaceId: 'special:scratchpad', targetKind: 'scratchpad' }), 'Scratchpad')
  assert.equal(queue.targetLabel({ workspaceId: 3 }), 'workspace 3')
})

test('creates a session-specific safe atomic-claim leaf', () => {
  assert.equal(queue.claimLeaf('instance/with unsafe chars'), 'workspace-display-autolaunch-instance_with_unsafe_chars.claim')
  assert.equal(queue.claimLeaf(''), '')
})

test('aggregates queue problems into one report and stays silent on success', () => {
  assert.equal(queue.problemMessage([]), '')
  assert.equal(queue.problemMessage(['workspace 2 skipped (occupied)', 'workspace 8 failed']),
    'Auto-launch finished with issues: workspace 2 skipped (occupied); workspace 8 failed.')
})

test('claims one compositor session atomically before starting the queue', () => {
  assert.match(source, /Quickshell\.env\("HYPRLAND_INSTANCE_SIGNATURE"\)/)
  assert.match(source, /loginClaimProcess\.command = \["mkdir", runtimeDir \+ "\/" \+ leaf\]/)
  assert.match(source, /onExited: function\(exitCode\) \{[\s\S]*if \(exitCode !== 0\) return[\s\S]*AutoLaunchQueue\.snapshot/)
})

test('skips occupied workspaces, continues failures, and disables manual launch', () => {
  assert.match(source, /var target = item\.targetKind === "scratchpad" \? root\.scratchpadKey : String\(item\.workspaceId\)[\s\S]*if \(root\.occupied\(target\)\) \{[\s\S]*skipped \(occupied\)[\s\S]*startNextLoginLaunch/)
  assert.match(source, /if \(automatic\) \{[\s\S]*failed \([\s\S]*root\.startNextLoginLaunch\(\)/)
  assert.match(source, /function canLaunch\(key\) \{ return !root\.launchActive && !root\.loginQueueActive/)
  assert.match(source, /function launchTemplate\(key, templateId\) \{\s*if \(root\.loginQueueActive\) return/)
})

test('focus advances only when a workspace actually begins and reports once', () => {
  const queueSection = source.slice(source.indexOf('function startNextLoginLaunch'), source.indexOf('function desktopEntry'))
  assert.doesNotMatch(queueSection, /focusWorkspace/)
  assert.match(source, /root\.beginLayoutLaunch\(target, item\.templateId, true\)/)
  assert.match(source, /function waitForLaunchWorkspace\(\) \{[\s\S]*root\.focusTarget\(root\.launchTargetKey\)/)
  assert.match(source, /function finishLoginQueue\(\) \{[\s\S]*AutoLaunchQueue\.problemMessage[\s\S]*omarchy-shell", "osd", "show"/)
})

function qmlMethod(name, context) {
  const [method] = source.match(new RegExp(`^  function ${name}\\([^\\n]+\\n[\\s\\S]*?^  }`, 'm'))
  return vm.runInNewContext(`(${method})`, context)
}

const desktop = { launcherType: 'desktop', appId: 'editor' }
const command = { launcherType: 'command', command: 'printf example' }

test('copied or edited layouts containing commands are skipped at login in both layout types', () => {
  const templates = {
    mixed: { id: 'mixed', layoutType: 'dwindle', tree: { type: 'split', first: desktop, second: command } },
    apps: { id: 'apps', layoutType: 'scrolling', items: [desktop] },
    commands: { id: 'commands', layoutType: 'scrolling', items: [command] }
  }
  const metadata = {
    1: { autoLaunchTemplateId: 'mixed', templates: [templates.mixed] },
    2: { autoLaunchTemplateId: 'apps', templates: [templates.apps] }
  }
  const scratchpad = { autoLaunchTemplateId: 'commands', templates: [templates.commands] }
  const started = []
  const skipped = []
  const root = {
    loginQueue: queue.snapshot(metadata, scratchpad),
    loginQueueActive: true,
    loginQueueIndex: 0,
    scratchpadKey: 'scratchpad',
    occupied: () => false,
    templateById: (_, id) => templates[id],
    addLoginQueueProblem: problem => skipped.push(problem),
    beginLayoutLaunch: (key, id) => { started.push([key, id]); return true },
    finishLoginQueue() { this.loginQueueActive = false }
  }
  root.startNextLoginLaunch = qmlMethod('startNextLoginLaunch', {
    root, AutoLaunchQueue: queue, LayoutModel: model, Qt: { callLater: action => action() }
  })
  while (root.loginQueueActive) root.startNextLoginLaunch()
  assert.deepEqual(started, [['2', 'apps']])
  assert.deepEqual(skipped, [
    'workspace 1 skipped (custom commands require manual launch)',
    'Scratchpad skipped (custom commands require manual launch)'
  ])
})

test('dispatch blocks a custom command during an automatic launch and permits manual launch', () => {
  const launched = []
  const cancelled = []
  const root = {
    launchActive: true,
    launchIndex: 0,
    launchSteps: [{ launcher: command, seed: true }],
    launchLayoutType: 'dwindle',
    launchIsAutomatic: true,
    occupied: () => false,
    targetIsFocused: () => true,
    workspaceForTarget: () => null,
    allWindowAddresses: () => ({}),
    cancelLaunch: reason => cancelled.push(reason)
  }
  const runNext = qmlMethod('runNextLaunchStep', {
    root, Quickshell: { execDetached: args => launched.push(Array.from(args)) },
    launchWindowTimeout: { restart() {} }, launchPoll: { restart() {} }
  })
  runNext()
  assert.deepEqual(launched, [])
  assert.deepEqual(cancelled, ['Custom commands require manual launch.'])
  root.launchIsAutomatic = false
  runNext()
  assert.deepEqual(launched[0].slice(-3), ['sh', '-lc', command.command])
})

test('rejects oversized settings and non-regular files before parsing them', () => {
  const temp = fs.mkdtempSync(path.join(os.tmpdir(), 'workspace-display-settings-'))
  try {
    const fixture = path.join(temp, 'settings.json')
    const reader = path.join(__dirname, '..', 'watch-settings.py')
    const read = file => JSON.parse(execFileSync('python3', ['-B', '-c', [
      'import json, runpy, sys',
      'print(json.dumps(runpy.run_path(sys.argv[1])["read_settings"](sys.argv[2], 16)))'
    ].join('\n'), reader, file], { encoding: 'utf8', timeout: 3000 }))
    const contents = '{"name":"éé"}'
    fs.writeFileSync(fixture, contents)
    assert.deepEqual(read(fixture), { settings: contents })
    fs.truncateSync(fixture, 17)
    assert.match(read(fixture).error, /exceed/)
    const fifo = path.join(temp, 'pipe')
    execFileSync('mkfifo', [fifo])
    assert.match(read(fifo).error, /regular file/)
  } finally {
    fs.rmSync(temp, { recursive: true, force: true })
  }
})

test('keeps the last valid settings when restored workspace or layout counts exceed the limits', () => {
  const problems = []
  const root = {
    maxSavedWorkspaces: 64,
    validId: id => Number.isInteger(id) && id > 0,
    cleanEntry: entry => entry || {},
    revision: 0,
    claimLoginAutoLaunch() {},
    reportSettingsError: problem => problems.push(problem)
  }
  const load = qmlMethod('loadMetadata', { root, LayoutModel: model })
  const workspaces = Object.fromEntries(Array.from({ length: 64 }, (_, i) => [i + 1, { name: 'saved' }]))
  load(JSON.stringify({ workspaces }))
  assert.equal(root.settingsWritable, true)
  const previous = root.metadata
  load(JSON.stringify({ workspaces: { ...workspaces, 65: { name: 'extra' } } }))
  assert.equal(root.settingsWritable, false)
  assert.equal(root.metadata, previous)
  const templates = Array.from({ length: 13 }, (_, i) => ({ id: String(i) }))
  load(JSON.stringify({ workspaces, scratchpad: { templates } }))
  assert.equal(root.metadata, previous)
  assert.equal(problems.length, 2)
})

test('shares the login app budget across layouts and keeps manual launches available', () => {
  const spawned = []
  const stopped = []
  const root = {
    launchActive: true,
    launchIndex: 0,
    launchSteps: [{ launcher: desktop, seed: true }],
    launchLayoutType: 'dwindle',
    launchIsAutomatic: true,
    loginLaunchesRemaining: 1,
    occupied: () => false,
    targetIsFocused: () => true,
    workspaceForTarget: () => null,
    allWindowAddresses: () => ({}),
    stopLoginQueue: message => stopped.push(message)
  }
  const timer = { restart() {} }
  const runNext = qmlMethod('runNextLaunchStep', {
    root, Quickshell: { execDetached: args => spawned.push(Array.from(args)) },
    launchWindowTimeout: timer, launchPoll: timer
  })
  runNext()
  assert.equal(root.loginLaunchesRemaining, 0)
  runNext()
  assert.equal(spawned.length, 1)
  assert.match(stopped[0], /24-app limit/)
  root.launchIsAutomatic = false
  runNext()
  assert.equal(spawned.length, 2)
})
