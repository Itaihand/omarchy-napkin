import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import "Model.js" as Model

// Scratch notes that live in a bottom corner. Hovering the paper tab there
// opens one; an empty note tucks itself away again, one with text floats on
// every workspace and moves to whichever monitor you are on. A pinned one stays
// on the workspace it was pinned to.
//
// Napkins are drawn on layer surfaces, one per monitor, not in windows, so
// Hyprland never tiles them and they have no workspace. A surface covers its
// screen but takes input only on the napkins.
//
// Notes live in memory: after a restart only the pinned ones are back. Every
// note is also kept in the history file for seven days, so a crash loses
// nothing.
Item {
  id: root

  readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/agentitai-napkin"

  property string corner: "left"
  // The history, newest first.
  property var notes: []
  // The napkins that exist now, shown or tucked, oldest first.
  property var open: []
  readonly property var tucked: open.filter(n => !n.shown).pop() || null
  // monitor name -> the item napkins are drawn in
  property var stages: ({})
  property int front: 1

  // The napkin with the keyboard: the one under the mouse, or a new one. Null
  // otherwise, so a note that follows you never takes focus from your window.
  property var active: null
  // Hyprland doesn't focus a surface that is already on screen when it starts
  // accepting the keyboard on demand. Demanding it for a moment does, as the
  // shell's own KeyboardPanel does; then on demand gives the pointer back.
  property bool primed: false

  // What a new note starts with: the last color and size used.
  property string color: "white"
  property real userWidth: 0
  property real userHeight: 0

  // Paper, whatever the theme.
  readonly property color ink: "#2b2a27"
  readonly property var papers: [
    { name: "white", color: "#fbf9f4" },
    { name: "yellow", color: "#fdeea3" },
    { name: "pink", color: "#fcd0d9" },
    { name: "blue", color: "#cbe3f8" },
    { name: "green", color: "#d0ecca" }
  ]
  function paperOf(name) {
    var found = papers.filter(p => p.name === name)[0]
    return (found || papers[0]).color
  }

  // monitor name -> the workspace it is showing
  property var desks: {
    var now = {}
    Hyprland.monitors.values.forEach(m => { if (m.activeWorkspace) now[m.name] = m.activeWorkspace.id })
    return now
  }

  // ---- keyboard ----

  function take(note) {
    var ready = active && active.onScreen === note.onScreen && note.windowActive
    active = note
    if (!ready) {
      primed = false
      prime.restart()
    }
    note.focusText()
  }

  function release(note) {
    if (active === note) active = null
  }

  // Long enough for a few Wayland commits, too short to notice.
  Timer { id: prime; interval: 75; onTriggered: root.primed = true }

  // ---- napkins ----

  Component { id: napkin; Note {} }

  function newId() { return Date.now().toString(36) + Math.random().toString(36).slice(2, 6) }

  function screenFor(name) {
    var screens = Quickshell.screens
    for (var i = 0; i < screens.length; i++) if (screens[i].name === name) return name
    return screens.length ? screens[0].name : ""
  }

  function sizeOf(name) {
    var screens = Quickshell.screens
    for (var i = 0; i < screens.length; i++) if (screens[i].name === name) return Qt.size(screens[i].width, screens[i].height)
    return Qt.size(0, 0)
  }

  // ---- pinned napkins as windows ----

  // Runs one command after another; `then` gets its output.
  property var queue: []
  function ask(command, then) {
    // Far more than ever wait at once; past it the answer is "don't know".
    if (queue.length >= 64) return then("")
    queue.push({ command: command, then: then })
    if (!asker.running) next()
  }
  function next() {
    if (!queue.length) return
    // At most three seconds and a megabyte for an answer.
    asker.command = ["sh", "-c", "timeout 3 \"$@\" | head -c 1000000", "napkin"].concat(queue[0].command)
    asker.running = true
  }
  Process {
    id: asker
    stdout: StdioCollector { id: answer }
    onExited: {
      var job = root.queue.shift(), text = answer.text
      job.then(text)
      root.next()
    }
  }

  // The title is made up by this shell (Note.windowKey) and the rest are whole
  // numbers; nothing saved or typed goes into the Lua.
  function placeWindow(note, then) {
    var rule = "hl.window_rule({ name = \"" + note.title.replace(" ", "-") + "\", match = { title = \"^" + note.title + "$\" }"
      + ", workspace = \"" + Math.trunc(Number(note.workspace) || 0) + " silent\", no_initial_focus = true"
      + ", move = { " + Math.round(note.posX - note.margin) + ", " + Math.round(note.posY - note.margin) + " }"
      + ", size = { " + Math.round(note.cardWidth + note.margin * 2) + ", " + Math.round(note.cardHeight + note.margin * 2) + " } })"
    ask(["hyprctl", "eval", rule], () => then())
  }

  // Hyprland keeps a new window wholly on screen, but the margin around the
  // paper may reach past the edge; an explicit move is taken as given.
  function settleWindow(note, then) {
    ask(["hyprctl", "eval", "hl.dispatch(hl.dsp.window.move({ window = \"title:^" + note.title + "$\", x = "
      + Math.round(screenX(note.onScreen) + note.posX - note.margin) + ", y = " + Math.round(screenY(note.onScreen) + note.posY - note.margin) + " }))"], () => then())
  }
  function screenX(name) { return (Quickshell.screens.filter(s => s.name === name)[0] || { x: 0 }).x }
  function screenY(name) { return (Quickshell.screens.filter(s => s.name === name)[0] || { y: 0 }).y }

  // Finds where a pinned napkin's window is now.
  function locate(note, then) {
    ask(["hyprctl", "clients", "-j"], text => {
      try {
        var found = JSON.parse(text).filter(c => c.title === note.title)[0]
        var screens = Quickshell.screens
        for (var i = 0; found && i < screens.length; i++) {
          var x = found.at[0] - screens[i].x, y = found.at[1] - screens[i].y
          // Only when its workspace is on screen; a hidden one may be mid-slide.
          if (desks[screens[i].name] !== found.workspace.id) continue
          note.workspace = found.workspace.id
          note.screenName = screens[i].name
          note.moveTo(x + note.margin, y + note.margin)
        }
        if (found && found.workspace.id > 0) note.workspace = found.workspace.id
      } catch (e) { console.warn("napkin: could not read the window list:", e) }
      then()
    })
  }

  // A napkin changes hands between surface and window. A still picture stands
  // in for it on the surface meanwhile, so it never blinks.
  property var ghosts: []
  property int ghostCount: 0
  // linger: how long the picture stays once the napkin has moved on
  function leaveGhost(note, item, linger, then) {
    if (!note.present || !item.Window.window) return then()
    var ghost = { id: ++ghostCount, screen: note.onScreen, x: note.posX - note.margin, y: note.posY - note.margin, w: item.width, h: item.height }
    var ok = item.grabToImage(result => {
      ghost.picture = result
      ghosts = ghosts.concat([ghost])
      handover.createObject(root, { ghostId: ghost.id, linger: linger, then: then })
    })
    if (!ok) then()
  }
  Component {
    id: handover
    Item {
      id: hand
      property int ghostId
      property int linger
      property var then
      Timer { running: true; interval: 70; onTriggered: hand.then() }
      Timer {
        running: true
        interval: 70 + hand.linger
        onTriggered: {
          root.ghosts = root.ghosts.filter(g => g.id !== hand.ghostId)
          hand.destroy()
        }
      }
    }
  }

  function raise(note) {
    if (note.z < front) note.z = ++front
  }

  // entry: a note from the history, or null for a new one
  function add(entry, screen) {
    var pin = entry && entry.pin
    var note = napkin.createObject(root, {
      host: root, noteId: entry ? entry.id : newId(), color: entry ? entry.color || "white" : color,
      screenName: pin ? pin.screen : screen, workspace: pin ? pin.workspace : 0, userWidth: pin ? pin.w : userWidth, userHeight: pin ? pin.h : userHeight,
      offsetX: pin ? pin.x : 0, offsetY: pin ? pin.y : 0, pinned: !!pin, z: ++front
    })
    if (entry) note.load(entry.text)
    open = open.concat([note])
    return note
  }

  function close(note) {
    release(note)
    open = open.filter(n => n !== note)
    note.dropWindow()
    note.destroy()
  }

  function others(note) {
    return open.filter(n => n !== note && n.present && n.onScreen === note.onScreen)
      .map(n => ({ x: n.posX, y: n.posY, w: n.cardWidth, h: n.cardHeight }))
  }

  function placeBeside(note, other) {
    var spot = Model.place({ w: note.cardWidth, h: note.cardHeight },
      { x: other.posX, y: other.posY, w: other.cardWidth, h: other.cardHeight },
      others(note), note.desk.width, note.desk.height, Style.space(14), Style.space(30))
    note.moveTo(spot.x, spot.y)
  }

  // Loose notes step aside for a pinned one that comes into view under them,
  // and go back to their place when it is gone.
  function arrange() {
    var loose = open.filter(n => n.present && !n.pinned && !n.busy && !n.leaving)
    loose.forEach(n => n.stepBack())
    loose.forEach(n => {
      var under = open.filter(p => p.pinned && p.present && p.onScreen === n.onScreen
        && Math.abs(p.posX + p.cardWidth / 2 - n.posX - n.cardWidth / 2) < Math.min(p.cardWidth, n.cardWidth) / 2
        && Math.abs(p.posY + p.cardHeight / 2 - n.posY - n.cardHeight / 2) < Math.min(p.cardHeight, n.cardHeight) / 2)[0]
      if (!under) return
      var place = { x: n.offsetX, y: n.offsetY }
      placeBeside(n, under)
      n.aside = place
    })
  }

  function addBeside(other, entry) {
    var note = add(entry, other.onScreen)
    placeBeside(note, other)
    note.appear(true)
    take(note)
    return note
  }

  // From the corner: the note tucked last, or a new one.
  function pop(name) {
    var screen = name || (Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "")
    var note = tucked || add(null, screen)
    note.screenName = screen
    note.aside = null
    note.offsetX = 0
    note.offsetY = 0
    note.visited = true
    var there = open.filter(n => n !== note && n.present && n.onScreen === note.onScreen && n.atHome)[0]
    if (there) placeBeside(note, there)
    raise(note)
    note.appear(true)
    take(note)
  }

  function restore(entry, from) {
    var already = open.filter(n => n.noteId === entry.id)[0]
    from.showHistory = false
    if (already && already !== from) {
      raise(already)
      // Tucked away, or pinned to another workspace: bring it here.
      if (already.present) return take(already)
      already.release(() => {
        already.screenName = from.onScreen
        placeBeside(already, from)
        already.appear(true)
        take(already)
      })
    } else if (already || !from.blank) {
      if (!already) addBeside(from, entry)
      else from.focusText()
    } else {
      from.noteId = entry.id
      from.color = entry.color || "white"
      from.load(entry.text)
      from.focusText()
    }
  }

  function forget(id, from) {
    var note = open.filter(n => n.noteId === id)[0]
    if (note === from && note) {
      note.noteId = newId()
      note.load("")
    } else if (note) close(note)
    notes = Model.without(notes, id)
    write()
  }

  function follow() {
    var m = Hyprland.focusedMonitor
    if (!m) return
    open.forEach(n => n.follow(m.name))
    Qt.callLater(arrange)
  }

  // ---- history ----

  function remember(id, text, paper, pin) {
    var next = Model.upsert(Model.prune(notes, Date.now()), id, text, Date.now(), paper, pin)
    if (JSON.stringify(next) === JSON.stringify(notes)) return
    notes = next
    write()
  }

  function colored(name) { color = name; write() }
  function sized(w, h) { userWidth = w; userHeight = h; write() }

  // Saving starts only once the history has been read, or is known to be absent
  // or put aside. If its folder can't be trusted, notes live in memory only.
  property bool storing: false

  function write() {
    if (!storing) return
    notes = Model.fit(notes)
    store.setText(JSON.stringify({ corner: corner, color: color, width: userWidth, height: userHeight, notes: notes }) + "\n")
  }

  function expire() {
    var kept = Model.prune(notes, Date.now())
    if (kept.length === notes.length) return
    notes = kept
    write()
  }
  Timer { interval: 3600 * 1000; running: true; repeat: true; onTriggered: root.expire() }

  readonly property string historyTool: Qt.resolvedUrl("history.sh").toString().replace(/^file:\/\//, "")
  function historyCommand(action) {
    return ["timeout", "10", "sh", historyTool, action, stateDir, String(Model.FILE_LIMIT)]
  }

  // Reads the history once, within its limit. The text and the exit code can
  // arrive in either order, and both are needed to know the read was complete.
  Process {
    id: reader
    property int code: -1
    property bool finished: false
    running: true
    command: root.historyCommand("read")
    stdout: StdioCollector {
      id: history
      onStreamFinished: { reader.finished = true; reader.settle() }
    }
    onExited: code => { reader.code = code; reader.settle() }
    function settle() {
      if (!finished || code < 0) return
      if (code === 3) console.warn("napkin: the history file was too big and has been put aside in " + root.stateDir)
      if (code === 0 && !Model.readable(history.text)) keeper.running = true
      else if (code === 0 || code === 3) root.begin(code === 0 ? history.text : "")
      else console.warn("napkin: " + root.stateDir + " is not a private folder of yours; notes will not be saved")
    }
  }

  // A damaged history is kept, not written over.
  Process {
    id: keeper
    command: root.historyCommand("aside")
    onExited: code => {
      console.warn("napkin: the history file could not be read" + (code === 0 ? " and has been put aside in " + root.stateDir : "; notes will not be saved"))
      if (code === 0) root.begin("")
    }
  }

  function begin(text) {
    var state = Model.parse(text, Date.now())
    corner = state.corner
    color = state.color
    userWidth = state.width
    userHeight = state.height
    // Keep anything typed before the history arrived.
    var early = notes.length > 0
    notes = notes.concat(state.notes)
    storing = true
    if (early) write()
    state.notes.filter(n => n.pin).slice(0, Model.PIN_LIMIT).reverse().forEach(n => {
      var note = add(n, "")
      note.appear(false)
      note.float()
    })
  }

  // Only ever written to; history.sh does the reading.
  FileView {
    id: store
    path: root.storing ? root.stateDir + "/history.json" : ""
    preload: false
    atomicWrites: true
    printErrors: false
    onSaveFailed: error => console.warn("napkin: could not save history:", error)
  }

  // ---- clipboard ----

  function copy(text, note) {
    copier.running = false
    copier.text = text
    copier.note = note
    copier.running = true
  }

  Process {
    id: copier
    property string text: ""
    property var note: null
    command: ["wl-copy", "--type", "text/plain;charset=utf-8"]
    stdinEnabled: true
    onStarted: {
      write(text)
      stdinEnabled = false
    }
    onExited: function(code) {
      stdinEnabled = true
      if (code === 0 && note) note.markCopied()
      text = ""
      note = null
    }
  }

  // ---- compositor ----

  // Hyprland slides new surfaces in from the screen edge, which for a surface
  // the size of the screen means from the top. The note does its own motion.
  // This is a runtime rule only; a config reload drops it, so it is reapplied.
  function stillSurface() {
    Quickshell.execDetached(["hyprctl", "eval",
      'hl.layer_rule({ match = { namespace = "^agentitai-napkin(-tab)?$" }, no_anim = true, animation = "none" })'])
    // Pinned napkins are windows that should look like nothing but paper.
    var bare = 'match = { title = "^Napkin [a-z0-9]+$" }'
    Quickshell.execDetached(["hyprctl", "eval",
      'hl.window_rule({ name = "napkin-windows", ' + bare + ', float = true, border_size = 0, rounding = 0, no_shadow = true, no_blur = true, no_dim = true, no_anim = true, opacity = "1 override 1 override" })'])
    // Omarchy's optional title bars; without that plugin this does nothing.
    Quickshell.execDetached(["hyprctl", "eval", 'pcall(hl.window_rule, { name = "napkin-bars", ' + bare + ', ["hyprbars:no_bar"] = true })'])
  }
  Component.onCompleted: stillSurface()

  Connections {
    target: Hyprland
    function onFocusedMonitorChanged() { root.follow() }
    function onRawEvent(event) { if (event.name === "configreloaded") root.stillSurface() }
  }

  IpcHandler {
    target: "agentitai.napkin"
    function toggle(): void {
      var loose = root.open.filter(n => n.shown && !n.pinned)
      if (loose.length) loose.forEach(n => n.tuck())
      else root.pop("")
    }
    function corner(side: string): string {
      if (side !== "left" && side !== "right") return "left or right"
      root.corner = side
      root.write()
      return side
    }
    // No note text here: anything on the session can call this.
    function status(): string {
      return JSON.stringify({ corner: root.corner, color: root.color, history: root.notes.length, desks: root.desks, notes: root.open.map(n => n.status()) })
    }
  }

  // The paper tab in the corner of every monitor.
  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: tab
      required property var modelData
      readonly property var monitor: Hyprland.monitorFor(modelData)
      readonly property bool fullscreen: !!(monitor && monitor.activeWorkspace && monitor.activeWorkspace.hasFullscreen)
      readonly property bool left: root.corner === "left"

      screen: modelData
      visible: !fullscreen && !root.open.some(n => n.present && !n.pinned && n.atHome && n.onScreen === modelData.name)
      anchors { bottom: true; left: tab.left; right: !tab.left }
      implicitWidth: Style.space(44)
      implicitHeight: Style.space(34)
      color: "transparent"
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.namespace: "agentitai-napkin-tab"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      onVisibleChanged: if (visible) { peek.rise = Style.space(20); peek.rise = 0 }

      Paper {
        id: peek
        property real rise: 0
        width: Style.space(40)
        height: Style.space(32)
        x: tab.left ? -Style.space(10) : tab.width - width + Style.space(10)
        y: tab.height - Style.space(corner.containsMouse ? 24 : 18) + rise
        rotation: tab.left ? 9 : -9
        embossed: 0
        seed: 3
        unit: Style.space(1)
        paper: root.paperOf(root.tucked ? root.tucked.color : root.color)
        opacity: !root.tucked && !corner.containsMouse ? 0.7 : 1
        Behavior on y { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }

        // A little writing when a note is tucked away.
        Column {
          visible: !!root.tucked
          x: Style.space(tab.left ? 14 : 8)
          y: Style.space(7)
          spacing: Style.space(3)
          Rectangle { width: Style.space(17); height: Math.max(1, Style.space(1.5)); color: Util.alpha(root.ink, 0.5) }
          Rectangle { width: Style.space(11); height: Math.max(1, Style.space(1.5)); color: Util.alpha(root.ink, 0.5) }
        }
      }

      MouseArea {
        id: corner
        anchors.fill: parent
        hoverEnabled: true
        onEntered: dwell.restart()
        onExited: dwell.stop()
        onClicked: { dwell.stop(); root.pop(tab.modelData.name) }
      }
      // Long enough that sweeping past the corner does nothing.
      Timer { id: dwell; interval: 120; onTriggered: root.pop(tab.modelData.name) }
    }
  }

  // One surface per monitor, there only while it has napkins to show.
  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: panel
      required property var modelData
      readonly property var here: root.open.filter(n => n.present && !n.floating && n.onScreen === modelData.name)
      readonly property bool engaged: !!root.active && here.indexOf(root.active) >= 0

      screen: modelData
      readonly property var standins: root.ghosts.filter(g => g.screen === modelData.name)
      visible: here.length > 0 || standins.length > 0
      anchors { top: true; bottom: true; left: true; right: true }
      color: "transparent"
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.namespace: "agentitai-napkin"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: !engaged ? WlrKeyboardFocus.None
        : root.primed ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive
      onBackingWindowVisibleChanged: if (backingWindowVisible && engaged) root.take(root.active)

      // Input lands only on the napkins.
      mask: Region { regions: masks.instances }
      Variants {
        id: masks
        // By rectangle, not by napkin: a mask doesn't notice when one of its
        // parts changes, only when it gets a new one.
        model: panel.here.map(n => n.reach)
        Region {
          required property var modelData
          x: Math.round(modelData.x)
          y: Math.round(modelData.y)
          width: Math.round(modelData.width)
          height: Math.round(modelData.height)
        }
      }

      Item {
        id: stage
        anchors.fill: parent
        Repeater {
          model: panel.standins
          Image {
            required property var modelData
            x: modelData.x
            y: modelData.y
            width: modelData.w
            height: modelData.h
            source: modelData.picture.url
          }
        }
      }

      function put(item) {
        var next = Object.assign({}, root.stages)
        if (item) next[modelData.name] = item
        else delete next[modelData.name]
        root.stages = next
      }
      Component.onCompleted: put(stage)
      Component.onDestruction: put(null)
    }
  }
}
