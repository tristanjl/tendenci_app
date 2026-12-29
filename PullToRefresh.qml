import QtQuick

Item {
    id: root

    property Flickable flickable: null
    property bool refreshing: false
    property real threshold: 64
    property real maxPullDistance: 150

    // Optional external drag hook (for non-vertical / grid containers)
    property real externalPullDistance: 0
    property bool externalDragging: false
    property bool wasRefreshing: false

    signal refreshRequested()

    readonly property real rawFlickablePull: flickable
        ? Math.max(0, flickable.originY - flickable.contentY)
        : 0
    readonly property real rawPullDistance: Math.max(rawFlickablePull, externalPullDistance)
    readonly property bool isDragging: (flickable ? flickable.dragging : false) || externalDragging
    readonly property bool readyToTrigger: !refreshing && rawPullDistance >= threshold

    property real smoothedPull: 0
    Behavior on smoothedPull {
        SpringAnimation {
            spring: 2.6
            damping: 0.42
            epsilon: 0.25
        }
    }

    onRawPullDistanceChanged: {
        smoothedPull = isDragging ? rawPullDistance : 0
    }

    onIsDraggingChanged: {
        if (!isDragging) {
            if (readyToTrigger) {
                refreshRequested()
            }
            smoothedPull = 0
        }
    }

    readonly property real extendedRatio: Math.min(1, smoothedPull / maxPullDistance)
    readonly property real progress: Math.min(1, smoothedPull / threshold)
    readonly property real arcSweep: {
        if (refreshing) return Math.PI * 1.65
        const base = Math.min(1, smoothedPull / (threshold * 1.15)) * (Math.PI * 1.22)
        const tail = Math.pow(extendedRatio, 0.75) * (Math.PI * 0.36)
        return Math.max(1.54, base + tail)
    }

    readonly property real dragRotation: isDragging ? (smoothedPull * 0.55) : 0

    parent: flickable ? flickable : parent
    z: 50
    anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
    width: 36
    height: 36

    readonly property real targetY: refreshing
        ? 12
        : Math.min(12, -height + smoothedPull * 0.78)
    y: targetY

    scale: 1.0
    visible: parent !== null && (smoothedPull > 2 || refreshing || dismissAnim.running)

    property real spinAngle: 0

    NumberAnimation {
        id: spinLoopAnim
        target: root
        property: "spinAngle"
        from: root.spinAngle
        to: root.spinAngle + 360
        duration: 780
        loops: Animation.Infinite
        running: root.refreshing
    }

    SequentialAnimation {
        id: dismissAnim

        PauseAnimation {
            duration: 60
        }

        NumberAnimation {
            target: root
            property: "scale"
            from: 1.0
            to: 0.0
            duration: 240
            easing.type: Easing.InBack
            easing.overshoot: 0.8
        }

        ScriptAction {
            script: {
                root.scale = 1.0
                root.spinAngle = 0
                spinnerCanvas.requestPaint()
            }
        }
    }

    onRefreshingChanged: {
        if (refreshing) {
            dismissAnim.stop()
            spinStopAnim.stop()
            root.scale = 1.0
            wasRefreshing = true
        } else if (wasRefreshing) {
            wasRefreshing = false
            spinStopAnim.stop()
            dismissAnim.restart()
        }
        spinnerCanvas.requestPaint()
    }

    onArcSweepChanged: spinnerCanvas.requestPaint()
    onDragRotationChanged: spinnerCanvas.requestPaint()
    onSpinAngleChanged: spinnerCanvas.requestPaint()
    onReadyToTriggerChanged: spinnerCanvas.requestPaint()

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: "#FFFFFF"
        border.width: 0

        Canvas {
            id: spinnerCanvas
            // Full disc bounds so the arrowhead isn't clipped at the Canvas edge
            anchors.fill: parent

            rotation: root.refreshing ? root.spinAngle : root.dragRotation

            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()

                const cx = width / 2
                const cy = height / 2
                const strokeWidth = 3

                // Smaller inner arc diameter inside the unchanged 36x36 disc
                const arcDiameter = 17.5
                const r = arcDiameter / 2

                const active = root.refreshing || root.readyToTrigger
                const color = active ? "#111111" : "#6E6E6E"

                const startAngle = -Math.PI / 2
                const endAngle = startAngle + root.arcSweep

                ctx.strokeStyle = color
                ctx.fillStyle = color
                ctx.lineWidth = strokeWidth
                ctx.lineCap = "round"
                ctx.lineJoin = "round"

                ctx.beginPath()
                ctx.arc(cx, cy, r, startAngle, endAngle, false)
                ctx.stroke()

                if (!root.refreshing && root.smoothedPull > 6) {
                    const baseX = cx + r * Math.cos(endAngle)
                    const baseY = cy + r * Math.sin(endAngle)

                    // Clockwise unit tangent at the base
                    const tx = -Math.sin(endAngle)
                    const ty = Math.cos(endAngle)

                    // Outward radial normal at the base
                    const nx = Math.cos(endAngle)
                    const ny = Math.sin(endAngle)

                    const headLen = 5.6 + root.progress * 1.6
                    const halfBase = 3.4 + root.progress * 1.0

                    const tipX = baseX + tx * headLen
                    const tipY = baseY + ty * headLen

                    const wingOutX = baseX + nx * halfBase
                    const wingOutY = baseY + ny * halfBase

                    const wingInX = baseX - nx * halfBase
                    const wingInY = baseY - ny * halfBase

                    ctx.beginPath()
                    ctx.moveTo(tipX, tipY)
                    ctx.lineTo(wingOutX, wingOutY)
                    ctx.lineTo(wingInX, wingInY)
                    ctx.closePath()
                    ctx.fill()
                }
            }
        }
    }
}