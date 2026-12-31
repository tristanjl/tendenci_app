import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root

    required property var api
    required property var credentialVault

    property bool pendingVaultLogin: false
    property string lastRegisteredUsername: ""
    property string authFeedbackMessage: ""
    property bool authFeedbackIsError: false

    component CaptchaRow: RowLayout {
        property alias imageSource: captchaImg.source
        property alias text: captchaField.text
        signal refreshClicked()

        Image {
            id: captchaImg
            cache: false
            fillMode: Image.PreserveAspectFit
            Layout.preferredHeight: 48
            Layout.fillWidth: true
        }

        TextField {
            id: captchaField
            placeholderText: qsTr("Type the letters")
            inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
        }

        Button {
            text: qsTr("Refresh")
            enabled: !root.api.busy
            onClicked: refreshClicked()
        }
    }

    Connections {
        target: root.api

        function onLoggedInChanged(loggedIn) {
            if (loggedIn) {
                root.authFeedbackMessage = ""
                if (!root.pendingVaultLogin) {
                    root.credentialVault.saveCredentials(
                        BrandTheme.appName,
                        usernameInput.text,
                        passwordInput.text
                    )
                }
            }
            root.pendingVaultLogin = false
        }

        function onRegistrationFinished(success, message) {
            root.authFeedbackIsError = !success
            root.authFeedbackMessage = message
            if (success) {
                if (root.lastRegisteredUsername.length > 0) {
                    usernameInput.text = root.lastRegisteredUsername
                    passwordInput.text = ""
                }
                registerDialog.close()
            } else {
                registerCaptchaRow.text = ""
            }
        }

        function onPasswordResetFinished(success, message) {
            root.authFeedbackIsError = !success
            root.authFeedbackMessage = message
            if (success) {
                forgotPasswordDialog.close()
            } else {
                resetCaptchaRow.text = ""
            }
        }
    }

    Connections {
        target: root.credentialVault

        function onCredentialsUnlocked(username, password) {
            root.pendingVaultLogin = true
            usernameInput.text = username
            passwordInput.text = password
            root.api.login(username, password)
        }
    }

    function triggerLogin() {
        if (!api.busy) {
            root.authFeedbackMessage = ""
            root.pendingVaultLogin = false
            passwordInput.focus = false
            api.login(usernameInput.text, passwordInput.text)
        }
    }

    function openForgotPasswordDialog() {
        root.authFeedbackMessage = ""
        resetEmailInput.text = usernameInput.text.trim()
        resetCaptchaInput.text = ""
        api.fetchResetCaptcha()
        forgotPasswordDialog.open()
    }

    function openRegisterDialog() {
        root.authFeedbackMessage = ""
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
            color: BrandTheme.ink
            Layout.alignment: Qt.AlignHCenter
        }

        Label {
            text: qsTr("Sign in to %1 to view the calendar.").arg(BrandTheme.siteHost)
            font.pixelSize: 13
            color: BrandTheme.mutedInk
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
            onAccepted: root.triggerLogin()
        }

        Button {
            text: api.busy ? "Signing In..." : "Sign In"
            enabled: !api.busy
            Layout.fillWidth: true
            onClicked: root.triggerLogin()
        }

        RowLayout {
            Layout.fillWidth: true

            ToolButton {
                text: qsTr("Forgot my password?")
                enabled: !api.busy
                onClicked: root.openForgotPasswordDialog()
            }

            Item { Layout.fillWidth: true }

            ToolButton {
                text: qsTr("Create Account")
                enabled: !api.busy
                onClicked: root.openRegisterDialog()
            }
        }

        Label {
            text: root.authFeedbackMessage.length > 0 ? root.authFeedbackMessage : api.statusMessage
            font.pixelSize: 12
            color: root.authFeedbackMessage.length > 0 && !root.authFeedbackIsError
                   ? BrandTheme.successText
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

    // Direct "Forgot my password?" Dialog (no WebView)
    Dialog {
        id: forgotPasswordDialog
        title: qsTr("Reset Password")
        modal: true
        anchors.centerIn: parent
        width: Math.min(root.width - 36, 380)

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

            CaptchaRow {}

            Label {
                text: root.authFeedbackMessage
                font.pixelSize: 12
                color: root.authFeedbackIsError ? BrandTheme.errorText : BrandTheme.successText
                visible: root.authFeedbackMessage.length > 0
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
                    root.authFeedbackMessage = ""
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
        width: Math.min(root.width - 36, 380)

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
                    root.authFeedbackMessage = ""
                    root.lastRegisteredUsername = regUsernameInput.text.trim()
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
            implicitHeight: Math.min(root.height * 0.65, 500)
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

                CaptchaRow {}

                Label {
                    text: root.authFeedbackMessage
                    font.pixelSize: 12
                    color: root.authFeedbackIsError ? BrandTheme.errorText : BrandTheme.successText
                    visible: root.authFeedbackMessage.length > 0
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }
            }
        }
    }

    // Move triggerLogin(), openForgotPasswordDialog(), openRegisterDialog(),
    // the login backdrop + ColumnLayout, forgotPasswordDialog, and registerDialog here,
    // replacing the two captcha RowLayouts with CaptchaRow { ... }
    // and using BrandTheme.termsUrl in the Terms of Service link.
}