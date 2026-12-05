import QtQuick
import qs.Commons

// The omabackup mark. Renders icon.svg itself, so the bar, the panel, the
// README and the repository all show exactly the same icon.
Item {
  id: root

  property real size: Style.bar.iconCanvas
  // Gentle pulse while a backup or restore runs.
  property bool busy: false

  implicitWidth: size
  implicitHeight: size

  Image {
    id: image
    anchors.fill: parent
    source: Qt.resolvedUrl("icon.svg")
    // Rasterise at the displayed pixel size so it stays sharp on HiDPI.
    sourceSize.width: Math.ceil(root.size * Screen.devicePixelRatio)
    sourceSize.height: Math.ceil(root.size * Screen.devicePixelRatio)
    fillMode: Image.PreserveAspectFit
    smooth: true
    mipmap: true
    asynchronous: false

    SequentialAnimation on opacity {
      running: root.busy && Style.duration(1000) > 0
      loops: Animation.Infinite
      NumberAnimation { to: 0.55; duration: 700; easing.type: Easing.InOutSine }
      NumberAnimation { to: 1.0; duration: 700; easing.type: Easing.InOutSine }
    }
  }

  onBusyChanged: if (!busy) image.opacity = 1
}
