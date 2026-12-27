#include "CredentialVault.h"

#if defined(Q_OS_ANDROID)
#include <QJniObject>
#include <QCoreApplication>
#include <jni.h>
#endif

CredentialVault *CredentialVault::s_instance = nullptr;

#if defined(Q_OS_ANDROID)
extern "C" {

JNIEXPORT void JNICALL
Java_com_tendenci_app_CredentialVaultBridge_nativeOnSaved(
    JNIEnv *, jclass, jboolean ok)
{
    if (!CredentialVault::instance()) return;
    const bool success = (ok == JNI_TRUE);
    QMetaObject::invokeMethod(
        CredentialVault::instance(),
        [success]()
        { CredentialVault::instance()->handleSaved(success); },
        Qt::QueuedConnection);
}

JNIEXPORT void JNICALL
Java_com_tendenci_app_CredentialVaultBridge_nativeOnUnlocked(
    JNIEnv *env, jclass, jstring jUser, jstring jPass)
{
    if (!CredentialVault::instance()) return;
    const char *uChars = jUser ? env->GetStringUTFChars(jUser, nullptr) : nullptr;
    const char *pChars = jPass ? env->GetStringUTFChars(jPass, nullptr) : nullptr;
    const QString user = uChars ? QString::fromUtf8(uChars) : QString();
    const QString pass = pChars ? QString::fromUtf8(pChars) : QString();
    if (uChars) env->ReleaseStringUTFChars(jUser, uChars);
    if (pChars) env->ReleaseStringUTFChars(jPass, pChars);

    QMetaObject::invokeMethod(
        CredentialVault::instance(),
        [user, pass]()
        { CredentialVault::instance()->handleUnlocked(user, pass); },
        Qt::QueuedConnection);
}

JNIEXPORT void JNICALL
Java_com_tendenci_app_CredentialVaultBridge_nativeOnError(
    JNIEnv *env, jclass, jstring jReason)
{
    if (!CredentialVault::instance()) return;
    const char *rChars = jReason ? env->GetStringUTFChars(jReason, nullptr) : nullptr;
    const QString reason = rChars ? QString::fromUtf8(rChars) : QString();
    if (rChars) env->ReleaseStringUTFChars(jReason, rChars);

    QMetaObject::invokeMethod(
        CredentialVault::instance(),
        [reason]()
        { CredentialVault::instance()->handleError(reason); },
        Qt::QueuedConnection);
}

} // extern "C"
#endif

CredentialVault::CredentialVault(QObject *parent)
    : QObject(parent)
{
    s_instance = this;
}

CredentialVault::~CredentialVault()
{
    if (s_instance == this)
    {
        s_instance = nullptr;
    }
}

CredentialVault *CredentialVault::instance()
{
    return s_instance;
}

bool CredentialVault::hasSavedCredentials() const
{
#if defined(Q_OS_ANDROID)
    const QJniObject context = QNativeInterface::QAndroidApplication::context();
    if (!context.isValid()) return false;
    return QJniObject::callStaticMethod<jboolean>(
        "com/tendenci/app/CredentialVaultBridge",
        "hasSavedCredentials",
        "(Landroid/content/Context;)Z",
        context.object());
#else
    return false;
#endif
}

void CredentialVault::tryAutoUnlockOnce(const QString &title)
{
    if (m_attemptedThisSession || !hasSavedCredentials())
    {
        return;
    }
    m_attemptedThisSession = true;

#if defined(Q_OS_ANDROID)
    const QJniObject activity = QNativeInterface::QAndroidApplication::context();
    if (!activity.isValid())
    {
        emit unlockDismissed(QStringLiteral("Activity unavailable"));
        return;
    }
    const QJniObject jTitle = QJniObject::fromString(title.trimmed());
    QJniObject::callStaticMethod<void>(
        "com/tendenci/app/CredentialVaultBridge",
        "startUnlock",
        "(Landroid/app/Activity;Ljava/lang/String;)V",
        activity.object(),
        jTitle.object<jstring>());
#else
    // iOS: LAContext + Keychain implementation goes here.
#endif
}

void CredentialVault::saveCredentials(const QString &title, const QString &username, const QString &password)
{
    if (username.trimmed().isEmpty() || password.isEmpty()) return;

#if defined(Q_OS_ANDROID)
    const QJniObject activity = QNativeInterface::QAndroidApplication::context();
    if (!activity.isValid()) return;
    const QJniObject jTitle = QJniObject::fromString(title.trimmed());
    const QJniObject jUser = QJniObject::fromString(username.trimmed());
    const QJniObject jPass = QJniObject::fromString(password);
    QJniObject::callStaticMethod<void>(
        "com/tendenci/app/CredentialVaultBridge",
        "startSave",
        "(Landroid/app/Activity;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)V",
        activity.object(),
        jTitle.object<jstring>(),
        jUser.object<jstring>(),
        jPass.object<jstring>());
#else
    Q_UNUSED(username)
    Q_UNUSED(password)
#endif
}

void CredentialVault::clearCredentials()
{
#if defined(Q_OS_ANDROID)
    const QJniObject context = QNativeInterface::QAndroidApplication::context();
    if (context.isValid())
    {
        QJniObject::callStaticMethod<void>(
            "com/tendenci/app/CredentialVaultBridge",
            "clear",
            "(Landroid/content/Context;)V",
            context.object());
    }
#endif
    m_attemptedThisSession = true;
    emit hasSavedCredentialsChanged();
}

void CredentialVault::handleSaved(bool ok)
{
    if (ok)
    {
        emit hasSavedCredentialsChanged();
    }
}

void CredentialVault::handleUnlocked(const QString &username, const QString &password)
{
    emit credentialsUnlocked(username, password);
}

void CredentialVault::handleError(const QString &reason)
{
    emit hasSavedCredentialsChanged();
    emit unlockDismissed(reason);
}