import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: root
    color: BrandTheme.subtleSurface

    required property var api
    signal openWebViewRequested(string title, string url)

    property string filterMode: "current" // "current" | "past"

    function todayIso()
    {
        const d = new Date()
        const y = d.getFullYear()
        const m = String(d.getMonth() + 1).padStart(2, "0")
        const day = String(d.getDate()).padStart(2, "0")
        return `${y}-${m}-${day}`
    }

    function normalizedEndDate(ev)
    {
        if (!ev) return ""
        const raw = String(ev.endDate || ev.date || "").trim()
        return raw.length >= 10 ? raw.slice(0, 10) : raw
    }

    readonly property var filteredRegistrations: {
        const all = (root.api && root.api.registrations) ? root.api.registrations : []
        const cutoff = todayIso()
        const showPast = (root.filterMode === "past")
        const result = []

        for (let i = 0; i < all.length; i++)
        {
            const ev = all[i]
            if (!ev) continue
            const endStr = normalizedEndDate(ev)
            // Treat missing end dates as current so valid upcoming items aren't hidden.
            const isPast = endStr.length > 0 && endStr < cutoff
            if (isPast === showPast)
            {
                result.push(ev)
            }
        }
        return result
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Button {
                Layout.fillWidth: true
                text: "Current"
                checkable: true
                checked: root.filterMode === "current"
                onClicked: root.filterMode = "current"
            }

            Button {
                Layout.fillWidth: true
                text: "Past"
                checkable: true
                checked: root.filterMode === "past"
                onClicked: root.filterMode = "past"
            }
        }

        ListView {
            id: registrationsList
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 6
            clip: true
            model: root.filteredRegistrations

            delegate: EventAgendaRow {
                width: registrationsList.width
                height: 64
                eventData: modelData
                onClicked: function(title, url) {
                    root.openWebViewRequested(title, url)
                }
            }

            Label {
                anchors.centerIn: parent
                visible: registrationsList.count === 0 && (!root.api || !root.api.busy)
                text: root.filterMode === "past"
                      ? "No past event registrations."
                      : "No current event registrations."
                horizontalAlignment: Text.AlignHCenter
                color: BrandTheme.mutedInk
            }
        }
    }
}