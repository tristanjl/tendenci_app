import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: root
    radius: 8
    color: BrandTheme.subtleSurface
    border.color: BrandTheme.border

    property var eventData: ({})
    property bool alwaysShowDate: false
    signal clicked(string title, string url)

    readonly property string evTitle: (eventData && eventData.title) ? eventData.title : "Event"
    readonly property string evTime: (eventData && eventData.time) ? eventData.time : ""
    readonly property string evLocation: (eventData && eventData.location) ? eventData.location : ""
    readonly property string evStartRaw: (eventData && eventData.startDate) ? eventData.startDate : (eventData && eventData.date ? eventData.date : "")
    readonly property string evEndRaw: (eventData && eventData.endDate) ? eventData.endDate : ""
    readonly property string evUrl: (eventData && eventData.url) ? eventData.url : ""
    readonly property string evColor: (eventData && eventData.color) ? eventData.color : BrandTheme.defaultEventColor

    readonly property bool isAllDay: {
        if (eventData && eventData.allDay !== undefined) return Boolean(eventData.allDay)
        const t = evTime.trim().toLowerCase()
        return t === "all day" || t === "00:00"
    }

    function formatShortDate(isoStr)
    {
        if (!isoStr) return ""
        const parts = String(isoStr).slice(0, 10).split("-")
        if (parts.length !== 3) return isoStr
        const y = Number(parts[0])
        const m = Number(parts[1]) - 1
        const d = Number(parts[2])
        const dt = new Date(y, m, d)
        if (isNaN(dt.getTime())) return isoStr
        return Qt.locale().toString(dt, "dddd, d MMM")
    }

    function subtitleText()
    {
        const parts = []
        const startFmt = formatShortDate(evStartRaw)
        const endFmt = formatShortDate(evEndRaw)
        const isMultiDay = startFmt.length > 0 && endFmt.length > 0 && startFmt !== endFmt

        if (!isAllDay && evTime.length > 0)
        {
            parts.push(evTime)
        }

        if (isMultiDay)
        {
            parts.push(`${startFmt} to ${endFmt}`)
        }
        else if (alwaysShowDate && startFmt.length > 0)
        {
            parts.push(startFmt)
        }

        if (evLocation.length > 0)
        {
            parts.push(evLocation)
        }

        return parts.join(" · ")
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: 10
        spacing: 10

        Rectangle {
            width: 5
            Layout.fillHeight: true
            radius: 3
            color: BrandTheme.colorForTitle(root.evTitle, root.evColor)
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Label {
                text: root.evTitle
                font.bold: true
                font.pixelSize: 14
                color: BrandTheme.ink
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            Label {
                visible: text.length > 0
                text: root.subtitleText()
                font.pixelSize: 12
                color: BrandTheme.mutedInk
                elide: Text.ElideRight
                Layout.fillWidth: true
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: root.clicked(root.evTitle, root.evUrl)
    }
}