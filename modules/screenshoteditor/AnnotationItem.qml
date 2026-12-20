pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Aether.Config

// One committed or in-progress mark. Every field is a plain number and the annotation is never
// mutated after it is committed, so undo only has to keep the old array around.
Item {
    id: root

    required property var annotation
    required property string imageSource

    property bool suppressed: false
    property bool preview: false
    property real imageWidth: 0
    property real imageHeight: 0

    readonly property var a: root.annotation
    readonly property bool isText: root.a?.type === "text" // qmllint disable redundant-optional-chaining
    readonly property bool isNumber: root.a?.type === "number"
    readonly property bool isEraser: root.a?.type === "eraser"
    readonly property bool isHighlighter: root.a?.type === "highlighter"
    readonly property bool isMosaicEffect: root.a?.type === "mosaic" || root.a?.type === "blur"
    readonly property string type: root.a?.type ?? ""
    readonly property color paintColour: root.a?.colour ?? "transparent"
    readonly property real effectCell: root.type === "blur" ? Math.max(2, root.a?.block ?? 1) * 2 : Math.max(1, root.a?.block ?? 1)

    // Vector paths keep live strokes cheap: a mouse move updates geometry instead of
    // re-rasterizing a full-resolution offscreen canvas on the GUI thread.
    readonly property string strokePath: {
        const a = root.annotation;
        if (!a)
            return "";

        if (a.type === "ellipse") {
            const rx = root.width / 2 - a.stroke;
            const ry = root.height / 2 - a.stroke;
            if (rx <= 0 || ry <= 0)
                return "";
            const cx = root.width / 2;
            const cy = root.height / 2;
            return `M ${cx - rx} ${cy} A ${rx} ${ry} 0 1 0 ${cx + rx} ${cy} A ${rx} ${ry} 0 1 0 ${cx - rx} ${cy} Z`;
        }

        if (a.type === "triangle")
            return `M ${root.width / 2} ${a.stroke} L ${root.width - a.stroke} ${root.height - a.stroke} L ${a.stroke} ${root.height - a.stroke} Z`;

        if (a.type === "line")
            return `M ${a.x1 - a.x} ${a.y1 - a.y} L ${a.x2 - a.x} ${a.y2 - a.y}`;

        if (a.type === "pen" || a.type === "highlighter" || ((a.type === "eraser" || a.type === "mosaic" || a.type === "blur") && a.points !== undefined)) {
            const p = a.points;
            if (p.length < 4)
                return "";
            let path = `M ${p[0]} ${p[1]}`;
            if (p.length === 4)
                return `${path} L ${p[2]} ${p[3]}`;

            // Quadratic curves through segment midpoints: keeps live and exported strokes smooth
            // without adding input latency.
            path += ` L ${(p[0] + p[2]) / 2} ${(p[1] + p[3]) / 2}`;
            for (let i = 2; i <= p.length - 4; i += 2) {
                const last = i === p.length - 4;
                const ex = last ? p[i + 2] : (p[i] + p[i + 2]) / 2;
                const ey = last ? p[i + 3] : (p[i + 1] + p[i + 3]) / 2;
                path += ` Q ${p[i]} ${p[i + 1]} ${ex} ${ey}`;
            }
            return path;
        }

        if (a.type === "arrow") {
            const x1 = a.x1 - a.x;
            const y1 = a.y1 - a.y;
            const x2 = a.x2 - a.x;
            const y2 = a.y2 - a.y;
            const angle = Math.atan2(y2 - y1, x2 - x1);
            const head = Math.max(a.stroke * 4, 10);
            return `M ${x1} ${y1} L ${x2 - head * 0.6 * Math.cos(angle)} ${y2 - head * 0.6 * Math.sin(angle)}`;
        }

        return "";
    }

    readonly property string fillPath: {
        const a = root.annotation;
        if (!a || a.type !== "arrow")
            return "";

        const x1 = a.x1 - a.x;
        const y1 = a.y1 - a.y;
        const x2 = a.x2 - a.x;
        const y2 = a.y2 - a.y;
        const angle = Math.atan2(y2 - y1, x2 - x1);
        const head = Math.max(a.stroke * 4, 10);
        return `M ${x2} ${y2} L ${x2 - head * Math.cos(angle - Math.PI / 7)} ${y2 - head * Math.sin(angle - Math.PI / 7)} L ${x2 - head * Math.cos(angle + Math.PI / 7)} ${y2 - head * Math.sin(angle + Math.PI / 7)} Z`;
    }

    readonly property bool strokeVisible: root.type === "arrow" || root.type === "pen" || root.type === "highlighter" || root.type === "ellipse" || root.type === "triangle" || root.type === "line" || (root.isEraser && root.preview && root.a?.rect !== true) || (root.isMosaicEffect && root.preview && root.a?.points !== undefined)

    x: root.a?.x ?? 0
    y: root.a?.y ?? 0
    width: root.a?.w ?? 0
    height: root.a?.h ?? 0
    rotation: root.a?.angle ?? 0
    scale: root.a?.scale ?? 1
    transformOrigin: Item.Center
    visible: !root.suppressed && root.a !== null && root.a !== undefined

    Rectangle {
        anchors.fill: parent
        visible: root.a?.type === "rect" // qmllint disable redundant-optional-chaining
        color: root.a?.filled === true ? root.paintColour : "transparent"
        border.width: root.a?.stroke ?? 0
        border.color: root.paintColour
        antialiasing: true
    }

    Rectangle {
        anchors.fill: parent
        visible: root.isNumber
        radius: width / 2
        color: root.paintColour
        antialiasing: true

        Text {
            anchors.centerIn: parent
            text: root.a?.number !== undefined ? String(root.a.number) : ""
            color: root.a?.ink ?? "#ffffff"
            font.family: Tokens.font.body.small.family
            font.pixelSize: root.a?.size ?? 16
            font.bold: true
            renderType: Text.NativeRendering
        }
    }

    Rectangle {
        anchors.fill: parent
        visible: root.isEraser && root.a?.rect === true && root.preview
        color: Qt.rgba(0.4, 0.62, 1, 0.12)
        border.width: Math.max(1, root.a?.stroke ?? 2)
        border.color: Qt.rgba(0.4, 0.62, 1, 0.85)
        antialiasing: true
    }

    Shape {
        anchors.fill: parent
        visible: root.strokeVisible
        antialiasing: true
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeColor: {
                if (root.isEraser)
                    return Qt.rgba(1, 1, 1, 0.45);
                if (root.isMosaicEffect && root.preview)
                    return Qt.rgba(0.4, 0.62, 1, 0.4);
                if (root.isHighlighter)
                    return Qt.rgba(root.paintColour.r, root.paintColour.g, root.paintColour.b, root.paintColour.a * 0.38);
                return root.paintColour;
            }
            strokeWidth: root.a?.stroke ?? 0
            fillColor: root.a?.filled === true && (root.a?.type === "ellipse" || root.a?.type === "triangle") ? root.paintColour : "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin

            PathSvg {
                path: root.strokePath
            }
        }

        ShapePath {
            strokeColor: "transparent"
            fillColor: root.a?.type === "arrow" ? root.paintColour : "transparent"

            PathSvg {
                path: root.fillPath
            }
        }
    }

    // Pixel eraser restores original screenshot pixels over earlier marks. Brush strokes are
    // clipped by their smoothed path; rectangle erasers crop the same source region directly.
    Item {
        anchors.fill: parent
        visible: root.isEraser && !root.preview
        clip: true

        Image {
            anchors.fill: parent
            visible: root.a?.rect !== true
            source: root.isEraser && !root.preview && root.a?.rect !== true ? root.imageSource : ""
            sourceClipRect: root.a ? Qt.rect(root.a.x, root.a.y, root.a.w, root.a.h) : Qt.rect(0, 0, 0, 0)
            fillMode: Image.Stretch
            smooth: true
            layer.enabled: root.isEraser && !root.preview && root.a?.rect !== true
            layer.smooth: true
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: eraserMask
                maskSpreadAtMin: 1
                maskThresholdMin: 0.5
            }
        }

        Image {
            anchors.fill: parent
            visible: root.a?.rect === true
            source: root.isEraser && !root.preview && root.a?.rect === true ? root.imageSource : ""
            sourceClipRect: root.a ? Qt.rect(root.a.x, root.a.y, root.a.w, root.a.h) : Qt.rect(0, 0, 0, 0)
            fillMode: Image.Stretch
            smooth: true
        }

        Item {
            id: eraserMask

            anchors.fill: parent
            visible: false
            layer.enabled: root.isEraser && !root.preview && root.a?.rect !== true

            Shape {
                anchors.fill: parent
                antialiasing: true
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    strokeColor: "white"
                    strokeWidth: root.a?.stroke ?? 0
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin

                    PathSvg {
                        path: root.strokePath
                    }
                }
            }
        }
    }

    // Pixelating/blurring by rendering the whole source into a deliberately tiny layer texture,
    // then stretching it back and clipping to the mark. The layer depends only on the image and
    // strength, so resizing the mark moves/clips it without re-rendering it.
    Item {
        anchors.fill: parent
        visible: root.isMosaicEffect && root.a?.brush !== true
        clip: true

        Image {
            x: root.isMosaicEffect ? -(root.a?.x ?? 0) : 0
            y: root.isMosaicEffect ? -(root.a?.y ?? 0) : 0
            width: root.imageWidth
            height: root.imageHeight
            source: root.isMosaicEffect ? root.imageSource : ""
            fillMode: Image.Stretch
            layer.enabled: root.isMosaicEffect
            layer.smooth: root.type === "blur"
            layer.textureSize: root.isMosaicEffect ? Qt.size(Math.max(1, Math.round(root.imageWidth / root.effectCell)), Math.max(1, Math.round(root.imageHeight / root.effectCell))) : Qt.size(1, 1)
        }
    }

    // Freehand mosaic/blur strokes clip the same tiny effect layer to the smoothed brush path.
    Item {
        anchors.fill: parent
        visible: root.isMosaicEffect && root.a?.brush === true && !root.preview
        clip: true
        layer.enabled: visible
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: brushEffectMask
            maskSpreadAtMin: 1
            maskThresholdMin: 0.5
        }

        Image {
            x: root.isMosaicEffect ? -(root.a?.x ?? 0) : 0
            y: root.isMosaicEffect ? -(root.a?.y ?? 0) : 0
            width: root.imageWidth
            height: root.imageHeight
            source: root.isMosaicEffect ? root.imageSource : ""
            fillMode: Image.Stretch
            layer.enabled: root.isMosaicEffect && root.a?.brush === true
            layer.smooth: root.type === "blur"
            layer.textureSize: root.isMosaicEffect ? Qt.size(Math.max(1, Math.round(root.imageWidth / root.effectCell)), Math.max(1, Math.round(root.imageHeight / root.effectCell))) : Qt.size(1, 1)
        }

        Item {
            id: brushEffectMask

            anchors.fill: parent
            visible: false
            layer.enabled: root.isMosaicEffect && root.a?.brush === true

            Shape {
                anchors.fill: parent
                antialiasing: true
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    strokeColor: "white"
                    strokeWidth: root.a?.stroke ?? 0
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin

                    PathSvg {
                        path: root.strokePath
                    }
                }
            }
        }
    }

    Text {
        id: textItem

        visible: root.isText
        text: root.a?.text ?? ""
        color: root.paintColour
        font.family: Tokens.font.body.small.family
        font.pixelSize: root.a?.size ?? 16
        style: Text.Outline
        styleColor: Qt.rgba(0, 0, 0, 0.55)
        renderType: Text.NativeRendering
    }
}
