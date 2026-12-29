import QtQuick
import qs.Commons

// Formatting for the selected text, with a field for a link's address.
Item {
  id: root

  property var editor
  property color ink: "black"
  property var words: key => key
  property bool linking: false
  readonly property string hint: {
    for (var i = 0; i < buttons.count; i++) {
      var item = buttons.itemAt(i)
      if (item && item.hovered) return item.hint
    }
    return ""
  }
  implicitWidth: row.width
  implicitHeight: row.height

  function askLink() {
    linking = true
    address.text = editor.formats.a || ""
    address.selectAll()
    address.forceActiveFocus()
  }
  function stopLinking() {
    linking = false
    editor.focusText()
  }
  onVisibleChanged: if (!visible) linking = false

  Row {
    id: row
    visible: !root.linking
    anchors.verticalCenter: parent.verticalCenter

    Repeater {
      id: buttons
      model: [
        { key: "b", glyph: "\u{F0264}", hint: "bold" }, { key: "i", glyph: "\u{F0277}", hint: "italic" },
        { key: "s", glyph: "\u{F0280}", hint: "strike" }, { key: "c", glyph: "\u{F0174}", hint: "code" },
        { key: "a", glyph: "\u{F0339}", hint: "link" }, { type: "h2", glyph: "\u{F05F4}", hint: "heading" },
        { type: "ul", glyph: "\u{F0279}", hint: "bullets" }, { type: "ol", glyph: "\u{F027B}", hint: "numbers" }
      ]
      PaperButton {
        required property var modelData
        width: Style.space(23)
        ink: root.ink
        glyph: modelData.glyph
        hint: root.words(modelData.hint)
        active: modelData.type ? root.editor.formats.type === modelData.type : !!root.editor.formats[modelData.key]
        onClicked: modelData.type ? root.editor.toggleType(modelData.type)
          : modelData.key === "a" ? root.askLink() : root.editor.toggle(modelData.key)
      }
    }
  }

  TextInput {
    id: address
    visible: root.linking
    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
    clip: true
    selectByMouse: true
    color: root.ink
    selectionColor: Util.alpha(root.ink, 0.18)
    selectedTextColor: root.ink
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    onAccepted: if (root.editor.setLink(text)) root.stopLinking(); else selectAll()
    Keys.onEscapePressed: root.stopLinking()

    Text {
      visible: !address.text
      textFormat: Text.PlainText
      text: root.words("address")
      color: Util.alpha(root.ink, 0.4)
      font: address.font
    }
    Rectangle {
      anchors { left: parent.left; right: parent.right; top: parent.bottom; topMargin: 2 }
      height: 1
      color: Util.alpha(root.ink, 0.25)
    }
  }
}
