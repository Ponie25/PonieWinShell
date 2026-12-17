#pragma once
#include "ponieshell/src/launcher.cxxqt.h"
#include "ponieshell/src/notifications.cxxqt.h"
#include "ponieshell/src/audio.cxxqt.h"
#include <QCache>
#include <QImageReader>
#include <QMutex>
#include <QQuickImageProvider>
#include <QSaveFile>
#include <qt_windows.h>

// Providers belong to their QQmlEngine. Cache QImage values independently.
namespace {
struct Icons {
    QMutex lock;
    QCache<QString,QImage> originals{64};
    QCache<QPair<qint64,QSize>,QImage> scaled{64};
};
Icons icons;

// active_window._bitmap_to_qimage: GetDIBits preserves the shell's alpha.
// QImage::fromHBITMAP normalizes the high byte to opaque on this path.
QImage shellBitmap(HBITMAP bitmap) {
    BITMAP bmp{};
    if (!GetObjectW(bitmap,sizeof(bmp),&bmp)) return {};
    const auto w=bmp.bmWidth, h=bmp.bmHeight;
    if (w<=0 || h<=0 || w>256 || h>256) return {};
    BITMAPINFO info{};
    auto &header=info.bmiHeader;
    header.biSize=sizeof(header);
    header.biWidth=w;
    header.biHeight=-h;
    header.biPlanes=1;
    header.biBitCount=32;
    header.biCompression=BI_RGB;
    QImage image(w,h,QImage::Format_ARGB32_Premultiplied);
    if (image.isNull()) return {};
    auto dc=GetDC(nullptr);
    if (!dc) return {};
    const int lines=GetDIBits(dc,bitmap,0,h,image.bits(),&info,DIB_RGB_COLORS);
    ReleaseDC(nullptr,dc);
    return lines==h ? image : QImage{};
}

QImage appImage(const QString &key, const QString &source={}) {
    const auto path=source.isNull()?icon_path(key):source;
    if (path.isEmpty()) return {};
    const auto stamp=!source.isNull() || path.startsWith("shell:AppsFolder\\") ? QString() : png_stamp(path);
    const auto disk=stamp.isEmpty() ? QString() : png_cache(key);
    if (!disk.isEmpty()) {
        QImageReader reader(disk,"png");
        const auto size=reader.size();
        if (!size.isEmpty() && size.width()<=256 && size.height()<=256) {
            auto cached=reader.read();
            if (!cached.isNull() && cached.text("mtime")==stamp) return cached;
        }
    }
    const auto bitmap=reinterpret_cast<HBITMAP>(icon_bitmap(path));
    if (!bitmap) return {};
    auto image=shellBitmap(bitmap);
    DeleteObject(bitmap);
    if (image.isNull()) return {};
    if (!disk.isEmpty()) {
        QSaveFile out(disk);
        if (out.open(QIODevice::WriteOnly)) {
            image.setText("mtime",stamp);
            if (image.save(&out,"PNG")) out.commit();
            else out.cancelWriting();
        }
    }
    return image;
}

class WinIcons final: public QQuickImageProvider {
public:
    WinIcons(): QQuickImageProvider(QQuickImageProvider::Image) {}
    QImage requestImage(const QString &id,QSize *size,const QSize &requested) override {
        const auto key=id.section('?',0,0);
        QImage image;
        {
            QMutexLocker guard(&icons.lock);
            if (auto cached=icons.originals.object(key)) image=*cached;
        }
        if (image.isNull()) {
            const bool app=key.startsWith("app/");
            if (app) image=appImage(key.mid(4));
            if (key.startsWith("sender/")) image=appImage(key,sender_path(key.mid(7)));
            if (key.startsWith("mixer/")) image=appImage(key,mixer_path(key.mid(6)));
            if (image.isNull()) {
                auto icon=reinterpret_cast<HICON>(file_icon(app ? QStringLiteral("application-x-executable") : key));
                if (icon) {
                    image=QImage::fromHICON(icon);
                    DestroyIcon(icon);
                }
            }
            if (!image.isNull()) {
                QMutexLocker guard(&icons.lock);
                icons.originals.insert(key,new QImage(image));
            }
        }
        if (image.isNull()) {
            image=QImage(1,1,QImage::Format_ARGB32);
            image.fill(0);
        } else if (!requested.isEmpty() && image.size()!=requested) {
            const auto k=qMakePair(image.cacheKey(),requested);
            QMutexLocker guard(&icons.lock);
            if (auto cached=icons.scaled.object(k)) image=*cached;
            else {
                image=image.scaled(requested);
                icons.scaled.insert(k,new QImage(image));
            }
        }
        if (size) *size=image.size();
        return image;
    }
};
}
bool hasIcon(const QString &key) {
    QMutexLocker guard(&icons.lock);
    return icons.originals.contains(key);
}
bool putIcon(const QString &key,quintptr handle) {
    auto image=QImage::fromHICON(reinterpret_cast<HICON>(handle));
    if (image.isNull()) return false;
    QMutexLocker guard(&icons.lock);
    return icons.originals.insert(key,new QImage(image));
}
