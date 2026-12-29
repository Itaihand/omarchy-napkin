import QtQuick
import qs.Commons

// A quiet icon button in the note's ink.
Item {
  id: root

  property string glyph: ""
  property string hint: ""
  property color ink: "black"
  property bool active: false
  readonly property bool hovered: area.containsMouse
  signal clicked()

  width: Style.space(26)
  height: Style.space(26)

  Rectangle {
    anchors.fill: parent
    radius: Style.space(6)
    color: Util.alpha(root.ink, area.pressed ? 0.18 : root.active ? 0.13 : area.containsMouse ? 0.08 : 0)
    Behavior on color { ColorAnimation { duration: Style.duration(100) } }
  }
  Text {
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: root.glyph
    color: Util.alpha(root.ink, area.containsMouse || root.active ? 0.95 : 0.55)
    font.family: Style.font.family
    font.pixelSize: Style.font.subtitle
  }
  MouseArea {
    id: area
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.clicked()
  }
}
