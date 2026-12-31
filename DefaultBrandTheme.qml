pragma Singleton
import QtQuick

QtObject {
    readonly property string appName: "Tendenci App"
    readonly property string siteHost: "demo.tendenci.com"
    readonly property string baseUrl: "https://" + siteHost
    readonly property string eventsFallbackUrl: baseUrl + "/events/"
    readonly property string termsUrl: baseUrl + "/terms/"

    // Brand palette + neutrals
    readonly property color primary: "#FFFFFF"
    readonly property color secondary: "#FFFFFF"
    readonly property color ink: "#000000"
    readonly property color mutedInk: "#5F6368"
    readonly property color surface: "#FFFFFF"
    readonly property color subtleSurface: "#F5F5F5"
    readonly property color outgoingBubble: "#FCE8F3"
    readonly property color outgoingInk: "#000000"
    readonly property color border: "#E0E0E0"
    readonly property color loginBackdropTop: "#FFFFFF"
    readonly property color loginBackdropBottom: "#FFFFFF"
    readonly property color errorText: "#B00020"
    readonly property color badgeBg: "#D93025"
    readonly property color successText: "#1E8E3E"
    readonly property color defaultEventColor: "#1A73E8"
    readonly property color dayCellBorder: "#E8EAED"
    readonly property color outOfMonthInk: "#9AA0A6"
}
