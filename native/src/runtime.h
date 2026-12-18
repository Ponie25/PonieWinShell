#pragma once
#include <QString>
#include <QVariant>

int run(const QString &qml, const QString &page,const QString &options);
QVariant mapFromJson(const QString &text);
QVariant primaryDisplay();
QString osName();
QString kernelVersion();
QString qtVersion();
void copyText(const QString &text);
void copyRecording(const QString &file);
bool trashRecording(const QString &file);
QString picturesFolder();
QString moviesFolder();
QVariant desktopCursor();
QStringList stringArgs(const QVariant &args);
bool readableImage(const QString &path);
bool wallThumbnail(const QString &path, const QString &dest);
quint32 parseKey(const QString &text);
bool setEditor(const QVariant &item);
bool editorFocused();
void postEditorKey(quint32 key, quint32 mods);
quintptr windowHandle(const QVariant &w);
double windowScale(const QVariant &w);
void bindBar(const QVariant &w);
QVariant mainBar();
QVariant spacer(const QVariant &w,int n);
void resetSpacers(bool destroy);
void setMask(const QVariant &w,int x,int y,int width,int height);
void maskBar(int depth,bool bottom,bool overflow);
bool hasIcon(const QString &key);
bool putIcon(const QString &key,quintptr handle);
void debounceWindow(bool restart);
QString asJson(const QVariant &v);
QString windowGeometry(const QVariant &w);
bool atCursor(int x,int y);
#include <QImage>
QString shotScreen();
QImage fallbackShot();
void prepareShot(const QVariant &w);
void holdShot(const QString &key,const QImage &im);
QImage getShot(const QString &key);
QImage ownDib(quintptr bits,quintptr bmp,int w,int h);
void copyImage(const QImage &im);
QString pixelName(const QImage &im);
QImage fileImage(const QString &file);
QSize pngSize(const QString &file);
QString localPathUrl(const QString &file);
void trashFile(const QString &file);
int writeShot(const QImage &im,const QString &path);
void setCover(const QImage &image);
QImage decodeCover(const QByteArray &data);
QVariant bandList(const QByteArray &bytes);
