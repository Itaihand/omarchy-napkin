import QtQuick
import QtQuick.Effects
import Quickshell
import qs.Commons
import qs.Commons as Commons
import "Markdown.js" as Markdown
import "Model.js" as Model

// One napkin. It fills its monitor's surface, so its place is a plain x and y,
// but only takes the mouse on the paper itself. The service (host) owns the
// list of napkins, the history and the keyboard.
Item {
  id: root

  required property var host
  property string noteId: ""
  property string color: "white"
  property string screenName: ""
  property bool shown: false
  // Stuck to its workspace: it shows only there, doesn't follow you, can't be dragged, stays when
  // empty, and comes back after a restart.
  property bool pinned: false
  // The workspace it is pinned to; 0 when that isn't known.
  property int workspace: 0
  property bool showHistory: false
  property bool choosing: false
  property bool resizing: false
  // Whether the mouse has been here yet. A new note may open away from it.
  property bool visited: false
  property real jolt: 0
  // Where it was before it stepped aside for a pinned note.
  property var aside: null

  // Distance from the home corner; reset when the note comes out of it.
  property real offsetX: 0
  property real offsetY: 0
  // The size it was dragged to; 0 until then, when it grows with the text.
  property real userWidth: 0
  property real userHeight: 0

  // A workspace can move to another monitor, and takes its notes along.
  readonly property string pinnedOn: pinned && workspace ? Object.keys(host.desks).filter(n => host.desks[n] === workspace)[0] || "" : ""
  readonly property string onScreen: host.screenFor(pinnedOn || screenName)
  // Shown, and on a workspace that is on screen now.
  readonly property bool present: shown && (!pinned || !workspace || pinnedOn !== "")
  readonly property color paper: host.paperOf(color)
  readonly property bool blank: edit.blank
  readonly property bool busy: drag.active || resizing
  readonly property bool lifted: drag.active && !pinned
  readonly property bool engaged: host.active === root
  readonly property bool leaving: leave.running
  readonly property bool atHome: Math.abs(offsetX) < 1 && Math.abs(offsetY) < 1
  readonly property bool windowActive: Window.active
  readonly property real cardWidth: card.width
  readonly property real cardHeight: card.height
  readonly property real homeX: host.corner === "left" ? card.gap : desk.width - card.width - card.gap
  readonly property real homeY: desk.height - card.height - card.gap
  readonly property real posX: Math.max(0, Math.min(desk.width - card.width, homeX + offsetX))
  readonly property real posY: Math.max(0, Math.min(desk.height - card.height, homeY + offsetY))
  // Where it takes the mouse on its monitor's surface. Spelled out in numbers,
  // since a mask that names an item misses it when the item's parent moves.
  readonly property rect reach: Qt.rect(frame.x + zone.x, frame.y + zone.y, zone.width, zone.height)
  // Every napkin is creased a little differently.
  readonly property real seed: {
    var n = 0
    for (var i = 0; i < noteId.length; i++) n = (n * 31 + noteId.charCodeAt(i)) % 97
    return n % 8
  }

  // Pinned to a workspace it is a window of its own, so that Hyprland carries
  // it along when workspaces slide. Loose it is drawn on its monitor's surface.
  property bool floating: false
  readonly property real margin: Style.space(24)
  // How the window rules find this window. Made up afresh every time, so nothing
  // read from the history file ever becomes part of a compositor command.
  readonly property string windowKey: host.newId()
  readonly property string title: "Napkin " + windowKey
  readonly property size desk: host.sizeOf(onScreen)
  // Its size before pinning fixed it.
  property var looseSize: null

  parent: floating && pane.item ? pane.item.stage : host.stages[onScreen] || host
  width: parent ? parent.width : 0
  height: parent ? parent.height : 0
  visible: floating ? shown : present
  onPresentChanged: {
    if (!present) { host.release(root); choosing = false }
    else if (pinned && !floating && !enter.running) { card.fold(false); enter.restart() }
    if (pinned) Qt.callLater(host.arrange)
  }

  function moveTo(x, y) {
    offsetX = x - homeX
    offsetY = y - homeY
  }

  function stepBack() {
    if (!aside) return
    offsetX = aside.x
    offsetY = aside.y
    aside = null
  }

  function load(text) {
    edit.load(text)
    saveTimer.stop()
  }

  function focusText() {
    if (showHistory) list.forceActiveFocus()
    else edit.focusText()
  }

  // folded: opens out of the corner; otherwise it only fades in.
  function appear(folded) {
    leave.stop()
    leave.crumple = false
    card.fold(folded)
    shown = true
    enter.restart()
  }

  function tuck() {
    if (!shown || leaving) return
    release(() => depart(false))
  }

  // Crumple it. The text stays in the history.
  function toss() {
    if (!shown || leaving) return
    release(() => depart(true))
  }

  function depart(crumpled) {
    save()
    host.release(root)
    enter.stop()
    choosing = false
    leave.crumple = crumpled
    leave.restart()
  }

  // Esc puts a loose note away; a pinned one only lets go of the keyboard.
  function dismiss() {
    if (choosing) choosing = false
    else if (pinned) host.release(root)
    else tuck()
  }

  function follow(name) {
    if (!shown || pinned || name === onScreen || busy || leaving) return
    host.release(root)
    screenName = name
    card.fold(false)
    enter.restart()
  }

  // After a drag or resize ends: the mouse may be off the note by then.
  function settle() {
    if (busy) return
    save()
    host.follow()
    if (!hover.hovered) { host.release(root); awayTimer.restart() }
  }

  function togglePin() {
    if (!pinned) {
      screenName = onScreen
      workspace = host.desks[onScreen] || 0
    } else screenName = onScreen
    pinned = !pinned
    aside = null
    if (pinned) {
      if (!Style.reduceMotion) knock.restart()
      looseSize = { w: userWidth, h: userHeight }
      userWidth = card.width
      userHeight = card.height
      save()
      // Once the pin is in.
      if (workspace) floatTimer.restart()
    } else {
      pinned = true
      release(() => host.follow())
    }
  }

  // Becomes a window. Hyprland is told where it goes before it appears.
  function float() {
    if (!pinned || floating || !shown) return
    host.placeWindow(root, () => {
      if (!root.pinned || root.floating) return
      host.leaveGhost(root, frame, 250, () => {
        pane.active = true
        root.floating = true
        pane.item.visible = true
      })
    })
  }

  // Pulls the pin out, turns back into a loose note where it stands, then goes
  // on with whatever is next.
  function release(next) {
    floatTimer.stop()
    var loosen = () => {
      root.floating = false
      pane.active = false
      root.pinned = false
      if (root.looseSize) { root.userWidth = root.looseSize.w; root.userHeight = root.looseSize.h }
      root.looseSize = null
      root.save()
      next()
    }
    if (!floating) loosen()
    else host.locate(root, () => host.leaveGhost(root, frame, 30, loosen))
  }

  function dropWindow() { floatTimer.stop(); floating = false; pane.active = false }

  // Hyprland closed the window, by its own shortcut.
  function closed() {
    floating = false
    pane.active = false
    pinned = false
    shown = false
    save()
    host.release(root)
    if (blank) host.close(root)
  }

  function recolor(name) {
    color = name
    choosing = false
    host.colored(name)
    save()
  }

  function save() {
    saveTimer.stop()
    host.remember(noteId, blank ? "" : edit.markdown(), color,
      pinned ? { screen: onScreen, workspace: workspace, x: Math.round(offsetX), y: Math.round(offsetY), w: userWidth, h: userHeight } : null)
  }

  function markCopied() { copied.restart() }

  function status() {
    return { shown: shown, present: present, floating: floating, pinned: pinned, workspace: workspace, choosing: choosing, color: color, screen: onScreen, engaged: engaged, hovered: hover.hovered,
      focused: edit.focused, formats: Object.keys(edit.formats).filter(k => edit.formats[k]).join(","), length: edit.length,
      x: Math.round(posX), y: Math.round(posY), w: Math.round(card.width), h: Math.round(card.height) }
  }

  // Letting go of the keyboard means keys stop landing here at once, whenever
  // the compositor gets round to moving the focus.
  onEngagedChanged: if (!engaged) nowhere.forceActiveFocus()
  Item { id: nowhere }

  // The keyboard went elsewhere while the mouse was somewhere else.
  onWindowActiveChanged: {
    if (windowActive) return
    if (engaged && !hover.hovered && !busy) { host.release(root); awayTimer.restart() }
    // It may have been moved with Hyprland's own shortcuts.
    if (floating) host.locate(root, save)
  }

  // The paper gives a little when the pin goes in.
  SequentialAnimation {
    id: knock
    PauseAnimation { duration: 110 }
    PropertyAction { target: root; property: "jolt"; value: -Style.space(9) }
    PauseAnimation { duration: 70 }
    PropertyAction { target: root; property: "jolt"; value: 0 }
  }

  Timer { id: floatTimer; interval: 340; onTriggered: root.float() }

  Timer { id: mapped; interval: 30; onTriggered: if (root.floating) root.host.settleWindow(root, () => { if (pane.item) pane.item.placed = true }) }

  LazyLoader {
    id: pane
    FloatingWindow {
      readonly property alias stage: stage
      // Unseen until it is where it belongs.
      property bool placed: false
      title: root.title
      visible: false
      color: "transparent"
      implicitWidth: frame.width
      implicitHeight: frame.height
      onBackingWindowVisibleChanged: if (backingWindowVisible) mapped.restart()
      mask: Region { item: zone }
      onClosed: if (root.floating) root.closed()
      Item { id: stage; anchors.fill: parent; opacity: placed ? 1 : 0 }
    }
  }

  // The colors, when the napkin is a window and can't draw outside itself.
  PopupWindow {
    id: bubbleWindow
    visible: root.floating && papers.visible
    color: "transparent"
    anchor.window: root.floating ? pane.item : null
    anchor.rect.x: root.margin + papers.place - Style.space(20)
    anchor.rect.y: root.margin - papers.height - Style.space(27)
    anchor.rect.width: 1
    anchor.rect.height: 1
    anchor.edges: Edges.Top | Edges.Left
    anchor.gravity: Edges.Bottom | Edges.Right
    implicitWidth: papers.width + Style.space(40)
    implicitHeight: papers.height + Style.space(27)
    mask: Region { item: papers }
    Item {
      id: bubbleStage
      anchors.fill: parent
      HoverHandler {
        id: bubbleHover
        onHoveredChanged: hovered ? awayTimer.stop() : awayTimer.restart()
      }
    }
  }

  Timer { id: saveTimer; interval: 400; onTriggered: root.save() }
  Timer { id: copied; interval: 1200 }

  // An empty note goes away once you have left it.
  Timer {
    id: awayTimer
    interval: root.visited ? 500 : 1500
    onTriggered: {
      if (hover.hovered || bubbleHover.hovered || root.busy) return
      root.choosing = false
      if (root.pinned) return
      if (root.blank && !root.showHistory && !root.engaged) root.tuck()
    }
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // The napkin with the room its shadow and pin need. Pinned, this is exactly
  // the window.
  Item {
    id: frame
    x: root.floating ? 0 : root.posX - root.margin
    y: root.floating ? 0 : root.posY - root.margin
    width: card.width + root.margin * 2
    height: card.height + root.margin * 2

    // The paper, and at home the gap to the screen edges too, so the mouse that
    // opened it from the corner is already on it. A pin sticks out at the top.
    Item {
      id: zone
      readonly property real pad: root.atHome && !root.pinned ? card.gap : 0
      readonly property real padTop: Math.max(pad, Style.space(13), papers.visible && papers.above && !root.floating ? papers.height + Style.space(12) : 0)
      x: root.margin - pad
      y: root.margin - padTop
      width: card.width + pad * 2
      height: card.height + pad + padTop

      HoverHandler {
        id: hover
        // Only the napkin on top is hovered where two overlap.
        blocking: true
        onHoveredChanged: {
          if (hovered) {
            root.visited = true
            awayTimer.stop()
            if (!root.leaving) root.host.take(root)
          } else if (!root.busy) {
            if (root.engaged) root.host.release(root)
            awayTimer.restart()
          }
        }
      }

      Item {
        id: card
        readonly property real gap: Style.space(14)
        readonly property real margin: Style.space(22)
        readonly property real headerHeight: Style.space(42)
        readonly property real minWidth: Style.space(230)
        readonly property real minHeight: Style.space(130)
        readonly property real grown: Math.min(root.desk.height * 0.6,
          Math.max(Style.space(220), headerHeight + edit.textHeight + margin))

        // Where an entrance starts: folded in four at home, or just faded when
        // the note follows you to another monitor.
        function fold(folded) {
          opacity = 0
          foldX = foldY = folded && !Style.reduceMotion ? 0 : 1
          crumple = 0
          fall = 0
        }

        property real foldX: 1
        property real foldY: 1
        property real crumple: 0
        property real fall: 0
        // How far the paper trails the hand. The spring lets it swing past and
        // settle when the hand stops.
        readonly property bool swinging: drag.active && !Style.reduceMotion
        property real swayX: !swinging ? 0 : root.pinned ? -limit(drag.pullX * 0.35) : limit(drag.centroid.velocity.x * 0.035)
        property real swayY: !swinging ? root.jolt : root.pinned ? -limit(drag.pullY * 0.35) : limit(drag.centroid.velocity.y * 0.035)
        // A window clips what leaves it, so a pinned note swings less far.
        function limit(v) { var most = Style.space(root.pinned ? 20 : 46); return most * Math.tanh(v / most) }
        Behavior on swayX { SpringAnimation { spring: 3.2; damping: 0.2; epsilon: 0.05 } }
        Behavior on swayY { SpringAnimation { spring: 3.2; damping: 0.2; epsilon: 0.05 } }
        // Only then is the note drawn through the motion shader; at rest its
        // text is drawn directly, sharp and at no cost.
        readonly property bool moving: foldX < 1 || foldY < 1 || crumple > 0 || Math.abs(swayX) > 0.1 || Math.abs(swayY) > 0.1

        width: Math.min(root.userWidth || Style.space(350), root.desk.width - gap * 2)
        height: Math.min(root.userHeight || grown, root.desk.height - gap * 2)
        x: zone.pad
        y: zone.padTop

        ParallelAnimation {
          id: enter
          NumberAnimation { target: card; property: "opacity"; to: 1; duration: Style.duration(70) }
          NumberAnimation { target: card; property: "foldX"; to: 1; duration: Style.duration(210); easing.type: Easing.OutCubic }
          SequentialAnimation {
            PauseAnimation { duration: Style.duration(110) }
            NumberAnimation { target: card; property: "foldY"; to: 1; duration: Style.duration(260); easing.type: Easing.OutCubic }
          }
        }

        // Folds back up into the corner, or crumples and drops.
        SequentialAnimation {
          id: leave
          property bool crumple: false
          ParallelAnimation {
            NumberAnimation { target: card; property: "crumple"; to: leave.crumple ? 1 : 0; duration: Style.duration(leave.crumple ? 300 : 0); easing.type: Easing.OutCubic }
            NumberAnimation { target: card; property: "foldY"; to: leave.crumple ? 1 : 0; duration: Style.duration(leave.crumple ? 0 : 130); easing.type: Easing.OutQuad }
            SequentialAnimation {
              PauseAnimation { duration: Style.duration(leave.crumple ? 0 : 70) }
              NumberAnimation { target: card; property: "foldX"; to: leave.crumple ? 1 : 0; duration: Style.duration(leave.crumple ? 0 : 110); easing.type: Easing.OutQuad }
            }
          }
          ParallelAnimation {
            NumberAnimation { target: card; property: "fall"; to: leave.crumple ? 1 : 0; duration: Style.duration(leave.crumple ? 230 : 0); easing.type: Easing.InQuad }
            NumberAnimation { target: card; property: "opacity"; to: 0; duration: Style.duration(leave.crumple ? 230 : 70); easing.type: Easing.InQuad }
          }
          onFinished: {
            var done = crumple || root.blank
            crumple = false
            root.shown = false
            root.showHistory = false
            card.fold(false)
            if (done) root.host.close(root)
          }
        }

        transform: [
          Rotation { origin.x: card.width / 2; origin.y: card.height / 2; angle: card.fall * 70 },
          Translate { y: card.fall * Style.space(150) }
        ]

        RectangularShadow {
          readonly property real wide: card.crumple > 0 ? 1 - 0.6 * card.crumple : 0.5 + 0.5 * Math.max(0, -Math.cos(card.foldX * Math.PI))
          readonly property real tall: card.crumple > 0 ? 1 - 0.5 * card.crumple : 0.5 + 0.5 * Math.max(0, -Math.cos(card.foldY * Math.PI))
          width: card.width * wide
          height: card.height * tall
          x: card.crumple > 0 ? (card.width - width) / 2 : root.host.corner === "left" ? 0 : card.width - width
          y: card.crumple > 0 ? (card.height - height) / 2 : card.height - height
          offset.y: Style.space(root.lifted ? 16 : 6)
          blur: Style.space(root.lifted ? 42 : 22)
          radius: card.crumple > 0 ? Math.min(width, height) / 2 * card.crumple : Style.space(3)
          color: Util.alpha("#000000", 0.38)
          Behavior on blur { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
          Behavior on offset.y { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
        }

        ShaderEffect {
          id: motion
          visible: card.moving
          x: -pad
          y: -pad
          width: card.width + pad * 2
          height: card.height + pad * 2
          fragmentShader: Qt.resolvedUrl("shaders/motion.frag.qsb")
          readonly property real pad: Style.space(90)
          readonly property size size: Qt.size(width, height)
          readonly property size card: Qt.size(face.width, face.height)
          readonly property real mirror: root.host.corner === "right" ? 1 : 0
          readonly property real foldX: face.parent.foldX
          readonly property real foldY: face.parent.foldY
          readonly property real crumple: face.parent.crumple
          readonly property point sway: Qt.point(face.parent.swayX, face.parent.swayY)
          readonly property point grab: root.pinned ? Qt.point(pin.tipX, pin.tipY) : Qt.point(drag.centroid.pressPosition.x, drag.centroid.pressPosition.y)
          readonly property color paper: root.paper
          readonly property var source: ShaderEffectSource { sourceItem: face; hideSource: motion.visible; live: motion.visible }
        }

        Item {
        id: face
        anchors.fill: parent

        Paper {
          anchors.fill: parent
          paper: root.paper
          unit: Style.space(1)
          seed: root.seed
        }

        Item {
          id: header
          readonly property string hint: {
            var all = buttons.children
            for (var i = 0; i < all.length; i++) if (all[i].hovered) return all[i].hint
            return pinArea.containsMouse ? strings.t(root.pinned ? "unpin" : "pin") : ""
          }
          width: parent.width
          height: card.headerHeight
          LayoutMirroring.enabled: Commons.I18n.rightToLeft
          LayoutMirroring.childrenInherit: true

          HoverHandler { cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor }
          DragHandler {
            id: drag
            target: null
            property real startX: 0
            property real startY: 0
            readonly property real pullX: centroid.scenePosition.x - centroid.scenePressPosition.x
            readonly property real pullY: centroid.scenePosition.y - centroid.scenePressPosition.y
            onActiveChanged: {
              if (active) {
                  root.aside = null
                startX = root.posX - root.homeX
                startY = root.posY - root.homeY
              } else {
                // Keep the clamped place, not where the mouse overshot to.
                root.moveTo(root.posX, root.posY)
                Qt.callLater(root.settle)
              }
            }
            // Scene coordinates: the surface stays still while the card moves.
            onCentroidChanged: {
              if (!active || root.pinned) return
              root.offsetX = startX + pullX
              root.offsetY = startY + pullY
            }
          }

          // The controls stay out of the way until you are on the note.
          Item {
            anchors.fill: parent
            anchors.leftMargin: card.margin
            anchors.rightMargin: Style.space(14)
            anchors.topMargin: Style.space(8)
            opacity: root.engaged || hover.hovered ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }

            FormatBar {
              id: format
              visible: edit.selecting && !root.showHistory
              editor: edit
              ink: root.host.ink
              words: key => strings.t(key)
              anchors { left: parent.left; verticalCenter: parent.verticalCenter }
              anchors.leftMargin: linking ? 0 : -Style.space(5)
              width: linking ? parent.width : implicitWidth
            }

            Text {
              visible: !format.visible
              anchors { left: parent.left; right: buttons.left; verticalCenter: parent.verticalCenter }
              textFormat: Text.PlainText
              text: copied.running ? strings.t("copied") : header.hint || (edit.hoveredLink ? strings.t("open") : "")
              elide: Text.ElideRight
              color: Util.alpha(root.host.ink, 0.55)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }

            Row {
              id: buttons
              // Formatting takes over the strip when both don't fit.
              visible: !format.visible || (!format.linking && format.width + width < parent.width)
              anchors { right: parent.right; verticalCenter: parent.verticalCenter }
              PaperButton {
                ink: root.host.ink
                glyph: root.showHistory ? "\u{F0CB6}" : "\u{F02DA}"
                hint: strings.t(root.showHistory ? "back" : "history")
                onClicked: {
                  root.save()
                  root.host.expire()
                  root.showHistory = !root.showHistory
                  if (root.showHistory) list.forceActiveFocus()
                  else edit.focusText()
                }
              }
              PaperButton { ink: root.host.ink; glyph: copied.running ? "\u{F012C}" : "\u{F018F}"; hint: strings.t("copy"); onClicked: root.host.copy(edit.selecting ? edit.selectedMarkdown() : edit.markdown(), root) }
              PaperButton { ink: root.host.ink; glyph: "\u{F0415}"; hint: strings.t("new"); onClicked: root.host.addBeside(root, null) }
              PaperButton { ink: root.host.ink; glyph: "\u{F0A7A}"; hint: strings.t("toss"); onClicked: root.toss() }
              PaperButton {
                ink: root.host.ink
                id: colorButton
                hint: strings.t("color")
                active: root.choosing
                onClicked: root.choosing = !root.choosing
                Rectangle {
                  anchors.centerIn: parent
                  width: Style.space(12)
                  height: width
                  radius: width / 2
                  color: Qt.darker(root.paper, 1.06)
                  border.width: Math.max(1, Style.space(1.5))
                  border.color: Util.alpha(root.host.ink, 0.55)
                }
              }
              PaperButton { ink: root.host.ink; glyph: "\u{F0140}"; hint: strings.t("tuck"); onClicked: root.tuck() }
            }
          }
        }

        Editor {
          id: edit
          anchors { fill: parent; topMargin: card.headerHeight; leftMargin: card.margin; rightMargin: card.margin; bottomMargin: card.margin }
          visible: !root.showHistory
          ink: root.host.ink
          placeholder: strings.t("placeholder")
          onEdited: { saveTimer.restart(); root.choosing = false; root.host.raise(root) }
          onEscaped: root.dismiss()
          onLinkRequested: format.askLink()
        }

        ListView {
          id: list
          Keys.onEscapePressed: root.dismiss()
          LayoutMirroring.enabled: Commons.I18n.rightToLeft
          LayoutMirroring.childrenInherit: true
          anchors.fill: edit
          visible: root.showHistory
          clip: true
          model: root.showHistory ? root.host.notes : []
          spacing: Style.space(2)
          boundsBehavior: Flickable.StopAtBounds

          Text {
            visible: root.host.notes.length === 0
            textFormat: Text.PlainText
            text: strings.t("empty")
            color: Util.alpha(root.host.ink, 0.45)
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          delegate: Item {
            id: row
            required property var modelData
            width: ListView.view.width
            height: Style.space(32)

            Rectangle {
              anchors.fill: parent
              radius: Style.space(4)
              color: Util.alpha(root.host.ink, rowArea.containsMouse ? 0.07 : 0)
            }
            MouseArea {
              id: rowArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.host.restore(row.modelData, root)
            }
            Rectangle {
              id: dot
              anchors { left: parent.left; leftMargin: Style.space(6); verticalCenter: parent.verticalCenter }
              width: Style.space(9)
              height: width
              radius: width / 2
              color: root.host.paperOf(row.modelData.color)
              border.width: 1
              border.color: Util.alpha(root.host.ink, 0.3)
            }
            Text {
              id: age
              anchors { left: dot.right; leftMargin: Style.space(8); verticalCenter: parent.verticalCenter }
              width: Style.space(38)
              textFormat: Text.PlainText
              text: {
                var age = Model.ago(row.modelData.at, Date.now())
                var words = strings.t("ago." + age.unit)
                return age.count ? words.arg(Commons.I18n.formatNumber(age.count)) : words
              }
              color: Util.alpha(root.host.ink, 0.45)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
            Text {
              anchors { left: age.right; right: remove.left; verticalCenter: parent.verticalCenter }
              textFormat: Text.PlainText
              text: Markdown.plain(Markdown.parse(row.modelData.text)).trim().replace(/\s+/g, " ")
              elide: Text.ElideRight
              maximumLineCount: 1
              color: root.host.ink
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }
            PaperButton {
              id: remove
              anchors { right: parent.right; verticalCenter: parent.verticalCenter }
              ink: root.host.ink; glyph: "\u{F0156}"; hint: strings.t("delete")
              onClicked: root.host.forget(row.modelData.id, root)
            }
          }
        }

        }

        // Resize from any edge or corner. Double-click one to go back to
        // growing with the text.
        Repeater {
          model: root.pinned ? [] : [[-1, 0], [1, 0], [0, -1], [0, 1], [-1, -1], [1, -1], [-1, 1], [1, 1]]

          MouseArea {
            id: edge
            required property var modelData
            readonly property int ex: modelData[0]
            readonly property int ey: modelData[1]
            readonly property real grab: Style.space(ex && ey ? 14 : 6)
            property var from: null
            property point origin

            x: ex < 0 ? 0 : ex > 0 ? card.width - width : 0
            y: ey < 0 ? 0 : ey > 0 ? card.height - height : 0
            width: ex ? grab : card.width
            height: ey ? grab : card.height
            preventStealing: true
            cursorShape: !ey ? Qt.SizeHorCursor : !ex ? Qt.SizeVerCursor
              : ex === ey ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor

            onPressed: mouse => {
              origin = mapToItem(root, mouse.x, mouse.y)
              from = { x: root.posX, y: root.posY, w: card.width, h: card.height }
              root.aside = null
              root.resizing = true
            }
            onPositionChanged: mouse => {
              if (!from) return
              var p = mapToItem(root, mouse.x, mouse.y)
              if (p.x === origin.x && p.y === origin.y) return
              var to = Model.resize(from, ex, ey, p.x - origin.x, p.y - origin.y,
                card.minWidth, card.minHeight, root.desk.width, root.desk.height)
              if (ex) root.userWidth = to.w
              if (ey) root.userHeight = to.h
              root.moveTo(to.x, to.y + (ey ? 0 : from.h - card.height))
            }
            onDoubleClicked: { root.userWidth = 0; root.userHeight = 0 }
            onReleased: done()
            onCanceled: done()
            function done() {
              from = null
              root.resizing = false
              root.host.sized(root.userWidth, root.userHeight)
              root.settle()
            }
          }
        }

        // Any press on the note brings it to the front, and goes on to
        // whatever it landed on.
        Item {
          anchors.fill: parent
          PointHandler {
            onActiveChanged: {
              if (!active) return
              root.host.raise(root)
              if (!root.engaged && !root.leaving) root.host.take(root)
            }
          }
        }

        // The five papers, in a bubble over the color button; under it when the
        // note is at the top of the screen.
        Item {
          id: papers
        parent: root.floating ? bubbleStage : card
        readonly property real place: Math.max(0, Math.min(card.width - width, target - width / 2))
          readonly property bool above: root.floating || root.posY >= height + Style.space(12)
          readonly property real target: {
            // Read so that this follows a resize or a change of direction.
            card.width + (Commons.I18n.rightToLeft ? 1 : 0) + (root.choosing ? 1 : 0)
            return colorButton.mapToItem(card, colorButton.width / 2, 0).x
          }
          property real open: root.choosing ? 1 : 0
          Behavior on open { NumberAnimation { duration: Style.duration(root.choosing ? 150 : 90); easing.type: Easing.OutCubic } }

          width: swatches.width + Style.space(18)
          height: swatches.height + Style.space(14)
          x: root.floating ? Style.space(20) : place
          y: root.floating ? Style.space(20) + Style.space(6) * (1 - open) : above ? -height - Style.space(7) + Style.space(6) * (1 - open) : card.headerHeight + Style.space(2)
          visible: open > 0 && !card.moving
          opacity: open
          scale: 0.92 + 0.08 * open
          transformOrigin: above ? Item.Bottom : Item.Top

          RectangularShadow { anchors.fill: bubble; radius: bubble.radius; blur: Style.space(16); offset.y: Style.space(3); color: Util.alpha("#000000", 0.35) }
          Rectangle {
            // The point of the bubble.
            x: papers.target - papers.place - width / 2
            y: papers.above ? papers.height - height / 2 - 1 : -height / 2 + 1
            width: Style.space(10)
            height: width
            rotation: 45
            color: bubble.color
          }
          Rectangle { id: bubble; anchors.fill: parent; radius: Style.space(9); color: "#fbf9f4" }

          // Between the swatches too, the bubble keeps clicks from what is under it.
          MouseArea { anchors.fill: parent; hoverEnabled: true }

          Row {
            id: swatches
            anchors.centerIn: parent
            spacing: Style.space(7)
            Repeater {
              model: root.host.papers
              Rectangle {
                required property var modelData
                readonly property bool chosen: modelData.name === root.color
                width: Style.space(22)
                height: width
                radius: width / 2
                color: modelData.color
                border.width: chosen ? 2 : 1
                border.color: Util.alpha(root.host.ink, chosen ? 0.7 : dab.containsMouse ? 0.5 : 0.25)
                scale: dab.containsMouse ? 1.12 : 1
                Behavior on scale { NumberAnimation { duration: Style.duration(100); easing.type: Easing.OutCubic } }
                MouseArea {
                  id: dab
                  anchors.fill: parent
                  anchors.margins: -Style.space(3)
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.recolor(modelData.name)
                }
              }
            }
          }
        }

        // The pin. Loose, it rests on the paper while you are on the note; pushed
        // in, it holds the paper to the screen. It is drawn over the paper rather
        // than on it, so it stays still while a tug swings the note around it.
        Item {
          id: pin
          readonly property real size: Style.space(26)
          // Where the point goes into the paper.
          readonly property real tipX: Style.space(13)
          readonly property real tipY: Style.space(13)
          property real raised: root.pinned ? 0 : pinArea.containsMouse ? 0.7 : 1
          Behavior on raised { NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic } }

          x: tipX - size * 0.06
          y: tipY - size * 0.95
          width: size
          height: size
          opacity: root.pinned || pinArea.containsMouse ? 1 : hover.hovered || root.engaged ? 0.65 : 0
          visible: opacity > 0 && card.crumple === 0 && card.foldX === 1 && card.foldY === 1
          Behavior on opacity { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

          // Its shadow slides out from under it as it lifts.
          Rectangle {
            x: Style.space(3 + 4 * pin.raised)
            y: pin.size * 0.95 - height / 2 + Style.space(3 * pin.raised)
            width: Style.space(15)
            height: Style.space(4)
            radius: height / 2
            rotation: -14
            transformOrigin: Item.Left
            color: Util.alpha(root.host.ink, 0.28 - 0.14 * pin.raised)
          }

          Text {
            x: Style.space(3) * pin.raised
            y: -Style.space(5) * pin.raised
            rotation: 16 * pin.raised
            textFormat: Text.PlainText
            text: "\u{1F4CC}"
            font.family: "Noto Color Emoji"
            font.pixelSize: pin.size * 0.86
          }

          MouseArea {
            id: pinArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.togglePin()
          }
        }
      }
    }
  }
}
