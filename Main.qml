import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtWebView
import Tendenci

ApplicationWindow {
    id: win
    width: 412
    height: 892
    visible: true
    title: BrandTheme.appName

    property string activePage: "events" // "events", "chat", "registrations"
    property string activeEventUrl: ""
    property string activeEventTitle: ""
    property var sessionCookies: []
    property bool pendingVaultLogin: false

    property string lastRegisteredUsername: ""
    property string authFeedbackMessage: ""
    property bool authFeedbackIsError: false

    function closeEventWebView() {
        win.activeEventUrl = ""
        win.activeEventTitle = ""
    }

    function openEvent(title, url) {
        win.activeEventTitle = title && title.length > 0 ? title : "Event"
        const targetUrl = url && url.length > 0 ? url : BrandTheme.eventsFallbackUrl
        if (win.activeEventUrl === targetUrl) {
            eventWebView.reload()
        } else {
            win.activeEventUrl = targetUrl
        }
    }

    function navigateBack() {
        if (win.activeEventUrl.length > 0) {
            win.closeEventWebView()
        } else if (win.activePage === "chat") {
            chatPage.goBack()
        }
    }

    function selectPage(page) {
        win.closeEventWebView()
        win.activePage = page
        navDrawer.close()
        rootContainer.forceActiveFocus()
        if (page === "chat") {
            api.fetchForums()
        } else if (page === "registrations") {
            api.fetchEvents(false)
        }
    }

    ApiClient {
        id: api
        baseUrl: BrandTheme.baseUrl

        onLoggedInChanged: function(loggedIn, cookies) {
            if (loggedIn) {
                win.authFeedbackMessage = ""
                win.sessionCookies = cookies || []
                api.fetchEvents()
                if (!win.pendingVaultLogin) {
                    credentialVault.saveCredentials(BrandTheme.appName, usernameInput.text, passwordInput.text)
                }
            } else {
                win.sessionCookies = []
                eventWebViewItem.clearCookies()
                win.closeEventWebView()
                rootContainer.forceActiveFocus()
                eventsPage.clear()
                chatPage.reset()
            }
            win.pendingVaultLogin = false
        }

        onEventsChanged: eventsPage.rebuildViews()

        onRegistrationFinished: function(success, message) {
            win.authFeedbackIsError = !success
            win.authFeedbackMessage = message
            if (success) {
                if (win.lastRegisteredUsername.length > 0) {
                    usernameInput.text = win.lastRegisteredUsername
                    passwordInput.text = ""
                    registerDialog.close()
                }
            }
            else {
                registerCaptcha.text = ""
            }
        }

        onPasswordResetFinished: function(success, message) {
            win.authFeedbackIsError = !success
            win.authFeedbackMessage = message
            if (success) {
                forgotPasswordDialog.close()
            }
            else {
                resetCaptcha.text = ""
            }
        }
    }

    CredentialVault {
        id: credentialVault
    }

    header: ToolBar {
        visible: api.loggedIn
        background: Rectangle { color: BrandTheme.surface }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 12

            ToolButton {
                visible: win.activeEventUrl.length === 0 && !(win.activePage === "chat" && chatPage.canGoBack)
                implicitWidth: 48
                implicitHeight: 48
                onClicked: navDrawer.open()

                contentItem: Column {
                    topPadding: 10
                    bottomPadding: 10
                    leftPadding: 7
                    rightPadding: 7
                    spacing: 4
                    Repeater {
                        model: 3
                        Rectangle {
                            width: 22
                            height: 2.5
                            radius: 1
                            color: BrandTheme.ink
                        }
                    }
                }
            }

            ToolButton {
                visible: win.activeEventUrl.length > 0 || (win.activePage === "chat" && chatPage.canGoBack)
                implicitWidth: 48
                implicitHeight: 48
                onClicked: win.navigateBack()

                contentItem: Column {
                    topPadding: 10
                    bottomPadding: 10
                    leftPadding: 7
                    rightPadding: 7

                    Canvas {
                        width: 20
                        height: 20
                        onPaint: {
                            const ctx = getContext("2d")
                            ctx.reset()
                            ctx.strokeStyle = BrandTheme.ink
                            ctx.lineWidth = 2.5
                            ctx.lineCap = "round"
                            ctx.lineJoin = "round"
                            ctx.beginPath()
                            ctx.moveTo(13, 3)
                            ctx.lineTo(6, 9)
                            ctx.lineTo(13, 15)
                            ctx.stroke()
                        }
                    }
                }
            }

            Item {
                readonly property bool isCalendarHeader:
                    win.activeEventUrl.length === 0 && win.activePage === "events"

                Layout.fillWidth: true
                Layout.fillHeight: true

                RowLayout {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.right: parent.right
                    spacing: 6

                    Label {
                        text: {
                            if (win.activeEventUrl.length > 0) return win.activeEventTitle
                            if (win.activePage === "chat") return chatPage.headerTitle
                            if (win.activePage === "registrations") return "Registrations"
                            return eventsPage.monthLabel(eventsPage.currentMonth)
                        }
                        font.pixelSize: 19
                        font.bold: true
                        color: BrandTheme.ink
                        elide: Text.ElideRight
                        Layout.maximumWidth: parent.width - 20
                    }

                    Canvas {
                        visible: parent.parent.isCalendarHeader
                        Layout.preferredWidth: 14
                        Layout.preferredHeight: 14
                        Layout.alignment: Qt.AlignVCenter
                        onPaint: {
                            const ctx = getContext("2d")
                            ctx.reset()
                            ctx.strokeStyle = BrandTheme.ink
                            ctx.lineWidth = 2.2
                            ctx.lineCap = "round"
                            ctx.lineJoin = "round"
                            ctx.beginPath()
                            ctx.moveTo(3, 5)
                            ctx.lineTo(7, 9.5)
                            ctx.lineTo(11, 5)
                            ctx.stroke()
                        }
                    }

                    Item { Layout.fillWidth: true }
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: parent.isCalendarHeader
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: eventsPage.openMonthPicker()
                }
            }

            BusyIndicator {
                running: api.busy
                visible: api.busy
                Layout.preferredWidth: 22
                Layout.preferredHeight: 22
            }
        }
    }

    Drawer {
        id: navDrawer
        width: Math.min(win.width * 0.72, 280)
        height: win.height
        interactive: api.loggedIn

        onClosed: rootContainer.forceActiveFocus()

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 96
                color: BrandTheme.primary

                Label {
                    anchors.left: parent.left
                    anchors.bottom: parent.bottom
                    anchors.margins: 16
                    text: BrandTheme.appName
                    color: "#FFFFFF"
                    font.pixelSize: 20
                    font.bold: true
                }
            }

            ItemDelegate {
                Layout.fillWidth: true
                text: "Events"
                implicitHeight: 56
                highlighted: win.activePage === "events"
                onClicked: win.selectPage("events")
            }

            ItemDelegate {
                Layout.fillWidth: true
                text: "Chat"
                implicitHeight: 56
                highlighted: win.activePage === "chat"
                onClicked: win.selectPage("chat")
            }

            ItemDelegate {
                Layout.fillWidth: true
                text: "Registrations"
                implicitHeight: 56
                highlighted: win.activePage === "registrations"
                onClicked: win.selectPage("registrations")
            }

            Item { Layout.fillHeight: true }

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: BrandTheme.border
            }

            ItemDelegate {
                Layout.fillWidth: true
                text: "Sign Out"
                implicitHeight: 56
                onClicked: {
                    navDrawer.close()
                    win.activePage = "events"
                    chatPage.reset()
                    credentialVault.clearCredentials()
                    api.logout()
                }
            }
        }
    }

    LoginView {
        anchors.fill: parent
        visible: !api.loggedIn
        api: api
        credentialVault: credentialVault
    }

    // Shared WebView for Events and Registrations
    Item {
        id: eventWebViewItem
        anchors.fill: parent
        visible: api.loggedIn && win.activeEventUrl.length > 0
        focus: visible

        property bool pendingCookieClear: false

        Keys.onBackPressed: function(event) {
            event.accepted = true
            win.closeEventWebView()
        }

        function clearCookies() {
            if (eventWebViewLoader.item) {
                eventWebViewLoader.item.deleteAllCookies()
            } else {
                pendingCookieClear = true
            }
        }

        Loader {
            id: eventWebViewLoader
            anchors.fill: parent
            active: eventWebViewItem.visible && width > 0 && height > 0

            sourceComponent: WebView {
                id: eventWebView
                x: 0
                y: 0
                width: eventWebViewLoader.width
                height: eventWebViewLoader.height
                url: win.activeEventUrl

                property bool iosLayoutKicked: false
                property bool pendingWidthRestore: false

                Connections {
                    target: win
                    enabled: eventWebView.pendingWidthRestore
                    function onFrameSwapped() {
                        eventWebView.pendingWidthRestore = false
                        eventWebView.width = Qt.binding(function() { return eventWebViewLoader.width })
                    }
                }

                onLoadingChanged: function(loadRequest) {
                    if (loadRequest.status === WebView.LoadStartedStatus) {
                        syncCookies()
                        if (Qt.platform.os === "ios" && !iosLayoutKicked) {
                            iosLayoutKicked = true
                            width = eventWebViewLoader.width - 1
                            pendingWidthRestore = true
                        }
                    }
                }

                function syncCookies() {
                    if (eventWebViewItem.pendingCookieClear) {
                        deleteAllCookies()
                        eventWebViewItem.pendingCookieClear = false
                    }
                    if (!api.loggedIn || !win.sessionCookies) return
                    for (let i = 0; i < win.sessionCookies.length; i++) {
                        const c = win.sessionCookies[i]
                        if (c && c.name) {
                            setCookie(c.domain || BrandTheme.siteHost, c.name, c.value || "")
                        }
                    }
                }
            }
        }
    }

    Item {
        id: rootContainer
        anchors.fill: parent
        visible: api.loggedIn && win.activeEventUrl.length === 0
        focus: visible

        Keys.onBackPressed: function(event) {
            if (navDrawer.opened) {
                event.accepted = true
                navDrawer.close()
                return
            }
            else if (win.activeEventUrl.length > 0 || (win.activePage === "chat" && chatPage.canGoBack)) {
                event.accepted = true
                win.navigateBack()
                return
            }
            event.accepted = false
        }

        EventsPage {
            id: eventsPage
            anchors.fill: parent
            visible: win.activePage === "events"
            api: api
            onOpenEventRequested: function(title, url) { win.openEvent(title, url) }
        }

        ChatPage {
            id: chatPage
            anchors.fill: parent
            visible: win.activePage === "chat"
            api: api
        }

        RegistrationsPage {
            id: registrationsPage
            anchors.fill: parent
            visible: win.activePage === "registrations"
            api: api
        }

        Connections {
            target: credentialVault
            function onCredentialsUnlocked(username, password) {
                win.pendingVaultLogin = true
                usernameInput.text = username
                passwordInput.text = password
                api.login(username, password)
            }
        }
    }
}