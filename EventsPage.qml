import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: root
    spacing: 0

    required property var api
    signal openEventRequested(string title, string url)

    property date currentMonth: new Date(new Date().getFullYear(), new Date().getMonth(), 1)
    property date selectedDate: new Date()
    property var monthPages: [[], [], []]
    property var selectedDayEvents: []

    function isoDate(d)
    {
        const y = d.getFullYear()
        const m = String(d.getMonth() + 1).padStart(2, "0")
        const day = String(d.getDate()).padStart(2, "0")
        return `${y}-${m}-${day}`
    }

    function monthLabel(d)
    {
        return d.toLocaleDateString(Qt.locale(), "MMMM yyyy")
    }

    function shiftMonth(delta)
    {
        root.currentMonth = new Date(root.currentMonth.getFullYear(), root.currentMonth.getMonth() + delta, 1)
        rebuildViews()
    }

    function computeEventsForDay(isoStr)
    {
        const list = []
        if (!root.api || !root.api.events) return list
        for (let i = 0; i < root.api.events.length; i++)
        {
            const ev = root.api.events[i]
            if (ev && ev.date === isoStr)
            {
                list.push(ev)
            }
        }
        return list
    }

    function extractUniqueEvents()
    {
        const allEvents = (root.api && root.api.events) ? root.api.events : []
        const uniqueEvents = []
        const seen = {}
        for (let i = 0; i < allEvents.length; i++)
        {
            const ev = allEvents[i]
            if (!ev || !ev.startDate) continue
            const startStr = ev.startDate
            const endStr = ev.endDate || ev.date || ev.startDate
            const key = `${ev.title || ""}|${startStr}|${endStr}|${ev.url || ""}`
            if (!seen[key])
            {
                seen[key] = true
                uniqueEvents.push({
                    title: ev.title || "Event",
                    startDate: startStr,
                    endDate: endStr,
                    time: ev.time || "",
                    location: ev.location || "",
                    url: ev.url || BrandTheme.eventsFallbackUrl,
                    color: ev.color || "#1A73E8"
                })
            }
        }
        return uniqueEvents
    }

    function computeWeekRowsForMonth(targetMonthDate, uniqueEvents)
    {
        const firstOfMonth = new Date(targetMonthDate.getFullYear(), targetMonthDate.getMonth(), 1)
        const mondayOffset = (firstOfMonth.getDay() + 6) % 7
        const gridStart = new Date(firstOfMonth.getFullYear(), firstOfMonth.getMonth(), 1 - mondayOffset)
        const todayIso = isoDate(new Date())
        const selIso = isoDate(root.selectedDate)

        const rows = []
        for (let w = 0; w < 6; w++)
        {
            const days = []
            for (let c = 0; c < 7; c++)
            {
                const idx = w * 7 + c
                const cellDate = new Date(gridStart.getFullYear(), gridStart.getMonth(), gridStart.getDate() + idx)
                const cIso = isoDate(cellDate)
                days.push({
                    dateObj: cellDate,
                    iso: cIso,
                    dayNum: cellDate.getDate(),
                    inMonth: cellDate.getMonth() === targetMonthDate.getMonth(),
                    isSelected: cIso === selIso,
                    isToday: cIso === todayIso
                })
            }

            const weekStartIso = days[0].iso
            const weekEndIso = days[6].iso

            const rawBars = []
            for (let e = 0; e < uniqueEvents.length; e++)
            {
                const uev = uniqueEvents[e]
                if (uev.endDate < weekStartIso || uev.startDate > weekEndIso) continue

                let startCol = 0
                let endCol = 6
                for (let c = 0; c < 7; c++)
                {
                    if (days[c].iso >= uev.startDate)
                    {
                        startCol = c
                        break
                    }
                }
                for (let c = 6; c >= 0; c--)
                {
                    if (days[c].iso <= uev.endDate)
                    {
                        endCol = c
                        break
                    }
                }
                if (endCol >= startCol)
                {
                    rawBars.push({
                        title: uev.title,
                        url: uev.url,
                        color: uev.color,
                        startCol: startCol,
                        endCol: endCol,
                        spanCols: endCol - startCol + 1,
                        lane: 0
                    })
                }
            }

            const laneEnds = []
            for (let b = 0; b < rawBars.length; b++)
            {
                const bar = rawBars[b]
                let placedLane = -1
                for (let l = 0; l < laneEnds.length; l++)
                {
                    if (bar.startCol > laneEnds[l])
                    {
                        placedLane = l
                        laneEnds[l] = bar.endCol
                        break
                    }
                }
                if (placedLane === -1)
                {
                    placedLane = laneEnds.length
                    laneEnds.push(bar.endCol)
                }
                bar.lane = placedLane
            }

            rows.push({
                weekIndex: w,
                days: days,
                bars: rawBars,
                laneCount: Math.min(laneEnds.length, 2)
            })
        }
        return rows
    }

    function rebuildViews()
    {
        const uniqueEvents = extractUniqueEvents()
        const prevM = new Date(root.currentMonth.getFullYear(), root.currentMonth.getMonth() - 1, 1)
        const currM = new Date(root.currentMonth.getFullYear(), root.currentMonth.getMonth(), 1)
        const nextM = new Date(root.currentMonth.getFullYear(), root.currentMonth.getMonth() + 1, 1)

        monthPages = [
            computeWeekRowsForMonth(prevM, uniqueEvents),
            computeWeekRowsForMonth(currM, uniqueEvents),
            computeWeekRowsForMonth(nextM, uniqueEvents)
        ]
        selectedDayEvents = computeEventsForDay(isoDate(selectedDate))

        if (monthCarousel && monthCarousel.currentIndex !== 1)
        {
            monthCarousel.positionViewAtIndex(1, ListView.SnapPosition)
        }
    }

    function clear()
    {
        monthPages = [[], [], []]
        selectedDayEvents = []
    }

    // Monday-first weekday header
    Row {
        id: weekdayHeaderRow
        Layout.fillWidth: true
        Layout.preferredHeight: 28

        Repeater {
            model: ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]
            Item {
                width: weekdayHeaderRow.width / 7
                height: weekdayHeaderRow.height

                Label {
                    anchors.fill: parent
                    text: modelData
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    font.pixelSize: 11
                    font.bold: true
                    color: "#5F6368"
                }
            }
        }
    }

    // 3-Month Horizontal Carousel
    ListView {
        id: monthCarousel
        Layout.fillWidth: true
        Layout.preferredHeight: Math.round(root.height * 0.62)
        orientation: ListView.Horizontal
        snapMode: ListView.SnapOneItem
        highlightRangeMode: ListView.StrictlyEnforceRange
        highlightMoveDuration: 220
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        model: root.monthPages
        currentIndex: 1

        onWidthChanged: {
            if (width > 0)
            {
                positionViewAtIndex(currentIndex, ListView.SnapPosition)
            }
        }

        onMovementEnded: {
            if (currentIndex === 0)
            {
                root.shiftMonth(-1)
            } else if (currentIndex === 2)
            {
                root.shiftMonth(1)
            }
        }

        delegate: Item {
            id: monthPage
            width: monthCarousel.width
            height: monthCarousel.height

            property var pageRows: modelData || []

            Column {
                id: monthGridColumn
                anchors.fill: parent
                spacing: 0

                Repeater {
                    model: monthPage.pageRows

                    Item {
                        id: weekRowItem
                        width: monthGridColumn.width
                        height: monthGridColumn.height / 6

                        property var rowDays: (modelData && modelData.days) ? modelData.days : []
                        property var rowBars: (modelData && modelData.bars) ? modelData.bars : []
                        property real colWidth: width / 7

                        Row {
                            anchors.fill: parent
                            Repeater {
                                model: weekRowItem.rowDays

                                Rectangle {
                                    id: dayCell
                                    width: weekRowItem.colWidth
                                    height: weekRowItem.height
                                    color: "#FFFFFF"
                                    border.color: "#E8EAED"
                                    border.width: 0.5

                                    property var dObj: (modelData && modelData.dateObj) ? modelData.dateObj : null
                                    property int dNum: (modelData && modelData.dayNum) ? Number(modelData.dayNum) : 0
                                    property bool dSelected: modelData ? Boolean(modelData.isSelected) : false
                                    property bool dToday: modelData ? Boolean(modelData.isToday) : false
                                    property bool dInMonth: modelData ? Boolean(modelData.inMonth) : true

                                    Rectangle {
                                        width: 24
                                        height: 24
                                        radius: 12
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.top: parent.top
                                        anchors.topMargin: 3
                                        color: dayCell.dSelected ? BrandTheme.accent
                                             : dayCell.dToday ? BrandTheme.subtleSurface : "transparent"

                                        Text {
                                            anchors.centerIn: parent
                                            text: dayCell.dNum > 0 ? dayCell.dNum : ""
                                            font.pixelSize: 12
                                            font.bold: dayCell.dSelected || dayCell.dToday
                                            color: dayCell.dSelected ? "#FFFFFF"
                                                 : !dayCell.dInMonth ? "#9AA0A6" : "#202124"
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: {
                                            if (!dayCell.dObj) return
                                            root.selectedDate = dayCell.dObj
                                            if (!dayCell.dInMonth)
                                            {
                                                root.currentMonth = new Date(dayCell.dObj.getFullYear(), dayCell.dObj.getMonth(), 1)
                                            }
                                            rebuildViews()
                                        }
                                    }
                                }
                            }
                        }

                        Repeater {
                            model: weekRowItem.rowBars

                            Rectangle {
                                id: spanBar
                                property int sCol: modelData ? Number(modelData.startCol) : 0
                                property int sSpan: modelData ? Number(modelData.spanCols) : 1
                                property int sLane: modelData ? Number(modelData.lane) : 0
                                property string bTitle: (modelData && modelData.title) ? modelData.title : "Event"
                                property string bUrl: (modelData && modelData.url) ? modelData.url : ""
                                property string bColor: BrandTheme.colorForTitle(spanBar.bTitle, modelData ? modelData.color : undefined)

                                visible: sLane < 2
                                x: sCol * weekRowItem.colWidth + 2
                                y: 29 + sLane * 18
                                width: Math.max(12, sSpan * weekRowItem.colWidth - 4)
                                height: 15
                                radius: 3
                                color: bColor

                                Text {
                                    anchors.fill: parent
                                    anchors.leftMargin: 4
                                    anchors.rightMargin: 4
                                    text: spanBar.bTitle
                                    color: "#FFFFFF"
                                    font.pixelSize: 9
                                    font.bold: true
                                    elide: Text.ElideRight
                                    verticalAlignment: Text.AlignVCenter
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: root.openEventRequested(spanBar.bTitle, spanBar.bUrl)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Selected Day Agenda
    Rectangle {
        Layout.fillWidth: true
        Layout.fillHeight: true
        color: BrandTheme.subtleSurface

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 8

            Label {
                text: root.selectedDate.toLocaleDateString(Qt.locale(), "dddd, d MMMM")
                font.pixelSize: 15
                font.bold: true
                color: BrandTheme.ink
            }

            ListView {
                id: dayAgendaList
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 6
                clip: true
                model: root.selectedDayEvents

                delegate: Rectangle {
                    id: agendaRow
                    width: dayAgendaList.width
                    height: 64
                    radius: 8
                    color: BrandTheme.subtleSurface
                    border.color: BrandTheme.border

                    property string evTitle: (modelData && modelData.title) ? modelData.title : "Event"
                    property string evTime: (modelData && modelData.time) ? modelData.time : ""
                    property string evLocation: (modelData && modelData.location) ? modelData.location : ""
                    property string evStart: (modelData && modelData.startDate) ? modelData.startDate : ""
                    property string evEnd: (modelData && modelData.endDate) ? modelData.endDate : ""
                    property string evUrl: (modelData && modelData.url) ? modelData.url : ""
                    property string evColor: (modelData && modelData.color) ? modelData.color : "#1A73E8"

                    function subtitleText()
                    {
                        const parts = []
                        if (evTime.length > 0) parts.push(evTime)
                        if (evStart.length > 0 && evEnd.length > 0 && evStart !== evEnd)
                        {
                            parts.push(`${evStart} to ${evEnd}`)
                        }
                        if (evLocation.length > 0) parts.push(evLocation)
                        return parts.join(" · ")
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 10
                        Rectangle {
                            width: 5
                            Layout.fillHeight: true
                            radius: 3
                            color: BrandTheme.colorForTitle(agendaRow.evTitle, agendaRow.evColor)
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Label {
                                text: agendaRow.evTitle
                                font.bold: true
                                font.pixelSize: 14
                                color: BrandTheme.ink
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Label {
                                text: agendaRow.subtitleText()
                                font.pixelSize: 12
                                color: BrandTheme.mutedInk
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.openEventRequested(agendaRow.evTitle, agendaRow.evUrl)
                    }
                }

                Label {
                    anchors.centerIn: parent
                    visible: dayAgendaList.count === 0
                    text: "No events scheduled on this day."
                    color: BrandTheme.mutedInk
                }
            }
        }
    }
}