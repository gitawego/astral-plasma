import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import "motion"
import Qt5Compat.GraphicalEffects
import "../tokens"
import Astral.Kernel.Host 1.0

Item {
    id: root

    // Active AI agent state
    property bool active: false
    property color brandColor: (typeof Colors !== "undefined" && Colors.primary) ? Colors.primary : "#818CF8"
    property real rpm: 0.0
    property real tokenRate: 0.0
    property real recentTokens: 0.0
    property real intensity: 0.0
    property string modelDisplayName: ""
    property var activeAgents: []

    readonly property var primaryAgent: (activeAgents && activeAgents.length > 0) ? activeAgents[0] : null
    readonly property var secondaryAgent: (activeAgents && activeAgents.length > 1) ? activeAgents[1] : null

    readonly property color primaryBrandColor: (primaryAgent && primaryAgent.brand_color)
        ? primaryAgent.brand_color
        : root.brandColor

    readonly property color secondaryBrandColor: (secondaryAgent && secondaryAgent.brand_color)
        ? secondaryAgent.brand_color
        : Qt.tint(root.energizedColor, Qt.rgba(0.40, 0.90, 1.0, 0.25))

    // Frame geometry
    property real borderT: 14
    property real cornerFilletR: 20
    property real bottomWidth: Math.min(860, Math.max(380, 420 + Math.max(0, (root.activeAgents ? root.activeAgents.length - 1 : 0)) * 130 + rpm * 20))
    property real rightHeight: Math.min(480, Math.max(220, 240 + rpm * 18))

    // Helper to clamp alpha strictly between 0.0 and 1.0 to prevent Qt setAlphaF warnings
    function safeAlpha(c, a) {
        return Qt.alpha(c, Math.max(0.0, Math.min(1.0, a)));
    }

    // Combined throughput load from request rate (RPM) and token processing rate
    readonly property real throughputLoad: Math.max(0.0, root.rpm + (root.tokenRate / 2500.0) + Math.min(15.0, root.recentTokens / 2000.0))

    // Velocity modulation: slowed down slightly for smooth, elegant, and trackable motion (1350ms to 3200ms)
    // Ensures crisp visual tracking without strobe flicker
    readonly property int currentTravelDuration: Math.max(1350, Math.min(3200, Math.round(3200.0 / (1.0 + 0.045 * throughputLoad))))

    // Electric packet length elongates with higher velocity/momentum (48px to 96px)
    readonly property real packetLength: Math.min(96, Math.max(48, 48 + throughputLoad * 1.5))

    // Energized color modulation based on throughput load
    readonly property color energizedColor: {
        if (throughputLoad >= 8.0) {
            return Qt.lighter(primaryBrandColor, 1.40);
        } else if (throughputLoad >= 3.0) {
            return Qt.lighter(primaryBrandColor, 1.20);
        } else {
            return primaryBrandColor;
        }
    }

    readonly property color accentColor: {
        if (throughputLoad >= 8.0) {
            return Qt.tint(energizedColor, Qt.rgba(1.0, 0.90, 0.40, 0.35));
        } else if (throughputLoad >= 4.0) {
            return Qt.tint(energizedColor, Qt.rgba(0.40, 0.90, 1.0, 0.25));
        } else {
            return energizedColor;
        }
    }

    // Breathing pulse. Driven by MotionPacer (Theme.decorativeMaxFps) instead of a
    // SequentialAnimation: the border effect is active for as long as an AI agent is
    // running, so a vsync-rate animation here would keep the whole full-screen shell
    // surface rendering at display refresh (165–240 Hz) indefinitely.
    readonly property int pulseDuration: Math.max(750, Math.min(2600, Math.round(2400.0 / (1.0 + 0.08 * root.throughputLoad))))
    MotionPacer {
        id: pulsePacer
        running: root.active
        period: root.pulseDuration * 2
    }
    readonly property real pulse: pulsePacer.breath

    // Synchronized electric current travel progress across both borders.
    MotionPacer {
        id: travelPacer
        running: root.active && root.growthProgress > 0.01
        period: root.currentTravelDuration
    }
    readonly property real currentTravelProgress: travelPacer.phase

    // Smooth entry / exit fade
    property real growthProgress: active ? 1.0 : 0.0
    Behavior on growthProgress {
        NumberAnimation {
            duration: Theme.animDurationNormal
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.curveExpressiveDefaultSpatial
        }
    }

    visible: active || growthProgress > 0.001
    opacity: growthProgress

    // =========================================================================
    // 1. BACKGROUND GROWING LIGHTING (Subtle Optical Bloom Contained to Frame Rim)
    // =========================================================================
    Item {
        id: bottomAmbientGlow
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: Math.min(220, Math.max(120, 140 + root.rpm * 4))
        height: Math.min(160, Math.max(90, 100 + root.rpm * 3))
        z: 0

        // Breathing is a cheap node-opacity update. The gradient itself stays
        // static on purpose: Qt5Compat's RadialGradient regenerates its offscreen
        // source on every gradient-stop change, which cost a second full frame per
        // pulse tick (measured 60 fps for a 30 Hz pulse).
        opacity: root.growthProgress * (0.6 + 0.4 * root.pulse)
        RadialGradient {
            anchors.fill: parent
            horizontalOffset: width * 0.5
            verticalOffset: height * 0.5
            horizontalRadius: width
            verticalRadius: height

            gradient: Gradient {
                GradientStop { position: 0.0; color: root.safeAlpha(root.brandColor, 0.10) }
                GradientStop { position: 0.35; color: root.safeAlpha(root.brandColor, 0.04 * root.intensity) }
                GradientStop { position: 0.70; color: root.safeAlpha(root.brandColor, 0.01 * root.intensity) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }
    }

    // =========================================================================
    // 2. FUSED CORNER NEXUS (Concave Inverted Fillet bridging bottom & right)
    // =========================================================================
    Item {
        id: fusedCornerNexus
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: root.borderT + root.cornerFilletR
        height: root.borderT + root.cornerFilletR
        z: 1

        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            // Fused Glass Fill (Single continuous closed polygon wrapping around the concave curve)
            ShapePath {
                fillColor: root.safeAlpha(root.energizedColor, 0.48 * (0.7 + 0.3 * root.pulse))
                strokeColor: "transparent"
                strokeWidth: 0
                startX: fusedCornerNexus.width; startY: 0
                PathLine { x: fusedCornerNexus.width; y: fusedCornerNexus.height }
                PathLine { x: 0; y: fusedCornerNexus.height }
                PathLine { x: 0; y: root.cornerFilletR }
                PathArc {
                    x: root.cornerFilletR
                    y: 0
                    radiusX: root.cornerFilletR
                    radiusY: root.cornerFilletR
                    direction: PathArc.Counterclockwise
                }
                PathLine { x: fusedCornerNexus.width; y: 0 }
            }

            // Continuous Specular Arc Stroke (1px hairline curving from bottom to right)
            ShapePath {
                fillColor: "transparent"
                strokeColor: Qt.lighter(root.energizedColor, 1.20)
                strokeWidth: 1
                capStyle: ShapePath.FlatCap
                startX: root.cornerFilletR; startY: 0
                PathArc {
                    x: 0
                    y: root.cornerFilletR
                    radiusX: root.cornerFilletR
                    radiusY: root.cornerFilletR
                    direction: PathArc.Clockwise
                }
            }

            // Luminous Arc Flash when electric currents meet at the nexus
            ShapePath {
                fillColor: "transparent"
                strokeColor: {
                    const p1 = Math.max(0.0, Math.sin(Math.max(0.0, root.currentTravelProgress - 0.70) / 0.30 * Math.PI));
                    const p2 = Math.max(0.0, Math.sin(Math.max(0.0, ((root.currentTravelProgress + 0.50) % 1.0) - 0.70) / 0.30 * Math.PI));
                    return root.safeAlpha(root.energizedColor, Math.max(p1, p2) * 0.60);
                }
                strokeWidth: 1.2
                capStyle: ShapePath.RoundCap
                startX: root.cornerFilletR; startY: 0
                PathArc {
                    x: 0
                    y: root.cornerFilletR
                    radiusX: root.cornerFilletR
                    radiusY: root.cornerFilletR
                    direction: PathArc.Clockwise
                }
            }

            // Prismatic chromatic corona halo when multiple agents converge at the nexus
            ShapePath {
                fillColor: "transparent"
                strokeColor: {
                    const p2 = Math.max(0.0, Math.sin(Math.max(0.0, ((root.currentTravelProgress + 0.50) % 1.0) - 0.70) / 0.30 * Math.PI));
                    return root.safeAlpha(root.secondaryBrandColor, p2 * 0.75);
                }
                strokeWidth: 3.5
                capStyle: ShapePath.RoundCap
                startX: root.cornerFilletR; startY: 0
                PathArc {
                    x: 0
                    y: root.cornerFilletR
                    radiusX: root.cornerFilletR
                    radiusY: root.cornerFilletR
                    direction: PathArc.Clockwise
                }
            }
        }
    }

    // =========================================================================
    // 3. BORDER SURFACE COLOR & SPECULAR DEGRADATION (Strictly 14px thickness)
    // =========================================================================

    // A. Bottom Border Section (Height is strictly root.borderT = 14px, partitioned before fusedCornerNexus)
    Rectangle {
        id: bottomBorderSection
        anchors.bottom: parent.bottom
        anchors.right: fusedCornerNexus.left
        height: root.borderT
        width: Math.max(0, root.bottomWidth - (root.borderT + root.cornerFilletR))
        z: 1

        // Smooth color degradation along the bottom border
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 0.25; color: root.safeAlpha(root.brandColor, 0.12 * root.intensity) }
            GradientStop { position: 0.70; color: root.safeAlpha(root.brandColor, 0.28 * root.intensity) }
            GradientStop { position: 1.0; color: root.safeAlpha(root.energizedColor, 0.48 * (0.7 + 0.3 * root.pulse)) }
        }

        // Top 1px specular hairline with seamless degradation merging with desktop frame
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 1
            z: 5

            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.20; color: root.safeAlpha(root.brandColor, 0.35 * root.intensity) }
                GradientStop { position: 0.65; color: root.safeAlpha(root.energizedColor, 0.70) }
                GradientStop { position: 1.0; color: root.safeAlpha(root.energizedColor, 0.85) }
            }
        }

        // Soft electric glow halo (horizontal)
        Rectangle {
            id: dataPacketGlow
            y: -2
            height: 5
            width: Math.round(root.packetLength * 1.25)
            z: 5
            radius: 2.5
            color: "transparent"
            opacity: 0.8 + 0.2 * root.pulse
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.50; color: root.safeAlpha(root.energizedColor, 0.45) }
                GradientStop { position: 1.0; color: "transparent" }
            }
            x: Math.round(root.currentTravelProgress * (bottomBorderSection.width - width))
        }

        // Traveling digital data packet (lead horizontal electric current) across the 1px specular border
        Rectangle {
            id: dataPacket
            y: -1
            width: root.packetLength
            height: 3
            z: 6
            radius: 1.5
            color: "transparent"
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.20; color: root.safeAlpha(root.primaryBrandColor, 0.85) }
                GradientStop { position: 0.50; color: "#FFFFFF" }
                GradientStop { position: 0.80; color: root.safeAlpha(root.primaryBrandColor, 0.85) }
                GradientStop { position: 1.0; color: "transparent" }
            }

            x: Math.round(root.currentTravelProgress * (bottomBorderSection.width - width))
        }

        // Interleaved trailing secondary electric pulse (ensures continuous multi-agent electrical flow)
        Rectangle {
            id: dataPacketSecondary
            y: -1
            width: Math.round(root.packetLength * 0.85)
            height: 3
            z: 6
            radius: 1.5
            color: "transparent"
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.25; color: root.safeAlpha(root.secondaryBrandColor, 0.75) }
                GradientStop { position: 0.50; color: (root.activeAgents && root.activeAgents.length > 1) ? "#FFFFFF" : Qt.lighter(root.secondaryBrandColor, 1.30) }
                GradientStop { position: 0.75; color: root.safeAlpha(root.secondaryBrandColor, 0.75) }
                GradientStop { position: 1.0; color: "transparent" }
            }

            x: Math.round(((root.currentTravelProgress + 0.50) % 1.0) * (bottomBorderSection.width - width))
        }

        // =====================================================================
        // 4. MATRIX HORIZONTAL DIGITAL CODE RAIN & EMBEDDED HUD
        // =====================================================================
        Row {
            id: matrixHorizontalTrack
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: 4
            spacing: 5
            z: 10

            // Trailing Matrix Glyphs (Left side, fading out)
            Repeater {
                model: 12
                delegate: Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.matrixGlyphs[(index * 3 + root.matrixTick) % root.matrixGlyphs.length]
                    width: 7; height: 11
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    font.family: (typeof Theme !== "undefined" && Theme.fontFamilyMonospace) ? Theme.fontFamilyMonospace : "monospace"
                    font.pixelSize: 9
                    font.weight: Font.Bold
                    opacity: 0.8 + 0.2 * root.pulse
                    color: {
                        // Degradation from left (faint) to right (brighter)
                        const alpha = Math.min(0.9, Math.max(0.08, (index + 1) / 12 * 0.9));
                        return root.safeAlpha(root.brandColor, alpha);
                    }
                }
            }

            // Central High-Contrast Cyberpunk / Matrix HUD Capsule
            Rectangle {
                id: hudCapsule
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: 0.5
                height: 12
                width: hudRow.width + 10
                radius: 3
                color: root.safeAlpha("#0A090D", 0.88)
                border.width: 1
                border.color: root.safeAlpha(root.energizedColor, 0.45)

                Row {
                    id: hudRow
                    anchors.centerIn: parent
                    spacing: 4

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "["
                        font.family: (typeof Theme !== "undefined" && Theme.fontFamilyMonospace) ? Theme.fontFamilyMonospace : "monospace"
                        font.pixelSize: 9
                        font.bold: true
                        color: Qt.lighter(root.energizedColor, 1.35)
                    }

                    // --- Multi-Agent Mode (2 or more active agents) ---
                    Repeater {
                        model: (root.activeAgents && root.activeAgents.length > 1) ? root.activeAgents.slice(0, 3) : []
                        delegate: Row {
                            spacing: 3
                            anchors.verticalCenter: parent.verticalCenter

                            readonly property var agentInfo: modelData || (root.activeAgents ? root.activeAgents[index] : null)

                            // Separator between multiple agents
                            Text {
                                visible: index > 0
                                anchors.verticalCenter: parent.verticalCenter
                                text: "│"
                                font.family: (typeof Theme !== "undefined" && Theme.fontFamilyMonospace) ? Theme.fontFamilyMonospace : "monospace"
                                font.pixelSize: 8
                                font.bold: true
                                color: root.safeAlpha("#FFFFFF", 0.45)
                            }

                            // Agent Token Glyph
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "\uf51e"
                                font.family: "Material Symbols Outlined, Font Awesome 6 Free, sans-serif"
                                font.pixelSize: 10
                                color: (agentInfo && agentInfo.brand_color) ? agentInfo.brand_color : root.energizedColor
                                scale: 0.92 + (root.pulse * 0.16)
                            }

                            // Agent Display Name
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: {
                                    if (!agentInfo) return (root.modelDisplayName || "Active Agent");
                                    const name = agentInfo.display_name;
                                    if (name && name.length > 0 && name !== "AI Agent") {
                                        if (name === "Gemini Flash") return "Gemini Flash 3.8";
                                        if (name === "Gemini Pro") return "Gemini Pro 3.8";
                                        return name;
                                    }
                                    return (root.modelDisplayName || "Active Agent");
                                }
                                font.family: (typeof Theme !== "undefined" && Theme.fontFamilyMonospace) ? Theme.fontFamilyMonospace : "monospace"
                                font.pixelSize: 9
                                font.bold: true
                                font.letterSpacing: 0.2
                                color: (agentInfo && agentInfo.brand_color) ? Qt.lighter(agentInfo.brand_color, 1.25) : "#FFFFFF"
                                style: Text.Outline
                                styleColor: Qt.rgba(0.0, 0.0, 0.0, 0.60)
                            }

                            // Individual agent token pill if >= 1k
                            Text {
                                visible: agentInfo && agentInfo.recent_tokens >= 1000
                                anchors.verticalCenter: parent.verticalCenter
                                text: {
                                    if (agentInfo && agentInfo.recent_tokens >= 1000) {
                                        const k = (agentInfo.recent_tokens / 1000).toFixed(agentInfo.recent_tokens >= 10000 ? 0 : 1);
                                        return "(" + k + "k)";
                                    }
                                    return "";
                                }
                                font.family: (typeof Theme !== "undefined" && Theme.fontFamilyMonospace) ? Theme.fontFamilyMonospace : "monospace"
                                font.pixelSize: 8
                                font.bold: true
                                color: root.safeAlpha("#FFFFFF", 0.70)
                            }
                        }
                    }

                    // Multi-agent overflow badge (+N if > 3 agents)
                    Text {
                        visible: root.activeAgents && root.activeAgents.length > 3
                        anchors.verticalCenter: parent.verticalCenter
                        text: "+" + (root.activeAgents.length - 3)
                        font.family: (typeof Theme !== "undefined" && Theme.fontFamilyMonospace) ? Theme.fontFamilyMonospace : "monospace"
                        font.pixelSize: 8
                        font.bold: true
                        color: Qt.lighter(root.accentColor, 1.30)
                    }

                    // --- Single-Agent Mode (1 agent or default) ---
                    Row {
                        visible: !root.activeAgents || root.activeAgents.length <= 1
                        spacing: 4
                        anchors.verticalCenter: parent.verticalCenter

                        // Stacked Token Glyphs
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "\uf51e" // FontAwesome / Material stacked tokens
                            font.family: "Material Symbols Outlined, Font Awesome 6 Free, sans-serif"
                            font.pixelSize: 10
                            color: root.energizedColor
                            scale: 0.92 + (root.pulse * 0.16)
                        }

                        // Active Model Code Name with Version (e.g. Space Bunny Alpha, Claude 3.7 Sonnet)
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: {
                                const name = root.modelDisplayName;
                                if (name && name.length > 0 && name !== "AI Agent") {
                                    if (name === "Gemini Flash") return "Gemini Flash 3.8";
                                    if (name === "Gemini Pro") return "Gemini Pro 3.8";
                                    return name;
                                }
                                return "Active Agent";
                            }
                            font.family: (typeof Theme !== "undefined" && Theme.fontFamilyMonospace) ? Theme.fontFamilyMonospace : "monospace"
                            font.pixelSize: 9
                            font.bold: true
                            font.letterSpacing: 0.3
                            color: "#FFFFFF"
                            style: Text.Outline
                            styleColor: Qt.rgba(0.0, 0.0, 0.0, 0.60)
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "::"
                        font.family: (typeof Theme !== "undefined" && Theme.fontFamilyMonospace) ? Theme.fontFamilyMonospace : "monospace"
                        font.pixelSize: 9
                        font.bold: true
                        color: root.safeAlpha("#FFFFFF", 0.65)
                    }

                    // Live RPM / Frequency Indicator & Token throughput
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: {
                            if (root.recentTokens >= 1000) {
                                const kTok = (root.recentTokens / 1000).toFixed(root.recentTokens >= 10000 ? 0 : 1);
                                return ((root.rpm > 0 ? (root.rpm >= 10 ? root.rpm.toFixed(0) : root.rpm.toFixed(1)) + " RPM " : "") + kTok + "k Tok").trim();
                            } else if (root.rpm > 0) {
                                return (root.rpm >= 10 ? root.rpm.toFixed(0) : root.rpm.toFixed(1)) + " RPM";
                            } else {
                                return "ACTIVE";
                            }
                        }
                        font.family: (typeof Theme !== "undefined" && Theme.fontFamilyMonospace) ? Theme.fontFamilyMonospace : "monospace"
                        font.pixelSize: 9
                        font.bold: true
                        font.letterSpacing: 0.2
                        color: Qt.lighter(root.energizedColor, 1.35)
                        style: Text.Outline
                        styleColor: Qt.rgba(0.0, 0.0, 0.0, 0.50)
                    }

                    // Digital Equalizer Binary Pulses
                    Row {
                        spacing: 2
                        anchors.verticalCenter: parent.verticalCenter

                        Rectangle {
                            width: 2
                            height: Math.min(7, Math.max(2, 3 + Math.round(4 * Math.abs(Math.sin(root.pulse * Math.PI)) * Math.min(1.2, Math.max(0.6, root.throughputLoad * 0.20)))))
                            color: root.primaryBrandColor
                            radius: 0.5
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Rectangle {
                            width: 2
                            height: Math.min(7, Math.max(2, 4 + Math.round(5 * Math.abs(Math.cos(root.pulse * Math.PI)) * Math.min(1.2, Math.max(0.6, root.throughputLoad * 0.20)))))
                            color: root.secondaryBrandColor
                            radius: 0.5
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        Rectangle {
                            width: 2
                            height: Math.min(7, Math.max(2, 3 + Math.round(4 * Math.abs(Math.sin((root.pulse + 0.5) * Math.PI)) * Math.min(1.2, Math.max(0.6, root.throughputLoad * 0.20)))))
                            color: root.primaryBrandColor
                            radius: 0.5
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "]"
                        font.family: (typeof Theme !== "undefined" && Theme.fontFamilyMonospace) ? Theme.fontFamilyMonospace : "monospace"
                        font.pixelSize: 9
                        font.bold: true
                        color: Qt.lighter(root.energizedColor, 1.35)
                    }
                }
            }

            // Leading Head Matrix Glyphs (Right side, glowing intense phosphor white & brand)
            Repeater {
                model: 8
                delegate: Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: 0.5
                    text: root.matrixGlyphs[(index * 5 + root.matrixTick + 7) % root.matrixGlyphs.length]
                    width: 7; height: 11
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    font.family: (typeof Theme !== "undefined" && Theme.fontFamilyMonospace) ? Theme.fontFamilyMonospace : "monospace"
                    font.pixelSize: 9
                    font.weight: (index >= 6) ? Font.Black : Font.Bold
                    color: (index >= 6) ? "#FFFFFF" : Qt.lighter(root.energizedColor, 1.25)
                    style: Text.Outline
                    styleColor: Qt.rgba(0.0, 0.0, 0.0, 0.40)
                }
            }
        }
    }

    // B. Right Border Section (Width is strictly root.borderT = 14px, partitioned above fusedCornerNexus)
    Rectangle {
        id: rightBorderSection
        anchors.right: parent.right
        anchors.bottom: fusedCornerNexus.top
        width: root.borderT
        height: Math.max(0, root.rightHeight - (root.borderT + root.cornerFilletR))
        z: 1

        // Smooth vertical color degradation
        gradient: Gradient {
            orientation: Gradient.Vertical
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 0.25; color: root.safeAlpha(root.brandColor, 0.12 * root.intensity) }
            GradientStop { position: 0.70; color: root.safeAlpha(root.brandColor, 0.28 * root.intensity) }
            GradientStop { position: 1.0; color: root.safeAlpha(root.energizedColor, 0.48 * (0.7 + 0.3 * root.pulse)) }
        }

        // Left 1px specular hairline with seamless vertical degradation
        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 1
            z: 5

            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.25; color: root.safeAlpha(root.brandColor, 0.35 * root.intensity) }
                GradientStop { position: 0.70; color: root.safeAlpha(root.energizedColor, 0.70) }
                GradientStop { position: 1.0; color: root.safeAlpha(root.energizedColor, 0.85) }
            }
        }

        // Soft electric glow halo (vertical)
        Rectangle {
            id: dataPacketVerticalGlow
            x: -2
            width: 5
            height: Math.round(root.packetLength * 1.25)
            z: 5
            radius: 2.5
            color: "transparent"
            opacity: 0.8 + 0.2 * root.pulse
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.50; color: root.safeAlpha(root.energizedColor, 0.45) }
                GradientStop { position: 1.0; color: "transparent" }
            }
            y: Math.round(root.currentTravelProgress * (rightBorderSection.height - height))
        }

        // Traveling digital data packet (lead vertical electric current) across the 1px specular border
        Rectangle {
            id: dataPacketVertical
            x: -1
            width: 3
            height: root.packetLength
            z: 6
            radius: 1.5
            color: "transparent"
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.20; color: root.safeAlpha(root.primaryBrandColor, 0.85) }
                GradientStop { position: 0.50; color: "#FFFFFF" }
                GradientStop { position: 0.80; color: root.safeAlpha(root.primaryBrandColor, 0.85) }
                GradientStop { position: 1.0; color: "transparent" }
            }

            y: Math.round(root.currentTravelProgress * (rightBorderSection.height - height))
        }

        // Interleaved trailing secondary vertical electric pulse (ensures continuous multi-agent electrical flow)
        Rectangle {
            id: dataPacketVerticalSecondary
            x: -1
            width: 3
            height: Math.round(root.packetLength * 0.85)
            z: 6
            radius: 1.5
            color: "transparent"
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.25; color: root.safeAlpha(root.secondaryBrandColor, 0.75) }
                GradientStop { position: 0.50; color: (root.activeAgents && root.activeAgents.length > 1) ? "#FFFFFF" : Qt.lighter(root.secondaryBrandColor, 1.30) }
                GradientStop { position: 0.75; color: root.safeAlpha(root.secondaryBrandColor, 0.75) }
                GradientStop { position: 1.0; color: "transparent" }
            }

            y: Math.round(((root.currentTravelProgress + 0.50) % 1.0) * (rightBorderSection.height - height))
        }

        // =====================================================================
        // 5. MATRIX VERTICAL DIGITAL RAIN (Falling downward into the corner)
        // =====================================================================
        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 4
            spacing: 2
            z: 10

            Repeater {
                model: 14
                delegate: Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.matrixGlyphs[(index * 7 + root.matrixTick + 3) % root.matrixGlyphs.length]
                    width: 7; height: 11
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    font.family: (typeof Theme !== "undefined" && Theme.fontFamilyMonospace) ? Theme.fontFamilyMonospace : "monospace"
                    font.pixelSize: 9
                    font.weight: (index >= 12) ? Font.Black : Font.Bold
                    color: {
                        if (index >= 12) {
                            return "#FFFFFF"; // Leading head is brilliant white
                        } else if (index >= 8) {
                            return Qt.lighter(root.energizedColor, 1.25);
                        } else {
                            const alpha = Math.max(0.12, index / 8 * 0.85);
                            return root.safeAlpha(root.brandColor, alpha);
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // 5. MATRIX ANIMATION TIMERS & GLYPH CYCLING (0% CPU when idle)
    // =========================================================================
    property int matrixTick: 0
    readonly property var matrixGlyphs: [
        "0", "1", "7", "A", "F", "X", "9", "4", "Z", "8", "E", "C", "3", "5", "B", "D",
        "\uFF66", "\uFF71", "\uFF76", "\uFF7E", "\uFF82", "\uFF84", "\uFF89", "\uFF8D", "\uFF90", "\uFF97"
    ]

    // Digital rain advances from the shared motion clock so its glyph changes land
    // on the same frame as the pulses (one clock, one frame) and no private timer
    // keeps the event loop busy while the effect is idle.
    property double lastRainMs: 0
    Connections {
        target: MotionClock
        function onTickChanged() {
            if (!root.active || root.growthProgress <= 0.01) {
                root.lastRainMs = MotionClock.elapsedMs;
                return;
            }
            const interval = Math.max(50, 110 - Math.round(root.rpm * 6));
            if (MotionClock.elapsedMs - root.lastRainMs < interval) return;
            root.lastRainMs = MotionClock.elapsedMs;
            root.matrixTick = (root.matrixTick + 1) % 10000;
        }
    }
}
