#pragma once

#include <QObject>
#include <QNetworkAccessManager>
#include <QNetworkCookieJar>
#include <QVariantList>
#include <QDate>
#include <QUrl>
#include <functional>

class QHttpMultiPart;

class ApiClient : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString baseUrl READ baseUrl WRITE setBaseUrl NOTIFY baseUrlChanged)
    Q_PROPERTY(bool loggedIn READ loggedIn NOTIFY loggedInChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString currentUsername READ currentUsername NOTIFY currentUsernameChanged)
    Q_PROPERTY(QString statusMessage READ statusMessage NOTIFY statusMessageChanged)
    Q_PROPERTY(QVariantList events READ events NOTIFY eventsChanged)
    Q_PROPERTY(QVariantList forums READ forums NOTIFY forumsChanged)
    Q_PROPERTY(QVariantList forumTopics READ forumTopics NOTIFY forumTopicsChanged)
    Q_PROPERTY(QVariantList topicPosts READ topicPosts NOTIFY topicPostsChanged)
    Q_PROPERTY(QVariantList registrations READ registrations NOTIFY registrationsChanged)

    Q_PROPERTY(QString registerCaptchaUrl READ registerCaptchaUrl NOTIFY registerCaptchaChanged)
    Q_PROPERTY(QString registerCaptchaKey READ registerCaptchaKey NOTIFY registerCaptchaChanged)
    Q_PROPERTY(QString resetCaptchaUrl READ resetCaptchaUrl NOTIFY resetCaptchaChanged)
    Q_PROPERTY(QString resetCaptchaKey READ resetCaptchaKey NOTIFY resetCaptchaChanged)

public:
    explicit ApiClient(QObject *parent = nullptr);

    QString baseUrl() const;
    void setBaseUrl(const QString &url);
    bool loggedIn() const { return m_loggedIn; }
    bool busy() const { return m_busy; }
    QString statusMessage() const { return m_statusMessage; }
    QVariantList events() const { return m_events; }
    QVariantList forums() const { return m_forums; }
    QVariantList forumTopics() const { return m_forumTopics; }
    QVariantList topicPosts() const { return m_topicPosts; }
    QVariantList registrations() const { return m_registrations; }
    QString currentUsername() const { return m_currentUsername; }
    QString registerCaptchaUrl() const { return m_registerCaptchaUrl; }
    QString registerCaptchaKey() const { return m_registerCaptchaKey; }
    QString resetCaptchaUrl() const { return m_resetCaptchaUrl; }
    QString resetCaptchaKey() const { return m_resetCaptchaKey; }

    Q_INVOKABLE void login(const QString &username, const QString &password);
    Q_INVOKABLE void logout();
    Q_INVOKABLE void registerAccount(const QString &username, const QString &firstName, const QString &lastName, const QString &email, const QString &emailConfirm, const QString &password, const QString &passwordConfirm, bool acceptedTerms, const QString &captchaSolution);
    Q_INVOKABLE void requestPasswordReset(const QString &email, const QString &captchaSolution);
    Q_INVOKABLE void fetchEventsIcs(bool force = false);
    Q_INVOKABLE void fetchForums(bool force = false);
    Q_INVOKABLE void fetchForumTopics(const QString &forumKey);
    Q_INVOKABLE void fetchTopicPosts(const QString &topicKey);
    Q_INVOKABLE void fetchRegistrations(bool force = false);
    Q_INVOKABLE void createTopicPost(const QString &topicId, const QString &body);
    Q_INVOKABLE void createForumTopic(const QString &forumKey, const QString &name, const QString &body);
    Q_INVOKABLE void fetchRegisterCaptcha();
    Q_INVOKABLE void fetchResetCaptcha();

signals:
    void baseUrlChanged();
    void currentUsernameChanged();
    void loggedInChanged(bool loggedIn, const QVariantList &cookies);
    void registerCaptchaChanged();
    void resetCaptchaChanged();
    void registrationFinished(bool success, const QString &message);
    void passwordResetFinished(bool success, const QString &message);
    void busyChanged();
    void statusMessageChanged();
    void eventsChanged();
    void forumsChanged();
    void forumTopicsChanged();
    void topicPostsChanged();
    void registrationsChanged();

private:
    static constexpr const char *kLoginPath = "/accounts/login/";
    static constexpr const char *kRegisterPath = "/accounts/register/";
    static constexpr const char *kPasswordResetPath = "/accounts/password/reset/";
    static constexpr const char *kIcsPath = "/events/ics";
    static constexpr const char *kForumsApiPath = "/json/forums/forums/";
    static constexpr const char *kForumTopicsApiPath = "/json/forums/topics/";
    static constexpr const char *kTopicPostsApiPath = "/json/forums/posts/";
    static constexpr const char *kTopicPostAddPathTemplate = "/forums/topic/%1/post/add/";
    static constexpr const char *kForumTopicAddPathTemplate = "/forums/forum/%1/topic/add/";
    static constexpr const char *kRegistrationsApiPath = "/json/registrations/";

    void setBusy(bool value);
    void setStatus(const QString &msg);
    void setLoggedIn(bool value);
    QString csrfToken() const;
    bool redirectedToLogin(QNetworkReply *reply) const;

    void sendAuthenticatedGet(const QUrl &url,
                              const QByteArray &acceptHeader,
                              const QString &label,
                              bool *cacheFlag,
                              std::function<void(const QByteArray &)> onSuccess);

    void sendAuthenticatedFormPost(const QUrl &url,
                                   const QUrl &refererUrl,
                                   const QString &pendingLabel,
                                   const QString &successLabel,
                                   const QString &errorLabel,
                                   QHttpMultiPart *multiPart,
                                   std::function<void()> onSuccess);

    void parseIcsData(const QByteArray &data);
    void parseForumsJson(const QByteArray &data);
    void parseTopicsJson(const QByteArray &data);
    void parseTopicPostsJson(const QByteArray &data);
    void parseRegistrationsJson(const QByteArray &data);

    QNetworkAccessManager m_nam;
    QNetworkCookieJar *m_cookieJar = nullptr;
    QUrl m_baseUrl;

    bool m_loggedIn = false;
    bool m_busy = false;
    bool m_icsLoaded = false;
    bool m_forumsLoaded = false;
    bool m_registrationsLoaded = false;
    QString m_currentUsername;
    QString m_statusMessage;
    QString m_resetCsrfToken;
    QString m_resetCaptchaUrl;
    QString m_resetCaptchaKey;
    QString m_registerCsrfToken;
    QString m_registerCaptchaUrl;
    QString m_registerCaptchaKey;
    QVariantList m_events;
    QVariantList m_forums;
    QVariantList m_forumTopics;
    QVariantList m_topicPosts;
    QVariantList m_registrations;
};