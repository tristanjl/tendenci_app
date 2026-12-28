import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: root
    radius: 8
    color: BrandTheme.subtleSurface
    border.color: BrandTheme.border

    property var eventData: ({})
    signal clicked(string title, string url)

    readonly property string evTitle: (eventData && eventData.title) ? eventData.title : "Event"
    readonly property string evTime: (eventData && eventData.time) ? eventData.time : ""
    readonly property string evLocation: (eventData && eventData.location) ? eventData.location : ""
    readonly property string evStart: (eventData && eventData.startDate) ? eventData.startDate : (eventData && eventData.date ? eventData.date : "")
    readonly property string evEnd: (eventData && eventData.endDate) ? eventData.endDate : ""
    readonly property string evUrl: (eventData && eventData.url) ? eventData.url : ""
    readonly property string evColor: (eventData && eventData.color) ? eventData.color : "#1A73E8"

    function subtitleText()
    {
        const parts = []
        if (evTime.length > 0) parts.push(evTime)
        if (evStart.length > 0 && evEnd.length > 0 && evStart !== evEnd)
        {
            parts.push(`${evStart} to ${evEnd}`)
        }
        else if (evStart.length > 0 && evTime.length === 0)
        {
            parts.push(evStart)
        }
        if (evLocation.length > 0) parts.push(evLocation)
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