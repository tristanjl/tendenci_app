#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QtWebView>
#include "ApiClient.h"
#include "CredentialVault.h"

int main(int argc, char *argv[])
{
    QtWebView::initialize();
    QGuiApplication app(argc, argv);

    qmlRegisterType<ApiClient>("Tendenci", 1, 0, "ApiClient");
    qmlRegisterType<CredentialVault>("Tendenci", 1, 0, "CredentialVault");

    QQmlApplicationEngine engine;
    QObject::connect(
        &engine,
        &QQmlApplicationEngine::objectCreationFailed,
        &app,
        []()
        { QCoreApplication::exit(-1); },
        Qt::QueuedConnection
        );
    engine.loadFromModule("Tendenci", "Main");

    return app.exec();
}