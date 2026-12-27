import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: root
    spacing: 0

    required property var api
    signal openWebViewRequested(string title, string url)

    ListView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        model: root.api.registrations

        delegate: ItemDelegate {
            width: parent.width
            text: modelData.title || "Event Registration"
            onClicked: root.openWebViewRequested(modelData.title || "Registration", modelData.url || "")
        }

        Label {
            anchors.centerIn: parent
            visible: parent.count === 0 && !root.api.busy
            text: "No registrations found.\nTap 'Open in WebView' to view directly."
            horizontalAlignment: Text.AlignHCenter
            color: "#5F6368"
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.margins: 8
        spacing: 8

        Button {
            text: "Refresh"
            onClicked: root.api.fetchRegistrations(true)
        }

        Button {
            Layout.fillWidth: true
            text: "Open in WebView"
            onClicked: root.openWebViewRequested("My Registrations", BrandTheme.registrationsFallbackUrl)
        }
    }
}