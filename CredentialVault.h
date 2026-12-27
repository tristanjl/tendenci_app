#pragma once

#include <QObject>
#include <QString>

class CredentialVault : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool hasSavedCredentials READ hasSavedCredentials NOTIFY hasSavedCredentialsChanged)

public:
    explicit CredentialVault(QObject *parent = nullptr);
    ~CredentialVault() override;

    static CredentialVault *instance();

    bool hasSavedCredentials() const;

    Q_INVOKABLE void tryAutoUnlockOnce(const QString &title);
    Q_INVOKABLE void saveCredentials(const QString &title, const QString &username, const QString &password);
    Q_INVOKABLE void clearCredentials();

    // Called from JNI callbacks on Android
    void handleSaved(bool ok);
    void handleUnlocked(const QString &username, const QString &password);
    void handleError(const QString &reason);

signals:
    void hasSavedCredentialsChanged();
    void credentialsUnlocked(const QString &username, const QString &password);
    void unlockDismissed(const QString &reason);

private:
    static CredentialVault *s_instance;
    bool m_attemptedThisSession = false;
};