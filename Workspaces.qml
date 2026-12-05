import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "IconRules.js" as IconRules
import "LayoutModel.js" as LayoutModel
import "AutoLaunchQueue.js" as AutoLaunchQueue

// Local workspace manager derived from Decent Workspaces. Numeric Hyprland
// ids are intentionally the only dispatch contract; presentation is separate.
BarWidget {
  id: root
  moduleName: "io.github.reggieaalbios.workspace-display"

  property var metadata: ({})
  property var scratchpadMetadata: ({})
  property int revision: 0
  property bool editorOpen: false
  readonly property bool editorPickerOpen: editorPickerPopup.visible
  property string editorPage: "workspace"
  property string editedTargetKey: "1"
  property string editorPreviewColor: ""
  property var menuAnchor: null
  property bool launchActive: false
  property bool loginQueueActive: false
  property bool loginClaimAttempted: false
  property bool launchIsAutomatic: false
  property var loginQueue: []
  property int loginQueueIndex: 0
  property var loginQueueProblems: []
  property string launchTargetKey: ""
  property string launchLayoutType: "dwindle"
  property var launchSteps: []
  property int launchIndex: 0
  property var launchAddresses: ({})
  property var launchDesktopAddresses: ({})
  property var launchSeenAddresses: ({})
  property var launchMissing: []
  property var launchBeforeAddresses: ({})
  property string launchScope: ""
  property int launchWorkspaceWaitAttempts: 0
  property string launchPendingMoveAddress: ""
  property string launchPendingTileAddress: ""
  property int launchTileStableChecks: 0
  property int launchEnforcePassesRemaining: 0
  property string launchNotice: ""
  property bool launchNoticeIsError: false
  property int templateSerial: 0
  // The special workspace has an independent persisted entry so it can use
  // the same editor without ever becoming a numbered workspace.
  readonly property bool showScratchpad: root.setting("showScratchpad", true)
  readonly property string scratchpadName: root.setting("scratchpadName", "special:scratchpad")
  readonly property string scratchpadLabel: root.setting("scratchpadLabel", "S")
  readonly property string scratchpadKey: "scratchpad"
  readonly property string storePath: Quickshell.env("HOME") + "/.config/omarchy/workspace-manager.json"
  readonly property int maxSettingsBytes: 1024 * 1024
  readonly property int maxSavedWorkspaces: 64
  readonly property int maxLoginLaunches: 24
  property int loginLaunchesRemaining: 0
  property bool settingsWritable: false
  property string settingsError: ""
  readonly property color foreground: root.bar ? root.bar.barForeground : Commons.Color.foreground
  readonly property color background: root.bar ? root.bar.background : Commons.Color.background

  function validId(id) { return Number.isInteger(id) && id > 0 }
  function cleanName(value) { return String(value === undefined || value === null ? "" : value).replace(/[\x00-\x1f\x7f]/g, "").trim().slice(0, 32) }
  function cleanColor(value) { var s = String(value === undefined || value === null ? "" : value).trim(); return /^#[0-9a-fA-F]{6}$/.test(s) ? s.toLowerCase() : "" }
  function styleValue(value) { var s = String(value || "app-icon"); return ["default", "app-icon", "workspace-name"].indexOf(s) !== -1 ? s : "app-icon" }
  function isScratchpadTarget(key) { return String(key) === root.scratchpadKey }
  function validTarget(key) { return root.isScratchpadTarget(key) || root.validId(Number(key)) }
  function entry(key) {
    var e = root.isScratchpadTarget(key) ? root.scratchpadMetadata : root.metadata[String(Number(key))]
    return e && typeof e === "object" ? e : {}
  }
  function targetLabel(key) { return root.isScratchpadTarget(key) ? "Scratchpad" : "Workspace " + Number(key) }
  function targetFallbackLabel(key) { return root.isScratchpadTarget(key) ? root.scratchpadLabel : "Workspace " + Number(key) }
  function styleFor(key) { return root.styleValue(root.entry(key).style) }
  function nameFor(key) { return root.cleanName(root.entry(key).name) }
  function displayNameFor(key) { var name = root.nameFor(key); return name !== "" ? name : root.targetFallbackLabel(key) }
  function colorFor(key) { return root.cleanColor(root.entry(key).color) }
  function templatesFor(key) { return LayoutModel.cleanTemplates(root.entry(key).templates) }
  function autoLaunchTemplateIdFor(key) {
    var template = root.templateById(key, root.entry(key).autoLaunchTemplateId || "")
    return template && !LayoutModel.hasCustomCommands(template) ? template.id : ""
  }
  function autoLaunchOptionsFor(key) {
    var options = [{ value: "", label: "Off" }], templates = root.templatesFor(key)
    for (var i = 0; i < templates.length; i++)
      if (!LayoutModel.hasCustomCommands(templates[i]))
        options.push({ value: templates[i].id, label: templates[i].name })
    return options
  }
  function templateAppCount(template) { return LayoutModel.templateLauncherIds(template).filter(function(id) { return id !== "" }).length }
  function templateLayoutLabel(template) { return String(template && template.layoutType) === "scrolling" ? "Scrolling" : "Dwindle" }
  function templateById(key, templateId) {
    var list = root.templatesFor(key)
    for (var i = 0; i < list.length; i++) if (list[i].id === templateId) return list[i]
    return null
  }
  function copyMap() { var next = {}; for (var k in root.metadata) next[k] = root.metadata[k]; return next }
  function cleanEntry(value) {
    var source = value && typeof value === "object" ? value : {}, item = {}
    for (var sourceKey in source) item[sourceKey] = source[sourceKey]
    item.style = root.styleValue(item.style)
    item.name = root.cleanName(item.name)
    item.color = root.cleanColor(item.color)
    item.templates = LayoutModel.cleanTemplates(item.templates)
    item.autoLaunchTemplateId = LayoutModel.cleanAutoLaunchTemplateId(item.autoLaunchTemplateId, item.templates)
    if (item.style === "app-icon") delete item.style
    if (item.name === "") delete item.name
    if (item.color === "") delete item.color
    if (item.templates.length === 0) delete item.templates
    if (item.autoLaunchTemplateId === "") delete item.autoLaunchTemplateId
    return item
  }
  function reportSettingsError(message) {
    if (root.settingsError === message) return
    root.settingsError = message
    Quickshell.execDetached(["omarchy-shell", "osd", "show", JSON.stringify({ icon: "⚠", message: message, duration: 5000 })])
  }
  function updateEntry(key, patch) {
    if (!root.validTarget(key) || !root.settingsWritable) return false
    var next = root.copyMap(), old = root.entry(key), item = {}
    for (var k in old) item[k] = old[k]
    for (var p in patch) item[p] = patch[p]
    item = root.cleanEntry(item)
    var scratchpad = root.scratchpadMetadata
    if (root.isScratchpadTarget(key)) scratchpad = item
    else if (Object.keys(item).length === 0) delete next[String(Number(key))]
    else next[String(Number(key))] = item
    var payload = JSON.stringify({ version: 5, workspaces: next, scratchpad: scratchpad }, null, 2) + "\n"
    if (Object.keys(next).length > root.maxSavedWorkspaces
        || encodeURIComponent(payload).replace(/%[0-9a-f]{2}/gi, "x").length > root.maxSettingsBytes) {
      root.reportSettingsError("Workspace settings exceed the save limit.")
      return false
    }
    storeFile.setText(payload)
    root.metadata = next
    root.scratchpadMetadata = scratchpad
    root.revision++
    return true
  }
  function setStyle(key, value) { root.updateEntry(key, { style: value }) }
  function setName(key, value) { root.updateEntry(key, { name: value }) }
  function setColor(key, value) { root.updateEntry(key, { color: value }) }
  function setTemplates(key, value) { return root.updateEntry(key, { templates: value }) }
  function setAutoLaunchTemplateId(key, value) { root.updateEntry(key, { autoLaunchTemplateId: value }) }
  function loadMetadata(payload) {
    try {
      var parsed = JSON.parse(payload || "{}"), source = parsed && parsed.workspaces ? parsed.workspaces : {}, next = {}
      if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)
          || typeof source !== "object" || Array.isArray(source))
        throw new Error("Workspace settings must contain a JSON object.")
      if (Object.keys(source).length > root.maxSavedWorkspaces
          || LayoutModel.exceedsTemplateLimit(parsed && parsed.scratchpad && parsed.scratchpad.templates))
        throw new Error("Workspace settings exceed the workspace or layout limit.")
      for (var key in source) {
        var id = parseInt(key, 10), item = source[key]
        if (!root.validId(id) || !item || typeof item !== "object") continue
        if (LayoutModel.exceedsTemplateLimit(item.templates))
          throw new Error("Workspace settings exceed the layout limit.")
        var clean = root.cleanEntry(item)
        if (Object.keys(clean).length) next[String(id)] = clean
      }
      var scratchpad = root.cleanEntry(parsed.scratchpad)
      root.metadata = next
      root.scratchpadMetadata = scratchpad
      root.settingsWritable = true
      root.settingsError = ""
      root.revision++
      root.claimLoginAutoLaunch()
    } catch (e) {
      root.settingsWritable = false
      root.reportSettingsError(e instanceof SyntaxError ? "Workspace settings contain invalid JSON." : e.message)
    }
  }

  FileView {
    id: storeFile
    path: root.storePath
    preload: false
    atomicWrites: true
    printErrors: false
  }

  Process {
    command: ["python3", decodeURIComponent(Qt.resolvedUrl("watch-settings.py").toString().replace(/^(qs|file):\/\//, "")),
              root.storePath, String(root.maxSettingsBytes)]
    running: true
    stdout: SplitParser {
      onRead: function(line) {
        var response = JSON.parse(line)
        if (response.error) {
          root.settingsWritable = false
          root.reportSettingsError(response.error)
        } else {
          root.loadMetadata(response.settings)
        }
      }
    }
    onExited: {
      root.settingsWritable = false
      root.reportSettingsError("Workspace settings watcher stopped.")
    }
  }

  // mkdir is the atomic once-per-compositor-session claim.  The directory is
  // namespaced by HYPRLAND_INSTANCE_SIGNATURE under the user runtime dir, so a
  // shell rescan/restart cannot replay the queue while a new Hyprland session
  // receives a fresh claim.
  Process {
    id: loginClaimProcess
    onExited: function(exitCode) {
      if (exitCode !== 0) return
      root.loginQueue = AutoLaunchQueue.snapshot(root.metadata, root.scratchpadMetadata)
      root.loginQueueIndex = 0
      root.loginQueueProblems = []
      if (root.loginQueue.length) {
        root.loginLaunchesRemaining = root.maxLoginLaunches
        root.loginQueueActive = true
        loginQueueDeadline.restart()
        root.startNextLoginLaunch()
      }
    }
  }

  Timer { id: loginQueueDeadline; interval: 90000; onTriggered: root.stopLoginQueue("Login auto-launch reached its 90-second limit.") }
  Timer { id: launchWorkspaceWait; interval: 80; repeat: true; onTriggered: root.checkLaunchWorkspaceReady() }
  Timer { id: launchNextDelay; interval: 180; onTriggered: root.runNextLaunchStep() }
  Timer { id: launchPoll; interval: 140; repeat: true; onTriggered: root.checkLaunchWindow() }
  Timer { id: launchWindowTimeout; interval: 12000; onTriggered: root.markLaunchMissing() }
  Timer { id: launchEnforceTimer; interval: 160; repeat: true; onTriggered: root.reassertDesktopLaunchWindows() }

  FileView { id: launchProcessGroup; blockLoading: true; blockAllReads: true; printErrors: false }

  function workspaceById(id) {
    var values = Hyprland.workspaces.values
    for (var i = 0; i < values.length; i++) if (values[i].id === id) return values[i]
    return null
  }
  function workspaceForTarget(key) { return root.isScratchpadTarget(key) ? root.scratchpadWorkspace : root.workspaceById(Number(key)) }
  function targetWorkspaceId(key) {
    var workspace = root.workspaceForTarget(key)
    return workspace ? Number(workspace.id) : (root.isScratchpadTarget(key) ? 0 : Number(key))
  }
  function targetWorkspaceName(key) { return root.isScratchpadTarget(key) ? root.scratchpadName : String(Number(key)) }
  function hasWindows(workspace) { return !!(workspace && workspace.toplevels && workspace.toplevels.values && workspace.toplevels.values.length) }
  function occupied(key) { var ws = root.workspaceForTarget(key); return !!(ws && ws.toplevels && ws.toplevels.values && ws.toplevels.values.length) }
  function metadataIds() { var out = []; for (var k in root.metadata) { var id = parseInt(k, 10); if (root.validId(id)) out.push(id) } return out }
  readonly property var runtimeIds: {
    var _ = root.revision, out = [], values = Hyprland.workspaces.values
    for (var i = 0; i < values.length; i++) if (root.validId(values[i].id)) out.push(values[i].id)
    return out
  }
  readonly property int activeId: Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 0
  property string focusedWindowAddress: ""
  property bool receivedWindowFocusEvent: false
  readonly property var barWindow: root.QsWindow ? root.QsWindow.window : null
  readonly property string screenName: barWindow && barWindow.screen ? String(barWindow.screen.name || "") : ""
  readonly property var hyprMonitor: {
    var _ = root.revision, monitors = Hyprland.monitors.values
    for (var i = 0; i < monitors.length; i++) if (String(monitors[i].name || "") === root.screenName) return monitors[i]
    return null
  }
  readonly property var scratchpadWorkspace: {
    var _ = root.revision, values = Hyprland.workspaces.values
    if (!root.showScratchpad) return null
    for (var i = 0; i < values.length; i++) if (String(values[i].name || "") === root.scratchpadName) return values[i]
    return null
  }
  readonly property bool scratchpadVisible: root.showScratchpad
    && (root.hasWindows(root.scratchpadWorkspace) || root.scratchpadDrops.length > 0)
  readonly property bool scratchpadOpen: {
    var _ = root.revision, ipc = root.hyprMonitor ? root.hyprMonitor.lastIpcObject : null
    var special = ipc ? ipc.specialWorkspace : null
    return !!special && String(special.name || "") === root.scratchpadName
  }
  readonly property var scratchpadDrops: {
    var monitor = root.hyprMonitor
    var workspace = monitor ? monitor.activeWorkspace : null
    if (!root.showScratchpad || !root.scratchpadOpen || !workspace || !root.validId(workspace.id)) return []

    // Pinned dropdowns belong to the desktop in Hyprland even when drawn above Scratchpad.
    return root.workspaceWindows(workspace).filter(function(window) {
      var ipc = window.lastIpcObject
      return root.isDropMode(ipc) && ipc.mapped && !ipc.hidden && ipc.pinned
        && ipc.monitor === monitor.id && root.windowAddress(window) !== ""
    })
  }
  readonly property var scratchpadDropAddresses: new Set(root.scratchpadDrops.map(function(window) {
    return root.windowAddress(window)
  }))
  readonly property var visibleIds: {
    var _ = root.revision, ids = [1, 2, 3, 4, 5], candidates = root.runtimeIds.concat(root.metadataIds())
    if (root.validId(root.activeId)) candidates.push(root.activeId)
    for (var i = 0; i < candidates.length; i++) {
      var id = candidates[i]
      if (root.occupied(id) || root.validId(root.activeId) && id === root.activeId || root.metadataIds().indexOf(id) !== -1) if (ids.indexOf(id) === -1) ids.push(id)
    }
    ids.sort(function(a, b) { return a - b }); return ids
  }

  function windowClass(t) { var ipc = t ? t.lastIpcObject : null; return String((ipc && ipc.class) || (t && (t.class || t.appId)) || "") }
  function windowTitle(t) { var ipc = t ? t.lastIpcObject : null; return String((t && t.title) || (ipc && ipc.title) || "") }
  function windowInitialClass(t) { var ipc = t ? t.lastIpcObject : null; return String((ipc && ipc.initialClass) || (t && t.initialClass) || "") }
  function windowInitialTitle(t) { var ipc = t ? t.lastIpcObject : null; return String((ipc && ipc.initialTitle) || (t && t.initialTitle) || "") }
  function iconFor(t) {
    return IconRules.resolve(
      root.windowClass(t).toLowerCase(),
      root.windowTitle(t).toLowerCase(),
      root.windowInitialClass(t).toLowerCase(),
      root.windowInitialTitle(t).toLowerCase()
    )
  }
  function previewFor(key) {
    var ws = root.workspaceForTarget(key), icons = ws && ws.toplevels ? ws.toplevels.values : []
    var style = root.styleFor(key), label = style === "workspace-name" ? root.displayNameFor(key) : root.targetFallbackLabel(key)
    if (style !== "app-icon") return label
    var shown = []; for (var i = 0; i < icons.length && i < 2; i++) shown.push(root.iconFor(icons[i]))
    return label + (shown.length ? " " + shown.join(" ") : "")
  }
  function makeTemplateId() {
    root.templateSerial++
    return "layout-" + Date.now().toString(36) + "-" + root.templateSerial.toString(36)
  }
  function openTemplateEditor(key, templateId) {
    var template = root.templateById(key, templateId)
    if (!template) template = {
      id: "", name: "", layoutType: "dwindle",
      tree: { type: "leaf", launcherType: "desktop", appId: "", command: "" },
      items: [{ type: "leaf", launcherType: "desktop", appId: "", command: "", width: 0.5 }]
    }
    root.editedTargetKey = String(key)
    root.editorPage = "layout"
    editorPickerPopup.close()
    layoutEditor.reset(template)
  }
  function closeTemplateEditor() { root.editorPage = "workspace" }
  function saveTemplate(key, templateId, name, layoutType, tree, items) {
    var list = root.templatesFor(key), nextId = templateId || root.makeTemplateId()
    var clean = LayoutModel.cleanTemplate({ id: nextId, name: name, layoutType: layoutType, tree: tree, items: items }, nextId)
    if (!clean || LayoutModel.validateTemplate(clean) !== "") return
    var replaced = false
    for (var i = 0; i < list.length; i++) {
      if (list[i].id === clean.id) { list[i] = clean; replaced = true; break }
    }
    if (!replaced) list.push(clean)
    if (LayoutModel.exceedsTemplateLimit(list)) {
      root.reportSettingsError("Save up to 12 layouts per workspace or Scratchpad.")
      return
    }
    if (!root.setTemplates(key, list)) return
    root.editorPage = "workspace"
  }
  function removeTemplate(key, templateId) {
    var list = root.templatesFor(key), next = []
    for (var i = 0; i < list.length; i++) if (list[i].id !== templateId) next.push(list[i])
    root.setTemplates(key, next)
  }
  function canLaunch(key) { return !root.launchActive && !root.loginQueueActive && !root.occupied(key) }

  function claimLoginAutoLaunch() {
    if (root.loginClaimAttempted) return
    root.loginClaimAttempted = true
    var signature = Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
    var runtimeDir = String(Quickshell.env("XDG_RUNTIME_DIR") || "").replace(/\/$/, "")
    var leaf = AutoLaunchQueue.claimLeaf(signature)
    if (!runtimeDir || !leaf) return
    loginClaimProcess.command = ["mkdir", runtimeDir + "/" + leaf]
    loginClaimProcess.running = true
  }

  function addLoginQueueProblem(message) {
    var next = root.loginQueueProblems.slice()
    next.push(String(message))
    root.loginQueueProblems = next
  }

  function startNextLoginLaunch() {
    if (!root.loginQueueActive || root.launchActive) return
    if (root.loginQueueIndex >= root.loginQueue.length) {
      root.finishLoginQueue()
      return
    }
    if (root.loginLaunchesRemaining <= 0) {
      root.stopLoginQueue("Login auto-launch reached its 24-app limit.")
      return
    }
    var item = root.loginQueue[root.loginQueueIndex++]
    var target = item.targetKind === "scratchpad" ? root.scratchpadKey : String(item.workspaceId)
    var label = AutoLaunchQueue.targetLabel(item)
    if (root.occupied(target)) {
      root.addLoginQueueProblem(label + " skipped (occupied)")
      Qt.callLater(function() { root.startNextLoginLaunch() })
      return
    }
    if (LayoutModel.hasCustomCommands(root.templateById(target, item.templateId))) {
      root.addLoginQueueProblem(label + " skipped (custom commands require manual launch)")
      Qt.callLater(function() { root.startNextLoginLaunch() })
      return
    }
    if (!root.beginLayoutLaunch(target, item.templateId, true)) {
      root.addLoginQueueProblem(label + " failed (preset unavailable)")
      Qt.callLater(function() { root.startNextLoginLaunch() })
    }
  }

  function finishLoginQueue() {
    loginQueueDeadline.stop()
    root.loginQueueActive = false
    root.launchIsAutomatic = false
    var message = AutoLaunchQueue.problemMessage(root.loginQueueProblems)
    if (message)
      Quickshell.execDetached(["omarchy-shell", "osd", "show", JSON.stringify({ icon: "⚠", message: message, duration: 5000 })])
  }
  function stopLoginQueue(message) {
    root.loginQueueIndex = root.loginQueue.length
    if (root.launchActive) {
      root.cancelLaunch(message)
    } else {
      root.addLoginQueueProblem(message)
      root.finishLoginQueue()
    }
  }
  function desktopEntry(appId) {
    try { return DesktopEntries.byId(String(appId || "").replace(/\.desktop$/, "")) }
    catch (e) { return null }
  }
  function desktopName(appId) {
    var entry = root.desktopEntry(appId)
    return String(entry && entry.name || appId || "application")
  }
  function launcherName(launcher) {
    return String(launcher && launcher.launcherType) === "command" ? String(launcher.command || "command") : root.desktopName(launcher && launcher.appId)
  }
  function normalizedAppToken(value) {
    return String(value || "").toLowerCase().replace(/\.desktop$/, "").replace(/[^a-z0-9]/g, "")
  }
  function windowAddress(t) {
    var address = String(t && (t.address || (t.lastIpcObject && t.lastIpcObject.address)) || "").trim()
    if (!address) return ""
    return "0x" + address.replace(/^0x/i, "")
  }
  function workspaceWindows(workspace) {
    return workspace && workspace.toplevels ? Array.from(workspace.toplevels.values) : []
  }
  function isDropMode(ipc) {
    return !!(ipc && ipc.tags && (ipc.tags.includes("omarchy-dropmode") || ipc.tags.includes("omarchy-dropmode*")))
  }
  function displayedWindows(workspace, special) {
    var windows = root.workspaceWindows(workspace).filter(function(window) {
      var ipc = window.lastIpcObject
      if (!special && root.scratchpadDropAddresses.has(root.windowAddress(window))) return false
      if (!root.isDropMode(ipc)) return true
      // A native fullscreen dropdown on closed Scratchpad can still be mapped.
      return ipc.mapped && !ipc.hidden && (!special || root.scratchpadOpen)
    })
    if (!special) return windows

    var addresses = new Set(windows.map(function(window) { return root.windowAddress(window) }))
    return windows.concat(root.scratchpadDrops.filter(function(window) {
      return !addresses.has(root.windowAddress(window))
    }))
  }
  function windowMatchesApp(t, appId) {
    var entry = root.desktopEntry(appId)
    var ipc = t ? t.lastIpcObject : null
    var wmClass = String((ipc && (ipc.class || ipc.initialClass)) || (t && (t.appId || t.class)) || "")
    var windowToken = root.normalizedAppToken(wmClass)
    var startupToken = root.normalizedAppToken(entry && entry.startupClass)
    var idToken = root.normalizedAppToken(appId)
    if (startupToken && (windowToken === startupToken || windowToken.indexOf(startupToken) === 0)) return true
    if (idToken && windowToken && (windowToken === idToken || windowToken.indexOf(idToken) === 0 || idToken.indexOf(windowToken) === 0)) return true
    try {
      var guessed = DesktopEntries.heuristicLookup(wmClass)
      return !!guessed && root.normalizedAppToken(guessed.id) === idToken
    } catch (e) { return false }
  }
  function workspaceAddresses(id) {
    var out = {}, workspace = root.workspaceById(id)
    var values = workspace && workspace.toplevels && workspace.toplevels.values ? workspace.toplevels.values : []
    for (var i = 0; i < values.length; i++) {
      var address = root.windowAddress(values[i])
      if (address) out[address] = true
    }
    return out
  }
  function allWindowAddresses() {
    var out = {}, values = Hyprland.toplevels && Hyprland.toplevels.values ? Hyprland.toplevels.values : []
    for (var i = 0; i < values.length; i++) {
      var address = root.windowAddress(values[i])
      if (address) out[address] = true
    }
    return out
  }
  function windowWorkspaceId(t) {
    var ipc = t ? t.lastIpcObject : null
    return Number((ipc && ipc.workspace && ipc.workspace.id) || (t && t.workspace && t.workspace.id) || 0)
  }
  function windowIsFloating(t) {
    var ipc = t ? t.lastIpcObject : null
    return !!((ipc && ipc.floating) || (t && t.floating))
  }
  function firstLaunchAddress() {
    for (var id in root.launchAddresses) if (root.launchAddresses[id]) return root.launchAddresses[id]
    return ""
  }
  function windowBelongsToScope(window, scope) {
    var ipc = window && window.lastIpcObject
    var pid = Number(ipc && ipc.pid)
    if (!scope || !Number.isInteger(pid) || pid <= 0) return false

    launchProcessGroup.path = "/proc/" + pid + "/cgroup"
    launchProcessGroup.reload()
    var group = launchProcessGroup.text().split("\n")[0]
    return launchProcessGroup.loaded && group.indexOf("0::/") === 0 && group.slice(3).split("/").includes(scope)
  }
  function findNewLaunchWindow(launcher) {
    var values = Hyprland.toplevels && Hyprland.toplevels.values ? Hyprland.toplevels.values : []
    var candidates = []
    var isCommand = String(launcher && launcher.launcherType) === "command"
    for (var i = 0; i < values.length; i++) {
      var address = root.windowAddress(values[i])
      if (!address || root.launchBeforeAddresses[address] || root.launchSeenAddresses[address]) continue
      if (!root.windowBelongsToScope(values[i], root.launchScope)) continue
      candidates.push(values[i])
      if (!isCommand && root.windowMatchesApp(values[i], launcher && launcher.appId)) return values[i]
    }
    // A custom command or a desktop entry with a generic window class can
    // still be identified if it produces exactly one window in its own scope.
    return candidates.length === 1 ? candidates[0] : null
  }
  function enforceDesktopAddresses(addresses) {
    var calls = []
    for (var address in addresses) {
      if (!/^0x[0-9a-f]+$/i.test(address)) continue
      var selector = "address:" + address
      // Desktop entries may inherit Omarchy rules that float, maximize, pin,
      // or pseudotile them. Override only captured launch windows so ordinary
      // application launches keep their configured behavior.
      // Use hyprctl's native batch protocol here. In-process dispatch did not
      // reliably override rules applied after map, and eval needlessly wraps
      // already-structured dispatchers in another Lua execution layer.
      calls.push('dispatch hl.dsp.window.float({ action = "off", window = "' + selector + '" })')
      calls.push('dispatch hl.dsp.window.fullscreen({ mode = "fullscreen", action = "unset", layout_aware = false, window = "' + selector + '" })')
      calls.push('dispatch hl.dsp.window.fullscreen({ mode = "maximized", action = "unset", layout_aware = false, window = "' + selector + '" })')
      calls.push('dispatch hl.dsp.window.pin({ action = "off", window = "' + selector + '" })')
      calls.push('dispatch hl.dsp.window.pseudo({ action = "off", window = "' + selector + '" })')
    }
    if (calls.length) Quickshell.execDetached(["hyprctl", "--batch", calls.join("; ")])
  }
  function enforceDesktopAddress(address) {
    var addresses = {}
    if (address) addresses[address] = true
    root.enforceDesktopAddresses(addresses)
  }
  function enforceDesktopLaunchWindow(step, address) {
    if (String(step && step.launcher && step.launcher.launcherType) === "command") return
    root.enforceDesktopAddress(address)
  }
  function rememberDesktopLaunchWindow(step, address) {
    if (String(step && step.launcher && step.launcher.launcherType) === "command" || !address) return
    var addresses = {}
    for (var known in root.launchDesktopAddresses) addresses[known] = root.launchDesktopAddresses[known]
    addresses[address] = root.launchScope
    root.launchDesktopAddresses = addresses
    root.launchEnforcePassesRemaining = 10
    launchEnforceTimer.restart()
  }
  function reassertDesktopLaunchWindows() {
    if (root.launchEnforcePassesRemaining <= 0) { launchEnforceTimer.stop(); return }
    var addresses = {}, values = Hyprland.toplevels && Hyprland.toplevels.values ? Hyprland.toplevels.values : []
    for (var i = 0; i < values.length; i++) {
      var address = root.windowAddress(values[i])
      var scope = root.launchDesktopAddresses[address]
      if (scope && root.windowBelongsToScope(values[i], scope)) addresses[address] = true
    }
    root.enforceDesktopAddresses(addresses)
    root.launchEnforcePassesRemaining--
    if (root.launchEnforcePassesRemaining <= 0) launchEnforceTimer.stop()
  }
  function launchTemplate(key, templateId) {
    if (root.loginQueueActive) return
    root.beginLayoutLaunch(key, templateId, false)
  }
  function beginLayoutLaunch(key, templateId, automatic) {
    key = String(key)
    var template = root.templateById(key, templateId)
    if (!template || root.launchActive) return false
    if (root.occupied(key)) {
      if (!automatic) {
        root.launchNotice = "Close existing windows on " + root.targetLabel(key).toLowerCase() + " before launching this layout."
        root.launchNoticeIsError = true
      }
      return false
    }
    var error = LayoutModel.validateTemplate(template)
    if (error) {
      if (!automatic) { root.launchNotice = error; root.launchNoticeIsError = true }
      return false
    }
    root.launchSteps = LayoutModel.buildTemplateSteps(template)
    root.launchIndex = 0
    root.launchTargetKey = key
    root.launchLayoutType = String(template.layoutType) === "scrolling" ? "scrolling" : "dwindle"
    root.launchAddresses = ({})
    root.launchDesktopAddresses = ({})
    root.launchSeenAddresses = ({})
    root.launchMissing = []
    root.launchPendingMoveAddress = ""
    root.launchPendingTileAddress = ""
    root.launchTileStableChecks = 0
    root.launchIsAutomatic = !!automatic
    root.launchNotice = automatic ? "" : "Launching " + template.name + "…"
    root.launchNoticeIsError = false
    root.launchActive = true
    root.close()
    root.applyLaunchWorkspaceLayout()
    root.waitForLaunchWorkspace()
    return true
  }
  function applyLaunchWorkspaceLayout() {
    var options = root.launchLayoutType === "scrolling" ? ', layout_opts = { direction = "right" }' : ""
    var expression = 'hl.workspace_rule({ workspace = "' + root.targetWorkspaceName(root.launchTargetKey) + '", layout = "' + root.launchLayoutType + '"' + options + ' })'
    Quickshell.execDetached(["hyprctl", "eval", expression])
  }
  function waitForLaunchWorkspace() {
    root.launchWorkspaceWaitAttempts = 0
    root.focusTarget(root.launchTargetKey)
    launchWorkspaceWait.restart()
  }
  function checkLaunchWorkspaceReady() {
    if (!root.launchActive) { launchWorkspaceWait.stop(); return }
    Hyprland.refreshWorkspaces()
    var workspace = root.workspaceForTarget(root.launchTargetKey)
    var ipc = workspace ? workspace.lastIpcObject : null
    var layout = String(ipc && ipc.tiledLayout || "")
    if (root.targetIsFocused(root.launchTargetKey) && layout === root.launchLayoutType) {
      launchWorkspaceWait.stop()
      root.runNextLaunchStep()
      return
    }
    root.launchWorkspaceWaitAttempts++
    if (root.launchWorkspaceWaitAttempts >= 25) {
      launchWorkspaceWait.stop()
      root.cancelLaunch("Could not activate " + root.targetLabel(root.launchTargetKey).toLowerCase() + " with " + root.launchLayoutType + " layout.")
    }
  }
  function runNextLaunchStep() {
    if (!root.launchActive) return
    if (root.launchIndex >= root.launchSteps.length) { root.finishLaunch(); return }
    if (root.launchIndex === 0 && root.occupied(root.launchTargetKey)) {
      root.cancelLaunch(root.targetLabel(root.launchTargetKey) + " is no longer empty.")
      return
    }
    if (!root.targetIsFocused(root.launchTargetKey)) { root.waitForLaunchWorkspace(); return }
    var step = root.launchSteps[root.launchIndex]
    var isCommand = String(step.launcher && step.launcher.launcherType) === "command"
    if (root.launchIsAutomatic && isCommand) {
      root.cancelLaunch("Custom commands require manual launch.")
      return
    }
    if (root.launchIsAutomatic && root.loginLaunchesRemaining <= 0) {
      root.stopLoginQueue("Login auto-launch reached its 24-app limit.")
      return
    }
    var workspace = root.workspaceForTarget(root.launchTargetKey)
    var ipc = workspace ? workspace.lastIpcObject : null
    var layout = String(ipc && ipc.tiledLayout || "dwindle")
    if (layout && layout !== root.launchLayoutType) {
      root.cancelLaunch(root.targetLabel(root.launchTargetKey) + " uses " + layout + "; expected " + root.launchLayoutType + ".")
      return
    }
    if (root.launchLayoutType === "dwindle" && !step.seed) {
      var target = String(root.launchAddresses[step.targetStepId] || root.firstLaunchAddress())
      if (target) Hyprland.dispatch('hl.dsp.focus({ window = "address:' + target + '" })')
      Hyprland.dispatch('hl.dsp.layout("preselect ' + (step.direction === "bottom" ? "d" : "r") + '")')
    }
    root.launchBeforeAddresses = root.allWindowAddresses()
    root.launchScope = "app-workspace-display-" + Date.now().toString(36) + "-" + Math.random().toString(36).slice(2) + ".scope"
    var command = ["uwsm-app", "-t", "scope", "-u", root.launchScope, "--"]
    if (isCommand)
      command.push("sh", "-lc", String(step.launcher.command || ""))
    else
      command.push("gtk-launch", "--", String(step.launcher && step.launcher.appId) + ".desktop")
    if (root.launchIsAutomatic) root.loginLaunchesRemaining--
    Quickshell.execDetached(command)
    launchWindowTimeout.restart()
    launchPoll.restart()
  }
  function checkLaunchWindow() {
    if (!root.launchActive || root.launchIndex >= root.launchSteps.length) return
    Hyprland.refreshWorkspaces()
    Hyprland.refreshToplevels()
    var step = root.launchSteps[root.launchIndex]
    var window = root.findNewLaunchWindow(step.launcher)
    if (!window) return
    var address = root.windowAddress(window)
    if (root.windowWorkspaceId(window) !== root.targetWorkspaceId(root.launchTargetKey)) {
      if (root.launchPendingMoveAddress !== address) {
        root.launchPendingMoveAddress = address
        Hyprland.dispatch('hl.dsp.window.move({ workspace = "' + root.targetWorkspaceName(root.launchTargetKey) + '", follow = false, window = "address:' + address + '" })')
      }
      return
    }
    root.launchPendingMoveAddress = ""
    root.rememberDesktopLaunchWindow(step, address)
    if (String(step && step.launcher && step.launcher.launcherType) !== "command") {
      if (root.launchPendingTileAddress !== address) {
        root.launchPendingTileAddress = address
        root.launchTileStableChecks = 0
        root.enforceDesktopLaunchWindow(step, address)
        return
      }
      if (root.windowIsFloating(window)) {
        root.launchTileStableChecks = 0
        root.enforceDesktopLaunchWindow(step, address)
        return
      }
      root.launchTileStableChecks++
      if (root.launchTileStableChecks < 2) return
    }
    root.launchPendingTileAddress = ""
    root.launchTileStableChecks = 0
    launchPoll.stop()
    launchWindowTimeout.stop()
    var addresses = {}, seen = {}
    for (var appId in root.launchAddresses) addresses[appId] = root.launchAddresses[appId]
    for (var prior in root.launchSeenAddresses) seen[prior] = true
    addresses[step.stepId] = address
    seen[address] = true
    root.launchAddresses = addresses
    root.launchSeenAddresses = seen
    if (root.launchLayoutType === "scrolling") {
      Hyprland.dispatch('hl.dsp.focus({ window = "address:' + address + '" })')
      Hyprland.dispatch('hl.dsp.layout("colresize ' + Number(step.width).toFixed(3) + '")')
    } else if (!step.seed) {
      Hyprland.dispatch('hl.dsp.focus({ window = "address:' + address + '" })')
      Hyprland.dispatch('hl.dsp.layout("splitratio ' + Number(step.ratio).toFixed(3) + ' exact")')
    }
    root.launchIndex++
    launchNextDelay.restart()
  }
  function markLaunchMissing() {
    launchPoll.stop()
    if (!root.launchActive || root.launchIndex >= root.launchSteps.length) return
    var step = root.launchSteps[root.launchIndex]
    var missing = root.launchMissing.slice()
    missing.push(root.launcherName(step.launcher))
    root.launchMissing = missing
    root.launchPendingMoveAddress = ""
    root.launchPendingTileAddress = ""
    root.launchTileStableChecks = 0
    root.launchIndex++
    launchNextDelay.restart()
  }
  function finishLaunch() {
    launchPoll.stop(); launchWindowTimeout.stop(); launchNextDelay.stop(); launchWorkspaceWait.stop()
    if (root.launchLayoutType === "dwindle") Hyprland.dispatch('hl.dsp.layout("preselect clear")')
    var automatic = root.launchIsAutomatic
    root.launchActive = false
    root.launchIsAutomatic = false
    root.launchPendingMoveAddress = ""
    root.launchPendingTileAddress = ""
    root.launchTileStableChecks = 0
    if (automatic) {
      if (root.launchMissing.length)
        root.addLoginQueueProblem(root.targetLabel(root.launchTargetKey) + " missing " + root.launchMissing.join(", "))
      root.launchNotice = ""
      root.launchNoticeIsError = false
      root.startNextLoginLaunch()
    } else if (root.launchMissing.length) {
      root.launchNotice = "Layout finished. Missing: " + root.launchMissing.join(", ") + "."
      root.launchNoticeIsError = true
      Quickshell.execDetached(["omarchy-shell", "osd", "show", JSON.stringify({ icon: "⚠", message: root.launchNotice, duration: 4000 })])
    } else {
      root.launchNotice = ""
      root.launchNoticeIsError = false
    }
  }
  function cancelLaunch(message) {
    launchPoll.stop(); launchWindowTimeout.stop(); launchNextDelay.stop(); launchWorkspaceWait.stop()
    if (root.launchLayoutType === "dwindle") Hyprland.dispatch('hl.dsp.layout("preselect clear")')
    var automatic = root.launchIsAutomatic
    root.launchActive = false
    root.launchIsAutomatic = false
    root.launchPendingMoveAddress = ""
    root.launchPendingTileAddress = ""
    root.launchTileStableChecks = 0
    if (automatic) {
      root.addLoginQueueProblem(root.targetLabel(root.launchTargetKey) + " failed (" + String(message || "launch cancelled") + ")")
      root.launchNotice = ""
      root.launchNoticeIsError = false
      root.startNextLoginLaunch()
    } else {
      root.launchNotice = String(message || "Launch layout cancelled.")
      root.launchNoticeIsError = true
      Quickshell.execDetached(["omarchy-shell", "osd", "show", JSON.stringify({ icon: "⚠", message: root.launchNotice, duration: 4000 })])
    }
  }
  function focusWorkspace(id) {
    var ws = root.workspaceById(id)
    if (ws) ws.activate()
    else if (root.bar) root.bar.run("hyprctl dispatch " + Util.shellQuote('hl.dsp.focus({ workspace = "' + id + '" })'))
  }
  function targetIsFocused(key) { return root.isScratchpadTarget(key) ? root.scratchpadOpen : root.activeId === Number(key) }
  function focusTarget(key) {
    if (root.isScratchpadTarget(key)) {
      if (!root.scratchpadOpen) root.toggleScratchpad()
    } else root.focusWorkspace(Number(key))
  }
  function toggleScratchpad() {
    if (!root.bar) return
    var name = root.scratchpadName.indexOf("special:") === 0 ? root.scratchpadName.slice(8) : root.scratchpadName
    root.bar.run("hyprctl dispatch " + Util.shellQuote('hl.dsp.workspace.toggle_special("' + name + '")'))
  }
  function editorAnchorFor(key) {
    if (root.isScratchpadTarget(key)) return root.scratchpadVisible ? scratchpadChip : root
    var index = root.visibleIds.indexOf(Number(key))
    return index >= 0 ? workspaceChips.itemAt(index) || root : root
  }
  function openEditor(key, anchor) {
    if (!root.validTarget(key)) return
    root.editedTargetKey = String(key)
    root.editorPreviewColor = root.colorFor(key)
    editorPickerPopup.close()
    root.editorPage = "workspace"
    root.menuAnchor = anchor || root.editorAnchorFor(key)
    root.editorOpen = true
    editorFocusRetry.restart()
    Qt.callLater(function() { workspaceEditor.resetCursor() })
  }
  function toggleEditorFor(key) {
    key = String(key)
    if (!root.validTarget(key)) return
    if (root.editorOpen && root.editedTargetKey === key) {
      root.close()
      return
    }
    root.openEditor(key)
  }
  function open() { root.openEditor(root.scratchpadOpen ? root.scratchpadKey : (root.validId(root.activeId) ? String(root.activeId) : "1")) }
  function close() { editorPickerPopup.close(); root.editorOpen = false; root.editorPage = "workspace" }
  function toggle() { root.editorOpen ? root.close() : root.open() }
  function openPicker(id) {
    root.openEditor(id)
    Qt.callLater(function() { root.showPicker() })
  }
  function showPicker() {
    root.editorPreviewColor = root.colorFor(root.editedTargetKey)
    editorPicker.reset(root.editorPreviewColor || String(Commons.Color.accent))
    editorPickerPopup.visible = true
    editorPicker.forceActiveFocus()
  }
  function closePicker() {
    if (!root.editorPickerOpen) return false
    editorPickerPopup.close()
    return true
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name === "activewindowv2") {
        root.receivedWindowFocusEvent = true
        root.focusedWindowAddress = root.windowAddress({ address: event.data })
      }
      root.revision++
      if (["openwindow", "closewindow", "movewindow", "windowtitle", "activewindow", "urgent"].indexOf(event.name) !== -1) {
        Hyprland.refreshWorkspaces(); Hyprland.refreshToplevels()
      }
      if (["fullscreen", "pin", "workspace"].indexOf(event.name) !== -1) {
        Hyprland.refreshToplevels()
      }
      if (["activespecial", "activespecialv2"].indexOf(event.name) !== -1) {
        Hyprland.refreshWorkspaces(); Hyprland.refreshMonitors(); Hyprland.refreshToplevels()
      }
    }
  }

  // Hyprland does not replay the current window's focus event to new listeners.
  Process {
    command: ["hyprctl", "-j", "activewindow"]
    running: true
    stdout: StdioCollector {
      onStreamFinished: {
        if (root.receivedWindowFocusEvent) return
        try {
          root.focusedWindowAddress = root.windowAddress(JSON.parse(text))
        } catch (error) {
          root.focusedWindowAddress = ""
        }
      }
    }
  }
  // The module id itself belongs to Omarchy's bar-level summon/hide route,
  // which has no argument payload for a bar widget.  Keep the parameterized
  // workspace editor on its own target.
  IpcHandler {
    target: "io.github.reggieaalbios.workspace-display.settings"
    function open(): void { root.open() }
    function close(): void { root.close() }
    function toggle(): void { root.toggle() }
    function workspace(id: int): void { root.toggleEditorFor(String(id)) }
    function scratchpad(): void { root.toggleEditorFor(root.scratchpadKey) }
    function picker(id: int): void { root.openPicker(String(id)) }
    function layouts(id: int): void { root.openEditor(String(id)); root.openTemplateEditor(String(id), "") }
    function launch(id: int, templateId: string): void { root.launchTemplate(String(id), templateId) }
  }

  component WorkspaceChip: Item {
    id: chip
    required property string workspaceKey

    readonly property bool special: root.isScratchpadTarget(workspaceKey)
    readonly property bool active: special ? root.scratchpadOpen : !root.scratchpadOpen && Number(workspaceKey) === root.activeId
    readonly property var workspace: root.workspaceForTarget(workspaceKey)
    readonly property var displayedWindows: root.displayedWindows(workspace, special)
    readonly property bool occupied: displayedWindows.length > 0
    readonly property string displayStyle: root.styleFor(workspaceKey)
    readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
    readonly property string customColor: root.colorFor(workspaceKey)
    readonly property bool darkBar: (0.2126 * root.background.r + 0.7152 * root.background.g + 0.0722 * root.background.b) < 0.5
    readonly property color focusColor: customColor
      ? Qt.tint(customColor, Util.alpha(darkBar ? "#ffffff" : "#000000", 0.42))
      : Commons.Color.accent
    readonly property color focusInk: relativeLuminance(focusColor) > 0.179 ? "#000000" : "#ffffff"
    readonly property int cellInset: 4

    function relativeLuminance(color) {
      function linear(channel) {
        return channel <= 0.04045 ? channel / 12.92 : Math.pow((channel + 0.055) / 1.055, 2.4)
      }
      return 0.2126 * linear(color.r) + 0.7152 * linear(color.g) + 0.0722 * linear(color.b)
    }

    implicitWidth: Math.ceil(Math.max(root.vertical ? 0 : Style.spaceReal(34), chipContent.implicitWidth + Style.spaceReal(12)))
    implicitHeight: root.barSize - Style.spaceReal(2)
    Layout.fillWidth: root.vertical
    Layout.alignment: Qt.AlignVCenter

    Rectangle {
      id: cell
      width: Math.round(chip.width - (root.vertical ? chip.cellInset : 0))
      // Preserve the tile size and clearance above the bar's bottom rule.
      height: Math.round(chip.height - (root.vertical ? 0 : chip.cellInset + 1))
      y: root.vertical ? 0 : Math.floor((chip.height - height) / 2)
      color: chip.active ? chip.focusColor
        : chip.customColor ? Qt.tint(root.background, Util.alpha(chip.focusColor, pointer.containsMouse ? 0.31 : 0.21))
        : pointer.containsMouse ? Util.alpha(root.foreground, 0.10) : "transparent"
      border.width: 1
      border.color: chip.active ? chip.focusColor
        : chip.customColor ? Qt.tint(root.background, Util.alpha(chip.focusColor, pointer.containsMouse ? 1 : 0.82))
        : Util.alpha(root.foreground, pointer.containsMouse ? 0.70 : chip.occupied ? 0.44 : 0.30)
    }

    Row {
      id: chipContent
      anchors.centerIn: cell
      anchors.alignWhenCentered: false
      height: Style.bar.iconCanvas
      spacing: Style.spaceReal(3)

      Text {
        id: chipLabel
        textFormat: Text.PlainText
        text: chip.displayStyle === "workspace-name" ? root.displayNameFor(chip.workspaceKey)
          : (chip.special ? root.scratchpadLabel : chip.workspaceKey)
        color: chip.active ? chip.focusInk
          : chip.customColor ? chip.focusColor : Util.alpha(root.foreground, chip.occupied ? 0.85 : 0.60)
        font.family: chip.fontFamily
        font.bold: chip.active
        font.pixelSize: Style.font.body
        y: Math.round(chipContent.y + (chipContent.height - labelMetrics.tightBoundingRect.height) / 2
          - baselineOffset - labelMetrics.tightBoundingRect.y) - chipContent.y
        renderType: Text.NativeRendering
      }

      TextMetrics {
        id: labelMetrics
        font: chipLabel.font
        text: chipLabel.text
      }

      Repeater {
        model: chip.occupied && (chip.special ? chip.displayStyle !== "workspace-name" : chip.displayStyle === "app-icon")
          ? chip.displayedWindows : []
        Item {
          id: windowIcon
          required property var modelData

          readonly property bool focused: root.hyprMonitor !== null && root.hyprMonitor === Hyprland.focusedMonitor
            && root.focusedWindowAddress !== "" && root.focusedWindowAddress === root.windowAddress(modelData)
          width: Style.bar.iconCanvas
          height: chipContent.height

          Loader {
            id: contour
            readonly property int padding: 3
            readonly property int samplesPerPixel: 4
            active: windowIcon.focused
            x: -padding
            y: -padding
            width: (windowIcon.width + 2 * padding) * samplesPerPixel
            height: (windowIcon.height + 2 * padding) * samplesPerPixel
            scale: 1 / samplesPerPixel
            transformOrigin: Item.TopLeft
            sourceComponent: Canvas {
              property bool hasPainted: false
              readonly property color edgeColor: chip.relativeLuminance(Qt.tint(root.background, cell.color)) > 0.179
                ? "#000000" : "#ffffff"
              readonly property color lineColor: edgeColor.r < 0.5 ? "#ffffff" : "#111111"
              readonly property var paintInputs: [glyph.text, glyph.fontFamily, glyph.renderedFontSize,
                glyph.paintedScale, glyph.ink, glyph.baselineY, glyph.color, edgeColor, lineColor]
              antialiasing: true
              smooth: true
              // Average the oversampled stroke when scaling it to the bar.
              layer.enabled: true
              layer.mipmap: true
              layer.smooth: true
              onPaintInputsChanged: requestPaint()
              onAvailableChanged: if (available) requestPaint()
              onPainted: hasPainted = true

              onPaint: {
                const ctx = getContext("2d")
                if (!ctx || glyph.paintedScale <= 0) return
                const scale = glyph.paintedScale
                const originX = contour.padding + glyph.width / 2
                  - (glyph.ink.x + glyph.tightWidth / 2) * scale
                const baseline = contour.padding + glyph.baselineY
                ctx.reset()
                ctx.clearRect(0, 0, width, height)
                ctx.scale(contour.samplesPerPixel, contour.samplesPerPixel)
                ctx.translate(originX, baseline)
                ctx.scale(scale, scale)
                ctx.font = glyph.renderedFontSize + 'px "' + glyph.fontFamily.replace(/"/g, "") + '"'
                ctx.textBaseline = "alphabetic"
                ctx.lineJoin = "round"

                // Stroke the vector glyph. Lower each stroke slightly to weight its bottom edge.
                ctx.strokeStyle = edgeColor
                ctx.lineWidth = 2.5 / scale
                ctx.strokeText(glyph.text, 0, 0.65 / scale)
                ctx.strokeStyle = lineColor
                ctx.lineWidth = 1.15 / scale
                ctx.strokeText(glyph.text, 0, 0.3 / scale)
                ctx.fillStyle = glyph.color
                ctx.fillText(glyph.text, 0, 0)
              }
            }
          }

          OpticalGlyph {
            id: glyph
            anchors.fill: parent
            visible: !contour.item || !contour.item.hasPainted
            fontFamily: chip.fontFamily
            fontSize: Style.bar.iconFont
            paintedSize: Math.min(Style.bar.iconCanvas, Style.bar.iconSize + Style.space(2))
            text: root.iconFor(windowIcon.modelData)
            color: chip.active ? chip.focusInk
              : chip.customColor ? chip.focusColor : chip.darkBar ? Qt.lighter(Commons.Color.accent, 1.35) : Qt.darker(Commons.Color.accent, 1.35)
          }
        }
      }
    }

    MouseArea {
      id: pointer
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: function(mouse) {
        if (mouse.button === Qt.RightButton) root.openEditor(chip.workspaceKey, chip)
        else if (chip.special) root.toggleScratchpad()
        else root.focusWorkspace(Number(chip.workspaceKey))
      }
    }
  }

  implicitWidth: root.vertical ? root.barSize : strip.implicitWidth + Style.spaceReal(8)
  implicitHeight: root.vertical ? strip.implicitHeight : root.barSize
  Item {
    id: strip
    anchors.left: parent.left; anchors.verticalCenter: root.vertical ? undefined : parent.verticalCenter
    implicitWidth: row.implicitWidth + Style.spaceReal(8); implicitHeight: row.implicitHeight + Style.spaceReal(8)
    width: implicitWidth; height: implicitHeight
    GridLayout {
      id: row
      anchors.centerIn: parent
      width: implicitWidth; height: implicitHeight
      columns: root.vertical ? 1 : root.visibleIds.length + (root.scratchpadVisible ? 1 : 0)
      columnSpacing: Style.spaceReal(4)
      rowSpacing: Style.spaceReal(4)

      Repeater {
        id: workspaceChips
        model: root.visibleIds
        WorkspaceChip {
          required property int modelData
          workspaceKey: String(modelData)
        }
      }

      WorkspaceChip {
        id: scratchpadChip
        visible: root.scratchpadVisible
        workspaceKey: root.scratchpadKey
        Layout.leftMargin: root.vertical ? 0 : Style.spaceReal(6)
        Layout.topMargin: root.vertical ? Style.spaceReal(4) : 0
      }
    }
  }

  // Keep KeyboardPanel's close/coordinator behavior without marking the
  // workspace widget itself as the bar's active popout (which draws an
  // unwanted underline beneath the workspace strip).
  QtObject {
    id: editorPanelOwner
    function close() { root.close() }
  }

  // IPC/keybinding launches can return focus to the invoking client just after
  // KeyboardPanel's initial prime. Re-prime once after that handoff, then let
  // the native component settle back to OnDemand focus as usual.
  Timer {
    id: editorFocusRetry
    interval: 160
    onTriggered: {
      if (!root.editorOpen) return
      editorPanel.focusPrimed = false
      editorPanel.beginFocusPrime()
      keyCatcher.forceActiveFocus()
    }
  }

  KeyboardPanel {
    id: editorPanel
    anchorItem: root.menuAnchor || root
    owner: editorPanelOwner; bar: root.bar; open: root.editorOpen; focusTarget: keyCatcher
    borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(1)))
    contentWidth: fittedContentWidth(Style.space(root.editorPage === "layout" ? 900 : 348))
    contentHeight: fittedContentHeight(
      root.editorPage === "layout" ? layoutEditor.implicitHeight : workspaceEditor.implicitHeight,
      Style.space(root.editorPage === "layout" ? 760 : 560)
    )
    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: (root.editorPage === "layout" && layoutEditor.dropdownOpen)
        || (root.editorPage === "workspace" && (workspaceEditor.editingText || root.editorPickerOpen))
      onMoveRequested: function(dx, dy) {
        if (root.editorPage !== "workspace") return
        if (workspaceEditor.dropdownOpen && dy !== 0) workspaceEditor.moveDropdownCursor(dy)
        else if (!workspaceEditor.dropdownOpen) workspaceEditor.movePanelCursor(dx, dy)
      }
      onActivateRequested: {
        if (root.editorPage !== "workspace") return
        if (workspaceEditor.dropdownOpen) workspaceEditor.activateDropdownCursor()
        else workspaceEditor.activatePanelCursor()
      }
      onCloseRequested: {
        if (root.editorPage === "workspace" && workspaceEditor.dropdownOpen)
          workspaceEditor.closeDropdown()
        else if (!root.closePicker()) root.close()
      }
    }
    Flickable {
      id: workspaceScroller
      anchors.fill: parent
      visible: root.editorPage === "workspace"
      clip: true
      contentWidth: width
      contentHeight: workspaceEditor.implicitHeight
      boundsBehavior: Flickable.StopAtBounds
      WorkspaceRow {
        id: workspaceEditor
        width: workspaceScroller.width
        host: root
        targetKey: root.editedTargetKey
        workspace: root.workspaceForTarget(root.editedTargetKey)
        previewColor: root.editorPreviewColor
        onPickerRequested: root.editorPickerOpen ? root.closePicker() : root.showPicker()
        onNavigationFocusRequested: Qt.callLater(function() { keyCatcher.forceActiveFocus() })
        onEnsureCursorVisible: function(item) {
          if (!item) return
          var point = item.mapToItem(workspaceEditor, 0, 0)
          var top = point.y
          var bottom = top + item.height
          if (top < workspaceScroller.contentY) workspaceScroller.contentY = Math.max(0, top - Style.space(8))
          else if (bottom > workspaceScroller.contentY + workspaceScroller.height)
            workspaceScroller.contentY = Math.min(Math.max(0, workspaceScroller.contentHeight - workspaceScroller.height), bottom - workspaceScroller.height + Style.space(8))
        }
      }
    }
    AppLayoutEditor {
      id: layoutEditor
      anchors.fill: parent
      visible: root.editorPage === "layout"
      host: root
      targetKey: root.editedTargetKey
    }
  }

  ColourPickerPopup {
      id: editorPickerPopup
      anchorItem: workspaceEditor.colorSwatch
      contentWidth: Style.space(244)
      contentHeight: editorPicker.implicitHeight
      surfaceColor: root.background
      outlineColor: Commons.Color.accent
      fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
      fontPixelSize: Style.font.caption
      ColourPicker {
      id: editorPicker
      anchors.fill: parent
      initialColor: root.editorPreviewColor || String(Commons.Color.accent)
      fontFamily: editorPickerPopup.fontFamily
      fontPixelSize: editorPickerPopup.fontPixelSize
      onPreviewChanged: function(hex) { root.editorPreviewColor = hex }
      onCommitted: function(hex) {
        root.setColor(root.editedTargetKey, hex)
        root.editorPreviewColor = root.colorFor(root.editedTargetKey)
      }
    }
  }
}
