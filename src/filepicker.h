#pragma once
#include <QObject>
#include <QUrl>

// Adapted from Omacut, copyright David Heinemeier Hansson, MIT.
class FilePicker : public QObject {
    Q_OBJECT
public:
    using QObject::QObject;
    virtual void openAudio(bool multiple = true) = 0;
    virtual void openArtwork() = 0;
    virtual void openVideo() = 0;
    virtual void openLyrics() = 0;
    virtual void saveAudio(const QUrl &suggestedUrl) = 0;
    virtual void folder(const QString &where) = 0;
signals:
    void openSelected(const QList<QUrl> &urls);
    void folderSelected(const QUrl &url);
    void exportSelected(const QUrl &url);
    void failed(const QString &message);
};
