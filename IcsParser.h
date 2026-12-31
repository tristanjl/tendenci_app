// IcsParser.h
#pragma once

#include <QByteArray>
#include <QUrl>
#include <QVariantList>

QVariantList parseIcsEvents(const QByteArray &data, const QUrl &baseUrl);
