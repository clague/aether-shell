pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Aether
import Aether.Config
import Aether.I18n
import qs.components
import qs.components.controls
import qs.services
import "../sidebar/aiendpoints.js" as AiEndpoints

// The editor surface. It lives on one screen, shows the capture at its native size scaled to
// fit, and draws the marks as QML items so the exported PNG keeps the capture's resolution.
Item {
    id: root

    required property string imagePath

    readonly property string imageSource: root.imagePath ? "file://" + root.imagePath : ""
    property int sourceWidth: 0
    property int sourceHeight: 0
    readonly property int minDimension: Math.min(root.sourceWidth, root.sourceHeight)
    property real strokeWidth: Math.max(2, Math.round(root.minDimension / 400))
    property int textSize: Math.max(16, Math.min(72, Math.round(root.minDimension / 40)))
    readonly property int blockSize: Math.max(8, Math.round(root.minDimension / 90))
    readonly property bool isBrushTool: root.tool === "pen" || root.tool === "highlighter" || (root.tool === "eraser" && root.eraserMode === "brush") || ((root.tool === "mosaic" || root.tool === "blur") && root.effectBrush)
    readonly property bool isTextTool: root.tool === "text" || root.tool === "number"

    // Pen input stabilizer, measured on screen so it feels the same on any capture size.
    readonly property real penStabilizerTau: 30 // ms

    readonly property real penMinStep: 1.0 // screen px
    readonly property real penMaxLag: 40 // screen px
    property string colour: "#ff453a"
    property real colourAlpha: 1
    property bool colourOpen: false
    property bool sizeOpen: false
    property bool effectBrush: false
    property bool shapeFill: false
    property string eraserMode: "rect"
    property bool shiftDown: false
    property var eraseSnapshot: null
    property bool eraseChanged: false
    readonly property list<string> swatches: ["#ff453a", "#ff9f0a", "#ffd60a", "#32d74b", "#64d2ff", "#0a84ff", "#bf5af2", "#ff375f", "#ff6b22", "#ffe620", "#30d158", "#40c8e0", "#5e5ce6", "#da8fff", "#ffffff", "#c7c7cc", "#8e8e93", "#48484a", "#000000", "#ff2d55", "#ac8e68", "#00c7be", "#a2845e", "#f2f2f7", "#f43f5e", "#d97706", "#84cc16", "#14b8a6", "#06b6d4", "#6366f1", "#a855f7", "#e879f9"]
    readonly property string tesseractPath: CUtils.findExecutable("tesseract")

    property rect cropRect: Qt.rect(0, 0, 0, 0)
    property real viewX: 0
    property real viewY: 0
    property real viewWidth: 0
    property real viewHeight: 0
    property bool viewAnimate: false
    property var annotations: []
    property var undoStack: []
    property var redoStack: []
    property string tool: "pointer"
    property var draft: null
    property var cropDraft: null
    property var penPoints: []
    property real penTargetX: 0
    property real penTargetY: 0
    property real penSmoothX: 0
    property real penSmoothY: 0
    property double penSampleTime: 0
    property real dragX: 0
    property real dragY: 0
    property int movingIndex: -1
    property var movingAnnotation: null
    property real moveX: 0
    property real moveY: 0
    property int hoverHit: -1
    property string hoverHandle: ""
    property int selectedIndex: -1
    property string dragMode: ""
    property real dragStartAngle: 0
    property real dragRefAngle: 0
    property real dragStartScale: 1
    property real dragRefDist: 1

    property bool textActive: false
    property real textX: 0
    property real textY: 0

    property bool panelOpen: false
    property bool ocrBusy: false
    property string ocrText: ""
    property bool translated: false
    property string translatedText: ""
    property bool translating: false
    property string panelError: ""
    property string ocrLangs: ""
    property string pendingOcrProvider: "local"

    readonly property bool canUndo: root.undoStack.length > 0
    readonly property bool canRedo: root.redoStack.length > 0
    readonly property bool cropReady: root.tool === "crop" && root.cropDraft !== null && root.draftRect().width >= 4 && root.draftRect().height >= 4
    readonly property bool imageReady: img.status === Image.Ready
    readonly property string ocrProvider: GlobalConfig.aether.screenshotEditor.ocrProvider

    readonly property bool canOcr: {
        if (!root.imageReady)
            return false;
        if (root.ocrProvider === "local")
            return root.tesseractPath !== "" && root.ocrLangs !== "";
        return true;
    }

    readonly property rect fullRect: Qt.rect(0, 0, root.sourceWidth, root.sourceHeight)

    // Cropping shows the whole capture again so a second crop can grow past the first one;
    // with only the cropped view on screen there was no way to take the selection back out.
    readonly property rect viewRect: Qt.rect(root.viewX, root.viewY, root.viewWidth, root.viewHeight)

    readonly property real fitScale: root.viewRect.width > 0 ? Math.min(1, viewport.width / root.viewRect.width, viewport.height / root.viewRect.height) : 1
    readonly property real canvasOriginX: canvasClip.x + canvas.x
    readonly property real canvasOriginY: canvasClip.y + canvas.y
    readonly property real imageX: viewport.x + canvasClip.x
    readonly property real imageY: viewport.y + canvasClip.y
    readonly property real imageWidth: canvasClip.width
    readonly property real imageHeight: canvasClip.height
    readonly property real floatGap: Tokens.spacing.medium
    readonly property real belowY: root.imageY + root.imageHeight + root.floatGap
    readonly property real aboveY: root.imageY - toolbar.implicitHeight - root.floatGap
    readonly property real maxToolbarY: root.height - toolbar.implicitHeight - Tokens.padding.large

    signal closed

    function reset(): void {
        root.annotations = [];
        root.undoStack = [];
        root.redoStack = [];
        root.draft = null;
        root.cropDraft = null;
        root.penPoints = [];
        root.penTargetX = 0;
        root.penTargetY = 0;
        root.penSmoothX = 0;
        root.penSmoothY = 0;
        root.penSampleTime = 0;
        root.movingIndex = -1;
        root.movingAnnotation = null;
        root.hoverHit = -1;
        root.hoverHandle = "";
        root.selectedIndex = -1;
        root.dragMode = "";
        root.colourOpen = false;
        root.sizeOpen = false;
        root.effectBrush = false;
        root.shapeFill = false;
        root.eraserMode = "rect";
        root.shiftDown = false;
        root.eraseSnapshot = null;
        root.eraseChanged = false;
        root.tool = "pointer";
        root.textActive = false;
        root.panelOpen = false;
        root.ocrBusy = false;
        root.ocrText = "";
        root.translated = false;
        root.translatedText = "";
        root.translating = false;
        root.panelError = "";
        const w = root.sourceWidth || img.sourceSize.width;
        const h = root.sourceHeight || img.sourceSize.height;
        if (w > 0 && h > 0) {
            root.sourceWidth = w;
            root.sourceHeight = h;
        }
        root.cropRect = Qt.rect(0, 0, root.sourceWidth, root.sourceHeight);
        root.syncViewRect(false);
        root.forceActiveFocus();
    }

    function prepareImage(): void {
        const size = CUtils.imageSize(root.imagePath);
        if (size.width > 0 && size.height > 0) {
            root.sourceWidth = size.width;
            root.sourceHeight = size.height;
            root.cropRect = Qt.rect(0, 0, root.sourceWidth, root.sourceHeight);
            root.syncViewRect(false);
        }
    }

    function syncViewRect(animate: bool): void {
        const target = root.tool === "crop" ? root.fullRect : root.cropRect;
        if (!animate) {
            root.viewAnimate = false;
            root.viewX = target.x;
            root.viewY = target.y;
            root.viewWidth = target.width;
            root.viewHeight = target.height;
            root.viewAnimate = true;
            return;
        }
        root.viewAnimate = true;
        root.viewX = target.x;
        root.viewY = target.y;
        root.viewWidth = target.width;
        root.viewHeight = target.height;
    }

    function floatingOpacity(x: real, y: real, w: real, h: real, hovered: bool): real {
        const overlapsImage = x < root.imageX + root.imageWidth && x + w > root.imageX && y < root.imageY + root.imageHeight && y + h > root.imageY;
        if (!overlapsImage)
            return 1;
        return hovered && !input.pressed ? 1 : 0.55;
    }

    // Popovers stay above or below the toolbar, never beside it on the same row.
    function popupPosition(w: real, h: real): var {
        const gap = Tokens.spacing.small;
        const pad = Tokens.padding.large;
        const tb = toolbar;
        const imgX = root.imageX;
        const imgY = root.imageY;
        const imgW = root.imageWidth;
        const imgH = root.imageHeight;
        const candidates = [
            {
                x: tb.x + (tb.width - w) / 2,
                y: tb.y - h - gap
            },
            {
                x: tb.x + (tb.width - w) / 2,
                y: tb.y + tb.height + gap
            }
        ];

        let best = null;
        for (const c of candidates) {
            if (c.x < pad - 0.5 || c.y < pad - 0.5 || c.x + w > root.width - pad + 0.5 || c.y + h > root.height - pad + 0.5)
                continue;
            if (c.x < tb.x + tb.width && c.x + w > tb.x && c.y < tb.y + tb.height && c.y + h > tb.y)
                continue;
            const ox = Math.max(0, Math.min(c.x + w, imgX + imgW) - Math.max(c.x, imgX));
            const oy = Math.max(0, Math.min(c.y + h, imgY + imgH) - Math.max(c.y, imgY));
            const overlap = ox * oy;
            const dist = Math.abs(c.y + h / 2 - (tb.y + tb.height / 2));
            if (!best || overlap < best.overlap - 0.5 || (Math.abs(overlap - best.overlap) <= 0.5 && dist < best.dist)) {
                best = {
                    x: c.x,
                    y: c.y,
                    overlap: overlap,
                    dist: dist
                };
            }
        }

        if (best)
            return {
                x: best.x,
                y: best.y
            };

        return {
            x: Math.max(pad, Math.min(root.width - w - pad, tb.x + (tb.width - w) / 2)),
            y: Math.max(pad, Math.min(root.height - h - pad, tb.y - h - gap))
        };
    }

    function toImage(px: real, py: real): var {
        const x = (px - root.canvasOriginX) / canvas.scale;
        const y = (py - root.canvasOriginY) / canvas.scale;
        return {
            x: Math.max(root.viewRect.x, Math.min(root.viewRect.x + root.viewRect.width, x)),
            y: Math.max(root.viewRect.y, Math.min(root.viewRect.y + root.viewRect.height, y))
        };
    }

    function shapeDraft(x1: real, y1: real, x2: real, y2: real): var {
        if (root.shiftDown && (root.tool === "line" || root.tool === "arrow")) {
            const dx = x2 - x1;
            const dy = y2 - y1;
            const length = Math.hypot(dx, dy);
            const angle = Math.round(Math.atan2(dy, dx) / (Math.PI / 4)) * (Math.PI / 4);
            x2 = x1 + Math.cos(angle) * length;
            y2 = y1 + Math.sin(angle) * length;
        } else if (root.shiftDown && (root.tool === "rect" || root.tool === "ellipse" || root.tool === "triangle" || root.tool === "mosaic" || root.tool === "blur" || (root.tool === "eraser" && root.eraserMode === "rect"))) {
            const side = Math.max(Math.abs(x2 - x1), Math.abs(y2 - y1));
            x2 = x1 + (x2 < x1 ? -side : side);
            y2 = y1 + (y2 < y1 ? -side : side);
        }

        const x = Math.min(x1, x2);
        const y = Math.min(y1, y2);
        const w = Math.abs(x2 - x1);
        const h = Math.abs(y2 - y1);

        if (root.tool === "eraser" && root.eraserMode === "rect")
            return {
                type: "eraser",
                rect: true,
                x,
                y,
                w,
                h,
                stroke: 2 / Math.max(0.01, canvas.scale)
            };

        if (root.tool === "mosaic" || root.tool === "blur")
            return {
                type: root.tool,
                x,
                y,
                w,
                h,
                block: root.blockSize
            };

        if (root.tool === "ellipse" || root.tool === "triangle") {
            const pad = root.strokeWidth;
            return {
                type: root.tool,
                x: x - pad,
                y: y - pad,
                w: w + pad * 2,
                h: h + pad * 2,
                stroke: root.strokeWidth,
                colour: root.drawingColour(),
                filled: root.shapeFill
            };
        }

        if (root.tool === "line") {
            const pad = root.strokeWidth * 2;
            return {
                type: "line",
                x: x - pad,
                y: y - pad,
                w: w + pad * 2,
                h: h + pad * 2,
                x1,
                y1,
                x2,
                y2,
                stroke: root.strokeWidth,
                colour: root.drawingColour()
            };
        }

        if (root.tool === "arrow") {
            const pad = root.strokeWidth * 3;
            return {
                type: "arrow",
                x: x - pad,
                y: y - pad,
                w: w + pad * 2,
                h: h + pad * 2,
                x1,
                y1,
                x2,
                y2,
                stroke: root.strokeWidth,
                colour: root.drawingColour()
            };
        }

        return {
            type: "rect",
            x,
            y,
            w,
            h,
            stroke: root.strokeWidth,
            colour: root.drawingColour(),
            filled: root.shapeFill
        };
    }

    function penDraft(points: var): var {
        let minX = Infinity;
        let minY = Infinity;
        let maxX = -Infinity;
        let maxY = -Infinity;
        for (let i = 0; i < points.length; i += 2) {
            minX = Math.min(minX, points[i]);
            maxX = Math.max(maxX, points[i]);
            minY = Math.min(minY, points[i + 1]);
            maxY = Math.max(maxY, points[i + 1]);
        }

        const pad = root.strokeWidth * 2;
        const x = minX - pad;
        const y = minY - pad;
        const local = [];
        for (let i = 0; i < points.length; i += 2) {
            local.push(points[i] - x);
            local.push(points[i + 1] - y);
        }

        const draft = {
            type: root.tool === "highlighter" || root.tool === "eraser" || root.tool === "mosaic" || root.tool === "blur" ? root.tool : "pen",
            x,
            y,
            w: maxX - minX + pad * 2,
            h: maxY - minY + pad * 2,
            points: local,
            stroke: root.strokeWidth,
            colour: root.drawingColour()
        };
        if (root.tool === "mosaic" || root.tool === "blur") {
            draft.brush = true;
            draft.block = root.blockSize;
        }
        return draft;
    }

    function selectionAnnotation(): var {
        const index = root.selectedIndex;
        if (index < 0 || index >= root.annotations.length)
            return null;
        return root.movingIndex === index && root.draft !== null ? root.draft : root.annotations[index];
    }

    function toLocal(a: var, px: real, py: real): var {
        const cx = a.x + a.w / 2;
        const cy = a.y + a.h / 2;
        const scale = a.scale ?? 1;
        const rad = -(a.angle ?? 0) * Math.PI / 180;
        const dx = (px - cx) / scale;
        const dy = (py - cy) / scale;
        return {
            x: cx + dx * Math.cos(rad) - dy * Math.sin(rad),
            y: cy + dx * Math.sin(rad) + dy * Math.cos(rad)
        };
    }

    function transformPoint(a: var, x: real, y: real): var {
        const cx = a.x + a.w / 2;
        const cy = a.y + a.h / 2;
        const scale = a.scale ?? 1;
        const rad = (a.angle ?? 0) * Math.PI / 180;
        const dx = (x - cx) * scale;
        const dy = (y - cy) * scale;
        return {
            x: cx + dx * Math.cos(rad) - dy * Math.sin(rad),
            y: cy + dx * Math.sin(rad) + dy * Math.cos(rad)
        };
    }

    function pointSegmentDistance(px: real, py: real, x1: real, y1: real, x2: real, y2: real): real {
        const dx = x2 - x1;
        const dy = y2 - y1;
        const len2 = dx * dx + dy * dy;
        if (len2 <= 0)
            return Math.hypot(px - x1, py - y1);
        const t = Math.max(0, Math.min(1, ((px - x1) * dx + (py - y1) * dy) / len2));
        return Math.hypot(px - (x1 + t * dx), py - (y1 + t * dy));
    }

    function segmentsIntersect(ax: real, ay: real, bx: real, by: real, cx: real, cy: real, dx: real, dy: real): bool {
        const d1 = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax);
        const d2 = (bx - ax) * (dy - ay) - (by - ay) * (dx - ax);
        const d3 = (dx - cx) * (ay - cy) - (dy - cy) * (ax - cx);
        const d4 = (dx - cx) * (by - cy) - (dy - cy) * (bx - cx);
        return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0));
    }

    function segmentDistance(ax: real, ay: real, bx: real, by: real, cx: real, cy: real, dx: real, dy: real): real {
        if (segmentsIntersect(ax, ay, bx, by, cx, cy, dx, dy))
            return 0;
        return Math.min(pointSegmentDistance(ax, ay, cx, cy, dx, dy), pointSegmentDistance(bx, by, cx, cy, dx, dy), pointSegmentDistance(cx, cy, ax, ay, bx, by), pointSegmentDistance(dx, dy, ax, ay, bx, by));
    }

    function pointInRect(px: real, py: real, x: real, y: real, w: real, h: real): bool {
        return px >= x && px <= x + w && py >= y && py <= y + h;
    }

    function pointRectDistance(px: real, py: real, x: real, y: real, w: real, h: real): real {
        const dx = Math.max(x - px, 0, px - (x + w));
        const dy = Math.max(y - py, 0, py - (y + h));
        return Math.hypot(dx, dy);
    }

    function pointInPolygon(poly: var, px: real, py: real): bool {
        let inside = false;
        for (let i = 0, j = poly.length - 1; i < poly.length; j = i++) {
            const xi = poly[i][0], yi = poly[i][1];
            const xj = poly[j][0], yj = poly[j][1];
            if (((yi > py) !== (yj > py)) && (px < (xj - xi) * (py - yi) / (yj - yi || 0.000001) + xi))
                inside = !inside;
        }
        return inside;
    }

    function polygonIntersectsRect(poly: var, x: real, y: real, w: real, h: real): bool {
        const corners = [[x, y], [x + w, y], [x + w, y + h], [x, y + h]];
        for (const c of corners)
            if (root.pointInPolygon(poly, c[0], c[1]))
                return true;
        for (const p of poly)
            if (root.pointInRect(p[0], p[1], x, y, w, h))
                return true;
        for (let i = 0; i < poly.length; i++) {
            const p = poly[i];
            const q = poly[(i + 1) % poly.length];
            for (let j = 0; j < 4; j++) {
                const c = corners[j];
                const d = corners[(j + 1) % 4];
                if (root.segmentsIntersect(p[0], p[1], q[0], q[1], c[0], c[1], d[0], d[1]))
                    return true;
            }
        }
        return false;
    }

    function markArea(a: var): bool {
        return a.type === "text" || a.type === "number" || ((a.type === "mosaic" || a.type === "blur") && a.brush !== true) || a.type === "eraser";
    }

    function markStrokeWidth(a: var): real {
        if (a.type === "rect" || a.type === "ellipse" || a.type === "triangle" || a.type === "line" || a.type === "arrow" || a.type === "pen" || a.type === "highlighter" || ((a.type === "mosaic" || a.type === "blur") && a.brush === true))
            return a.stroke ?? 0;
        return 0;
    }

    function markSegments(a: var): var {
        const out = [];
        const x = a.x;
        const y = a.y;
        const w = a.w;
        const h = a.h;
        if (a.type === "line" || a.type === "arrow") {
            out.push([a.x1, a.y1, a.x2, a.y2]);
        } else if (a.type === "rect") {
            out.push([x, y, x + w, y], [x + w, y, x + w, y + h], [x + w, y + h, x, y + h], [x, y + h, x, y]);
        } else if (a.type === "ellipse") {
            const rx = Math.max(0, w / 2 - a.stroke);
            const ry = Math.max(0, h / 2 - a.stroke);
            const cx = x + w / 2;
            const cy = y + h / 2;
            let px = cx + rx;
            let py = cy;
            for (let i = 1; i <= 32; i++) {
                const t = i / 32 * Math.PI * 2;
                const nx = cx + rx * Math.cos(t);
                const ny = cy + ry * Math.sin(t);
                out.push([px, py, nx, ny]);
                px = nx;
                py = ny;
            }
        } else if (a.type === "triangle") {
            const s = a.stroke ?? 0;
            const p0x = x + w / 2, p0y = y + s;
            const p1x = x + w - s, p1y = y + h - s;
            const p2x = x + s, p2y = y + h - s;
            out.push([p0x, p0y, p1x, p1y], [p1x, p1y, p2x, p2y], [p2x, p2y, p0x, p0y]);
        } else if (a.points !== undefined) {
            const pts = a.points;
            if (pts.length === 2)
                out.push([x + pts[0], y + pts[1], x + pts[0], y + pts[1]]);
            for (let i = 2; i < pts.length; i += 2)
                out.push([x + pts[i - 2], y + pts[i - 1], x + pts[i], y + pts[i + 1]]);
        }
        return out;
    }

    function markWorldBounds(a: var): var {
        const corners = [[a.x, a.y], [a.x + a.w, a.y], [a.x + a.w, a.y + a.h], [a.x, a.y + a.h]];
        let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
        for (const c of corners) {
            const p = root.transformPoint(a, c[0], c[1]);
            minX = Math.min(minX, p.x);
            minY = Math.min(minY, p.y);
            maxX = Math.max(maxX, p.x);
            maxY = Math.max(maxY, p.y);
        }
        const pad = root.markStrokeWidth(a) / 2 + 2;
        return [minX - pad, minY - pad, maxX + pad, maxY + pad];
    }

    function strokeHitsMark(a: var, points: var, radius: real): bool {
        const scale = a.scale ?? 1;
        const localRadius = radius / Math.max(0.01, scale);
        const lp = [];
        for (let i = 0; i < points.length; i += 2) {
            const p = root.toLocal(a, points[i], points[i + 1]);
            lp.push(p.x, p.y);
        }
        if (root.markArea(a)) {
            for (let i = 0; i < lp.length; i += 2) {
                if (root.pointInRect(lp[i], lp[i + 1], a.x, a.y, a.w, a.h) || root.pointRectDistance(lp[i], lp[i + 1], a.x, a.y, a.w, a.h) <= localRadius)
                    return true;
            }
            const corners = [[a.x, a.y], [a.x + a.w, a.y], [a.x + a.w, a.y + a.h], [a.x, a.y + a.h]];
            for (let i = 2; i < lp.length; i += 2) {
                for (let j = 0; j < 4; j++) {
                    const c = corners[j];
                    const d = corners[(j + 1) % 4];
                    if (root.segmentDistance(lp[i - 2], lp[i - 1], lp[i], lp[i + 1], c[0], c[1], d[0], d[1]) <= localRadius)
                        return true;
                }
            }
            return false;
        }
        const segments = root.markSegments(a);
        const tolerance = localRadius + root.markStrokeWidth(a) / 2 + 0.5;
        if (lp.length === 2) {
            for (const seg of segments)
                if (root.pointSegmentDistance(lp[0], lp[1], seg[0], seg[1], seg[2], seg[3]) <= tolerance)
                    return true;
            return false;
        }
        for (let i = 2; i < lp.length; i += 2) {
            for (const seg of segments) {
                if (root.segmentDistance(lp[i - 2], lp[i - 1], lp[i], lp[i + 1], seg[0], seg[1], seg[2], seg[3]) <= tolerance)
                    return true;
            }
        }
        return false;
    }

    function polygonHitsMark(a: var, poly: var): bool {
        if (root.markArea(a))
            return root.polygonIntersectsRect(poly, a.x, a.y, a.w, a.h);
        const segments = root.markSegments(a);
        const tolerance = root.markStrokeWidth(a) / 2 + 0.5;
        for (const p of poly)
            if (segments.length === 0)
                return false;
        for (let i = 0; i < poly.length; i++) {
            const p = poly[i];
            const q = poly[(i + 1) % poly.length];
            for (const seg of segments) {
                if (root.pointInPolygon(poly, seg[0], seg[1]) || root.pointInPolygon(poly, seg[2], seg[3]))
                    return true;
                if (root.segmentDistance(p[0], p[1], q[0], q[1], seg[0], seg[1], seg[2], seg[3]) <= tolerance)
                    return true;
            }
        }
        return false;
    }

    function eraseWithStroke(points: var, radius: real): void {
        if (root.eraseSnapshot === null || points.length < 2)
            return;
        let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
        for (let i = 0; i < points.length; i += 2) {
            minX = Math.min(minX, points[i]);
            maxX = Math.max(maxX, points[i]);
            minY = Math.min(minY, points[i + 1]);
            maxY = Math.max(maxY, points[i + 1]);
        }
        const kept = [];
        let changed = false;
        for (const a of root.annotations) {
            const b = root.markWorldBounds(a);
            const hit = b[0] <= maxX + radius && b[2] >= minX - radius && b[1] <= maxY + radius && b[3] >= minY - radius && root.strokeHitsMark(a, points, radius);
            if (hit)
                changed = true;
            else
                kept.push(a);
        }
        if (!changed)
            return;
        root.eraseChanged = true;
        root.selectedIndex = -1;
        root.annotations = kept;
    }

    function eraseWithRect(x: real, y: real, w: real, h: real): void {
        if (root.eraseSnapshot === null || w <= 0 || h <= 0)
            return;
        const kept = [];
        let changed = false;
        const corners = [[x, y], [x + w, y], [x + w, y + h], [x, y + h]];
        for (const a of root.annotations) {
            let poly;
            if (a.angle || (a.scale ?? 1) !== 1) {
                poly = [];
                for (const c of corners) {
                    const q = root.toLocal(a, c[0], c[1]);
                    poly.push([q.x, q.y]);
                }
            } else {
                poly = corners;
            }
            if (root.polygonHitsMark(a, poly))
                changed = true;
            else
                kept.push(a);
        }
        if (!changed)
            return;
        root.eraseChanged = true;
        root.selectedIndex = -1;
        root.annotations = kept;
    }

    function handleAt(px: real, py: real): string {
        const a = root.selectionAnnotation();
        if (!a || root.tool !== "pointer")
            return "";
        const tolerance = 11 / Math.max(0.01, canvas.scale);
        const corners = [[a.x, a.y], [a.x + a.w, a.y], [a.x, a.y + a.h], [a.x + a.w, a.y + a.h]];
        for (const corner of corners) {
            const c = root.transformPoint(a, corner[0], corner[1]);
            if (Math.hypot(px - c.x, py - c.y) <= tolerance)
                return "resize";
        }
        const scale = a.scale ?? 1;
        const offset = 28 / Math.max(0.01, canvas.scale) / scale;
        const rotate = root.transformPoint(a, a.x + a.w / 2, a.y - offset);
        if (Math.hypot(px - rotate.x, py - rotate.y) <= tolerance)
            return "rotate";
        return "";
    }

    function hitTest(px: real, py: real): int {
        for (let i = root.annotations.length - 1; i >= 0; i--) {
            const a = root.annotations[i];
            if (a.type === "eraser" || a.brush === true)
                continue;
            const p = root.toLocal(a, px, py);
            if (p.x >= a.x && p.x <= a.x + a.w && p.y >= a.y && p.y <= a.y + a.h)
                return i;
        }
        return -1;
    }

    function nextNumber(): int {
        let next = 1;
        for (const a of root.annotations)
            if (a.type === "number" && a.number >= next)
                next = a.number + 1;
        return next;
    }

    function drawingColour(): string {
        const alpha = Math.round(Math.max(0, Math.min(1, root.colourAlpha)) * 255).toString(16).padStart(2, "0");
        return root.colour.length === 7 ? `#${alpha}${root.colour.slice(1)}` : root.colour;
    }

    function contrastInk(hex: string): string {
        if (!hex || hex.length < 7)
            return "#ffffff";
        const r = parseInt(hex.slice(1, 3), 16);
        const g = parseInt(hex.slice(3, 5), 16);
        const b = parseInt(hex.slice(5, 7), 16);
        return r * 299 + g * 587 + b * 114 > 160000 ? "#141923" : "#ffffff";
    }

    function addNumber(px: real, py: real): void {
        const number = root.nextNumber();
        const digits = String(number).length;
        const size = root.textSize;
        const radius = Math.max(size * 0.7, size * (digits * 0.32 + 0.25));
        root.commit({
            type: "number",
            x: px - radius,
            y: py - radius,
            w: radius * 2,
            h: radius * 2,
            number,
            size,
            ink: root.contrastInk(root.colour),
            colour: root.drawingColour()
        });
    }

    function adjustSize(delta: real): void {
        if (root.isTextTool)
            root.textSize = Math.max(12, Math.min(120, Math.round(root.textSize + delta * 2)));
        else
            root.strokeWidth = Math.max(1, Math.min(64, root.strokeWidth + delta));
    }

    function movedAnnotation(annotation: var, dx: real, dy: real): var {
        const clampedX = Math.max(-annotation.x, Math.min(root.fullRect.width - (annotation.x + annotation.w), dx));
        const clampedY = Math.max(-annotation.y, Math.min(root.fullRect.height - (annotation.y + annotation.h), dy));
        const moved = Object.assign({}, annotation, {
            x: annotation.x + clampedX,
            y: annotation.y + clampedY
        });

        if (annotation.x1 !== undefined) {
            moved.x1 = annotation.x1 + clampedX;
            moved.y1 = annotation.y1 + clampedY;
            moved.x2 = annotation.x2 + clampedX;
            moved.y2 = annotation.y2 + clampedY;
        }

        return moved;
    }

    function begin(px: real, py: real): void {
        root.sizeOpen = false;
        if (root.textActive) {
            root.commitText();
            return;
        }

        const p = root.toImage(px, py);
        if (root.tool === "eraser" && root.eraserMode === "mark") {
            root.eraseSnapshot = root.snapshot();
            root.eraseChanged = false;
            root.penPoints = [p.x, p.y];
            root.eraseWithStroke(root.penPoints, 6 / Math.max(0.01, canvas.scale));
            return;
        }

        if (root.tool === "crop") {
            root.cropDraft = {
                x1: p.x,
                y1: p.y,
                x2: p.x,
                y2: p.y
            };
        } else if (root.tool === "text") {
            root.textX = p.x;
            root.textY = p.y;
            root.textActive = true;
            textInput.text = "";
            textInput.forceActiveFocus();
        } else if (root.tool === "number") {
            root.addNumber(p.x, p.y);
        } else if (root.isBrushTool) {
            root.penTargetX = p.x;
            root.penTargetY = p.y;
            root.penSmoothX = p.x;
            root.penSmoothY = p.y;
            root.penSampleTime = Date.now();
            root.penPoints = [p.x, p.y];
            root.draft = root.penDraft(root.penPoints);
        } else if (root.tool === "pointer") {
            const handle = root.handleAt(p.x, p.y);
            if (handle !== "") {
                const a = root.selectionAnnotation();
                root.movingIndex = root.selectedIndex;
                root.movingAnnotation = a;
                root.dragMode = handle;
                root.moveX = p.x;
                root.moveY = p.y;
                if (handle === "rotate") {
                    root.dragStartAngle = a.angle ?? 0;
                    root.dragRefAngle = Math.atan2(p.y - (a.y + a.h / 2), p.x - (a.x + a.w / 2));
                } else {
                    root.dragStartScale = a.scale ?? 1;
                    root.dragRefDist = Math.max(1, Math.hypot(p.x - (a.x + a.w / 2), p.y - (a.y + a.h / 2)));
                }
                return;
            }
            const hit = root.hitTest(p.x, p.y);
            if (hit >= 0) {
                root.selectedIndex = hit;
                root.movingIndex = hit;
                root.movingAnnotation = root.annotations[hit];
                root.dragMode = "move";
                root.moveX = p.x;
                root.moveY = p.y;
            } else {
                root.selectedIndex = -1;
            }
        } else if (root.tool !== "pointer") {
            root.dragX = p.x;
            root.dragY = p.y;
            root.draft = root.shapeDraft(p.x, p.y, p.x, p.y);
        }
    }

    function move(px: real, py: real): void {
        const p = root.toImage(px, py);
        if (root.tool === "eraser" && root.eraserMode === "mark") {
            const n = root.penPoints.length;
            if (n >= 2) {
                const segment = [root.penPoints[n - 2], root.penPoints[n - 1], p.x, p.y];
                root.eraseWithStroke(segment, 6 / Math.max(0.01, canvas.scale));
            }
            root.penPoints = [p.x, p.y];
            return;
        }
        if (root.tool === "pointer" && root.movingIndex >= 0) {
            const a = root.movingAnnotation;
            if (root.dragMode === "rotate") {
                const cx = a.x + a.w / 2;
                const cy = a.y + a.h / 2;
                let angle = root.dragStartAngle + (Math.atan2(p.y - cy, p.x - cx) - root.dragRefAngle) * 180 / Math.PI;
                if (root.shiftDown)
                    angle = Math.round(angle / 15) * 15;
                root.draft = Object.assign({}, a, {
                    angle
                });
            } else if (root.dragMode === "resize") {
                const cx = a.x + a.w / 2;
                const cy = a.y + a.h / 2;
                const ratio = Math.hypot(p.x - cx, p.y - cy) / root.dragRefDist;
                root.draft = Object.assign({}, a, {
                    scale: Math.max(0.1, Math.min(12, root.dragStartScale * ratio))
                });
            } else {
                root.draft = root.movedAnnotation(a, p.x - root.moveX, p.y - root.moveY);
            }
        } else if (root.tool === "crop" && root.cropDraft !== null) {
            root.cropDraft = {
                x1: root.cropDraft.x1,
                y1: root.cropDraft.y1,
                x2: p.x,
                y2: p.y
            };
        } else if (root.isBrushTool && root.penPoints.length > 0) {
            root.updatePen(p.x, p.y);
        } else if (root.draft !== null) {
            root.draft = root.shapeDraft(root.dragX, root.dragY, p.x, p.y);
        }
    }

    function updatePen(x: real, y: real): void {
        const now = Date.now();
        const dt = Math.max(1, Math.min(50, now - root.penSampleTime));
        root.penSampleTime = now;
        root.penTargetX = x;
        root.penTargetY = y;

        const scale = Math.max(0.01, canvas.scale);
        // Time-based easing keeps the stabilizer identical at 60 Hz and high-polling mice.
        const alpha = 1 - Math.exp(-dt / root.penStabilizerTau);
        root.penSmoothX += (x - root.penSmoothX) * alpha;
        root.penSmoothY += (y - root.penSmoothY) * alpha;

        // Cap the trailing distance on fast flicks so the stroke does not lag far behind.
        const maxLag = root.penMaxLag / scale;
        const lag = Math.hypot(x - root.penSmoothX, y - root.penSmoothY);
        if (lag > maxLag) {
            root.penSmoothX = x - (x - root.penSmoothX) * maxLag / lag;
            root.penSmoothY = y - (y - root.penSmoothY) * maxLag / lag;
        }

        // Drop micro-jitter below the dead zone instead of adding points to the stroke.
        const n = root.penPoints.length;
        const step = root.penMinStep / scale;
        if (Math.hypot(root.penSmoothX - root.penPoints[n - 2], root.penSmoothY - root.penPoints[n - 1]) >= step) {
            root.penPoints.push(root.penSmoothX, root.penSmoothY);
            root.draft = root.penDraft(root.penPoints);
        }
    }

    function finishPen(): void {
        const n = root.penPoints.length;
        if (n < 2)
            return;
        const scale = Math.max(0.01, canvas.scale);
        if (Math.hypot(root.penTargetX - root.penPoints[n - 2], root.penTargetY - root.penPoints[n - 1]) > 0.5 / scale) {
            root.penPoints.push(root.penTargetX, root.penTargetY);
            root.draft = root.penDraft(root.penPoints);
        }
    }

    function finish(): void {
        if (root.tool === "crop") {
            const r = root.draftRect();
            if (r.width < 4 || r.height < 4) {
                // A click, not a drag: keep the current selection on screen instead of
                // replacing it with an empty one.
                root.cropDraft = root.cropRect.width > 0 ? {
                    x1: root.cropRect.x,
                    y1: root.cropRect.y,
                    x2: root.cropRect.x + root.cropRect.width,
                    y2: root.cropRect.y + root.cropRect.height
                } : null;
            }
            return;
        }

        if (root.tool === "pointer") {
            if (root.movingIndex >= 0) {
                const index = root.movingIndex;
                const moved = root.draft;
                const original = root.annotations[index];
                root.movingIndex = -1;
                root.movingAnnotation = null;
                root.dragMode = "";
                root.draft = null;

                if (moved !== null && original !== undefined && (moved.x !== original.x || moved.y !== original.y || (moved.angle ?? 0) !== (original.angle ?? 0) || (moved.scale ?? 1) !== (original.scale ?? 1))) {
                    root.pushUndo();
                    const next = root.annotations.slice();
                    next[index] = moved;
                    root.annotations = next;
                }
            }
            return;
        }

        if (root.tool === "eraser") {
            if (root.eraserMode === "mark") {
                if (root.eraseChanged && root.eraseSnapshot !== null) {
                    root.undoStack = root.undoStack.concat([root.eraseSnapshot]).slice(-100);
                    root.redoStack = [];
                }
                root.eraseSnapshot = null;
                root.eraseChanged = false;
                root.penPoints = [];
                return;
            }
            if (root.eraserMode === "brush" && root.draft !== null)
                root.finishPen();
            if (root.draft === null)
                return;
            const d = root.draft;
            root.draft = null;
            root.penPoints = [];
            root.penTargetX = 0;
            root.penTargetY = 0;
            root.penSmoothX = 0;
            root.penSmoothY = 0;
            root.penSampleTime = 0;
            if (d.rect === true) {
                if (d.w < 4 || d.h < 4)
                    return;
            } else if (d.points === undefined || d.points.length < 4) {
                return;
            }
            root.commit(d);
            return;
        }

        if (root.isBrushTool && root.draft !== null)
            root.finishPen();

        if (root.draft === null)
            return;

        const d = root.draft;
        root.draft = null;
        root.penPoints = [];
        root.penTargetX = 0;
        root.penTargetY = 0;
        root.penSmoothX = 0;
        root.penSmoothY = 0;
        root.penSampleTime = 0;

        if (d.type === "rect" || ((d.type === "mosaic" || d.type === "blur") && d.brush !== true) || d.type === "ellipse" || d.type === "triangle") {
            if (d.w < 4 || d.h < 4)
                return;
        } else if (d.type === "arrow" || d.type === "line") {
            if (Math.hypot(d.x2 - d.x1, d.y2 - d.y1) < 6)
                return;
        } else if (d.points !== undefined && d.points.length < 4) {
            return;
        }

        root.commit(d);
    }

    function snapshot(): var {
        const r = root.cropRect;
        return {
            annotations: root.annotations.slice(),
            // Plain numbers, not the live rect value: assigning cropRect later must not rewrite history.
            crop: {
                x: r.x,
                y: r.y,
                width: r.width,
                height: r.height
            }
        };
    }

    function pushUndo(): void {
        root.undoStack = root.undoStack.concat([root.snapshot()]).slice(-100);
        root.redoStack = [];
    }

    function commit(annotation: var): void {
        root.pushUndo();
        root.selectedIndex = -1;
        root.annotations = root.annotations.concat([annotation]);
    }

    function deleteSelected(): void {
        const index = root.selectedIndex;
        if (index < 0 || index >= root.annotations.length)
            return;
        root.pushUndo();
        const next = root.annotations.slice();
        next.splice(index, 1);
        root.annotations = next;
        root.selectedIndex = -1;
        root.movingIndex = -1;
        root.movingAnnotation = null;
        root.dragMode = "";
        root.draft = null;
    }

    function undo(): void {
        if (!root.canUndo)
            return;

        const state = root.undoStack[root.undoStack.length - 1];
        root.undoStack = root.undoStack.slice(0, -1);
        root.redoStack = root.redoStack.concat([root.snapshot()]);
        root.annotations = state.annotations;
        root.cropRect = Qt.rect(state.crop.x, state.crop.y, state.crop.width, state.crop.height);
        root.selectedIndex = -1;
        root.syncViewRect(true);
    }

    function redo(): void {
        if (!root.canRedo)
            return;

        const state = root.redoStack[root.redoStack.length - 1];
        root.redoStack = root.redoStack.slice(0, -1);
        root.undoStack = root.undoStack.concat([root.snapshot()]);
        root.annotations = state.annotations;
        root.cropRect = Qt.rect(state.crop.x, state.crop.y, state.crop.width, state.crop.height);
        root.selectedIndex = -1;
        root.syncViewRect(true);
    }

    function selectTool(name: string): void {
        root.sizeOpen = false;
        root.selectedIndex = -1;
        root.eraseSnapshot = null;
        root.eraseChanged = false;
        const next = root.tool === name ? "pointer" : name;
        if (next === "mosaic" || next === "blur" || next === "eraser")
            root.colourOpen = false;
        if (next === "crop" && root.cropRect.width > 0) {
            root.cropDraft = {
                x1: root.cropRect.x,
                y1: root.cropRect.y,
                x2: root.cropRect.x + root.cropRect.width,
                y2: root.cropRect.y + root.cropRect.height
            };
        } else {
            root.cropDraft = null;
        }

        root.tool = next;
        root.draft = null;
        root.commitText();
        root.syncViewRect(true);
    }

    function commitText(): void {
        if (!root.textActive)
            return;

        const value = textInput.text.trim();
        const width = textInput.implicitWidth / canvas.scale;
        const height = textInput.implicitHeight / canvas.scale;
        root.textActive = false;
        textInput.text = "";

        if (value)
            root.commit({
                type: "text",
                x: root.textX,
                y: root.textY,
                w: width,
                h: height,
                text: value,
                size: root.textSize,
                colour: root.drawingColour()
            });
    }

    function cancelText(): void {
        root.textActive = false;
        textInput.text = "";
    }

    function draftRect(): rect {
        const d = root.cropDraft;
        if (d === null)
            return Qt.rect(0, 0, 0, 0);
        return Qt.rect(Math.min(d.x1, d.x2), Math.min(d.y1, d.y2), Math.abs(d.x2 - d.x1), Math.abs(d.y2 - d.y1));
    }

    function applyCrop(): void {
        const r = root.draftRect();
        root.cropDraft = null;
        root.tool = "pointer";

        if (r.width >= 4 && r.height >= 4) {
            root.pushUndo();
            root.cropRect = Qt.rect(Math.round(r.x), Math.round(r.y), Math.round(r.width), Math.round(r.height));
        }
        root.syncViewRect(true);
    }

    function previousCropTarget(): var {
        const cur = root.cropRect;
        for (let i = root.undoStack.length - 1; i >= 0; i--) {
            const c = root.undoStack[i].crop;
            if (c.x !== cur.x || c.y !== cur.y || c.width !== cur.width || c.height !== cur.height) {
                return {
                    x: c.x,
                    y: c.y,
                    width: c.width,
                    height: c.height
                };
            }
        }
        const full = root.fullRect;
        return {
            x: full.x,
            y: full.y,
            width: full.width,
            height: full.height
        };
    }

    function cancelCrop(): void {
        root.cropDraft = null;
        root.tool = "pointer";
        const cur = root.cropRect;
        const full = root.fullRect;
        if (cur.x !== full.x || cur.y !== full.y || cur.width !== full.width || cur.height !== full.height) {
            const prev = root.previousCropTarget();
            root.pushUndo();
            root.cropRect = Qt.rect(prev.x, prev.y, prev.width, prev.height);
        }
        root.syncViewRect(true);
    }

    function tempPath(kind: string): string {
        return `${Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"}/aether/editor-${kind}-${Date.now()}.png`;
    }

    function screenshotsDir(): string {
        const configured = Quickshell.env("AETHER_SCREENSHOTS_DIR");
        if (configured)
            return configured;

        const pictures = Quickshell.env("XDG_PICTURES_DIR") || `${Quickshell.env("HOME")}/Pictures`;
        return `${pictures}/Screenshots`;
    }

    function timestamp(): string {
        const d = new Date();
        const pad = n => (n < 10 ? "0" : "") + n;
        return `${d.getFullYear()}${pad(d.getMonth() + 1)}${pad(d.getDate())}-${pad(d.getHours())}${pad(d.getMinutes())}${pad(d.getSeconds())}`;
    }

    function copyImage(): void {
        if (!root.imageReady)
            return;

        const path = root.tempPath("copy");
        CUtils.saveItemPixels(canvas, "file://" + path, root.cropRect, saved => {
            Quickshell.execDetached(["sh", "-c", 'wl-copy --type image/png < "$1"', "sh", saved]);
            Toaster.toast(Tr.tr("Screenshot copied"), Tr.tr("Copied to clipboard"), "content_copy");
            root.closed();
        }, () => Toaster.toast(Tr.tr("Screenshot editor"), Tr.tr("Failed to save the image"), "error"));
    }

    function saveImage(): void {
        if (!root.imageReady)
            return;

        const path = `${root.screenshotsDir()}/aether-${root.timestamp()}.png`;
        CUtils.saveItemPixels(canvas, "file://" + path, root.cropRect, saved => {
            Toaster.toast(Tr.tr("Screenshot saved"), Tr.tr("Saved to %1").arg(saved), "save");
            root.closed();
        }, () => Toaster.toast(Tr.tr("Screenshot editor"), Tr.tr("Failed to save the image"), "error"));
    }

    function copyText(): void {
        const value = root.translated ? root.translatedText : root.ocrText;
        if (!value)
            return;

        Quickshell.execDetached(["sh", "-c", 'printf %s "$1" | wl-copy', "sh", value]);
        Toaster.toast(Tr.tr("Copied to clipboard"), value, "content_copy");
    }

    function startOcr(): void {
        if (!root.canOcr || root.ocrBusy)
            return;

        root.panelOpen = true;
        root.ocrBusy = true;
        root.panelError = "";
        root.ocrText = "";
        root.translated = false;
        root.translatedText = "";

        const provider = root.ocrProvider;
        root.pendingOcrProvider = provider;
        const path = root.tempPath("ocr");
        CUtils.saveItemPixels(canvas, "file://" + path, root.cropRect, saved => {
            if (provider === "local") {
                ocrProcess.command = ["tesseract", saved, "stdout", "-l", root.ocrLangs];
                ocrProcess.running = true;
            } else {
                base64Process.command = ["base64", "-w0", saved];
                base64Process.running = true;
            }
        }, () => {
            root.finishOcr(Tr.tr("Failed to save the image"), "");
        });
    }

    function finishOcr(error: string, text: string): void {
        root.ocrBusy = false;
        root.ocrText = text;
        root.panelError = error !== "" ? error : text === "" ? Tr.tr("No text found") : "";
    }

    function failOcr(message: string): void {
        root.finishOcr(Tr.tr("OCR request failed: %1").arg(message), "");
    }

    function ocrLanguage(): string {
        const configured = GlobalConfig.aether.screenshotEditor.ocrLanguage;
        if (configured !== "")
            return configured;
        return (Quickshell.env("LANG") || "").toLowerCase().startsWith("zh") ? "chs" : "eng";
    }

    function activeAiProvider(): string {
        return GlobalConfig.ai.activeProvider || "ollama";
    }

    function activeAiModel(provider: string): string {
        if (provider === "openrouter")
            return GlobalConfig.ai.openRouterModel || "openrouter/auto";
        if (provider === "openclaw")
            return GlobalConfig.ai.openClawModel || "openclaw/default";
        if (provider === "custom")
            return GlobalConfig.ai.customModel || "";
        return GlobalConfig.ai.defaultOllamaModel || "llama3";
    }

    function sendOnlineOcr(base64: string): void {
        if (base64 === "") {
            root.failOcr(Tr.tr("Failed to encode the image"));
            return;
        }

        if (root.pendingOcrProvider === "ocrspace")
            root.ocrspaceOcr(base64);
        else if (root.pendingOcrProvider === "vision")
            root.visionOcr(base64);
        else
            root.finishOcr(Tr.tr("Unknown OCR service"), "");
    }

    function ocrspaceOcr(base64: string): void {
        const config = GlobalConfig.aether.screenshotEditor;
        if (config.ocrApiKey === "") {
            root.finishOcr(Tr.tr("OCR.space needs an API key"), "");
            return;
        }

        const body = `base64Image=${encodeURIComponent("data:image/png;base64," + base64)}&language=${encodeURIComponent(root.ocrLanguage())}&isOverlayRequired=false&scale=true&OCREngine=2`;
        const xhr = new XMLHttpRequest();
        xhr.open("POST", config.ocrUrl || "https://api.ocr.space/parse/image");
        xhr.setRequestHeader("Content-Type", "application/x-www-form-urlencoded");
        xhr.setRequestHeader("apikey", config.ocrApiKey);
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== 4)
                return;

            if (xhr.status !== 200) {
                root.failOcr(`HTTP ${xhr.status}`);
                return;
            }

            let data;
            try {
                data = JSON.parse(xhr.responseText);
            } catch (e) {
                root.failOcr(String(e));
                return;
            }

            if (data.IsErroredOnProcessing) {
                const message = Array.isArray(data.ErrorMessage) ? data.ErrorMessage.join("; ") : String(data.ErrorMessage || "");
                root.failOcr(message);
                return;
            }

            const text = (data.ParsedResults || []).map(item => item.ParsedText || "").join("\n").trim();
            root.finishOcr("", text);
        };
        xhr.send(body);
    }

    function visionOcr(base64: string): void {
        const provider = root.activeAiProvider();
        const config = GlobalConfig.aether.screenshotEditor;
        const url = config.ocrUrl || AiEndpoints.chatUrl(provider, GlobalConfig.ai);
        const model = config.ocrModel || root.activeAiModel(provider);

        if (url === "" || model === "") {
            root.finishOcr(Tr.tr("Vision OCR needs a model and endpoint"), "");
            return;
        }

        const prompt = "Extract every character from this screenshot. Return only the text, keep the original line breaks, and do not add commentary or Markdown fences.";
        const ollama = provider === "ollama";
        const body = ollama ? {
            model,
            stream: false,
            messages: [
                {
                    role: "user",
                    content: prompt,
                    images: [base64]
                }
            ]
        } : {
            model,
            stream: false,
            messages: [
                {
                    role: "user",
                    content: [
                        {
                            type: "text",
                            text: prompt
                        },
                        {
                            type: "image_url",
                            image_url: {
                                url: "data:image/png;base64," + base64
                            }
                        }
                    ]
                }
            ]
        };

        const xhr = new XMLHttpRequest();
        xhr.open("POST", url);
        xhr.setRequestHeader("Content-Type", "application/json");
        const headers = AiEndpoints.authHeaders(provider, GlobalConfig.ai);
        for (const key in headers)
            xhr.setRequestHeader(key, headers[key]);

        xhr.onreadystatechange = () => {
            if (xhr.readyState !== 4)
                return;

            if (xhr.status !== 200) {
                root.failOcr(`HTTP ${xhr.status}`);
                return;
            }

            let data;
            try {
                data = JSON.parse(xhr.responseText);
            } catch (e) {
                root.failOcr(String(e));
                return;
            }

            const raw = ollama ? (data.message ? data.message.content : "") : (data.choices && data.choices[0] && data.choices[0].message ? data.choices[0].message.content : "");
            const text = (Array.isArray(raw) ? raw.map(part => part.text || "").join("") : String(raw || "")).trim().replace(/^```[a-z]*\n?/i, "").replace(/\n?```$/, "").trim();
            root.finishOcr("", text);
        };
        xhr.send(JSON.stringify(body));
    }

    function chooseLanguages(available: var): void {
        if (available.length === 0) {
            root.ocrLangs = "";
            return;
        }

        const lang = (Quickshell.env("LANG") || "").toLowerCase();
        const wanted = lang.startsWith("zh") ? ["chi_sim", "eng"] : ["eng", "chi_sim"];
        const found = wanted.filter(l => available.includes(l));
        root.ocrLangs = (found.length > 0 ? found : available.slice(0, 2)).join("+");
    }

    function chunkText(text: string, size: int): var {
        const chunks = [];
        let current = "";
        for (const line of text.split("\n")) {
            if (current.length > 0 && current.length + line.length + 1 > size) {
                chunks.push(current);
                current = "";
            }
            current += (current.length > 0 ? "\n" : "") + line;
        }
        if (current.length > 0)
            chunks.push(current);
        return chunks.length > 0 ? chunks : [text];
    }

    function deeplTarget(target: string): string {
        const lower = target.toLowerCase();
        if (lower.startsWith("zh"))
            return lower.includes("tw") || lower.includes("hant") ? "ZH-HANT" : "ZH-HANS";
        return target.split("-")[0].toUpperCase();
    }

    function libreTarget(target: string): string {
        const lower = target.toLowerCase();
        if (lower.startsWith("zh"))
            return lower.includes("tw") || lower.includes("hant") ? "zh-Hant" : "zh";
        return target.split("-")[0];
    }

    function googleTranslate(text: string, target: string, endpoint: string, done, fail): void {
        const chunks = root.chunkText(text, 1800);
        let result = "";

        const next = index => {
            if (index >= chunks.length) {
                done(result.trim());
                return;
            }

            const url = `${endpoint || "https://translate.googleapis.com/translate_a/single"}?client=gtx&sl=auto&dt=t&tl=${encodeURIComponent(target)}&q=${encodeURIComponent(chunks[index])}`;
            const xhr = new XMLHttpRequest();
            xhr.open("GET", url);
            xhr.onreadystatechange = () => {
                if (xhr.readyState !== 4)
                    return;

                if (xhr.status !== 200) {
                    fail(`HTTP ${xhr.status}`);
                    return;
                }

                try {
                    const data = JSON.parse(xhr.responseText);
                    result += data[0].map(part => part[0]).join("") + "\n";
                } catch (e) {
                    fail(String(e));
                    return;
                }

                next(index + 1);
            };
            xhr.send();
        };

        next(0);
    }

    function deeplTranslate(text: string, target: string, endpoint: string, key: string, done, fail): void {
        if (!key) {
            fail(Tr.tr("DeepL needs an API key"));
            return;
        }

        const chunks = root.chunkText(text, 4000);
        const body = `source_lang=auto&target_lang=${encodeURIComponent(root.deeplTarget(target))}${chunks.map(chunk => `&text=${encodeURIComponent(chunk)}`).join("")}`;
        const xhr = new XMLHttpRequest();
        xhr.open("POST", endpoint || "https://api-free.deepl.com/v2/translate");
        xhr.setRequestHeader("Content-Type", "application/x-www-form-urlencoded");
        xhr.setRequestHeader("Authorization", `DeepL-Auth-Key ${key}`);
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== 4)
                return;

            if (xhr.status !== 200) {
                fail(`HTTP ${xhr.status}`);
                return;
            }

            try {
                const data = JSON.parse(xhr.responseText);
                done(data.translations.map(item => item.text).join("\n"));
            } catch (e) {
                fail(String(e));
            }
        };
        xhr.send(body);
    }

    function libreTranslate(text: string, target: string, endpoint: string, key: string, done, fail): void {
        const payload = {
            q: text,
            source: "auto",
            target: root.libreTarget(target),
            format: "text"
        };
        if (key)
            payload.api_key = key;

        const xhr = new XMLHttpRequest();
        xhr.open("POST", endpoint || "https://libretranslate.com/translate");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== 4)
                return;

            if (xhr.status !== 200) {
                fail(`HTTP ${xhr.status}`);
                return;
            }

            try {
                const data = JSON.parse(xhr.responseText);
                if (data.error) {
                    fail(data.error);
                    return;
                }
                done(data.translatedText);
            } catch (e) {
                fail(String(e));
            }
        };
        xhr.send(JSON.stringify(payload));
    }

    function translateText(): void {
        if (!root.ocrText || root.translating)
            return;

        const config = GlobalConfig.aether.screenshotEditor;
        root.translating = true;
        root.panelError = "";

        const done = value => {
            root.translating = false;
            root.translatedText = value;
            root.translated = true;
        };
        const fail = message => {
            root.translating = false;
            root.panelError = Tr.tr("Translation failed: %1").arg(message);
        };

        if (config.translateProvider === "deepl")
            root.deeplTranslate(root.ocrText, config.translateTarget, config.translateUrl, config.translateApiKey, done, fail);
        else if (config.translateProvider === "libretranslate")
            root.libreTranslate(root.ocrText, config.translateTarget, config.translateUrl, config.translateApiKey, done, fail);
        else
            root.googleTranslate(root.ocrText, config.translateTarget, config.translateUrl, done, fail);
    }

    focus: true

    Keys.onEscapePressed: event => {
        if (root.textActive)
            root.cancelText();
        else if (root.cropDraft !== null)
            root.cancelCrop();
        else if (root.colourOpen)
            root.colourOpen = false;
        else if (root.sizeOpen)
            root.sizeOpen = false;
        else if (root.panelOpen)
            root.panelOpen = false;
        else if (root.selectedIndex >= 0)
            root.selectedIndex = -1;
        else
            root.closed();
        event.accepted = true;
    }

    Keys.onPressed: event => {
        if (root.textActive)
            return;

        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (root.cropDraft !== null) {
                root.applyCrop();
                event.accepted = true;
            }
            return;
        }

        if (!(event.modifiers & Qt.ControlModifier))
            return;

        if (event.key === Qt.Key_Z) {
            event.modifiers & Qt.ShiftModifier ? root.redo() : root.undo();
            event.accepted = true;
        } else if (event.key === Qt.Key_C) {
            root.copyImage();
            event.accepted = true;
        } else if (event.key === Qt.Key_S) {
            root.saveImage();
            event.accepted = true;
        }
    }

    Component.onCompleted: {
        root.prepareImage();
        root.forceActiveFocus();
    }

    onImagePathChanged: {
        root.prepareImage();
        root.forceActiveFocus();
    }

    Behavior on viewX {
        enabled: root.viewAnimate

        Anim {
            type: Anim.Standard
        }
    }

    Behavior on viewY {
        enabled: root.viewAnimate

        Anim {
            type: Anim.Standard
        }
    }

    Behavior on viewWidth {
        enabled: root.viewAnimate

        Anim {
            type: Anim.Standard
        }
    }

    Behavior on viewHeight {
        enabled: root.viewAnimate

        Anim {
            type: Anim.Standard
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.55)
    }

    LoadingIndicator {
        anchors.centerIn: viewport
        visible: !root.imageReady && root.imagePath !== ""
        implicitSize: 42
    }

    Item {
        id: viewport

        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        clip: true

        Item {
            id: canvasClip

            x: Math.round((viewport.width - root.viewRect.width * root.fitScale) / 2)
            y: Math.round((viewport.height - root.viewRect.height * root.fitScale) / 2)
            width: root.viewRect.width * root.fitScale
            height: root.viewRect.height * root.fitScale
            clip: true

            Item {
                id: canvas

                x: Math.round(-root.viewRect.x * root.fitScale)
                y: Math.round(-root.viewRect.y * root.fitScale)
                width: root.sourceWidth
                height: root.sourceHeight
                scale: root.fitScale
                transformOrigin: Item.TopLeft

                Image {
                    id: img

                    anchors.fill: parent
                    source: root.imageSource
                    cache: false
                    // Decode off the GUI thread so the overlay appears before a large capture finishes.
                    asynchronous: true
                    smooth: true

                    onStatusChanged: {
                        if (status === Image.Ready)
                            root.reset();
                        else if (status === Image.Error && root.imagePath !== "") {
                            Toaster.toast(Tr.tr("Screenshot editor"), Tr.tr("Failed to load the image"), "error");
                            Qt.callLater(() => root.closed());
                        }
                    }
                }

                Repeater {
                    model: root.annotations

                    AnnotationItem {
                        required property int index
                        required property var modelData

                        // Keep the original visible until the drag actually produces a copy. Hiding on
                        // press alone made the mark vanish for a click that never moved.
                        suppressed: index === root.movingIndex && root.draft !== null
                        annotation: modelData
                        imageSource: root.imageSource
                        imageWidth: root.sourceWidth
                        imageHeight: root.sourceHeight
                    }
                }

                AnnotationItem {
                    visible: root.draft !== null
                    preview: true
                    annotation: root.draft
                    imageSource: root.imageSource
                    imageWidth: root.sourceWidth
                    imageHeight: root.sourceHeight
                }

                Item {
                    id: selectionFrame

                    readonly property var a: root.tool === "pointer" ? root.selectionAnnotation() : null
                    readonly property real itemScale: selectionFrame.a?.scale ?? 1
                    readonly property real inverse: 1 / Math.max(0.0001, canvas.scale * selectionFrame.itemScale)
                    readonly property real handleSize: 10 * selectionFrame.inverse
                    readonly property real lineWidth: Math.max(1, 1.5 * selectionFrame.inverse)
                    readonly property real rotateOffset: 28 * selectionFrame.inverse

                    z: 10
                    visible: selectionFrame.a !== null
                    x: selectionFrame.a ? selectionFrame.a.x : 0
                    y: selectionFrame.a ? selectionFrame.a.y : 0
                    width: selectionFrame.a ? selectionFrame.a.w : 0
                    height: selectionFrame.a ? selectionFrame.a.h : 0
                    rotation: selectionFrame.a?.angle ?? 0
                    scale: selectionFrame.itemScale
                    transformOrigin: Item.Center

                    Rectangle {
                        anchors.fill: parent
                        color: "transparent"
                        border.width: selectionFrame.lineWidth
                        border.color: Colours.palette.m3primary
                        antialiasing: true
                    }

                    Rectangle {
                        width: selectionFrame.handleSize
                        height: selectionFrame.handleSize
                        radius: width / 2
                        x: -width / 2
                        y: -height / 2
                        color: "white"
                        border.width: selectionFrame.lineWidth
                        border.color: Colours.palette.m3primary
                        antialiasing: true
                    }

                    Rectangle {
                        width: selectionFrame.handleSize
                        height: selectionFrame.handleSize
                        radius: width / 2
                        x: selectionFrame.width - width / 2
                        y: -height / 2
                        color: "white"
                        border.width: selectionFrame.lineWidth
                        border.color: Colours.palette.m3primary
                        antialiasing: true
                    }

                    Rectangle {
                        width: selectionFrame.handleSize
                        height: selectionFrame.handleSize
                        radius: width / 2
                        x: -width / 2
                        y: selectionFrame.height - height / 2
                        color: "white"
                        border.width: selectionFrame.lineWidth
                        border.color: Colours.palette.m3primary
                        antialiasing: true
                    }

                    Rectangle {
                        width: selectionFrame.handleSize
                        height: selectionFrame.handleSize
                        radius: width / 2
                        x: selectionFrame.width - width / 2
                        y: selectionFrame.height - height / 2
                        color: "white"
                        border.width: selectionFrame.lineWidth
                        border.color: Colours.palette.m3primary
                        antialiasing: true
                    }

                    Rectangle {
                        x: selectionFrame.width / 2 - selectionFrame.lineWidth / 2
                        y: -selectionFrame.rotateOffset
                        width: selectionFrame.lineWidth
                        height: selectionFrame.rotateOffset
                        color: Colours.palette.m3primary
                        opacity: 0.7
                    }

                    Rectangle {
                        width: selectionFrame.handleSize * 1.1
                        height: width
                        radius: width / 2
                        x: selectionFrame.width / 2 - width / 2
                        y: -selectionFrame.rotateOffset - height / 2
                        color: "white"
                        border.width: selectionFrame.lineWidth
                        border.color: Colours.palette.m3primary
                        antialiasing: true
                    }
                }
            }
        }

        MouseArea {
            id: input

            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            enabled: root.imageReady
            hoverEnabled: true
            cursorShape: root.tool === "text" ? Qt.IBeamCursor : root.tool === "pointer" ? root.hoverHandle === "rotate" ? Qt.OpenHandCursor : root.hoverHandle === "resize" ? Qt.SizeFDiagCursor : root.hoverHit >= 0 ? Qt.SizeAllCursor : Qt.ArrowCursor : Qt.CrossCursor

            onPressed: mouse => {
                root.shiftDown = (mouse.modifiers & Qt.ShiftModifier) !== 0;
                root.begin(mouse.x, mouse.y);
            }
            onPositionChanged: mouse => {
                root.shiftDown = (mouse.modifiers & Qt.ShiftModifier) !== 0;
                if (pressed) {
                    root.move(mouse.x, mouse.y);
                } else if (root.tool === "pointer") {
                    const p = root.toImage(mouse.x, mouse.y);
                    root.hoverHandle = root.handleAt(p.x, p.y);
                    root.hoverHit = root.hoverHandle === "" ? root.hitTest(p.x, p.y) : -1;
                } else {
                    root.hoverHandle = "";
                    root.hoverHit = -1;
                }
            }
            onReleased: root.finish()
        }

        IconButton {
            id: deleteMark

            readonly property var a: root.tool === "pointer" ? root.selectionAnnotation() : null
            readonly property var corner: {
                const a = deleteMark.a;
                if (!a)
                    return null;
                const p = root.transformPoint(a, a.x + a.w, a.y);
                return {
                    x: root.canvasOriginX + p.x * canvas.scale,
                    y: root.canvasOriginY + p.y * canvas.scale
                };
            }

            visible: deleteMark.a !== null
            x: deleteMark.corner ? Math.max(Tokens.spacing.small, Math.min(viewport.width - width - Tokens.spacing.small, deleteMark.corner.x + Tokens.spacing.extraSmall)) : 0
            y: deleteMark.corner ? Math.max(Tokens.spacing.small, Math.min(viewport.height - height - Tokens.spacing.small, deleteMark.corner.y - height - Tokens.spacing.extraSmall)) : 0
            icon: "delete"
            type: ButtonBase.Filled
            isRound: true
            font: Tokens.font.icon.small
            padding: Tokens.padding.extraSmall
            inactiveColour: Colours.palette.m3error
            inactiveOnColour: Colours.palette.m3onError
            activeColour: Colours.palette.m3error
            activeOnColour: Colours.palette.m3onError
            Accessible.name: Tr.tr("Delete")
            onClicked: root.deleteSelected()
        }

        Item {
            id: cropOverlay

            readonly property rect area: root.draftRect()
            readonly property real cutLeft: Math.max(0, Math.min(width, root.canvasOriginX + cropOverlay.area.x * canvas.scale))
            readonly property real cutTop: Math.max(0, Math.min(height, root.canvasOriginY + cropOverlay.area.y * canvas.scale))
            readonly property real cutRight: Math.max(cutLeft, Math.min(width, root.canvasOriginX + (cropOverlay.area.x + cropOverlay.area.width) * canvas.scale))
            readonly property real cutBottom: Math.max(cutTop, Math.min(height, root.canvasOriginY + (cropOverlay.area.y + cropOverlay.area.height) * canvas.scale))

            anchors.fill: parent
            visible: root.cropDraft !== null

            Rectangle {
                x: 0
                y: 0
                width: cropOverlay.width
                height: cropOverlay.cutTop
                color: "black"
                opacity: 0.45
            }

            Rectangle {
                x: 0
                y: cropOverlay.cutBottom
                width: cropOverlay.width
                height: cropOverlay.height - cropOverlay.cutBottom
                color: "black"
                opacity: 0.45
            }

            Rectangle {
                x: 0
                y: cropOverlay.cutTop
                width: cropOverlay.cutLeft
                height: cropOverlay.cutBottom - cropOverlay.cutTop
                color: "black"
                opacity: 0.45
            }

            Rectangle {
                x: cropOverlay.cutRight
                y: cropOverlay.cutTop
                width: cropOverlay.width - cropOverlay.cutRight
                height: cropOverlay.cutBottom - cropOverlay.cutTop
                color: "black"
                opacity: 0.45
            }

            Rectangle {
                x: cropOverlay.cutLeft
                y: cropOverlay.cutTop
                width: cropOverlay.cutRight - cropOverlay.cutLeft
                height: cropOverlay.cutBottom - cropOverlay.cutTop
                color: "transparent"
                border.width: 2
                border.color: Colours.palette.m3primary
                antialiasing: true
            }
        }

        StyledRect {
            id: cropActions

            readonly property real gap: Tokens.spacing.small
            readonly property real belowY: cropOverlay.cutBottom + gap
            readonly property real aboveY: cropOverlay.cutTop - height - gap

            visible: root.tool === "crop" && root.cropDraft !== null
            implicitWidth: cropActionsRow.implicitWidth + Tokens.padding.large * 2
            implicitHeight: cropActionsRow.implicitHeight + Tokens.padding.small * 2
            radius: Tokens.rounding.full
            color: Colours.palette.m3surfaceContainer
            border.width: 1
            border.color: Colours.palette.m3outlineVariant
            x: Math.max(Tokens.padding.large, Math.min(viewport.width - width - Tokens.padding.large, cropOverlay.cutRight - width))
            y: belowY + height <= viewport.height - Tokens.padding.large ? belowY : aboveY >= Tokens.padding.large ? aboveY : Math.max(Tokens.padding.large, cropOverlay.cutBottom - height - gap)

            MouseArea {
                anchors.fill: parent
            }

            RowLayout {
                id: cropActionsRow

                anchors.centerIn: parent
                spacing: Tokens.spacing.extraSmall

                StyledText {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.rightMargin: Tokens.spacing.extraSmall
                    text: Tr.tr("Drag to select the crop area.")
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.small
                }

                IconButton {
                    Layout.alignment: Qt.AlignVCenter
                    icon: "check"
                    type: ButtonBase.Filled
                    padding: Tokens.padding.extraSmall / 2
                    disabled: !root.cropReady
                    Accessible.name: Tr.tr("Confirm crop")
                    onClicked: root.applyCrop()
                }

                IconButton {
                    Layout.alignment: Qt.AlignVCenter
                    icon: "close"
                    type: ButtonBase.Text
                    Accessible.name: Tr.tr("Cancel crop")
                    onClicked: root.cancelCrop()
                }
            }
        }

        Item {
            id: textBox

            visible: root.textActive
            x: Math.max(0, Math.min(viewport.width - width, root.canvasOriginX + root.textX * canvas.scale))
            y: Math.max(0, Math.min(viewport.height - height, root.canvasOriginY + root.textY * canvas.scale))
            width: Math.min(360, viewport.width)
            implicitHeight: textInput.implicitHeight + 8

            Rectangle {
                anchors.fill: parent
                radius: 4
                color: Qt.rgba(0, 0, 0, 0.65)
                border.width: 1
                border.color: Colours.palette.m3primary
            }

            TextInput {
                id: textInput

                anchors.fill: parent
                anchors.margins: 4
                color: "white"
                selectionColor: Colours.palette.m3primary
                selectedTextColor: Colours.palette.m3onPrimary
                font.family: Tokens.font.body.small.family
                font.pixelSize: Math.max(10, root.textSize * canvas.scale)
                focus: root.textActive

                onAccepted: root.commitText()

                Keys.onEscapePressed: event => {
                    root.cancelText();
                    event.accepted = true;
                }
            }
        }
    }

    StyledRect {
        id: toolbar

        visible: root.sourceWidth > 0 && root.sourceHeight > 0
        // Float next to the capture rather than at the screen edge. Below it when there is
        // room, above it otherwise, and over its bottom edge when the capture fills the
        // screen and neither side fits.
        x: Math.max(Tokens.padding.large, Math.min(root.width - width - Tokens.padding.large, root.imageX + (root.imageWidth - width) / 2))
        y: root.belowY <= root.maxToolbarY ? root.belowY : root.aboveY >= Tokens.padding.large ? root.aboveY : root.maxToolbarY
        implicitWidth: toolRow.implicitWidth + Tokens.padding.large * 2
        implicitHeight: toolRow.implicitHeight + Tokens.padding.small * 2
        opacity: root.floatingOpacity(toolbar.x, toolbar.y, toolbar.width, toolbar.height, toolbarHover.hovered)
        radius: Tokens.rounding.full
        color: Colours.palette.m3surfaceContainer
        border.width: 1
        border.color: Colours.palette.m3outlineVariant

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }

        HoverHandler {
            id: toolbarHover

            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        }

        MouseArea {
            anchors.fill: parent
        }

        RowLayout {
            id: toolRow

            anchors.centerIn: parent
            spacing: Tokens.spacing.small

            Row {
                Layout.alignment: Qt.AlignVCenter
                spacing: Tokens.spacing.extraSmall

                IconButton {
                    icon: "open_with"
                    type: ButtonBase.Text
                    checked: root.tool === "pointer"
                    Accessible.name: Tr.tr("Move marks")
                    onClicked: root.selectTool("pointer")
                }

                IconButton {
                    icon: "crop"
                    type: ButtonBase.Text
                    checked: root.tool === "crop"
                    Accessible.name: Tr.tr("Crop")
                    onClicked: root.selectTool("crop")
                }

                IconButton {
                    icon: "rectangle"
                    iconFill: root.shapeFill ? 1 : 0
                    type: ButtonBase.Text
                    checked: root.tool === "rect"
                    Accessible.name: Tr.tr("Rectangle")
                    onClicked: root.selectTool("rect")
                }

                IconButton {
                    icon: "circle"
                    iconFill: root.shapeFill ? 1 : 0
                    type: ButtonBase.Text
                    checked: root.tool === "ellipse"
                    Accessible.name: Tr.tr("Ellipse")
                    onClicked: root.selectTool("ellipse")
                }

                IconButton {
                    icon: "change_history"
                    iconFill: root.shapeFill ? 1 : 0
                    type: ButtonBase.Text
                    checked: root.tool === "triangle"
                    Accessible.name: Tr.tr("Triangle")
                    onClicked: root.selectTool("triangle")
                }

                IconButton {
                    icon: "format_color_fill"
                    type: ButtonBase.Text
                    checked: root.shapeFill
                    Accessible.name: Tr.tr("Fill")
                    onClicked: root.shapeFill = !root.shapeFill
                }

                IconButton {
                    icon: "horizontal_rule"
                    type: ButtonBase.Text
                    checked: root.tool === "line"
                    Accessible.name: Tr.tr("Line")
                    onClicked: root.selectTool("line")
                }

                IconButton {
                    icon: "north_east"
                    type: ButtonBase.Text
                    checked: root.tool === "arrow"
                    Accessible.name: Tr.tr("Arrow")
                    onClicked: root.selectTool("arrow")
                }

                IconButton {
                    icon: "draw"
                    type: ButtonBase.Text
                    checked: root.tool === "pen"
                    Accessible.name: Tr.tr("Pen")
                    onClicked: root.selectTool("pen")
                }

                IconButton {
                    icon: "ink_highlighter"
                    type: ButtonBase.Text
                    checked: root.tool === "highlighter"
                    Accessible.name: Tr.tr("Highlighter")
                    onClicked: root.selectTool("highlighter")
                }

                IconButton {
                    icon: "text_fields"
                    type: ButtonBase.Text
                    checked: root.tool === "text"
                    Accessible.name: Tr.tr("Text")
                    onClicked: root.selectTool("text")
                }

                IconButton {
                    icon: "format_list_numbered"
                    type: ButtonBase.Text
                    checked: root.tool === "number"
                    Accessible.name: Tr.tr("Number")
                    onClicked: root.selectTool("number")
                }

                IconButton {
                    icon: "blur_on"
                    type: ButtonBase.Text
                    checked: root.tool === "mosaic"
                    Accessible.name: Tr.tr("Mosaic")
                    onClicked: root.selectTool("mosaic")
                }

                IconButton {
                    icon: "water_drop"
                    type: ButtonBase.Text
                    checked: root.tool === "blur"
                    Accessible.name: Tr.tr("Blur")
                    onClicked: root.selectTool("blur")
                }

                IconButton {
                    icon: "ink_eraser"
                    type: ButtonBase.Text
                    checked: root.tool === "eraser"
                    Accessible.name: Tr.tr("Eraser")
                    onClicked: root.selectTool("eraser")
                }

                IconButton {
                    icon: "palette"
                    type: ButtonBase.Text
                    checked: root.colourOpen
                    Accessible.name: Tr.tr("Colour")
                    onClicked: {
                        root.sizeOpen = false;
                        root.colourOpen = !root.colourOpen;
                    }

                    Rectangle {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 3
                        width: 8
                        height: 8
                        radius: 4
                        color: root.colour
                        border.width: 1
                        border.color: Colours.palette.m3outline
                    }
                }

                IconButton {
                    icon: root.isTextTool ? "format_size" : "line_weight"
                    type: ButtonBase.Text
                    checked: root.sizeOpen
                    Accessible.name: Tr.tr("Size")
                    onClicked: {
                        root.colourOpen = false;
                        root.sizeOpen = !root.sizeOpen;
                    }
                }

                Rectangle {
                    width: 1
                    height: 22
                    y: (parent.height - height) / 2
                    color: Colours.palette.m3outlineVariant
                    opacity: 0.6
                }

                IconButton {
                    icon: "undo"
                    type: ButtonBase.Text
                    disabled: !root.canUndo
                    Accessible.name: Tr.tr("Undo")
                    onClicked: root.undo()
                }

                IconButton {
                    icon: "redo"
                    type: ButtonBase.Text
                    disabled: !root.canRedo
                    Accessible.name: Tr.tr("Redo")
                    onClicked: root.redo()
                }

                Rectangle {
                    width: 1
                    height: 22
                    y: (parent.height - height) / 2
                    color: Colours.palette.m3outlineVariant
                    opacity: 0.6
                }

                IconButton {
                    icon: "document_scanner"
                    type: ButtonBase.Text
                    disabled: !root.canOcr
                    Accessible.name: Tr.tr("Recognise text")
                    onClicked: root.startOcr()
                }

                IconButton {
                    icon: "content_copy"
                    type: ButtonBase.Text
                    disabled: !root.imageReady
                    Accessible.name: Tr.tr("Copy")
                    onClicked: root.copyImage()
                }

                IconButton {
                    icon: "save"
                    type: ButtonBase.Filled
                    // Filled buttons default to the larger icon padding, which made this
                    // one button taller than the rest and set the whole toolbar's height.
                    padding: Tokens.padding.extraSmall / 2
                    disabled: !root.imageReady
                    Accessible.name: Tr.tr("Save")
                    onClicked: root.saveImage()
                }

                IconButton {
                    icon: "close"
                    type: ButtonBase.Text
                    Accessible.name: Tr.tr("Close")
                    onClicked: root.closed()
                }
            }
        }
    }

    StyledRect {
        id: effectBar

        readonly property bool active: root.tool === "mosaic" || root.tool === "blur" || root.tool === "eraser"
        readonly property bool isEraser: root.tool === "eraser"
        readonly property bool brushMode: effectBar.isEraser ? root.eraserMode === "brush" : root.effectBrush
        readonly property bool rectMode: effectBar.isEraser ? root.eraserMode === "rect" : !root.effectBrush
        readonly property real gap: Tokens.spacing.small
        readonly property var spot: root.popupPosition(width, height)

        visible: effectBar.active && !root.colourOpen && !root.sizeOpen
        x: effectBar.spot.x
        y: effectBar.spot.y
        implicitWidth: effectRow.implicitWidth + Tokens.padding.medium * 2
        implicitHeight: effectRow.implicitHeight + Tokens.padding.small * 2
        opacity: root.floatingOpacity(effectBar.x, effectBar.y, effectBar.width, effectBar.height, effectBarHover.hovered)
        radius: Tokens.rounding.full
        color: Colours.palette.m3surfaceContainer
        border.width: 1
        border.color: Colours.palette.m3outlineVariant

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }

        HoverHandler {
            id: effectBarHover

            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        }

        MouseArea {
            anchors.fill: parent
        }

        RowLayout {
            id: effectRow

            anchors.centerIn: parent
            spacing: Tokens.spacing.small

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                text: effectBar.isEraser ? Tr.tr("Eraser mode") : Tr.tr("Effect shape")
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.small
            }

            IconTextButton {
                icon: "brush"
                text: Tr.tr("Brush")
                type: effectBar.brushMode ? ButtonBase.Filled : ButtonBase.Tonal
                Accessible.name: Tr.tr("Brush")
                onClicked: {
                    if (effectBar.isEraser)
                        root.eraserMode = "brush";
                    else
                        root.effectBrush = true;
                }
            }

            IconTextButton {
                icon: "crop_square"
                text: Tr.tr("Rectangle")
                type: effectBar.rectMode ? ButtonBase.Filled : ButtonBase.Tonal
                Accessible.name: Tr.tr("Rectangle")
                onClicked: {
                    if (effectBar.isEraser)
                        root.eraserMode = "rect";
                    else
                        root.effectBrush = false;
                }
            }

            IconTextButton {
                visible: effectBar.isEraser
                icon: "auto_fix_normal"
                text: Tr.tr("Erase marks")
                type: root.eraserMode === "mark" ? ButtonBase.Filled : ButtonBase.Tonal
                Accessible.name: Tr.tr("Erase marks")
                onClicked: root.eraserMode = "mark"
            }
        }
    }

    StyledRect {
        id: colourPopover

        readonly property var spot: root.popupPosition(width, height)

        visible: root.colourOpen
        x: colourPopover.spot.x
        y: colourPopover.spot.y
        implicitWidth: colourColumn.implicitWidth + Tokens.padding.large * 2
        implicitHeight: colourColumn.implicitHeight + Tokens.padding.large * 2
        opacity: root.floatingOpacity(colourPopover.x, colourPopover.y, colourPopover.width, colourPopover.height, colourPopoverHover.hovered)
        radius: Tokens.rounding.extraLarge
        color: Colours.palette.m3surfaceContainer
        border.width: 1
        border.color: Colours.palette.m3outlineVariant

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }

        HoverHandler {
            id: colourPopoverHover

            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        }

        MouseArea {
            anchors.fill: parent
        }

        Column {
            id: colourColumn

            anchors.centerIn: parent
            spacing: Tokens.spacing.small

            Grid {
                id: colourGrid

                columns: 8
                columnSpacing: Tokens.spacing.extraSmall
                rowSpacing: Tokens.spacing.extraSmall

                Repeater {
                    model: root.swatches

                    Rectangle {
                        required property var modelData

                        width: 24
                        height: 24
                        radius: 12
                        color: modelData
                        border.width: modelData === root.colour ? 2 : 1
                        border.color: modelData === root.colour ? Colours.palette.m3primary : Colours.palette.m3outlineVariant

                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.colour = modelData
                        }
                    }
                }
            }

            RowLayout {
                width: colourGrid.width
                spacing: Tokens.spacing.small

                StyledText {
                    Layout.alignment: Qt.AlignVCenter
                    text: Tr.tr("Opacity")
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.small
                }

                StyledSlider {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.fillWidth: true
                    value: root.colourAlpha
                    stepSize: 0.01
                    onInteraction: v => root.colourAlpha = v
                }

                StyledText {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: 36
                    horizontalAlignment: Text.AlignRight
                    text: `${Math.round(root.colourAlpha * 100)}%`
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.small
                }
            }
        }
    }

    StyledRect {
        id: sizePopover

        readonly property var spot: root.popupPosition(width, height)

        visible: root.sizeOpen
        x: sizePopover.spot.x
        y: sizePopover.spot.y
        implicitWidth: sizeRow.implicitWidth + Tokens.padding.medium * 2
        implicitHeight: sizeRow.implicitHeight + Tokens.padding.small * 2
        opacity: root.floatingOpacity(sizePopover.x, sizePopover.y, sizePopover.width, sizePopover.height, sizePopoverHover.hovered)
        radius: Tokens.rounding.full
        color: Colours.palette.m3surfaceContainer
        border.width: 1
        border.color: Colours.palette.m3outlineVariant

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }

        HoverHandler {
            id: sizePopoverHover

            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        }

        MouseArea {
            anchors.fill: parent
        }

        RowLayout {
            id: sizeRow

            anchors.centerIn: parent
            spacing: Tokens.spacing.small

            IconButton {
                icon: "remove"
                type: ButtonBase.Text
                Accessible.name: Tr.tr("Decrease size")
                onClicked: root.adjustSize(-1)
            }

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                text: root.isTextTool ? Tr.tr("Font size: %1").arg(root.textSize) : Tr.tr("Stroke width: %1").arg(Math.round(root.strokeWidth))
                color: Colours.palette.m3onSurface
                font: Tokens.font.label.small
            }

            IconButton {
                icon: "add"
                type: ButtonBase.Text
                Accessible.name: Tr.tr("Increase size")
                onClicked: root.adjustSize(1)
            }
        }
    }

    StyledRect {
        id: panel

        visible: root.panelOpen
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Tokens.padding.large
        width: Math.min(420, root.width * 0.38)
        height: Math.min(560, root.height - toolbar.height - Tokens.padding.large * 3)
        radius: Tokens.rounding.extraLarge
        color: Colours.palette.m3surfaceContainer
        border.width: 1
        border.color: Colours.palette.m3outlineVariant

        MouseArea {
            anchors.fill: parent
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Tokens.padding.large
            spacing: Tokens.spacing.small

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    text: Tr.tr("Recognised text")
                    font: Tokens.font.title.small
                }

                IconButton {
                    icon: "close"
                    type: ButtonBase.Text
                    font: Tokens.font.icon.small
                    onClicked: root.panelOpen = false
                }
            }

            StyledText {
                Layout.fillWidth: true
                visible: root.panelError !== ""
                text: root.panelError
                color: Colours.palette.m3error
                font: Tokens.font.body.small
                wrapMode: Text.Wrap
            }

            StyledText {
                Layout.fillWidth: true
                visible: root.ocrBusy
                text: Tr.tr("Reading text…")
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.body.small
            }

            Flickable {
                id: panelFlick

                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: !root.ocrBusy
                clip: true
                contentHeight: panelText.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                StyledScrollBar.vertical: StyledScrollBar {
                    flickable: panelFlick
                }

                TextEdit {
                    id: panelText

                    width: panelFlick.width
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.Wrap
                    color: Colours.palette.m3onSurface
                    font: Tokens.font.body.small
                    text: root.translated ? root.translatedText : root.ocrText
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                IconTextButton {
                    type: ButtonBase.Tonal
                    icon: "content_copy"
                    text: Tr.tr("Copy")
                    enabled: root.ocrText !== "" || root.translatedText !== ""
                    onClicked: root.copyText()
                }

                IconTextButton {
                    type: ButtonBase.Tonal
                    icon: "translate"
                    text: Tr.tr("Translate")
                    visible: !root.translated
                    enabled: root.ocrText !== "" && !root.translating
                    onClicked: root.translateText()
                }

                StyledText {
                    Layout.alignment: Qt.AlignVCenter
                    visible: root.translating
                    text: Tr.tr("Translating…")
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.small
                }

                IconTextButton {
                    type: ButtonBase.Tonal
                    icon: "article"
                    text: Tr.tr("Show original")
                    visible: root.translated
                    onClicked: root.translated = false
                }

                Item {
                    Layout.fillWidth: true
                }
            }
        }
    }

    Process {
        id: ocrProcess

        stdout: StdioCollector {
            id: ocrOutput
        }

        stderr: StdioCollector {
            id: ocrError
        }

        onExited: code => {
            if (code !== 0) {
                root.finishOcr(Tr.tr("Text recognition failed: %1").arg(ocrError.text.trim()), "");
                return;
            }

            root.finishOcr("", ocrOutput.text.trim());
        }
    }

    Process {
        id: base64Process

        stdout: StdioCollector {
            id: base64Output
        }

        stderr: StdioCollector {
            id: base64Error
        }

        onExited: code => {
            if (code !== 0) {
                root.failOcr(base64Error.text.trim());
                return;
            }

            root.sendOnlineOcr(base64Output.text.trim());
        }
    }

    Process {
        id: langProcess

        command: ["tesseract", "--list-langs"]
        running: root.tesseractPath !== ""

        stdout: StdioCollector {
            onStreamFinished: {
                const available = text.split("\n").map(line => line.trim()).filter(line => line !== "" && !line.startsWith("List") && line !== "osd");
                root.chooseLanguages(available);
            }
        }
    }
}
