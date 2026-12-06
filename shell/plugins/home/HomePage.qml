import QtQuick
import "owl" as Owl

// One page of the home screen: an OWL face (owl/, the widget store's
// Quickshell runtime) drawn over the page's whole size, as the launcher
// draws a face over a home page. A face's `screen { }`, which a tap can
// open (screen()), covers the page until a swipe to the right closes it, or
// the home screen is left.
Item {
  id: page

  required property string path
  property var host: null
  property var palette: ({})
  // Sources run and animations draw only while the page is on screen.
  property bool active: false
  // One OWL dp in logical pixels: the launcher's dp is Android's, which a
  // phone's logical pixel already is.
  property real dp: 1

  readonly property alias owl: widget

  function closeScreen() { widget.closeScreen() }

  function rootNode(tree) {
    if (!tree) return null
    return tree.children.length === 1 ? tree.children[0] : { kind: "Column", p: { gap: 0 }, h: {}, a: {}, c: tree.children }
  }

  // A face's own background, a color or a gradient: it has no tile behind it.
  Owl.OwlNode {
    anchors.fill: parent
    visible: !!widget.tree && !!widget.tree.background
    widget: widget
    node: widget.tree ? { kind: "Box", p: { background: widget.tree.background }, h: {}, a: {}, c: [], level: widget.level } : null
  }

  Owl.OwlWidget {
    id: widget
    anchors.fill: parent
    anchors.margins: (widget.program ? widget.program.padding : 0) * page.dp
    path: page.path
    host: page.host
    palette: page.palette
    active: page.active
    cols: 6
    rows: Math.max(1, Math.floor(page.height / (page.width / 6)))
    dp: page.dp
    screenWidth: page.width
    screenHeight: page.height
  }

  TapHandler {
    enabled: !!(widget.tree && widget.tree.onTap)
    onTapped: (point) => widget.tree.onTap(point.position.x / widget.dp, point.position.y / widget.dp)
  }

  Owl.OwlNode {
    anchors.fill: widget
    visible: !widget.error && !!widget.tree
    widget: widget
    node: page.rootNode(widget.tree)
  }

  Text {
    anchors.fill: widget
    anchors.margins: 16 * page.dp
    visible: !!widget.error
    text: widget.error
    color: widget.ink("red")
    font.family: "monospace"
    font.pixelSize: 12 * page.dp
    wrapMode: Text.Wrap
  }

  // The face's screen, over the page.
  Rectangle {
    id: screenLayer
    anchors.fill: parent
    visible: widget.screenOpen && !!widget.screenTree
    color: widget.ink("background")

    Owl.OwlNode {
      anchors.fill: parent
      anchors.margins: (widget.program ? widget.program.padding : 0) * page.dp
      widget: widget
      node: screenLayer.visible ? page.rootNode(widget.screenTree) : null
    }

    // A phone goes back with its back gesture; here a swipe to the right
    // does, wherever it starts, since a screen scrolls only up and down.
    DragHandler {
      target: null
      yAxis.enabled: false
      onActiveChanged: if (!active && translation.x > 48 * page.dp) widget.closeScreen()
    }
  }
}
