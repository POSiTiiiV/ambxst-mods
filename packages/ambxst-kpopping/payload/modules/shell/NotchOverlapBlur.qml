import QtQuick
import QtQuick.Effects
import qs.modules.services
import qs.config

// Blurs bar and dock widgets whenever an expanded notch panel overlaps them.
Item {
    id: root

    required property var panel
    required property var barItem
    required property var dockItem
    required property var notchItem

    visible: false
    width: 0
    height: 0

    readonly property Item coordItem: root.parent instanceof Item ? root.parent : null
    readonly property var notch: notchItem ? notchItem.notchContainerRef : null
    readonly property bool notchOpen: !!(notch && notch.screenNotchOpen && (notch.farewell === undefined || notch.farewell === 0))

    // Blur only the bar/dock strip item instead of the full-screen 1920x1080 wrapper.
    readonly property var barBlurTarget: (barItem && barItem.barHitbox) ? barItem.barHitbox : barItem
    readonly property var dockBlurTarget: (dockItem && dockItem.dockHitbox) ? dockItem.dockHitbox : dockItem

    readonly property var _cache: ({ layout: null })

    function _findBarLayout(node, depth) {
        if (!node || depth > 10)
            return null;
        const kids = node.children;
        if (!kids)
            return null;
        for (let i = 0; i < kids.length; i++) {
            const c = kids[i];
            if (!c || !c.visible)
                continue;
            const t = String(c);
            if (t.indexOf("QQuickRowLayout(") !== -1 || t.indexOf("QQuickColumnLayout(") !== -1)
                return c;
            const found = _findBarLayout(c, depth + 1);
            if (found)
                return found;
        }
        return null;
    }

    function _barLayout() {
        const cached = _cache.layout;
        if (cached && cached.visible)
            return cached;
        const found = _findBarLayout(barItem, 0);
        _cache.layout = found;
        return found;
    }

    function _rectsOverlap(ax1, ay1, ax2, ay2, item) {
        if (!item || !item.visible || item.width <= 0 || item.height <= 0 || !coordItem)
            return false;
        const pt = item.mapToItem(coordItem, 0, 0);
        return ax1 < pt.x + item.width && ax2 > pt.x && ay1 < pt.y + item.height && ay2 > pt.y;
    }

    function _layoutOverlaps(container, b, depth) {
        if (!container || !container.visible || depth > 3)
            return false;
        const kids = container.children;
        if (!kids)
            return false;
        for (let i = 0; i < kids.length; i++) {
            const c = kids[i];
            if (!c || !c.visible || c.width <= 0 || c.height <= 0)
                continue;
            const t = String(c);
            const isPlainItem = t.indexOf("QQuickItem(") === 0;
            const isLayout = t.indexOf("QQuickRowLayout(") === 0 || t.indexOf("QQuickColumnLayout(") === 0;
            if (isPlainItem || isLayout) {
                if (!c.children || c.children.length === 0)
                    continue; // empty Layout.fillWidth / Layout.fillHeight spacer
                if (_layoutOverlaps(c, b, depth + 1))
                    return true;
                continue;
            }
            if (_rectsOverlap(b.l, b.t, b.r, b.b, c))
                return true;
        }
        return false;
    }

    function _notchBounds() {
        if (!panel || !notch || !notchOpen)
            return null;
        const current = notch.stackView ? notch.stackView.currentItem : null;
        const hasImplicit = current && current.implicitWidth > 0 && current.implicitHeight > 0;
        const innerW = hasImplicit ? current.implicitWidth + 32 : 0;
        const innerH = hasImplicit ? current.implicitHeight + 32 : 0;
        const cornerW = notch.totalCornerWidth !== undefined ? notch.totalCornerWidth : 0;
        // Read animated notch dimensions only when no implicit size exists, avoiding per-frame JS work.
        const targetW = hasImplicit ? Math.max(innerW + cornerW, 290) : Math.max(notch.width, 290);
        const targetH = hasImplicit ? innerH : notch.height;
        const pad = 24;
        const cw = coordItem ? coordItem.width : panel.width;
        const ch = coordItem ? coordItem.height : panel.height;
        const cx = cw / 2;
        const nL = cx - targetW / 2 - pad;
        const nR = cx + targetW / 2 + pad;
        const isBottom = notch.position === "bottom";
        const framePad = notchItem ? (isBottom ? Math.max(0, notchItem.height - (notch.y + notch.height)) : Math.max(0, notch.y)) : 0;
        const nT = (isBottom ? (ch - framePad - targetH) : framePad) - pad;
        const nB = (isBottom ? (ch - framePad) : (framePad + targetH)) + pad;
        return { l: nL, t: nT, r: nR, b: nB };
    }

    readonly property bool barOverlapped: {
        if (!KpoppingService.blurOverlappedWidgets || !notchOpen || !barItem || !barItem.visible || !barItem.reveal || !panel)
            return false;
        const cur = notch.stackView ? notch.stackView.currentItem : null;
        const hasImplicit = cur && cur.implicitWidth > 0 && cur.implicitHeight > 0;
        const deps = panel.width + panel.height
            + barItem.barTargetWidth + barItem.barTargetHeight
            + (hasImplicit ? (cur.implicitWidth + cur.implicitHeight) : (notch.width + notch.height));
        if (deps < 0 || barItem.barPosition === "" || KpoppingService.panelSize === "")
            return false;
        const b = _notchBounds();
        if (!b)
            return false;
        const layout = _barLayout();
        if (!layout)
            return _rectsOverlap(b.l, b.t, b.r, b.b, barItem.barHitbox);
        return _layoutOverlaps(layout, b, 0);
    }

    readonly property bool dockOverlapped: {
        if (!KpoppingService.blurOverlappedWidgets || !notchOpen || !dockItem || !dockItem.visible || !dockItem.reveal || !panel)
            return false;
        const cur = notch.stackView ? notch.stackView.currentItem : null;
        const hasImplicit = cur && cur.implicitWidth > 0 && cur.implicitHeight > 0;
        const deps = panel.width + panel.height
            + (hasImplicit ? (cur.implicitWidth + cur.implicitHeight) : (notch.width + notch.height));
        if (deps < 0 || KpoppingService.panelSize === "")
            return false;
        const b = _notchBounds();
        if (!b)
            return false;
        return _rectsOverlap(b.l, b.t, b.r, b.b, dockItem.dockHitbox);
    }

    readonly property int blurAnimDuration: Math.round((Config.animDuration !== undefined ? Config.animDuration : 0) * 0.65)

    property real barBlur: barOverlapped ? 1.0 : 0.0
    property real dockBlur: dockOverlapped ? 1.0 : 0.0

    Behavior on barBlur {
        enabled: root.blurAnimDuration > 0
        NumberAnimation {
            duration: root.blurAnimDuration
            easing.type: Easing.OutCubic
        }
    }

    Behavior on dockBlur {
        enabled: root.blurAnimDuration > 0
        NumberAnimation {
            duration: root.blurAnimDuration
            easing.type: Easing.OutCubic
        }
    }

    onBarBlurChanged: {
        if (barBlurTarget && barBlurTarget.layer)
            barBlurTarget.layer.enabled = barBlur > 0.001;
    }

    onDockBlurChanged: {
        if (dockBlurTarget && dockBlurTarget.layer)
            dockBlurTarget.layer.enabled = dockBlur > 0.001;
    }

    Component {
        id: barBlurEffect
        MultiEffect {
            blurEnabled: true
            blurMax: 16
            blur: 0.92 * root.barBlur
            saturation: -0.25 * root.barBlur
            brightness: -0.08 * root.barBlur
        }
    }

    Component {
        id: dockBlurEffect
        MultiEffect {
            blurEnabled: true
            blurMax: 16
            blur: 0.92 * root.dockBlur
            saturation: -0.25 * root.dockBlur
            brightness: -0.08 * root.dockBlur
        }
    }

    function _initLayer(target, effectComp, enabled) {
        if (target && target.layer) {
            target.layer.effect = effectComp;
            target.layer.enabled = enabled;
        }
    }

    Connections {
        target: barItem
        ignoreUnknownSignals: true
        function onBarPositionChanged() { root._cache.layout = null; }
        function onVisibleChanged() { root._cache.layout = null; }
    }

    onBarBlurTargetChanged: {
        _cache.layout = null;
        _initLayer(barBlurTarget, barBlurEffect, barBlur > 0.001);
    }
    onDockBlurTargetChanged: _initLayer(dockBlurTarget, dockBlurEffect, dockBlur > 0.001)

    Component.onCompleted: {
        _initLayer(barBlurTarget, barBlurEffect, barBlur > 0.001);
        _initLayer(dockBlurTarget, dockBlurEffect, dockBlur > 0.001);
    }
}
