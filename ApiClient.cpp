#include "ApiClient.h"

#include <QNetworkRequest>
#include <QNetworkReply>
#include <QNetworkCookie>
#include <QUrlQuery>
#include <QJsonDocument>
#include <QJsonArray>
#include <QJsonObject>
#include <QRegularExpression>
#include <QDateTime>
#include <QTimeZone>
#include <QHttpMultiPart>
#include <QHttpPart>
#include <algorithm>

namespace {

QString extractCsrfFromHtml(const QByteArray &html)
{
    static const QRegularExpression re(
        QStringLiteral("name=[\"']csrfmiddlewaretoken[\"'][^>]*value=[\"']([^\"']+)[\"']"));
    const QRegularExpressionMatch match = re.match(QString::fromUtf8(html));
    return match.hasMatch() ? match.captured(1) : QString();
}

QString extractRegistrationErrors(const QString &html, int httpStatus, const QString &netError)
{
    if (httpStatus == 0)
    {
        return netError.isEmpty()
        ? QStringLiteral("Network error while submitting registration.")
        : netError;
    }

    QStringList messages;

    static const QRegularExpression ulRe(
        QStringLiteral("<ul[^>]*class=[\"'][^\"']*errorlist[^\"']*[\"'][^>]*>(.*?)</ul>"),
        QRegularExpression::DotMatchesEverythingOption | QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression liRe(
        QStringLiteral("<li[^>]*>(.*?)</li>"),
        QRegularExpression::DotMatchesEverythingOption | QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression tagRe(QStringLiteral("<[^>]+>"));

    QRegularExpressionMatchIterator ulIt = ulRe.globalMatch(html);
    while (ulIt.hasNext())
    {
        const QString ulHtml = ulIt.next().captured(1);
        QRegularExpressionMatchIterator liIt = liRe.globalMatch(ulHtml);
        while (liIt.hasNext())
        {
            QString item = liIt.next().captured(1);
            item.remove(tagRe);
            item = item.simplified();
            if (!item.isEmpty() && !messages.contains(item, Qt::CaseInsensitive))
            {
                messages.append(item);
            }
        }
    }

    if (messages.isEmpty() && (httpStatus < 200 || httpStatus >= 400))
    {
        messages.append(QStringLiteral("Server returned HTTP %1.").arg(httpStatus));
    }

    if (messages.isEmpty())
    {
        messages.append(QStringLiteral("Registration could not be completed. Check your details and captcha."));
    }

    return messages.join(QStringLiteral(" • "));
}

QString extractInputValueByName(const QString &html, const QString &fieldName)
{
    const QString pattern = QStringLiteral(
                                "<input[^>]*name=[\"']%1[\"'][^>]*value=[\"']([^\"']*)[\"']|"
                                "<input[^>]*value=[\"']([^\"']*)[\"'][^>]*name=[\"']%1[\"']")
                                .arg(QRegularExpression::escape(fieldName));
    const QRegularExpression re(pattern, QRegularExpression::CaseInsensitiveOption);
    const QRegularExpressionMatch match = re.match(html);
    if (!match.hasMatch()) return {};
    return !match.captured(1).isEmpty() ? match.captured(1) : match.captured(2);
}

QString extractCaptchaImageSrc(const QString &html)
{
    static const QRegularExpression re(
        QStringLiteral("<img[^>]*class=[\"'][^\"']*captcha[^\"']*[\"'][^>]*src=[\"']([^\"']+)[\"']|"
                       "<img[^>]*src=[\"']([^\"']+)[\"'][^>]*class=[\"'][^\"']*captcha[^\"']*[\"']"),
        QRegularExpression::CaseInsensitiveOption);
    const QRegularExpressionMatch match = re.match(html);
    if (!match.hasMatch()) return {};
    return !match.captured(1).isEmpty() ? match.captured(1) : match.captured(2);
}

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

bool extractJsonArray(const QByteArray &data, const QString &key, QJsonArray &outArray)
{
    QJsonParseError parseErr;
    const QJsonDocument doc = QJsonDocument::fromJson(data, &parseErr);
    if (parseErr.error != QJsonParseError::NoError)
    {
        return false;
    }
    if (doc.isArray())
    {
        outArray = doc.array();
        return true;
    }
    if (doc.isObject())
    {
        const QJsonValue val = doc.object().value(key);
        if (val.isArray())
        {
            outArray = val.toArray();
            return true;
        }
    }
    outArray = {};
    return true;
}

void appendFormField(QHttpMultiPart *multiPart, const QByteArray &name, const QByteArray &value)
{
    QHttpPart part;
    part.setHeader(QNetworkRequest::ContentDispositionHeader,
                   QVariant(QStringLiteral("form-data; name=\"%1\"").arg(QString::fromLatin1(name))));
    part.setBody(value);
    multiPart->append(part);
}

QString trailingPathSegment(const QString &key)
{
    const QUrl parsed(key);
    if (parsed.isValid() && !parsed.scheme().isEmpty())
    {
        const QStringList parts = parsed.path().split(QLatin1Char('/'), Qt::SkipEmptyParts);
        if (!parts.isEmpty())
        {
            return parts.last();
        }
    }
    return key;
}

QDateTime parseRegistrationDateTime(const QString &raw)
{
    QString s = raw.trimmed();
    if (s.isEmpty()) return {};

    // Strip trailing Z / offset if present so local wall-clock parsing is consistent
    if (s.endsWith(QLatin1Char('Z'), Qt::CaseInsensitive))
    {
        s.chop(1);
    }

    QDateTime dt = QDateTime::fromString(s, Qt::ISODateWithMs);
    if (!dt.isValid())
    {
        dt = QDateTime::fromString(s, Qt::ISODate);
    }
    if (!dt.isValid())
    {
        // Fallback for space-separated timestamps
        QString alt = s;
        alt.replace(QLatin1Char(' '), QLatin1Char('T'));
        dt = QDateTime::fromString(alt, Qt::ISODateWithMs);
        if (!dt.isValid())
        {
            dt = QDateTime::fromString(alt, Qt::ISODate);
        }
    }
    return dt;
}

bool isAllDaySpan(const QDateTime &startDt, const QDateTime &endDt)
{
    if (!startDt.isValid() || !endDt.isValid()) return false;
    const QTime st = startDt.time();
    const QTime et = endDt.time();
    const bool startIsMidnight = (st.hour() == 0 && st.minute() == 0 && st.second() == 0 && st.msec() == 0);
    const bool endIsEndOfDay = (et.hour() == 23 && et.minute() == 59 && et.second() == 59);
    return startIsMidnight && endIsEndOfDay;
}

} // namespace

ApiClient::ApiClient(QObject *parent)
    : QObject(parent)
    , m_cookieJar(new QNetworkCookieJar(this))
{
    m_nam.setCookieJar(m_cookieJar);
    m_nam.setRedirectPolicy(QNetworkRequest::NoLessSafeRedirectPolicy);
}

QString ApiClient::baseUrl() const
{
    return m_baseUrl.toString();
}

void ApiClient::setBaseUrl(const QString &url)
{
    const QUrl normalized(url.trimmed());
    if (!normalized.isValid() || normalized == m_baseUrl) return;

    m_baseUrl = normalized;
    m_icsLoaded = false;
    m_forumsLoaded = false;
    m_registrationsLoaded = false;
    emit baseUrlChanged();
}

void ApiClient::setBusy(bool value)
{
    if (m_busy == value) return;
    m_busy = value;
    emit busyChanged();
}

void ApiClient::setStatus(const QString &msg)
{
    if (m_statusMessage == msg) return;
    m_statusMessage = msg;
    emit statusMessageChanged();
}

void ApiClient::setLoggedIn(bool value)
{
    if (m_loggedIn == value) return;
    m_loggedIn = value;

    QVariantList cookieList;
    if (m_loggedIn)
    {
        const QString fallbackDomain = m_baseUrl.host();
        const QList<QNetworkCookie> cookies = m_cookieJar->cookiesForUrl(m_baseUrl);
        for (const QNetworkCookie &cookie : cookies)
        {
            QString cookieDomain = cookie.domain().trimmed();
            if (cookieDomain.startsWith(QLatin1Char('.')))
            {
                cookieDomain.remove(0, 1);
            }
            if (cookieDomain.isEmpty())
            {
                cookieDomain = fallbackDomain;
            }

            QVariantMap entry;
            entry.insert(QStringLiteral("domain"), cookieDomain);
            entry.insert(QStringLiteral("name"), QString::fromUtf8(cookie.name()));
            entry.insert(QStringLiteral("value"), QString::fromUtf8(cookie.value()));
            cookieList.append(entry);
        }
    }

    emit loggedInChanged(m_loggedIn, cookieList);
}

QString ApiClient::csrfToken() const
{
    const QList<QNetworkCookie> cookies = m_cookieJar->cookiesForUrl(m_baseUrl);
    for (const QNetworkCookie &cookie : cookies)
    {
        if (cookie.name() == "csrftoken" || cookie.name().endsWith("_csrftoken"))
        {
            return QString::fromUtf8(cookie.value());
        }
    }
    return {};
}

bool ApiClient::redirectedToLogin(QNetworkReply *reply) const
{
    const QUrl finalUrl = reply->url();
    return finalUrl.path().contains(QStringLiteral("/login"), Qt::CaseInsensitive)
           || finalUrl.query().contains(QStringLiteral("next="), Qt::CaseInsensitive);
}

void ApiClient::sendAuthenticatedGet(const QUrl &url,
                                     const QByteArray &acceptHeader,
                                     const QString &label,
                                     bool *cacheFlag,
                                     std::function<void(const QByteArray &)> onSuccess)
{
    setBusy(true);
    setStatus(QStringLiteral("Loading %1...").arg(label));

    QNetworkRequest req(url);
    req.setRawHeader("Accept", acceptHeader);

    QNetworkReply *reply = m_nam.get(req);
    connect(reply, &QNetworkReply::finished, this,
            [this, reply, label, cacheFlag, onSuccess = std::move(onSuccess)]() {
        const QByteArray data = reply->readAll();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const bool authFailed = redirectedToLogin(reply) || status == 401 || status == 403;
        reply->deleteLater();
        setBusy(false);

        if (authFailed)
        {
            if (cacheFlag) *cacheFlag = false;
            setLoggedIn(false);
            setStatus(QStringLiteral("Session expired. Please sign in again."));
            return;
        }
        if (status < 200 || status >= 400)
        {
            setStatus(QStringLiteral("Failed to load %1 (HTTP %2).").arg(label).arg(status));
            return;
        }
        onSuccess(data);
    });
}

void ApiClient::sendAuthenticatedFormPost(const QUrl &url,
                                        const QUrl &refererUrl,
                                        const QString &pendingLabel,
                                        const QString &successLabel,
                                        const QString &errorLabel,
                                        QHttpMultiPart *multiPart,
                                        std::function<void()> onSuccess)
{
    setBusy(true);
    setStatus(pendingLabel);

    const QString token = csrfToken();
    if (!token.isEmpty())
    {
        appendFormField(multiPart, "csrfmiddlewaretoken", token.toUtf8());
    }
    if (!m_currentUsername.isEmpty())
    {
        appendFormField(multiPart, "login", m_currentUsername.toUtf8());
    }

    QNetworkRequest req(url);
    req.setRawHeader("Referer", refererUrl.toString().toUtf8());
    if (!token.isEmpty())
    {
        req.setRawHeader("X-CSRFToken", token.toUtf8());
    }

    QNetworkReply *reply = m_nam.post(req, multiPart);
    multiPart->setParent(reply);

    connect(reply, &QNetworkReply::finished, this,
            [this, reply, successLabel, errorLabel, onSuccess = std::move(onSuccess)]() {
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const bool authFailed = redirectedToLogin(reply) || status == 401 || status == 403;
        reply->deleteLater();
        setBusy(false);

        if (authFailed)
        {
            setLoggedIn(false);
            setStatus(QStringLiteral("Session expired. Please sign in again."));
            return;
        }
        if (status >= 200 && status < 400)
        {
            onSuccess();
            setStatus(successLabel);
        }
        else
        {
            setStatus(errorLabel.arg(status));
        }
    });
}

void ApiClient::login(const QString &username, const QString &password)
{
    if (username.trimmed().isEmpty() || password.isEmpty())
    {
        setStatus(QStringLiteral("Enter both username/email and password."));
        return;
    }

    setBusy(true);
    setStatus(QStringLiteral("Requesting login page..."));

    const QUrl loginUrl = m_baseUrl.resolved(QUrl(QString::fromLatin1(kLoginPath)));
    QNetworkRequest getReq(loginUrl);
    getReq.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("TendenciClient/1.0"));

    QNetworkReply *getReply = m_nam.get(getReq);
    connect(getReply, &QNetworkReply::finished, this, [this, getReply, loginUrl, username, password]() {
        const QByteArray html = getReply->readAll();
        const int httpStatus = getReply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        getReply->deleteLater();

        if (httpStatus >= 400 || httpStatus == 0)
        {
            setBusy(false);
            setStatus(QStringLiteral("Could not reach login page (HTTP %1).").arg(httpStatus));
            return;
        }

        QString token = csrfToken();
        if (token.isEmpty())
        {
            const QRegularExpression re(QStringLiteral("name=[\"']csrfmiddlewaretoken[\"'][^>]*value=[\"']([^\"']+)[\"']"));
            const QRegularExpressionMatch match = re.match(QString::fromUtf8(html));
            if (match.hasMatch())
            {
                token = match.captured(1);
            }
        }

        QUrlQuery formData;
        formData.addQueryItem(QStringLiteral("username"), username);
        formData.addQueryItem(QStringLiteral("password"), password);
        if (!token.isEmpty())
        {
            formData.addQueryItem(QStringLiteral("csrfmiddlewaretoken"), token);
        }

        QNetworkRequest postReq(loginUrl);
        postReq.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/x-www-form-urlencoded"));
        postReq.setRawHeader("Referer", loginUrl.toString().toUtf8());
        if (!token.isEmpty())
        {
            postReq.setRawHeader("X-CSRFToken", token.toUtf8());
        }

        QNetworkReply *postReply = m_nam.post(postReq, formData.toString(QUrl::FullyEncoded).toUtf8());
        connect(postReply, &QNetworkReply::finished, this, [this, postReply, username]() {
            const QByteArray body = postReply->readAll();
            const int status = postReply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            const QString bodyStr = QString::fromUtf8(body);
            const bool stillOnLogin = redirectedToLogin(postReply)
                                      || bodyStr.contains(QStringLiteral("name=\"password\""), Qt::CaseInsensitive)
                                      || bodyStr.contains(QStringLiteral("errorlist"), Qt::CaseInsensitive);
            postReply->deleteLater();
            setBusy(false);

            if (status >= 200 && status < 400 && !stillOnLogin)
            {
                m_icsLoaded = false;
                m_currentUsername = username.trimmed();
                emit currentUsernameChanged();
                setLoggedIn(true);
                const QString host = m_baseUrl.host();
                setStatus(host.isEmpty() ? QStringLiteral("Signed in.") : QStringLiteral("Signed in to %1").arg(host));
            }
            else
            {
                setLoggedIn(false);
                setStatus(QStringLiteral("Sign-in rejected (HTTP %1). Check credentials.").arg(status));
            }
        });
    });
}

void ApiClient::logout()
{
    m_cookieJar->setCookiesFromUrl({}, m_baseUrl);

    m_icsLoaded = false;
    m_forumsLoaded = false;
    m_registrationsLoaded = false;
    m_events.clear();
    m_forums.clear();
    m_forumTopics.clear();
    m_topicPosts.clear();
    m_registrations.clear();
    emit eventsChanged();
    emit forumsChanged();
    emit forumTopicsChanged();
    emit topicPostsChanged();
    emit registrationsChanged();
    setLoggedIn(false);
    setStatus(QStringLiteral("Signed out."));
}

void ApiClient::registerAccount(const QString &username, const QString &firstName, const QString &lastName, const QString &email, const QString &emailConfirm, const QString &password, const QString &passwordConfirm, bool acceptedTerms, const QString &captchaSolution)
{
    const QString u = username.trimmed();
    const QString fn = firstName.trimmed();
    const QString ln = lastName.trimmed();
    const QString e0 = email.trimmed();
    const QString e1 = emailConfirm.trimmed();
    const QString cSol = captchaSolution.trimmed();

    if (!acceptedTerms)
    {
        const QString msg = QStringLiteral("You must agree to the Terms of Service before registering.");
        setStatus(msg);
        emit registrationFinished(false, msg);
        return;
    }
    if (u.isEmpty() || fn.isEmpty() || ln.isEmpty() || e0.isEmpty() || e1.isEmpty()
        || password.isEmpty() || passwordConfirm.isEmpty() || cSol.isEmpty())
    {
        const QString msg = QStringLiteral("Please complete all required fields, including the captcha.");
        setStatus(msg);
        emit registrationFinished(false, msg);
        return;
    }
    if (e0.compare(e1, Qt::CaseInsensitive) != 0)
    {
        const QString msg = QStringLiteral("Email addresses do not match.");
        setStatus(msg);
        emit registrationFinished(false, msg);
        return;
    }
    if (password != passwordConfirm)
    {
        const QString msg = QStringLiteral("Passwords do not match.");
        setStatus(msg);
        emit registrationFinished(false, msg);
        return;
    }

    setBusy(true);
    setStatus(QStringLiteral("Creating account..."));

    const QUrl registerUrl = m_baseUrl.resolved(QUrl(QString::fromLatin1(kRegisterPath)));
    const QString token = csrfToken().isEmpty() ? m_registerCsrfToken : csrfToken();

    QUrlQuery formData;
    formData.addQueryItem(QStringLiteral("username"), u);
    formData.addQueryItem(QStringLiteral("first_name"), fn);
    formData.addQueryItem(QStringLiteral("last_name"), ln);
    formData.addQueryItem(QStringLiteral("email_0"), e0);
    formData.addQueryItem(QStringLiteral("email_1"), e1);
    formData.addQueryItem(QStringLiteral("password1"), password);
    formData.addQueryItem(QStringLiteral("password2"), passwordConfirm);
    formData.addQueryItem(QStringLiteral("captcha_0"), m_registerCaptchaKey);
    formData.addQueryItem(QStringLiteral("captcha_1"), cSol);
    if (!token.isEmpty())
    {
        formData.addQueryItem(QStringLiteral("csrfmiddlewaretoken"), token);
    }

    QNetworkRequest postReq(registerUrl);
    postReq.setHeader(QNetworkRequest::ContentTypeHeader,
                      QStringLiteral("application/x-www-form-urlencoded"));
    postReq.setRawHeader("Referer", registerUrl.toString().toUtf8());
    if (!token.isEmpty())
    {
        postReq.setRawHeader("X-CSRFToken", token.toUtf8());
    }

    QNetworkReply *postReply = m_nam.post(postReq, formData.toString(QUrl::FullyEncoded).toUtf8());
    connect(postReply, &QNetworkReply::finished, this, [this, postReply]() {
        const QByteArray body = postReply->readAll();
        const int status = postReply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QString htmlBody = QString::fromUtf8(body);
        const QUrl finalUrl = postReply->url();
        const bool hasForm = htmlBody.contains(QStringLiteral("t-accounts-registration-form"), Qt::CaseInsensitive);
        const bool hasSuccessPhrase =
            htmlBody.contains(QStringLiteral("registration complete"), Qt::CaseInsensitive)
            || htmlBody.contains(QStringLiteral("account has been created"), Qt::CaseInsensitive)
            || htmlBody.contains(QStringLiteral("confirmation email"), Qt::CaseInsensitive)
            || htmlBody.contains(QStringLiteral("check your email"), Qt::CaseInsensitive)
            || finalUrl.path().contains(QStringLiteral("/done"), Qt::CaseInsensitive)
            || finalUrl.path().contains(QStringLiteral("/login"), Qt::CaseInsensitive);

        const QString detailedError = extractRegistrationErrors(htmlBody, status, postReply->errorString());

        postReply->deleteLater();
        setBusy(false);

        if (status >= 200 && status < 400 && (hasSuccessPhrase || (!hasForm && detailedError.isEmpty())))
        {
            const QString msg = QStringLiteral("Account created. Sign in or check your email to verify.");
            setStatus(msg);
            emit registrationFinished(true, msg);
        }
        else
        {
            setStatus(detailedError);
            emit registrationFinished(false, detailedError);
            fetchRegisterCaptcha(); // captcha_0 is single-use once attempted
        }
    });
}

void ApiClient::requestPasswordReset(const QString &email, const QString &captchaSolution)
{
    const QString trimmed = email.trimmed();
    if (trimmed.isEmpty())
    {
        const QString msg = QStringLiteral("Enter your email to reset your password.");
        setStatus(msg);
        emit passwordResetFinished(false, msg);
        return;
    }

    setBusy(true);
    setStatus(QStringLiteral("Requesting password reset..."));

    const QUrl resetUrl = m_baseUrl.resolved(QUrl(QString::fromLatin1(kPasswordResetPath)));
    QNetworkRequest getReq(resetUrl);
    getReq.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("TendenciClient/1.0"));

    QNetworkReply *getReply = m_nam.get(getReq);
    connect(getReply, &QNetworkReply::finished, this, [this, getReply, resetUrl, trimmed, captchaSolution]() {
        const QByteArray html = getReply->readAll();
        const int getStatus = getReply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        getReply->deleteLater();

        if (getStatus < 200 || getStatus >= 400)
        {
            setBusy(false);
            const QString msg = QStringLiteral("Could not reach password reset page (HTTP %1).").arg(getStatus);
            setStatus(msg);
            emit passwordResetFinished(false, msg);
            return;
        }

        QString token = csrfToken();
        if (token.isEmpty())
        {
            token = extractCsrfFromHtml(html);
        }

        QUrlQuery formData;
        formData.addQueryItem(QStringLiteral("email"), trimmed);
        formData.addQueryItem(QStringLiteral("captcha_0"), m_resetCaptchaKey);
        formData.addQueryItem(QStringLiteral("captcha_1"), captchaSolution.trimmed());
        if (!token.isEmpty())
        {
            formData.addQueryItem(QStringLiteral("csrfmiddlewaretoken"), token);
        }

        QNetworkRequest postReq(resetUrl);
        postReq.setHeader(QNetworkRequest::ContentTypeHeader,
                          QStringLiteral("application/x-www-form-urlencoded"));
        postReq.setRawHeader("Referer", resetUrl.toString().toUtf8());
        if (!token.isEmpty())
        {
            postReq.setRawHeader("X-CSRFToken", token.toUtf8());
        }

        QNetworkReply *postReply = m_nam.post(postReq, formData.toString(QUrl::FullyEncoded).toUtf8());
        connect(postReply, &QNetworkReply::finished, this, [this, postReply]() {
            const int status = postReply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            const QString body = QString::fromUtf8(postReply->readAll());
            const QString errSummary = extractRegistrationErrors(body, status, postReply->errorString());
            postReply->deleteLater();
            setBusy(false);

            if (status >= 200 && status < 400 && errSummary.isEmpty())
            {
                const QString msg = QStringLiteral("If an account matches, a password reset email has been sent.");
                setStatus(msg);
                emit passwordResetFinished(true, msg);
            }
            else
            {
                const QString msg = !errSummary.isEmpty()
                ? errSummary
                : QStringLiteral("Password reset failed (HTTP %1).").arg(status);
                setStatus(msg);
                emit passwordResetFinished(false, msg);
            }
        });
    });
}

void ApiClient::fetchEventsIcs(bool force)
{
    if (!m_loggedIn)
    {
        setStatus(QStringLiteral("Please sign in first."));
        return;
    }
    if (m_icsLoaded && !force) return;

    const QUrl url = m_baseUrl.resolved(QUrl(QString::fromLatin1(kIcsPath)));
    sendAuthenticatedGet(url, "text/calendar, */*;q=0.8", QStringLiteral("calendar feed"), &m_icsLoaded,
                         [this](const QByteArray &data) { parseIcsData(data); });
}

void ApiClient::parseIcsData(const QByteArray &data)
{
    const QString unfolded = unfoldIcsLines(QString::fromUtf8(data));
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

                const QString resolvedUrl = m_baseUrl.resolved(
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

    m_events = parsed;
    m_icsLoaded = true;
    emit eventsChanged();
    setStatus(QStringLiteral("Loaded %1 calendar entry/entries.").arg(parsed.size()));
}

void ApiClient::fetchForums(bool force)
{
    if (!m_loggedIn)
    {
        setStatus(QStringLiteral("Please sign in first."));
        return;
    }
    if (m_forumsLoaded && !force) return;

    const QUrl url = m_baseUrl.resolved(QUrl(QString::fromLatin1(kForumsApiPath)));
    sendAuthenticatedGet(url, "application/json", QStringLiteral("forums"), &m_forumsLoaded,
                         [this](const QByteArray &data) { parseForumsJson(data); });
}

void ApiClient::parseForumsJson(const QByteArray &data)
{
    QJsonArray arr;
    if (!extractJsonArray(data, QStringLiteral("forums"), arr))
    {
        setStatus(QStringLiteral("Invalid JSON in forums response."));
        return;
    }

    QVariantList parsed;
    for (const QJsonValue &val : arr)
    {
        if (!val.isObject()) continue;
        const QJsonObject obj = val.toObject();
        const QString rawCategory = obj.value(QStringLiteral("category")).toString().trimmed();
        const QString category = rawCategory.isEmpty() ? QStringLiteral("General") : rawCategory;

        QVariantMap item;
        item.insert(QStringLiteral("id"), obj.value(QStringLiteral("id")).toVariant().toString());
        item.insert(QStringLiteral("title"), obj.value(QStringLiteral("title")).toString(QStringLiteral("Forum")));
        item.insert(QStringLiteral("category"), category);
        item.insert(QStringLiteral("url"), m_baseUrl.resolved(QUrl(obj.value(QStringLiteral("url")).toString(QStringLiteral("/forums/")))).toString());
        item.insert(QStringLiteral("topicCount"), obj.value(QStringLiteral("topicCount")).toInt(0));
        item.insert(QStringLiteral("unreadCount"), obj.value(QStringLiteral("unreadCount")).toInt(0));
        parsed.append(item);
    }

    std::sort(parsed.begin(), parsed.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap mapA = a.toMap();
        const QVariantMap mapB = b.toMap();
        const QString catA = mapA.value(QStringLiteral("category")).toString();
        const QString catB = mapB.value(QStringLiteral("category")).toString();
        const int catCmp = QString::compare(catA, catB, Qt::CaseInsensitive);
        if (catCmp != 0) return catCmp < 0;

        const QString titleA = mapA.value(QStringLiteral("title")).toString();
        const QString titleB = mapB.value(QStringLiteral("title")).toString();
        return QString::compare(titleA, titleB, Qt::CaseInsensitive) < 0;
    });

    m_forums = parsed;
    m_forumsLoaded = true;
    emit forumsChanged();
    setStatus(QStringLiteral("Loaded %1 forum(s).").arg(parsed.size()));
}

void ApiClient::fetchForumTopics(const QString &forumKey)
{
    if (!m_loggedIn || forumKey.isEmpty()) return;

    m_forumTopics.clear();
    emit forumTopicsChanged();

    QUrl url = m_baseUrl.resolved(QUrl(QString::fromLatin1(kForumTopicsApiPath)));
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("forum"), forumKey);
    url.setQuery(query);

    sendAuthenticatedGet(url, "application/json", QStringLiteral("topics"), nullptr,
                         [this](const QByteArray &data) { parseTopicsJson(data); });
}

void ApiClient::parseTopicsJson(const QByteArray &data)
{
    QJsonArray arr;
    if (!extractJsonArray(data, QStringLiteral("topics"), arr))
    {
        setStatus(QStringLiteral("Invalid JSON in topics response."));
        return;
    }

    QVariantList parsed;
    for (const QJsonValue &val : arr)
    {
        if (!val.isObject()) continue;
        const QJsonObject obj = val.toObject();
        QVariantMap item;
        item.insert(QStringLiteral("id"), obj.value(QStringLiteral("id")).toVariant().toString());
        item.insert(QStringLiteral("name"), obj.value(QStringLiteral("name")).toString(QStringLiteral("Topic")));
        item.insert(QStringLiteral("url"), m_baseUrl.resolved(QUrl(obj.value(QStringLiteral("url")).toString())).toString());
        item.insert(QStringLiteral("lastActivity"), obj.value(QStringLiteral("lastActivity")).toString());
        item.insert(QStringLiteral("unreadCount"), obj.value(QStringLiteral("unreadCount")).toInt(0));
        parsed.append(item);
    }

    m_forumTopics = parsed;
    emit forumTopicsChanged();
    setStatus(QStringLiteral("Loaded %1 topic(s).").arg(parsed.size()));
}

void ApiClient::fetchTopicPosts(const QString &topicKey)
{
    if (!m_loggedIn || topicKey.isEmpty()) return;

    m_topicPosts.clear();
    emit topicPostsChanged();

    QUrl url = m_baseUrl.resolved(QUrl(QString::fromLatin1(kTopicPostsApiPath)));
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("topic"), topicKey);
    url.setQuery(query);

    sendAuthenticatedGet(url, "application/json", QStringLiteral("chat messages"), nullptr,
                         [this](const QByteArray &data) { parseTopicPostsJson(data); });
}

void ApiClient::parseTopicPostsJson(const QByteArray &data)
{
    QJsonArray arr;
    if (!extractJsonArray(data, QStringLiteral("posts"), arr))
    {
        setStatus(QStringLiteral("Invalid JSON in topic posts response."));
        return;
    }

    QVariantList parsed;
    for (const QJsonValue &val : arr)
    {
        if (!val.isObject()) continue;
        const QJsonObject obj = val.toObject();
        QString authorName = QStringLiteral("Member");
        const QJsonValue authorVal = obj.value(QStringLiteral("author"));
        if (authorVal.isObject())
        {
            authorName = authorVal.toObject().value(QStringLiteral("username")).toString(authorName);
        }
        else if (authorVal.isString() && !authorVal.toString().isEmpty())
        {
            authorName = authorVal.toString();
        }

        QVariantMap item;
        item.insert(QStringLiteral("id"), obj.value(QStringLiteral("id")).toVariant().toString());
        item.insert(QStringLiteral("author"), authorName);
        item.insert(QStringLiteral("createdAt"), obj.value(QStringLiteral("createdAt")).toString());
        item.insert(QStringLiteral("body"), obj.value(QStringLiteral("body")).toString());
        parsed.append(item);
    }
    std::reverse(parsed.begin(), parsed.end());
    m_topicPosts = parsed;
    emit topicPostsChanged();
    setStatus(QStringLiteral("Loaded %1 message(s).").arg(parsed.size()));
}

void ApiClient::fetchRegistrations(bool force)
{
    if (!m_loggedIn)
    {
        setStatus(QStringLiteral("Please sign in first."));
        return;
    }
    if (m_registrationsLoaded && !force) return;

    const QUrl url = m_baseUrl.resolved(QUrl(QString::fromLatin1(kRegistrationsApiPath)));
    sendAuthenticatedGet(url, "application/json", QStringLiteral("registrations"), &m_registrationsLoaded,
                         [this](const QByteArray &data) { parseRegistrationsJson(data); });
}

void ApiClient::createTopicPost(const QString &topicId, const QString &body)
{
    const QString trimmedTopicId = topicId.trimmed();
    const QString trimmedBody = body.trimmed();
    if (!m_loggedIn || trimmedTopicId.isEmpty() || trimmedBody.isEmpty()) return;

    const QUrl url = m_baseUrl.resolved(QUrl(QString::fromLatin1(kTopicPostAddPathTemplate).arg(trimmedTopicId)));
    const QUrl referer = m_baseUrl.resolved(QUrl(QStringLiteral("/forums/topic/%1/").arg(trimmedTopicId)));

    auto *multiPart = new QHttpMultiPart(QHttpMultiPart::FormDataType);
    appendFormField(multiPart, "body", trimmedBody.toUtf8());

    sendAuthenticatedFormPost(url, referer,
                              QStringLiteral("Sending message..."),
                              QStringLiteral("Message posted."),
                              QStringLiteral("Post rejected (HTTP %1). Check form field name."),
                              multiPart,
                              [this, trimmedTopicId]() { fetchTopicPosts(trimmedTopicId); });
}

void ApiClient::fetchResetCaptcha()
{
    setBusy(true);
    setStatus(QStringLiteral("Loading password reset captcha..."));

    const QUrl resetUrl = m_baseUrl.resolved(QUrl(QString::fromLatin1(kPasswordResetPath)));
    QNetworkRequest getReq(resetUrl);
    getReq.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("TendenciClient/1.0"));

    QNetworkReply *reply = m_nam.get(getReq);
    connect(reply, &QNetworkReply::finished, this, [this, reply, resetUrl]() {
        const QByteArray htmlBytes = reply->readAll();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        reply->deleteLater();

        if (status < 200 || status >= 400)
        {
            setBusy(false);
            setStatus(QStringLiteral("Could not load reset form (HTTP %1).").arg(status));
            return;
        }

        const QString html = QString::fromUtf8(htmlBytes);
        m_resetCsrfToken = csrfToken();
        if (m_resetCsrfToken.isEmpty())
        {
            m_resetCsrfToken = extractInputValueByName(html, QStringLiteral("csrfmiddlewaretoken"));
        }

        m_resetCaptchaKey = extractInputValueByName(html, QStringLiteral("captcha_0"));
        const QString imgSrc = extractCaptchaImageSrc(html);
        emit resetCaptchaChanged();

        if (imgSrc.isEmpty())
        {
            setBusy(false);
            setStatus(QStringLiteral("Captcha image not found on reset page."));
            return;
        }

        const QUrl imgUrl = m_baseUrl.resolved(QUrl(imgSrc));
        QNetworkRequest imgReq(imgUrl);
        imgReq.setRawHeader("Referer", resetUrl.toString().toUtf8());

        QNetworkReply *imgReply = m_nam.get(imgReq);
        connect(imgReply, &QNetworkReply::finished, this, [this, imgReply]() {
            const QByteArray bytes = imgReply->readAll();
            const int imgStatus = imgReply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            const QString contentType = imgReply->header(QNetworkRequest::ContentTypeHeader).toString();
            imgReply->deleteLater();
            setBusy(false);

            if (imgStatus < 200 || imgStatus >= 400 || bytes.isEmpty())
            {
                setStatus(QStringLiteral("Failed to download captcha image (HTTP %1).").arg(imgStatus));
                return;
            }

            const QString mime = contentType.isEmpty() ? QStringLiteral("image/png") : contentType.section(QLatin1Char(';'), 0, 0).trimmed();
            m_resetCaptchaUrl = QStringLiteral("data:%1;base64,%2")
                                        .arg(mime, QString::fromLatin1(bytes.toBase64()));
            emit resetCaptchaChanged();
            setStatus(QString());
        });
    });
}


void ApiClient::fetchRegisterCaptcha()
{
    setBusy(true);
    setStatus(QStringLiteral("Loading register account captcha..."));

    const QUrl registerUrl = m_baseUrl.resolved(QUrl(QString::fromLatin1(kRegisterPath)));
    QNetworkRequest getReq(registerUrl);
    getReq.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("TendenciClient/1.0"));

    QNetworkReply *reply = m_nam.get(getReq);
    connect(reply, &QNetworkReply::finished, this, [this, reply, registerUrl]() {
        const QByteArray htmlBytes = reply->readAll();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        reply->deleteLater();

        if (status < 200 || status >= 400)
        {
            setBusy(false);
            setStatus(QStringLiteral("Could not load register form (HTTP %1).").arg(status));
            return;
        }

        const QString html = QString::fromUtf8(htmlBytes);
        m_registerCsrfToken = csrfToken();
        if (m_registerCsrfToken.isEmpty())
        {
            m_registerCsrfToken = extractInputValueByName(html, QStringLiteral("csrfmiddlewaretoken"));
        }

        m_registerCaptchaKey = extractInputValueByName(html, QStringLiteral("captcha_0"));
        const QString imgSrc = extractCaptchaImageSrc(html);
        emit registerCaptchaChanged();

        if (imgSrc.isEmpty())
        {
            setBusy(false);
            setStatus(QStringLiteral("Captcha image not found on register page."));
            return;
        }

        const QUrl imgUrl = m_baseUrl.resolved(QUrl(imgSrc));
        QNetworkRequest imgReq(imgUrl);
        imgReq.setRawHeader("Referer", registerUrl.toString().toUtf8());

        QNetworkReply *imgReply = m_nam.get(imgReq);
        connect(imgReply, &QNetworkReply::finished, this, [this, imgReply]() {
            const QByteArray bytes = imgReply->readAll();
            const int imgStatus = imgReply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            const QString contentType = imgReply->header(QNetworkRequest::ContentTypeHeader).toString();
            imgReply->deleteLater();
            setBusy(false);

            if (imgStatus < 200 || imgStatus >= 400 || bytes.isEmpty())
            {
                setStatus(QStringLiteral("Failed to download captcha image (HTTP %1).").arg(imgStatus));
                return;
            }

            const QString mime = contentType.isEmpty() ? QStringLiteral("image/png") : contentType.section(QLatin1Char(';'), 0, 0).trimmed();
            m_registerCaptchaUrl = QStringLiteral("data:%1;base64,%2")
                                    .arg(mime, QString::fromLatin1(bytes.toBase64()));
            emit registerCaptchaChanged();
            setStatus(QString());
        });
    });
}

void ApiClient::createForumTopic(const QString &forumKey, const QString &name, const QString &body)
{
    const QString trimmedForum = forumKey.trimmed();
    const QString trimmedName = name.trimmed();
    const QString trimmedBody = body.trimmed();
    if (!m_loggedIn || trimmedForum.isEmpty() || trimmedName.isEmpty() || trimmedBody.isEmpty()) return;

    const QString forumSegment = trailingPathSegment(trimmedForum);
    const QUrl url = m_baseUrl.resolved(QUrl(QString::fromLatin1(kForumTopicAddPathTemplate).arg(forumSegment)));
    const QUrl referer = m_baseUrl.resolved(QUrl(QStringLiteral("/forums/%1/").arg(forumSegment)));

    auto *multiPart = new QHttpMultiPart(QHttpMultiPart::FormDataType);
    appendFormField(multiPart, "name", trimmedName.toUtf8());
    appendFormField(multiPart, "body", trimmedBody.toUtf8());
    appendFormField(multiPart, "poll_type", "0");

    sendAuthenticatedFormPost(url, referer,
                              QStringLiteral("Creating topic..."),
                              QStringLiteral("Topic created."),
                              QStringLiteral("Topic creation rejected (HTTP %1)."),
                              multiPart,
                              [this, trimmedForum]() { fetchForumTopics(trimmedForum); });
}

void ApiClient::parseRegistrationsJson(const QByteArray &data)
{
    QJsonArray arr;
    if (!extractJsonArray(data, QStringLiteral("registrations"), arr))
    {
        setStatus(QStringLiteral("Invalid JSON in registrations response."));
        return;
    }

    QVariantList parsed;
    for (const QJsonValue &val : arr)
    {
        if (!val.isObject()) continue;
        const QJsonObject obj = val.toObject();
        QVariantMap item;
        QString id = obj.value(QStringLiteral("id")).toVariant().toString();
        const QString startString = obj.value(QStringLiteral("startDate")).toString(
            obj.value(QStringLiteral("start_date")).toString());
        const QString endString = obj.value(QStringLiteral("endDate")).toString(
            obj.contains(QStringLiteral("EndDate"))
                ? obj.value(QStringLiteral("EndDate")).toString()
                : obj.value(QStringLiteral("end_date")).toString());

        const QDateTime startDt = parseRegistrationDateTime(startString);
        const QDateTime endDt = parseRegistrationDateTime(endString);

        const QString startIso = startDt.date().toString(Qt::ISODate);
        const QString endIso = endDt.date().toString(Qt::ISODate);
        const bool allDay = isAllDaySpan(startDt, endDt);
        QString timeLabel;
        if (!allDay)
        {
            timeLabel = startDt.time().toString(QStringLiteral("h:mm ap"));
            if (endDt.date() == startDt.date() && endDt.time() != startDt.time())
            {
                timeLabel += QStringLiteral(" - %1").arg(endDt.time().toString(QStringLiteral("h:mm ap")));
            }
        }

        item.insert(QStringLiteral("id"), id);
        item.insert(QStringLiteral("title"), obj.value(QStringLiteral("title")).toString(QStringLiteral("Event Registration")));
        item.insert(QStringLiteral("startDate"), startIso);
        item.insert(QStringLiteral("endDate"), endIso);
        item.insert(QStringLiteral("endDateTime"), endDt.toString(Qt::ISODate));
        item.insert(QStringLiteral("allDay"), allDay);
        item.insert(QStringLiteral("time"), timeLabel);
        item.insert(QStringLiteral("location"), obj.value(QStringLiteral("location")).toString());
        item.insert(QStringLiteral("color"), obj.value(QStringLiteral("color")).toString(QStringLiteral("#1A73E8")));
        item.insert(QStringLiteral("url"), m_baseUrl.resolved(QUrl(QStringLiteral("/events/") + id)).toString());
        parsed.append(item);
    }

    m_registrations = parsed;
    m_registrationsLoaded = true;
    emit registrationsChanged();
    setStatus(QStringLiteral("Loaded %1 registration(s).").arg(parsed.size()));
}
