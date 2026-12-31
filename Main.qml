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
        eventWebViewItem.applyCookies()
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
            api.fetchRegistrations()
        }
    }

    function triggerLogin() {
        if (!api.busy) {
            win.authFeedbackMessage = ""
            win.pendingVaultLogin = false
            passwordInput.focus = false
            api.login(usernameInput.text, passwordInput.text)
        }
    }

    function openForgotPasswordDialog() {
        win.authFeedbackMessage = ""
        resetEmailInput.text = usernameInput.text.trim()
        resetCaptchaInput.text = ""
        api.fetchResetCaptcha()
        forgotPasswordDialog.open()
    }

    function openRegisterDialog() {
        win.authFeedbackMessage = ""
        regUsernameInput.text = ""
        regFirstNameInput.text = ""
        regLastNameInput.text = ""
        regEmailInput.text = ""
        regEmailConfirmInput.text = ""
        regPasswordInput.text = ""
        regPasswordConfirmInput.text = ""
        registerCaptchaInput.text = ""
        acceptTermsCheckBox.checked = false
        api.fetchRegisterCaptcha()
        registerDialog.open()
    }

    ApiClient {
        id: api
        baseUrl: BrandTheme.baseUrl

        onLoggedInChanged: function(loggedIn, cookies) {
            if (loggedIn) {
                win.authFeedbackMessage = ""
                win.sessionCookies = cookies || []
                eventWebViewItem.applyCookies()
                api.fetchEventsIcs()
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
                registerCaptchaInput.text = ""
            }
        }

        onPasswordResetFinished: function(success, message) {
            win.authFeedbackIsError = !success
            win.authFeedbackMessage = message
            if (success) {
                forgotPasswordDialog.close()
            }
            else {
                resetCaptchaInput.text = ""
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
                            color: "#1F1F1F"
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
                            ctx.strokeStyle = "#1F1F1F"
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

            Label {
                Layout.alignment: Qt.AlignVCenter
                verticalAlignment: Text.AlignVCenter
                text: {
                    if (win.activeEventUrl.length > 0) return win.activeEventTitle
                    if (win.activePage === "chat") return chatPage.headerTitle
                    if (win.activePage === "registrations") return "Registrations"
                    return eventsPage.monthLabel(eventsPage.currentMonth)
                }
                font.pixelSize: 19
                font.bold: true
                color: "#1F1F1F"
                elide: Text.ElideRight
                Layout.fillWidth: true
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
                color: "#E0E0E0"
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

    // Login Gate
    Item {
        anchors.fill: parent
        visible: !api.loggedIn

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: BrandTheme.loginBackdropTop }
                GradientStop { position: 1.0; color: BrandTheme.loginBackdropBottom }
            }
        }

        ColumnLayout {
            anchors.centerIn: parent
            width: Math.min(parent.width - 40, 360)
            spacing: 14

            Label {
                text: BrandTheme.appName
                font.pixelSize: 24
                font.bold: true
                color: "#202124"
                Layout.alignment: Qt.AlignHCenter
            }

            Label {
                text: qsTr("Sign in to %1 to view the calendar.").arg(BrandTheme.siteHost)
                font.pixelSize: 13
                color: "#5F6368"
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
                Layout.fillWidth: true
            }

            TextField {
                id: usernameInput
                placeholderText: "Username"
                Layout.fillWidth: true
                inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                EnterKey.type: Qt.EnterKeyNext
                onAccepted: passwordInput.forceActiveFocus()
            }

            TextField {
                id: passwordInput
                placeholderText: "Password"
                echoMode: TextInput.Password
                Layout.fillWidth: true
                inputMethodHints: Qt.ImhSensitiveData
                EnterKey.type: Qt.EnterKeyGo
                onAccepted: win.triggerLogin()
            }

            Button {
                text: api.busy ? "Signing In..." : "Sign In"
                enabled: !api.busy
                Layout.fillWidth: true
                onClicked: win.triggerLogin()
            }

            RowLayout {
                Layout.fillWidth: true

                ToolButton {
                    text: qsTr("Forgot my password?")
                    enabled: !api.busy
                    onClicked: win.openForgotPasswordDialog()
                }

                Item { Layout.fillWidth: true }

                ToolButton {
                    text: qsTr("Create Account")
                    enabled: !api.busy
                    onClicked: win.openRegisterDialog()
                }
            }

            Label {
                text: win.authFeedbackMessage.length > 0 ? win.authFeedbackMessage : api.statusMessage
                font.pixelSize: 12
                color: win.authFeedbackMessage.length > 0 && !win.authFeedbackIsError
                       ? "#1E8E3E"
                       : BrandTheme.errorText
                visible: text.length > 0
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
        }

        Component.onCompleted: {
            if (!api.loggedIn && credentialVault.hasSavedCredentials) {
                credentialVault.tryAutoUnlockOnce(BrandTheme.appName)
            }
        }
    }

    // Direct "Forgot my password?" Dialog (no WebView)
    Dialog {
        id: forgotPasswordDialog
        title: qsTr("Reset Password")
        modal: true
        anchors.centerIn: parent
        width: Math.min(win.width - 36, 380)

        contentItem: ColumnLayout {
            spacing: 12

            Label {
                text: qsTr("Enter the email address associated with your %1 account.").arg(BrandTheme.siteHost)
                font.pixelSize: 13
                color: BrandTheme.mutedInk
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }

            TextField {
                id: resetEmailInput
                placeholderText: qsTr("Email")
                Layout.fillWidth: true
                inputMethodHints: Qt.ImhEmailCharactersOnly | Qt.ImhNoAutoUppercase
                onAccepted: forgotPasswordDialog.accept()
            }

            RowLayout {
                Image {
                    source: api.resetCaptchaUrl;
                    cache: false;
                    fillMode: Image.PreserveAspectFit;
                    Layout.preferredHeight: 48;
                    Layout.fillWidth: true
                }

                TextField {
                    id: resetCaptchaInput;
                    placeholderText: qsTr("Type the letters");
                    inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                }

                Button {
                    text: qsTr("Refresh");
                    enabled: !api.busy;
                    onClicked: api.fetchResetCaptcha()
                }
            }

            Label {
                text: win.authFeedbackMessage
                font.pixelSize: 12
                color: win.authFeedbackIsError ? BrandTheme.errorText : "#1E8E3E"
                visible: win.authFeedbackMessage.length > 0
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
        }

        footer: RowLayout {
            Layout.fillWidth: true
            Layout.margins: 12

            Button {
                text: qsTr("Cancel")
                enabled: !api.busy
                onClicked: forgotPasswordDialog.close()
            }

            Item { Layout.fillWidth: true }

            Button {
                text: api.busy ? qsTr("Sending...") : qsTr("Reset")
                enabled: !api.busy
                onClicked: {
                    win.authFeedbackMessage = ""
                    api.requestPasswordReset(resetEmailInput.text, resetCaptchaInput.text)
                }
            }
        }
    }

    // Direct Registration + Terms of Service Dialog (no WebView)
    Dialog {
        id: registerDialog
        title: qsTr("Create Account")
        modal: true
        anchors.centerIn: parent
        width: Math.min(win.width - 36, 380)

        footer: RowLayout {
            Layout.fillWidth: true
            Layout.margins: 12

            Button {
                text: qsTr("Cancel")
                enabled: !api.busy
                onClicked: registerDialog.close()
            }

            Item { Layout.fillWidth: true }

            Button {
                text: api.busy ? qsTr("Registering...") : qsTr("Register")
                enabled: !api.busy && acceptTermsCheckBox.checked
                onClicked: {
                    win.authFeedbackMessage = ""
                    win.lastRegisteredUsername = regUsernameInput.text.trim()
                    api.registerAccount(
                        regUsernameInput.text,
                        regFirstNameInput.text,
                        regLastNameInput.text,
                        regEmailInput.text,
                        regEmailConfirmInput.text,
                        regPasswordInput.text,
                        regPasswordConfirmInput.text,
                        acceptTermsCheckBox.checked,
                        registerCaptchaInput.text
                    )
                }
            }
        }

        contentItem: ScrollView {
            implicitHeight: Math.min(win.height * 0.65, 500)
            clip: true

            ColumnLayout {
                width: registerDialog.availableWidth
                spacing: 10

                TextField {
                    id: regUsernameInput
                    placeholderText: qsTr("Username")
                    Layout.fillWidth: true
                    inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                }

                TextField {
                    id: regFirstNameInput
                    placeholderText: qsTr("First Name")
                    Layout.fillWidth: true
                }

                TextField {
                    id: regLastNameInput
                    placeholderText: qsTr("Last Name")
                    Layout.fillWidth: true
                }

                TextField {
                    id: regEmailInput
                    placeholderText: qsTr("Email")
                    Layout.fillWidth: true
                    inputMethodHints: Qt.ImhEmailCharactersOnly | Qt.ImhNoAutoUppercase
                }

                TextField {
                    id: regEmailConfirmInput
                    placeholderText: qsTr("Confirm Email")
                    Layout.fillWidth: true
                    inputMethodHints: Qt.ImhEmailCharactersOnly | Qt.ImhNoAutoUppercase
                }

                TextField {
                    id: regPasswordInput
                    placeholderText: qsTr("Password")
                    echoMode: TextInput.Password
                    Layout.fillWidth: true
                    inputMethodHints: Qt.ImhSensitiveData
                }

                TextField {
                    id: regPasswordConfirmInput
                    placeholderText: qsTr("Confirm Password")
                    echoMode: TextInput.Password
                    Layout.fillWidth: true
                    inputMethodHints: Qt.ImhSensitiveData
                }

                Frame {
                    Layout.fillWidth: true
                    padding: 10
                    background: Rectangle {
                        color: BrandTheme.subtleSurface
                        border.color: BrandTheme.border
                        radius: 4
                    }

                    ColumnLayout {
                        width: parent.width
                        spacing: 6

                        Label {
                            text: qsTr("Terms of Service")
                            font.bold: true
                            font.pixelSize: 13
                        }

                        Label {
                            text: qsTr("By registering an account on %1, you agree to follow community guidelines, provide accurate registration details, and comply with applicable site policies.").arg(BrandTheme.siteHost)
                            font.pixelSize: 12
                            color: BrandTheme.mutedInk
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }

                        Label {
                            text: qsTr("Open full Terms of Service in browser")
                            font.pixelSize: 12
                            color: BrandTheme.primary
                            font.underline: true
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Qt.openUrlExternally(BrandTheme.termsUrl)
                            }
                        }
                    }
                }

                CheckBox {
                    id: acceptTermsCheckBox
                    text: qsTr("I agree to the Terms of Service")
                    Layout.fillWidth: true
                }

                RowLayout {
                    Image {
                        source: api.registerCaptchaUrl;
                        cache: false;
                        fillMode: Image.PreserveAspectFit;
                        Layout.preferredHeight: 48;
                        Layout.fillWidth: true
                    }

                    TextField {
                        id: registerCaptchaInput;
                        placeholderText: qsTr("Type the letters");
                        inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                    }

                    Button {
                        text: qsTr("Refresh");
                        enabled: !api.busy;
                        onClicked: api.fetchRegisterCaptcha()
                    }
                }

                Label {
                    text: win.authFeedbackMessage
                    font.pixelSize: 12
                    color: win.authFeedbackIsError ? BrandTheme.errorText : "#1E8E3E"
                    visible: win.authFeedbackMessage.length > 0
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }
            }
        }
    }

    // Shared WebView for Events, Forums, and Registrations
    Item {
        id: eventWebViewItem
        anchors.fill: parent
        visible: api.loggedIn && win.activeEventUrl.length > 0
        focus: visible

        Keys.onBackPressed: function(event) {
            event.accepted = true
            win.closeEventWebView()
        }

        function applyCookies() {
            if (!api.loggedIn || !win.sessionCookies) return
            for (let i = 0; i < win.sessionCookies.length; i++) {
                const c = win.sessionCookies[i]
                if (c && c.name) {
                    eventWebView.setCookie(c.domain || BrandTheme.siteHost, c.name, c.value || "")
                }
            }
        }

        function clearCookies() {
            eventWebView.deleteAllCookies()
        }

        WebView {
            id: eventWebView
            anchors.fill: parent
            url: win.activeEventUrl
            onLoadingChanged: function(loadRequest) {
                if (loadRequest.status === WebView.LoadStartedStatus) {
                    eventWebViewItem.applyCookies()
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