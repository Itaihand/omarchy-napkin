import QtQuick

// The napkin itself, drawn and lit by shaders/paper.frag.
ShaderEffect {
  property color paper: "white"
  property real unit: 1
  property real seed: 0
  property real embossed: 1
  readonly property size size: Qt.size(width, height)
  fragmentShader: Qt.resolvedUrl("shaders/paper.frag.qsb")
}
