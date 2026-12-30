import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: root
    spacing: 0

    required property var api
    signal openWebViewRequested(string title, string url)

    property string activeForumId: ""
    property string activeForumUrl: ""
    property string activeForumTitle: ""
    property string activeTopicUrl: ""
    property string activeTopicTitle: ""

    property bool scrollToBottomOnNextLoad: true

    readonly property bool canGoBack: activeForumUrl.length > 0 || activeTopicUrl.length > 0
    readonly property string headerTitle: activeTopicTitle.length > 0 ? activeTopicTitle
                                        : activeForumTitle.length > 0 ? activeForumTitle
                                        : "Chat"

    function goBack()
    {
        if (activeTopicUrl.length > 0)
        {
            activeTopicUrl = ""
            activeTopicTitle = ""
            if (root.api) {
                root.api.fetchForumTopics(root.activeForumId || root.activeForumUrl)
            }
            return true
        }
        if (activeForumUrl.length > 0)
        {
            activeForumUrl = ""
            activeForumTitle = ""
            if (root.api) {
                root.api.fetchForums(true)
            }
            return true
        }
        return false
    }

    function reset()
{
        activeForumId = ""
        activeForumUrl = ""
        activeForumTitle = ""
        activeTopicUrl = ""
        activeTopicTitle = ""
    }

    // Level 0: Categorized forums
    ListView {
        id: forumsList
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: root.activeForumUrl.length === 0
        clip: true
        model: root.api.forums

        section.property: "category"
        section.criteria: ViewSection.FullString
        section.labelPositioning: ViewSection.InlineLabels
        section.delegate: Rectangle {
            width: forumsList.width
            height: 34
            color: BrandTheme.subtleSurface

            Label {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: 18
                anchors.right: parent.right
                anchors.rightMargin: 18
                text: section
                font.bold: true
                font.pixelSize: 13
                color: BrandTheme.primary
                elide: Text.ElideRight
            }
        }

        PullToRefresh {
            flickable: forumsList
            refreshing: root.api ? root.api.busy : false
            onRefreshRequested: {
                if (root.api) root.api.fetchForums(true)
            }
        }

        delegate: ItemDelegate {
            width: parent.width
            implicitHeight: 64
            leftPadding: 18
            rightPadding: 18

            readonly property int unreadCount: Number(modelData.unreadCount || 0)

            contentItem: RowLayout {
                spacing: 12

                Label {
                    Layout.fillWidth: true
                    text: modelData.title || "Forum"
                    font.pixelSize: 17
                    color: BrandTheme.ink
                    elide: Text.ElideRight
                    verticalAlignment: Text.AlignVCenter
                }

                Rectangle {
                    visible: unreadCount > 0
                    implicitWidth: Math.max(24, forumBadgeText.implicitWidth + 12)
                    implicitHeight: 24
                    radius: height / 2
                    color: "#D93025"

                    Label {
                        id: forumBadgeText
                        anchors.centerIn: parent
                        text: unreadCount > 99 ? "99+" : String(unreadCount)
                        color: "#FFFFFF"
                        font.pixelSize: 12
                        font.bold: true
                    }
                }
            }

            onClicked: {
                root.activeForumId = String(modelData.id || "")
                root.activeForumTitle = modelData.title || "Forum"
                root.activeForumUrl = modelData.url || ""
                root.api.fetchForumTopics(modelData.id || root.activeForumUrl)
            }
        }

        Label {
            anchors.centerIn: parent
            visible: parent.count === 0 && !root.api.busy
            text: "No forums found.\nTap below to open the live forums page."
            horizontalAlignment: Text.AlignHCenter
            color: "#5F6368"
        }
    }

    // Level 1: Topics inside selected forum
    ListView {
        id: topicsList
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: root.activeForumUrl.length > 0 && root.activeTopicUrl.length === 0
        clip: true
        model: root.api.forumTopics

        PullToRefresh {
            flickable: topicsList
            refreshing: root.api ? root.api.busy : false
            onRefreshRequested: {
                if (root.api) {
                    root.api.fetchForumTopics(root.activeForumId || root.activeForumUrl)
                }
            }
        }

        delegate: ItemDelegate {
            width: parent.width
            implicitHeight: 72
            leftPadding: 18
            rightPadding: 18

            readonly property int unreadCount: Number(modelData.unreadCount || 0)

            contentItem: RowLayout {
                spacing: 12

                Label {
                    Layout.fillWidth: true
                    text: modelData.title || modelData.name || "Topic"
                    font.pixelSize: 17
                    color: BrandTheme.ink
                    elide: Text.ElideRight
                    verticalAlignment: Text.AlignVCenter
                }

                Rectangle {
                    visible: unreadCount > 0
                    implicitWidth: Math.max(24, topicBadgeText.implicitWidth + 12)
                    implicitHeight: 24
                    radius: height / 2
                    color: "#D93025"

                    Label {
                        id: topicBadgeText
                        anchors.centerIn: parent
                        text: unreadCount > 99 ? "99+" : String(unreadCount)
                        color: "#FFFFFF"
                        font.pixelSize: 12
                        font.bold: true
                    }
                }
            }

            onClicked: {
                root.activeTopicTitle = modelData.title || modelData.name || "Topic"
                root.activeTopicUrl = String(modelData.id || modelData.url || "")
                root.api.fetchTopicPosts(root.activeTopicUrl)
            }
        }

        Label {
            anchors.centerIn: parent
            visible: parent.count === 0 && !root.api.busy
            text: "No topics parsed for this forum."
            color: "#5F6368"
        }
    }

    // New Topic composer (Level 1: inside a forum, before opening a topic)
    ColumnLayout {
        visible: root.activeForumUrl.length > 0 && root.activeTopicUrl.length === 0
        Layout.fillWidth: true
        Layout.margins: 8
        spacing: 8

        TextField {
            id: newTopicNameInput
            Layout.fillWidth: true
            implicitHeight: 48
            placeholderText: "New topic title..."
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            TextField {
                id: newTopicBodyInput
                Layout.fillWidth: true
                implicitHeight: 48
                placeholderText: "First message..."
            }

            Button {
                text: "Create"
                implicitHeight: 48
                implicitWidth: 88
                enabled: newTopicNameInput.text.trim().length > 0 &&
                         newTopicBodyInput.text.trim().length > 0 &&
                         !root.api.busy
                onClicked: {
                    const forumKey = root.activeForumId || root.activeForumUrl
                    root.api.createForumTopic(forumKey, newTopicNameInput.text, newTopicBodyInput.text)
                    newTopicNameInput.text = ""
                    newTopicBodyInput.text = ""
                }
            }
        }
    }

    // Level 2: Chat bubbles for selected topic
    ListView {
        id: chatList
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: root.activeTopicUrl.length > 0
        clip: true
        spacing: 8
        model: root.api.topicPosts

        Connections {
            target: root.api
            function onTopicPostsChanged() {
                Qt.callLater(function() {
                    if (chatList.count > 0) {
                        chatList.positionViewAtEnd()
                    }
                })
            }
        }

        PullToRefresh {
            flickable: chatList
            refreshing: root.api ? root.api.busy : false
            onRefreshRequested: {
                if (root.api && root.activeTopicUrl.length > 0) {
                    root.api.fetchTopicPosts(root.activeTopicUrl)
                }
            }
        }

        delegate: Item {
            width: parent.width
            height: bubble.height + 8

            readonly property string authorName: modelData.author || "Member"
            readonly property string meName: (root.api && root.api.currentUsername) ? root.api.currentUsername : ""
            readonly property bool isMine: meName.length > 0 && authorName.toLowerCase() === meName.toLowerCase()

            Rectangle {
                id: bubble
                width: Math.min(parent.width * 0.78, parent.width - 32)
                height: bubbleCol.implicitHeight + 18
                radius: 12
                color: isMine ? BrandTheme.outgoingBubble : BrandTheme.subtleSurface
                x: isMine ? (parent.width - width - 20) : 12
                y: 4

                ColumnLayout {
                    id: bubbleCol
                    anchors.fill: parent
                    anchors.margins: 9
                    spacing: 3

                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            text: authorName
                            font.bold: true
                            font.pixelSize: 12
                            color: isMine ? BrandTheme.outgoingInk : BrandTheme.primary
                        }
                        Label {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignRight
                            text: modelData.createdAt || ""
                            font.pixelSize: 10
                            color: BrandTheme.ink
                            elide: Text.ElideRight
                        }
                    }

                    Label {
                        Layout.fillWidth: true
                        text: modelData.body || ""
                        wrapMode: Text.WordWrap
                        color: BrandTheme.mutedInk
                    }
                }
            }
        }
    }

    // Composer when inside a topic
    RowLayout {
        visible: root.activeTopicUrl.length > 0
        Layout.fillWidth: true
        Layout.margins: 8
        spacing: 8

        TextField {
            id: messageInput
            Layout.fillWidth: true
            implicitHeight: 48
            placeholderText: "Write a message..."
        }

        Button {
            text: "Send"
            implicitHeight: 48
            implicitWidth: 76
            enabled: messageInput.text.trim().length > 0 && !root.api.busy
            onClicked: {
                root.api.createTopicPost(root.activeTopicUrl, messageInput.text)
                messageInput.text = ""
            }
        }
    }
}