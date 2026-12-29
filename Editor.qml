import QtQuick
import Quickshell
import qs.Commons
import "Markdown.js" as Markdown

// A rich text editor that reads and writes Markdown. Typing goes straight to
// Qt's editor; anything that changes formatting rebuilds the note from its
// blocks (Markdown.js), so the result is always something Markdown can say.
Flickable {
  id: root

  property color ink: "black"
  property color link: "#2f5d8a"
  property string placeholder: ""
  readonly property int length: edit.length
  readonly property bool blank: edit.length === 0 || edit.getText(0, edit.length).trim() === ""
  readonly property bool selecting: edit.selectionStart !== edit.selectionEnd
  readonly property bool focused: edit.activeFocus
  readonly property string hoveredLink: edit.hoveredLink
  readonly property real textHeight: edit.contentHeight
  // What the selection already is, for the format bar.
  property var formats: ({})
  signal edited()
  signal escaped()
  signal linkRequested()

  // Where text just turned into bold, code and so on ends: typing there goes
  // on in plain text.
  property int plainAt: -1
  property bool loading: false
  property bool endsHere: false

  readonly property var theme: ({
    size: Style.font.title,
    link: String(link),
    code: "rgba(43,42,39,0.10)"
  })

  clip: true
  contentWidth: width
  contentHeight: Math.max(height, edit.contentHeight)
  boundsBehavior: Flickable.StopAtBounds
  interactive: false

  function focusText() { edit.forceActiveFocus() }
  // An empty note can still be an empty heading or list item, which only the
  // whole document tells.
  function blocks() { return Markdown.fromHtml(edit.length ? edit.getFormattedText(0, edit.length) : edit.text) }
  function markdown() { return edit.length ? Markdown.serialize(blocks()) : "" }
  function selectedMarkdown() {
    return Markdown.serialize(Markdown.fromHtml(edit.getFormattedText(edit.selectionStart, edit.selectionEnd)))
  }

  // A fresh note: nothing to undo back to.
  function load(md) {
    loading = true
    plainAt = -1
    edit.text = md ? Markdown.toHtml(Markdown.parse(md), theme) : ""
    edit.cursorPosition = edit.length
    contentY = 0
    loading = false
  }

  function rebuild(next, start, end) {
    loading = true
    var html = Markdown.toHtml(next, theme)
    // Inserting an empty heading or list item into an empty note changes
    // nothing, so a note that is only that is set outright.
    if (next.length === 1 && !next[0].runs.length) edit.text = next[0].type === "p" ? "" : html
    else {
      edit.remove(0, edit.length)
      edit.insert(0, html)
    }
    if (start === end) edit.cursorPosition = Math.min(start, edit.length)
    else edit.select(start, Math.min(end, edit.length))
    loading = false
    // The editor would carry a heading's bold into an emptied note.
    plainAt = edit.length === 0 && next[0].type === "p" ? 0 : -1
    refresh()
    edited()
  }

  function toggle(key) {
    var from = edit.selectionStart, to = edit.selectionEnd
    if (from !== to) rebuild(Markdown.toggleStyle(blocks(), from, to, key), from, to)
  }

  function toggleType(type) {
    var from = edit.selectionStart, to = edit.selectionEnd
    rebuild(Markdown.toggleType(blocks(), from, to, type), from, to)
  }

  // An empty address removes the link. Returns whether the address was usable.
  function setLink(address) {
    var url = address.trim()
    if (url && !/^[a-z][a-z0-9+.-]*:/i.test(url)) url = (/^[^\s\/@]+@[^\s\/@]+$/.test(url) ? "mailto:" : "https://") + url
    if (url && !Markdown.safeUrl(url)) return false
    var from = edit.selectionStart, to = edit.selectionEnd
    rebuild(Markdown.setStyle(blocks(), from, to, "a", url), from, to)
    return true
  }

  function copySelection() { edit.copy() }

  function refresh() {
    if (!selecting) { formats = ({}); return }
    var all = blocks(), from = edit.selectionStart, to = edit.selectionEnd
    formats = {
      b: Markdown.has(all, from, to, "b"), i: Markdown.has(all, from, to, "i"),
      s: Markdown.has(all, from, to, "s"), c: Markdown.has(all, from, to, "c"),
      a: Markdown.linkAt(all, from, to), type: Markdown.typeAt(all, from, to)
    }
  }

  function autoformat() {
    if (selecting) return
    var hit = Markdown.autoformat(blocks(), edit.cursorPosition)
    if (!hit) return
    rebuild(hit.blocks, hit.cursor, hit.cursor)
    if (hit.inline) plainAt = hit.cursor
  }

  // Pasting takes the clipboard's plain text and reads it as Markdown, so
  // nothing brings along fonts, colors or remote images.
  function paste() {
    var md = Quickshell.clipboardText
    if (!md) return
    var hit = Markdown.paste(blocks(), edit.selectionStart, edit.selectionEnd, md)
    rebuild(hit.blocks, hit.cursor, hit.cursor)
  }

  // A rebuild is a removal and an insertion; step over the empty note between.
  function undo() {
    edit.undo()
    if (edit.length === 0 && edit.canUndo) edit.undo()
  }
  function redo() {
    edit.redo()
    if (edit.length === 0 && edit.canRedo) edit.redo()
  }

  // Text typed at the edge of a link isn't part of the link.
  function leavingLink() {
    var r = edit.positionToRectangle(edit.cursorPosition), y = r.y + r.height / 2
    return !!edit.linkAt(r.x - 3, y) !== !!edit.linkAt(r.x + 3, y)
  }

  // At the start of a list item or heading, or in an empty one: back to text.
  // Returns whether there was anything to undo.
  function plainLine(onlyEmpty) {
    if (selecting) return false
    var at = edit.cursorPosition, all = blocks(), found = null
    Markdown.touched(all, at, at, (block, from) => {
      if (block.type !== "p" && from === 0 && (!onlyEmpty || !block.runs.length)) found = block.type
    })
    if (!found) return false
    rebuild(Markdown.toggleType(all, at, at, found), at, at)
    return true
  }

  // A Hebrew line sits on the right even when the note starts in English.
  function align() {
    if (selecting) return
    var text = edit.getText(0, edit.length), at = edit.cursorPosition
    var from = Math.max(text.lastIndexOf("\u2029", at - 1), text.lastIndexOf("\n", at - 1)) + 1
    var side = Markdown.rightToLeft(text.slice(from, at)) ? TextEdit.AlignRight : TextEdit.AlignLeft
    if (edit.cursorSelection.alignment === side) return
    var all = blocks()
    // A list's marker changes sides too, which takes a rebuild.
    if (/^[uo]l$/.test(Markdown.typeAt(all, at, at))) rebuild(all, at, at)
    else edit.cursorSelection.alignment = side
  }

  function afterEnter() {
    var at = edit.cursorPosition
    // A link, or formatting that just ended, doesn't carry on to the next line.
    if (endsHere) rebuild(blocks(), at, at)
    // A heading is one line; what follows it is text.
    if (/^h/.test(Markdown.typeAt(blocks(), at, at))) rebuild(Markdown.toggleType(blocks(), at, at, "p"), at, at)
  }

  WheelHandler {
    onWheel: event => {
      var max = root.contentHeight - root.height
      root.contentY = Math.max(0, Math.min(max, root.contentY - event.angleDelta.y / 2))
    }
  }

  TextEdit {
    id: edit
    width: root.width
    height: Math.max(root.height, contentHeight)
    focus: true
    textFormat: TextEdit.RichText
    wrapMode: TextEdit.Wrap
    selectByMouse: true
    persistentSelection: true
    color: root.ink
    selectionColor: Util.alpha(root.link, 0.24)
    selectedTextColor: root.ink
    font.family: Style.font.family
    font.pixelSize: Style.font.title

    onTextChanged: if (!root.loading) root.edited()
    onSelectionStartChanged: if (!root.loading) refreshLater.restart()
    onSelectionEndChanged: if (!root.loading) refreshLater.restart()
    onCursorPositionChanged: if (cursorPosition !== root.plainAt) root.plainAt = -1
    onCursorRectangleChanged: {
      var r = cursorRectangle
      if (r.y < root.contentY) root.contentY = Math.max(0, r.y)
      else if (r.y + r.height > root.contentY + root.height) root.contentY = r.y + r.height - root.height
    }
    Timer { id: refreshLater; interval: 0; onTriggered: root.refresh() }

    // Shortcuts go by letter, or by its place on the keyboard in a layout that
    // has no such letter, such as Hebrew.
    readonly property var keys: ({ 56: "b", 31: "i", 45: "k", 26: "e", 53: "x", 55: "v", 52: "z", 29: "y", 17: "8", 16: "7" })

    Keys.onPressed: event => {
      var mods = event.modifiers & ~Qt.KeypadModifier
      var ctrl = mods === Qt.ControlModifier, both = mods === (Qt.ControlModifier | Qt.ShiftModifier)
      var key = !ctrl && !both ? "" : event.key >= Qt.Key_A && event.key <= Qt.Key_Z
        ? String.fromCharCode(event.key).toLowerCase() : keys[event.nativeScanCode] || ""
      event.accepted = true
      if (event.key === Qt.Key_Escape) root.escaped()
      else if (event.key === Qt.Key_Paste || (ctrl && key === "v") || (both && key === "v")
        || (event.key === Qt.Key_Insert && mods === Qt.ShiftModifier)) root.paste()
      else if (ctrl && key === "b") root.toggle("b")
      else if (ctrl && key === "i") root.toggle("i")
      else if (ctrl && key === "e") root.toggle("c")
      else if (both && key === "x") root.toggle("s")
      else if (both && key === "8") root.toggleType("ul")
      else if (both && key === "7") root.toggleType("ol")
      else if (ctrl && key === "k") { if (root.selecting) root.linkRequested() }
      else if (ctrl && key === "z") root.undo()
      else if ((both && key === "z") || (ctrl && key === "y")) root.redo()
      else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !mods) {
        if (root.plainLine(true)) return
        root.endsHere = !root.selecting && (root.plainAt === cursorPosition || root.leavingLink())
        event.accepted = false
        Qt.callLater(root.afterEnter)
      } else if (event.key === Qt.Key_Backspace && !mods) event.accepted = root.plainLine(false)
      else if (event.text && event.text >= " " && event.text !== "\u007f" && !(mods & ~Qt.ShiftModifier)) {
        if (!root.selecting && (root.plainAt === cursorPosition || root.leavingLink())) {
          root.plainAt = -1
          insert(cursorPosition, '<span style="white-space:pre-wrap;">' + (event.text === " " ? "&nbsp;" : Markdown.escapeHtml(event.text)) + "</span>")
        } else event.accepted = false
        Qt.callLater(root.align)
        if (/[ *_~`)]/.test(event.text)) Qt.callLater(root.autoformat)
      } else event.accepted = false
    }

    HoverHandler { enabled: edit.hoveredLink !== ""; cursorShape: Qt.PointingHandCursor }
    TapHandler {
      acceptedModifiers: Qt.ControlModifier
      onTapped: point => {
        var url = edit.linkAt(point.position.x, point.position.y)
        if (url && Markdown.safeUrl(url)) Qt.openUrlExternally(url)
      }
    }
    // Middle click would paste the selection with its formatting.
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.MiddleButton; cursorShape: Qt.IBeamCursor }

    Text {
      visible: edit.length === 0 && !edit.inputMethodComposing
      textFormat: Text.PlainText
      text: root.placeholder
      color: Util.alpha(root.ink, 0.35)
      font: edit.font
    }
  }
}
