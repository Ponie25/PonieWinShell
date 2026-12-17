#pragma once
#include "ponieshell/src/capture.cxxqt.h"
#include <QJsonObject>
#include <QPixmap>
#include <QFile>

namespace {
QMutex shotLock;
QHash<QString,QImage> shotImages;
QPointer<QScreen> selectedScreen;
}
void holdShot(const QString &key,const QImage &im) {
    QMutexLocker guard(&shotLock);
    if (im.isNull()) shotImages.remove(key);
    else shotImages.insert(key,im);
}
QImage getShot(const QString &key) {
    QMutexLocker guard(&shotLock);
    return shotImages.value(key);
}
QImage ownDib(quintptr bits,quintptr bmp,int w,int h) {
    const auto handle=reinterpret_cast<void *>(bmp);
    QImage img(reinterpret_cast<uchar *>(bits),w,h,w*4,QImage::Format_RGB32,
               [](void *p){DeleteObject(reinterpret_cast<HBITMAP>(p));},handle);
    if (img.isNull()) DeleteObject(reinterpret_cast<HBITMAP>(handle));
    return img;
}
QString shotScreen() {
    selectedScreen=qGuiApp->screenAt(QCursor::pos());
    if (!selectedScreen) selectedScreen=qGuiApp->primaryScreen();
    if (!selectedScreen) return {};
    const auto geo=selectedScreen->geometry();
    return QString::fromUtf8(QJsonDocument(QJsonObject{{"x",geo.x()},{"y",geo.y()},
        {"width",geo.width()},{"height",geo.height()},{"dpr",selectedScreen->devicePixelRatio()}})
        .toJson(QJsonDocument::Compact));
}
QImage fallbackShot() {
    if (!selectedScreen) return {};
    auto image=selectedScreen->grabWindow(0).toImage();
    image.setDevicePixelRatio(1);
    return image;
}
void prepareShot(const QVariant &v) {
    if (auto w=asWindow(v)) {
        auto format=w->format();
        format.setSwapInterval(0);
        w->setFormat(format);
    }
}
QString pixelName(const QImage &image) {return image.pixelColor(0,0).name().toUpper();}
void copyImage(const QImage &image) {if (!image.isNull()) qGuiApp->clipboard()->setImage(image);}
QImage fileImage(const QString &file) {return QImage(file);}
QSize pngSize(const QString &file) {return QImageReader(file).size();}
QString localPathUrl(const QString &file) {return QUrl::fromLocalFile(file).toString(QUrl::FullyEncoded);}
void trashFile(const QString &file) {QFile::moveToTrash(file);}
int writeShot(const QImage &image,const QString &path) {
    QFile file(path);
    if (!file.open(QIODevice::WriteOnly|QIODevice::NewOnly)) return file.exists()?0:-1;
    if (image.save(&file,"PNG") && file.flush()) return 1;
    file.close();
    file.remove();
    return -1;
}
class FrozenScreen final: public QQuickImageProvider {
public:
    FrozenScreen(): QQuickImageProvider(QQuickImageProvider::Image) {}
    QImage requestImage(const QString &key,QSize *size,const QSize &requested) override {
        QImage im;
        if (key.startsWith("wallpaper/")) {
            bool a=false,b=false;
            const int x=key.section('/',1,1).toInt(&a),y=key.section('/',2,2).toInt(&b);
            if (a && b) im=desktop_image(x,y);
            if (requested.width()>0 && requested.width()<im.width())
                im=im.scaledToWidth(requested.width(),Qt::SmoothTransformation);
        } else im=getShot(key.startsWith("pin/") ? key.mid(4) : QString());
        if (size) *size=im.size();
        return im;
    }
};
