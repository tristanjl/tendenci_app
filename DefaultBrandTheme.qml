pragma Singleton
import QtQuick

QtObject {
    readonly property string appName: "Tendenci App"
    readonly property string siteHost: "demo.tendenci.com"
    readonly property string baseUrl: "https://" + siteHost
    readonly property string eventsFallbackUrl: baseUrl + "/events/"
    readonly property string registrationsFallbackUrl: baseUrl + "/events/my-registrations/"
    readonly property string registerUrl: baseUrl + "/accounts/register/"
    readonly property string passwordResetUrl: baseUrl + "/accounts/password/reset/"
    readonly property string termsUrl: baseUrl + "/terms/"

    // Brand palette + neutrals
    readonly property color primary: "#FFFFFF"      // Magenta (drawer header, active accents, Social)
    readonly property color accent: "#FFFFFF"       // Gold (selected day ring, primary CTA / highlights)
    readonly property color ink: "#000000"          // Primary text / icons
    readonly property color mutedInk: "#5F6368"     // Secondary labels
    readonly property color surface: "#FFFFFF"      // Functional lists, cards, toolbar
    readonly property color subtleSurface: "#F5F5F5"// Agenda panel, incoming chat bubbles
    readonly property color outgoingBubble: "#FCE8F3" // Tinted primary for sent messages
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

    // Event category colors (keyed by title substring)
    readonly property var eventPalette: ({
    })

    function colorForTitle(title, fallbackColor) {
        const t = String(title || "")
        for (const key in eventPalette) {
            if (t.toLowerCase().indexOf(key.toLowerCase()) !== -1) {
                return eventPalette[key]
            }
        }
        return fallbackColor || "#1A73E8"
    }
}
