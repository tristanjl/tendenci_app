#include "IcsParser.h"

#include <QRegularExpression>
#include <QDateTime>
#include <QTimeZone>

QString unescapeIcsText(QString text)
{
    text.replace(QStringLiteral("\\\\"), QStringLiteral("\\"));
    text.replace(QStringLiteral("\\n"), QStringLiteral("\n"));
    text.replace(QStringLiteral("\\N"), QStringLiteral("\n"));
    text.replace(QStringLiteral("\\,"), QStringLiteral(","));
    text.replace(QStringLiteral("\\;"), QStringLiteral(";"));
    return text.trimmed();
}

QString unfoldIcsLines(const QString &raw)
{
    QString normalized = raw;
    normalized.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
    normalized.replace(QStringLiteral("\r"), QStringLiteral("\n"));
    normalized.replace(QRegularExpression(QStringLiteral("\n[ \t]")), QString());
    return normalized;
}

bool parseIcsDateTime(const QString &rawValue, QDate &outDate, QString &outTime, bool &outIsDateOnly)
{
    QString val = rawValue.trimmed();
    if (val.isEmpty()) return false;

    if (val.size() == 8 && !val.contains(QLatin1Char('T')))
    {
        const QDate d = QDate::fromString(val, QStringLiteral("yyyyMMdd"));
        if (!d.isValid()) return false;
        outDate = d;
        outTime.clear();
        outIsDateOnly = true;
        return true;
    }

    outIsDateOnly = false;
    const bool isUtc = val.endsWith(QLatin1Char('Z'));
    if (isUtc)
    {
        val.chop(1);
    }
    const QString compact = val.left(15);
    QDateTime dt = QDateTime::fromString(compact, QStringLiteral("yyyyMMdd'T'HHmmss"));
    if (!dt.isValid())
    {
        dt = QDateTime::fromString(val.left(13), QStringLiteral("yyyyMMdd'T'HHmm"));
    }
    if (!dt.isValid()) return false;

    dt.setTimeZone(isUtc ? QTimeZone::utc() : QTimeZone::systemTimeZone());
    if (isUtc)
    {
        dt = dt.toTimeZone(QTimeZone::systemTimeZone());
    }

    outDate = dt.date();
    outTime = dt.time().toString(QStringLiteral("h:mm ap"));
    return true;
}

QVariantList parseIcsEvents(const QByteArray &data, const QUrl &baseUrl)
{    const QString unfolded = unfoldIcsLines(QString::fromUtf8(data));
    const QStringList lines = unfolded.split(QLatin1Char('\n'));

    QVariantList parsed;
    bool inEvent = false;
    QString summary, location, eventUrl, startTime, endTime;
    QDate startDate, endDate;
    bool startIsDateOnly = false, endIsDateOnly = false, hasStart = false, hasEnd = false;

    for (const QString &line : lines)
    {
        if (line == QLatin1String("BEGIN:VEVENT"))
        {
            inEvent = true;
            summary.clear();
            location.clear();
            eventUrl.clear();
            startTime.clear();
            endTime.clear();
            startDate = QDate();
            endDate = QDate();
            startIsDateOnly = endIsDateOnly = hasStart = hasEnd = false;
            continue;
        }

        if (line == QLatin1String("END:VEVENT"))
        {
            if (inEvent && hasStart && startDate.isValid())
            {
                QDate rangeEnd = startDate;
                if (hasEnd && endDate.isValid())
                {
                    const QDate effectiveEnd = (startIsDateOnly && endIsDateOnly && endDate > startDate)
                    ? endDate.addDays(-1)
                    : endDate;
                    if (effectiveEnd >= startDate)
                    {
                        rangeEnd = effectiveEnd;
                    }
                }

                const QString resolvedUrl = baseUrl.resolved(
                                                         QUrl(eventUrl.isEmpty() ? QStringLiteral("/events/") : eventUrl)
                                                         ).toString();
                const QString title = summary.isEmpty() ? QStringLiteral("Event") : summary;
                const QString eventColor = QStringLiteral("#1A73E8");
                const QString startIso = startDate.toString(Qt::ISODate);
                const QString endIso = rangeEnd.toString(Qt::ISODate);

                const bool allDay = (startIsDateOnly && endIsDateOnly)
                                    || (startTime == QLatin1String("12:00 am")
                                        && endTime.startsWith(QLatin1String("11:59 pm")));

                int dayCount = 0;
                for (QDate d = startDate; d <= rangeEnd && dayCount < 366; d = d.addDays(1), ++dayCount)
                {
                    QVariantMap item;
                    item.insert(QStringLiteral("title"), title);
                    item.insert(QStringLiteral("date"), d.toString(Qt::ISODate));
                    item.insert(QStringLiteral("startDate"), startIso);
                    item.insert(QStringLiteral("endDate"), endIso);
                    item.insert(QStringLiteral("time"), startTime);
                    item.insert(QStringLiteral("endTime"), endTime);
                    item.insert(QStringLiteral("location"), location);
                    item.insert(QStringLiteral("url"), resolvedUrl);
                    item.insert(QStringLiteral("color"), eventColor);
                    item.insert(QStringLiteral("allDay"), allDay);
                    parsed.append(item);
                }
            }
            inEvent = false;
            continue;
        }

        if (!inEvent) continue;

        const int colonIdx = line.indexOf(QLatin1Char(':'));
        if (colonIdx <= 0) continue;

        const QString propName = line.left(colonIdx).split(QLatin1Char(';')).first().toUpper();
        const QString propVal = line.mid(colonIdx + 1).trimmed();

        if (propName == QLatin1String("SUMMARY")) summary = unescapeIcsText(propVal);
        else if (propName == QLatin1String("LOCATION")) location = unescapeIcsText(propVal);
        else if (propName == QLatin1String("URL")) eventUrl = unescapeIcsText(propVal);
        else if (propName == QLatin1String("UID") && eventUrl.isEmpty())
        {
            const QString uid = unescapeIcsText(propVal);
            const int atIdx = uid.indexOf(QLatin1Char('@'));
            if (atIdx > 3)
            {
                eventUrl = QStringLiteral("/events/%1/").arg(uid.mid(3, atIdx - 3));
            }
        }
        else if (propName == QLatin1String("DTSTART")) hasStart = parseIcsDateTime(propVal, startDate, startTime, startIsDateOnly);
        else if (propName == QLatin1String("DTEND")) hasEnd = parseIcsDateTime(propVal, endDate, endTime, endIsDateOnly);
    }

    return parsed;
}
