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
    readonly property string selectedDateIso: isoDate(selectedDate)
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
        const all = (root.api && root.api.events) ? root.api.events : []
        const list = all.filter(ev => ev && ev.startDate <= isoStr && ev.endDate >= isoStr)
        list.sort((a, b) => (a.startDateTime || "").localeCompare(b.startDateTime || ""))
        return list
    }

    function computeWeekRowsForMonth(targetMonthDate, uniqueEvents)
    {
        const firstOfMonth = new Date(targetMonthDate.getFullYear(), targetMonthDate.getMonth(), 1)
        const mondayOffset = (firstOfMonth.getDay() + 6) % 7
        const gridStart = new Date(firstOfMonth.getFullYear(), firstOfMonth.getMonth(), 1 - mondayOffset)
        const todayIso = isoDate(new Date())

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

            rawBars.sort((a, b) => a.startCol - b.startCol || b.spanCols - a.spanCols)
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
            })
        }
        return rows
    }

    function rebuildViews()
    {
        const uniqueEvents = (root.api && root.api.events) ? root.api.events : []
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

    function openMonthPicker()
    {
        monthPickerDialog.pickerYear = root.currentMonth.getFullYear()
        monthPickerDialog.open()
    }

    function jumpToMonth(year, monthIndex)
    {
        root.currentMonth = new Date(year, monthIndex, 1)
        rebuildViews()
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
                    color: BrandTheme.mutedInk
                }
            }
        }
    }

    // 3-Month Horizontal Carousel
    Item {
        id: carouselContainer
        Layout.fillWidth: true
        Layout.preferredHeight: Math.round(root.height * 0.62)

        property real gridPullDistance: 0
        property bool gridDragging: false
        ListView {
            id: monthCarousel
            anchors.fill: parent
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
                                        color: BrandTheme.surface
                                        border.color: BrandTheme.dayCellBorder
                                        border.width: 0.5

                                        property var dObj: (modelData && modelData.dateObj) ? modelData.dateObj : null
                                        property int dNum: (modelData && modelData.dayNum) ? Number(modelData.dayNum) : 0
                                        property string dIso: (modelData && modelData.iso) ? modelData.iso : ""
                                        readonly property bool dSelected: dIso === root.selectedDateIso
                                        property bool dToday: modelData ? Boolean(modelData.isToday) : false
                                        property bool dInMonth: modelData ? Boolean(modelData.inMonth) : true

                                        Rectangle {
                                            width: 24
                                            height: 24
                                            radius: 12
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            anchors.top: parent.top
                                            anchors.topMargin: 3
                                            color: dayCell.dSelected ? BrandTheme.secondary
                                                 : dayCell.dToday ? BrandTheme.subtleSurface : "transparent"

                                            Text {
                                                anchors.centerIn: parent
                                                text: dayCell.dNum > 0 ? dayCell.dNum : ""
                                                font.pixelSize: 12
                                                font.bold: dayCell.dSelected || dayCell.dToday
                                                color: dayCell.dSelected ? BrandTheme.surface
                                                     : !dayCell.dInMonth ? BrandTheme.outOfMonthInk : BrandTheme.ink
                                            }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            onClicked: {
                                                if (!dayCell.dObj) return
                                                root.selectedDate = dayCell.dObj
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
                                    property string bColor: (modelData && modelData.color) ? modelData.color : BrandTheme.defaultEventColor

                                    visible: sLane < 3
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
                                        color: BrandTheme.surface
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

        DragHandler {
            id: gridPullHandler
            target: null
            acceptedDevices: PointerDevice.TouchScreen | PointerDevice.Mouse
            xAxis.enabled: false
            yAxis.enabled: true

            onActiveChanged: {
                carouselContainer.gridDragging = active
                if (!active) {
                    carouselContainer.gridPullDistance = 0
                }
            }

            onTranslationChanged: {
                if (!active) return
                if (translation.y > 0 && Math.abs(translation.y) > Math.abs(translation.x) * 1.35) {
                    carouselContainer.gridPullDistance = translation.y
                } else {
                    carouselContainer.gridPullDistance = 0
                }
            }
        }

        PullToRefresh {
            refreshing: root.api ? root.api.busy : false
            externalPullDistance: carouselContainer.gridPullDistance
            externalDragging: carouselContainer.gridDragging
            onRefreshRequested: {
                if (root.api) {
                    root.api.fetchEvents(true)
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

                PullToRefresh {
                    flickable: dayAgendaList
                    refreshing: root.api ? root.api.busy : false
                    onRefreshRequested: {
                        if (root.api) {
                            root.api.fetchEvents(true)
                        }
                    }
                }

                delegate: EventAgendaRow {
                    width: dayAgendaList.width
                    height: 64
                    eventData: modelData
                    onClicked: function(title, url) {
                        root.openEventRequested(title, url)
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

    Dialog {
        id: monthPickerDialog
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(parent ? parent.width - 40 : 320, 340)
        modal: true

        property int pickerYear: root.currentMonth.getFullYear()
        readonly property var monthNames: [
            "Jan", "Feb", "Mar", "Apr",
            "May", "Jun", "Jul", "Aug",
            "Sep", "Oct", "Nov", "Dec"
        ]

        contentItem: ColumnLayout {
            spacing: 14

            // Year stepper
            RowLayout {
                Layout.fillWidth: true

                ToolButton {
                    text: "‹"
                    font.pixelSize: 22
                    font.bold: true
                    onClicked: monthPickerDialog.pickerYear -= 1
                }

                Label {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: String(monthPickerDialog.pickerYear)
                    font.pixelSize: 18
                    font.bold: true
                    color: BrandTheme.ink
                }

                ToolButton {
                    text: "›"
                    font.pixelSize: 22
                    font.bold: true
                    onClicked: monthPickerDialog.pickerYear += 1
                }
            }

            // 3x4 Month grid (1-tap jump)
            GridLayout {
                Layout.fillWidth: true
                columns: 4
                rowSpacing: 8
                columnSpacing: 8

                Repeater {
                    model: monthPickerDialog.monthNames

                    Rectangle {
                        readonly property bool isCurrent:
                            monthPickerDialog.pickerYear === root.currentMonth.getFullYear()
                            && index === root.currentMonth.getMonth()

                        Layout.fillWidth: true
                        implicitHeight: 42
                        radius: 8
                        color: isCurrent ? BrandTheme.secondary : BrandTheme.subtleSurface

                        Label {
                            anchors.centerIn: parent
                            text: modelData
                            font.pixelSize: 14
                            font.bold: parent.isCurrent
                            color: parent.isCurrent ? "#FFFFFF" : BrandTheme.ink
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                root.jumpToMonth(monthPickerDialog.pickerYear, index)
                                monthPickerDialog.close()
                            }
                        }
                    }
                }
            }

            // Footer actions
            RowLayout {
                Layout.fillWidth: true

                ToolButton {
                    text: qsTr("Today")
                    onClicked: {
                        const now = new Date()
                        root.selectedDate = now
                        root.jumpToMonth(now.getFullYear(), now.getMonth())
                        monthPickerDialog.close()
                    }
                }

                Item { Layout.fillWidth: true }

                ToolButton {
                    text: qsTr("Cancel")
                    onClicked: monthPickerDialog.close()
                }
            }
        }
    }
}