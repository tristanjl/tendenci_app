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
        const raw = String(ev.endDate || ev.startDate || "").trim()
        return raw.length >= 10 ? raw.slice(0, 10) : raw
    }

    function parseEndMs(ev)
    {
        if (!ev) return NaN
        const raw = String(ev.endDateTime || ev.endDate || "").trim()
        if (!raw) return NaN
        // If only YYYY-MM-DD is present, treat end of that local day
        const normalized = /^\d{4}-\d{2}-\d{2}$/.test(raw) ? `${raw}T23:59:59.999` : raw
        const ms = Date.parse(normalized)
        return Number.isNaN(ms) ? NaN : ms
    }

    readonly property var filteredRegistrations: {
        const all = (root.api && root.api.registrations) ? root.api.registrations : []
        const nowMs = Date.now()
        const showPast = (root.filterMode === "past")
        const result = []

        for (let i = 0; i < all.length; i++)
        {
            const ev = all[i]
            if (!ev) continue
            const endMs = parseEndMs(ev)
            const isPast = !Number.isNaN(endMs) && endMs < nowMs
            if (isPast === showPast)
            {
                result.push(ev)
            }
        }
        return result
    }

    function eventYear(ev)
    {
        if (!ev) return NaN
        const raw = String(ev.startDate || ev.date || ev.endDate || "").trim()
        if (raw.length < 4) return NaN
        const y = Number(raw.slice(0, 4))
        return Number.isNaN(y) ? NaN : y
    }

    readonly property var displayEntries: {
        const list = root.filteredRegistrations || []
        const entries = []
        const currentYear = new Date().getFullYear()

        let hasOtherYear = false
        for (let i = 0; i < list.length; i++)
        {
            const y = eventYear(list[i])
            if (!Number.isNaN(y) && y !== currentYear)
            {
                hasOtherYear = true
                break
            }
        }

        let lastHeaderYear = null
        for (let i = 0; i < list.length; i++)
        {
            const ev = list[i]
            const y = eventYear(ev)
            const validYear = !Number.isNaN(y)

            if (hasOtherYear && validYear && y !== lastHeaderYear)
            {
                entries.push({ isHeader: true, yearLabel: String(y) })
                lastHeaderYear = y
            }

            entries.push({ isHeader: false, eventData: ev })
        }

        return entries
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
            model: root.displayEntries

            PullToRefresh {
                flickable: registrationsList
                refreshing: root.api ? root.api.busy : false
                onRefreshRequested: {
                    if (root.api) {
                        root.api.fetchRegistrations(true)
                    }
                }
            }

            delegate: Loader {
                width: registrationsList.width
                sourceComponent: (modelData && modelData.isHeader) ? yearHeaderComponent : eventRowComponent
                property var entryData: modelData
            }

            Component {
                id: yearHeaderComponent

                Label {
                    width: registrationsList.width
                    topPadding: 8
                    bottomPadding: 2
                    leftPadding: 2
                    text: entryData ? entryData.yearLabel : ""
                    font.pixelSize: 13
                    font.bold: true
                    color: BrandTheme.mutedInk
                }
            }

            Component {
                id: eventRowComponent

                EventAgendaRow {
                    width: registrationsList.width
                    height: 64
                    eventData: entryData ? entryData.eventData : ({})
                    alwaysShowDate: true
                    onClicked: function(title, url) {
                        root.openWebViewRequested(title, url)
                    }
                }
            }

            Label {
                anchors.centerIn: parent
                visible: root.displayEntries.length === 0 && (!root.api || !root.api.busy)
                text: root.filterMode === "past"
                      ? "No past event registrations."
                      : "No current event registrations."
                horizontalAlignment: Text.AlignHCenter
                color: BrandTheme.mutedInk
            }
        }
    }
}