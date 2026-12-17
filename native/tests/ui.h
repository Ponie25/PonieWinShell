#pragma once
#include <QQuickItem>
#include <QFile>
#include <QJsonObject>
#include <QSaveFile>

static void testSettings(QQuickWindow *window, Config &config, QElapsedTimer &elapsed, qint64 loadStart) {
    QObject::connect(window, &QQuickWindow::frameSwapped, window, [&,loadStart] {
        fprintf(stderr, "first frame %.3f ms, load %.3f ms\n",
                elapsed.nsecsElapsed()/1e6, (elapsed.nsecsElapsed()-loadStart)/1e6);
    }, Qt::SingleShotConnection);
    QTimer::singleShot(850, window, [window, &config] {
        const auto out = qEnvironmentVariable("PONIE_TEST_OUTPUT");
        if (out.isEmpty() || QGuiApplication::platformName() != "offscreen" ||
            QDir(config.directory()).canonicalPath()!=QDir(out + "/rice").canonicalPath()) {
            QCoreApplication::exit(2);
            return;
        }
        if (qEnvironmentVariableIsSet("PONIE_TEST_PAGES")) {
            auto *timer = new QTimer(window);
            QStringList pages = qEnvironmentVariable("PONIE_TEST_PAGES").split(',');
            QObject::connect(timer, &QTimer::timeout, window, [window, pages, out, index = 0]() mutable {
                if (index > 0) {
                    const auto path = out + "/" + pages[index - 1] + ".png";
                    if (!window->grabWindow().save(path)) { QCoreApplication::exit(3); return; }
                }
                if (index==pages.size()) { window->close(); return; }
                const auto page = pages[index++];
                fprintf(stderr, "Opening %s\n", qPrintable(page));
                QMetaObject::invokeMethod(window, "navigate", Q_ARG(QVariant, page));
            });
            timer->start(640);
            return;
        }
        if (!window->grabWindow().save(out + "/native-motion.png")) {
            QCoreApplication::exit(3);
            return;
        }
        QObject *row = nullptr;
        for (auto *item : window->findChildren<QObject *>()) {
            if (item->property("hz").isValid() && item->property("options").isValid()) row = item;
        }
        if (!row) { fprintf(stderr, "Missing Motion SegRow\n"); QCoreApplication::exit(4); return; }
        config.reset("rofi");
        const auto launcher=QJsonDocument::fromJson(config.section("rofi").toUtf8()).object();
        if (launcher.value("position")!="center" || launcher.value("opacity")!=0.82 ||
            launcher.value("lines")!=8 || launcher.value("icon_scale")!=100 ||
            config.shortcutStatus("launcher","")!="Off" || !config.setShortcut("launcher","") ||
            config.getWindowsOverrides().toMap()["shortcuts"].toMap()["launcher"].toString()!="") {
            fprintf(stderr,"Reset or disabled shortcut failed\n"); QCoreApplication::exit(9); return;
        }
        fprintf(stderr,"Launcher reset and disabled shortcut PASS\n");
        for (int fps : {30,60,120,0}) {
            if (!QMetaObject::invokeMethod(row,"chosen",Q_ARG(QString,QString::number(fps))) ||
                config.getAnimationFps()!=fps || row->property("current").toString()!=QString::number(fps)) {
                fprintf(stderr, "SegRow failed at %d\n", fps);
                QCoreApplication::exit(5);
                return;
            }
        }
        const auto path = out + "/rice/windows-overrides.json";
        QFile src(path);
        if (!src.open(QIODevice::ReadOnly)) { QCoreApplication::exit(6); return; }
        auto data=QJsonDocument::fromJson(src.readAll()).object();
        src.close();
        data.insert("animation_fps", 60);
        QSaveFile file(path);
        if (!file.open(QIODevice::WriteOnly) || file.write(QJsonDocument(data).toJson())<0 || !file.commit()) {
            QCoreApplication::exit(7); return;
        }
        QTimer::singleShot(400, window, [row,&config]{
            const bool ok = config.getAnimationFps()==60 && row->property("current").toString()=="60";
            fprintf(stderr,"Motion 30/60/120/Screen and external save %s\n",ok?"PASS":"FAIL");
            QCoreApplication::exit(ok ? 0 : 8);
        });
    });
}
