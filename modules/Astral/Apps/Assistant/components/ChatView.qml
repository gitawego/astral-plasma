import QtQuick
import QtQuick.Layouts
import Astral.Kernel 1.0
import ".."
import Astral.Kernel.Host 1.0

SmoothFlickable {
    id: root

    // Design tokens from the assistant context (the window fills it from ThemePort).
    readonly property var theme: (typeof AssistantContext !== "undefined" && AssistantContext.theme)
        ? AssistantContext.theme : ({})
    readonly property var colors: (typeof AssistantContext !== "undefined" && AssistantContext.colors)
        ? AssistantContext.colors : ({})

    contentWidth: width
    contentHeight: msgCol.implicitHeight + 40
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    property bool testMode: false
    property var testMessages: null

    readonly property var currentMessages: {
        if (testMode && testMessages !== null) return testMessages;
        if (AssistantContext.assistant != null) {
            let _ = AssistantContext.assistant.messagesRevision;
            return AssistantContext.assistant.messages;
        }
        return [];
    }

    function scrollToBottom() {
        if (contentHeight > height) {
            contentY = contentHeight - height;
        }
    }

    Connections {
        target: (AssistantContext.assistant != null) ? AssistantPort : null
        function onMessagesChanged() {
            Qt.callLater(root.scrollToBottom);
        }
        function onActiveStreamingContentChanged() {
            Qt.callLater(root.scrollToBottom);
        }
    }

    onContentHeightChanged: {
        Qt.callLater(root.scrollToBottom);
    }

    function parseBlocks(content) {
        if (!content) return [{ type: "text", text: "" }];
        const blocks = [];
        const regex = /```mermaid\s*\n([\s\S]*?)```/g;
        let lastIndex = 0;
        let match;

        while ((match = regex.exec(content)) !== null) {
            if (match.index > lastIndex) {
                const txt = content.substring(lastIndex, match.index).trim();
                if (txt.length > 0) {
                    blocks.push({ type: "text", text: txt });
                }
            }
            blocks.push({ type: "mermaid", source: match[1].trim() });
            lastIndex = regex.lastIndex;
        }

        if (lastIndex < content.length) {
            const remaining = content.substring(lastIndex).trim();
            if (remaining.length > 0) {
                blocks.push({ type: "text", text: remaining });
            }
        }

        return blocks.length > 0 ? blocks : [{ type: "text", text: content }];
    }

    function normalizeMarkdown(text) {
        if (!text) return "";
        let str = String(text);
        // Split by fenced code blocks (``` or ~~~) so we never modify headers inside code fences
        const parts = str.split(/(```[\s\S]*?```|~~~[\s\S]*?~~~)/g);
        for (let i = 0; i < parts.length; i += 2) {
            let chunk = parts[i];
            // 1. Ensure blank line before any ATX heading so top block margin is preserved
            chunk = chunk.replace(/([^\n])\r?\n(#{1,6}[ \t]+)/g, "$1\n\n$2");
            // 2. ATX headings:
            chunk = chunk.replace(/^(#{1,6})[ \t]+([^\n]+)$/gm, function(match, hashes, title) {
                const cleanTitle = title.replace(/\s+#+\s*$/, "").trim();
                const level = hashes.length;
                if (level === 1) return "## " + cleanTitle;
                if (level === 2) return "### " + cleanTitle;
                if (level === 3) return "#### " + cleanTitle;
                if (level === 4) {
                    const inner = cleanTitle.replace(/^[*_]+|[*_]+$/g, "").trim();
                    return "#### *" + inner + "*";
                }
                if (level === 5) return "##### " + cleanTitle;
                return "###### " + cleanTitle;
            });
            // 3. Setext headings (with optional preceding text blank line):
            chunk = chunk.replace(/([^\n])\r?\n([^\n#`~]+)\r?\n={2,}$/gm, "$1\n\n## $2");
            chunk = chunk.replace(/^([^\n#`~]+)\r?\n={2,}$/gm, "## $1");
            chunk = chunk.replace(/([^\n])\r?\n([^\n#`~]+)\r?\n-{2,}$/gm, "$1\n\n### $2");
            chunk = chunk.replace(/^([^\n#`~]+)\r?\n-{2,}$/gm, "### $1");
            parts[i] = chunk;
        }
        return parts.join("");
    }

    Column {
        id: msgCol
        width: root.width - (theme.padLarge * 2)
        x: theme.padLarge
        y: theme.padSmall
        spacing: theme.spaceMedium

    Repeater {
        model: root.currentMessages
        delegate: Item {
            id: delegateItem
            width: msgCol.width
            implicitHeight: delCol.implicitHeight

            readonly property bool isUser: modelData.role === "user"
            readonly property bool isTool: modelData.role === "tool"
            readonly property bool isSystem: modelData.role === "system"

            readonly property bool isLastAssistantMessage: index === (root.currentMessages.length - 1) && modelData.role === "assistant"
            readonly property bool isCurrentlyStreaming: isLastAssistantMessage && (AssistantContext.assistant != null && AssistantContext.assistant.isStreaming)
            readonly property int itemRevision: (AssistantContext.assistant != null) ? AssistantContext.assistant.messagesRevision : 0

            readonly property string fullContent: {
                let _ = itemRevision;
                if (isCurrentlyStreaming) {
                    let live = (AssistantContext.assistant != null) ? AssistantContext.assistant.activeStreamingContent : "";
                    if (live && live.length > 0) return live;
                    return "Thinking...";
                }
                let msg = (root.currentMessages && index < root.currentMessages.length) ? root.currentMessages[index] : modelData;
                return (msg && msg.content) ? msg.content : "";
            }

            readonly property var contentBlocks: root.parseBlocks(fullContent)
            readonly property var attachedImages: {
                let _ = itemRevision;
                let msg = (root.currentMessages && index < root.currentMessages.length) ? root.currentMessages[index] : modelData;
                let imgs = (msg && msg.images && msg.images.length > 0) ? msg.images : [];
                let fls = (msg && msg.files && msg.files.length > 0) ? msg.files : [];
                return imgs.concat(fls);
            }

            Column {
                id: delCol
                width: parent.width
                spacing: 6

                // Attached Files Strip (User uploads or message attachments)
                Item {
                    id: imagesContainer
                    width: parent.width
                    implicitHeight: delegateItem.attachedImages.length > 0 ? imagesRow.implicitHeight : 0
                    height: implicitHeight
                    visible: delegateItem.attachedImages.length > 0

                    Row {
                        id: imagesRow
                        anchors.right: isUser ? parent.right : undefined
                        anchors.left: isUser ? undefined : parent.left
                        spacing: 8

                        Repeater {
                            model: delegateItem.attachedImages
                            delegate: Rectangle {
                                readonly property bool isImg: /\.(png|jpg|jpeg|webp|svg|gif|bmp)$/i.test(String(modelData))
                                width: isImg ? Math.min(160, Math.round(msgCol.width * 0.38)) : Math.min(220, Math.max(120, fileCardRow.implicitWidth + 24))
                                height: isImg ? 110 : 44
                                radius: 10
                                clip: true
                                color: (colors.isDarkMode) ? Qt.rgba(0.12, 0.14, 0.20, 0.85) : colors.glassCard
                                border.width: 1
                                border.color: colors.glassBorderSpecular

                                Image {
                                    visible: isImg
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    source: isImg ? (String(modelData).startsWith("file://") ? String(modelData) : ("file://" + String(modelData))) : ""
                                    fillMode: Image.PreserveAspectCrop
                                    smooth: true
                                }

                                RowLayout {
                                    id: fileCardRow
                                    visible: !isImg
                                    anchors.fill: parent
                                    anchors.margins: 8
                                    spacing: 8

                                    Rectangle {
                                        implicitWidth: 28
                                        implicitHeight: 22
                                        radius: 4
                                        color: Qt.alpha(colors.primary, 0.20)
                                        border.width: 1
                                        border.color: Qt.alpha(colors.primary, 0.40)

                                        Text {
                                            anchors.centerIn: parent
                                            text: {
                                                let p = String(modelData);
                                                let parts = p.split(".");
                                                return parts.length > 1 ? parts[parts.length - 1].toUpperCase().substring(0, 4) : "FILE";
                                            }
                                            font.family: theme.fontMonospace
                                            font.pixelSize: 9
                                            font.weight: Font.Bold
                                            color: colors.primary
                                        }
                                    }

                                    Text {
                                        text: {
                                            let p = String(modelData);
                                            let parts = p.split("/");
                                            return parts[parts.length - 1];
                                        }
                                        font.family: theme.fontFamily
                                        font.pixelSize: 11
                                        color: colors.m3onSurface
                                        elide: Text.ElideMiddle
                                        Layout.fillWidth: true
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        let p = String(modelData).startsWith("file://") ? String(modelData) : ("file://" + String(modelData));
                                        Qt.openUrlExternally(p);
                                    }
                                }
                            }
                        }
                    }
                }

                // Render Content Blocks (Text and Mermaid Diagrams)
                Repeater {
                    model: delegateItem.contentBlocks
                    delegate: Item {
                        id: blockItem
                        width: msgCol.width
                        implicitHeight: blockLoader.implicitHeight

                        Loader {
                            id: blockLoader
                            width: msgCol.width
                            sourceComponent: modelData.type === "mermaid" ? mermaidComp : textComp
                        }

                        // Mermaid Diagram Component
                        Component {
                            id: mermaidComp
                            Item {
                                width: msgCol.width
                                implicitHeight: mCard.implicitHeight
                                MermaidDiagramCard {
                                    id: mCard
                                    width: Math.min(msgCol.width * 0.95, 600)
                                    mermaidSource: modelData.source || ""
                                    x: isUser ? (msgCol.width - width) : 0
                                }
                            }
                        }

                        // Standard Text Bubble Component
                        Component {
                            id: textComp
                            Item {
                                width: msgCol.width
                                implicitHeight: bubbleRect.implicitHeight

                                Rectangle {
                                    id: bubbleRect
                                    x: isUser ? (msgCol.width - width) : 0
                                    width: isUser 
                                        ? Math.min(msgCol.width * 0.90, bubbleText.implicitWidth + 32)
                                        : (isTool ? Math.min(msgCol.width * 0.95, bubbleText.implicitWidth + 24) : msgCol.width)
                                    height: bubbleText.implicitHeight + (isUser ? 20 : (isTool ? 20 : 12))
                                    implicitHeight: bubbleText.implicitHeight + (isUser ? 20 : (isTool ? 20 : 12))
                                    radius: isUser ? 14 : (isTool ? 8 : 0)
                                    color: isUser 
                                        ? (colors.isDarkMode ? Qt.tint(Qt.alpha(colors.m3primaryContainer, 0.85), Qt.rgba(0, 0, 0, 0.20)) : Qt.alpha(colors.m3primaryContainer, 0.90))
                                        : (isTool ? (colors.isDarkMode ? Qt.rgba(0.04, 0.05, 0.08, 0.60) : Qt.rgba(0.96, 0.97, 0.99, 0.70)) : "transparent")
                                    border.width: (isUser || isTool) ? 1 : 0
                                    border.color: isUser ? colors.primary : (isTool ? colors.glassBorderSpecular : "transparent")

                                    Text {
                                        id: bubbleText
                                        x: isUser ? 16 : (isTool ? 12 : 4)
                                        y: isUser ? 10 : (isTool ? 10 : 4)
                                        width: isUser 
                                            ? Math.min(implicitWidth, msgCol.width * 0.90 - 32)
                                            : (isTool ? Math.min(implicitWidth, msgCol.width * 0.95 - 24) : (msgCol.width - 8))
                                        text: isTool ? (modelData.text || "") : root.normalizeMarkdown(modelData.text || "")
                                        textFormat: isTool ? Text.PlainText : Text.MarkdownText
                                        font.family: isTool ? theme.fontMonospace : theme.fontFamily
                                        font.pixelSize: (theme.fontBodySmall) ? theme.fontBodySmall : 13
                                        lineHeight: 1.25
                                        color: isUser ? colors.m3onPrimaryContainer : colors.m3onSurface
                                        wrapMode: Text.Wrap
                                    }
                                }
                            }
                        }
                    }
                }

                // Interactive Tool Proposal Cards (if any)
                Repeater {
                    model: {
                        let _ = itemRevision;
                        if (isCurrentlyStreaming && AssistantContext.assistant != null) {
                            return AssistantContext.assistant.activeToolProposals || [];
                        }
                        return (modelData.tool_calls && modelData.tool_calls.length > 0) ? modelData.tool_calls : [];
                    }
                    delegate: ToolConfirmationCard {
                        toolProposal: modelData
                        onApproved: {
                            if (AssistantContext.assistant != null) AssistantContext.assistant.approveToolCall(modelData);
                        }
                        onDenied: {
                            if (AssistantContext.assistant != null) AssistantContext.assistant.denyToolCall(modelData);
                        }
                    }
                }
            }
        }
    }
}
}
