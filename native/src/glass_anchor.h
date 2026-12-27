#pragma once
#include <QQuickItem>

// Child of PanelGlass. Registration follows the Qt scene, including
// lazy loaders, reparenting and stand-alone Settings windows.
class GlassAnchor : public QQuickItem {
    Q_OBJECT
    Q_PROPERTY(bool overWindow READ overWindow NOTIFY overWindowChanged)
    Q_PROPERTY(bool backdropAvailable READ backdropAvailable NOTIFY backdropAvailableChanged)
    Q_PROPERTY(bool liveActive READ liveActive NOTIFY liveActiveChanged)
    bool live = false;
    bool covered = false;
    bool available = false;
Q_SIGNALS:
    void liveActiveChanged();
    void overWindowChanged();
    void backdropAvailableChanged();
public:
    bool liveActive() const { return live; }
    void setLiveActive(bool value) {
        if (live == value) return;
        live = value;
        Q_EMIT liveActiveChanged();
    }
    Q_INVOKABLE void requestSync();
    bool backdropAvailable() const { return available; }
    void setBackdropAvailable(bool value) {
        if (available == value) return;
        available = value;
        Q_EMIT backdropAvailableChanged();
    }
    bool overWindow() const { return covered; }
    void setOverWindow(bool value) {
        if (covered == value) return;
        covered = value;
        Q_EMIT overWindowChanged();
    }
    Q_INVOKABLE qreal sampleLuminance() const;
    explicit GlassAnchor(QQuickItem *parent = nullptr);
};

void installGlassHosts();
