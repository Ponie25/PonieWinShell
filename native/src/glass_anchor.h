#pragma once
#include <QQuickItem>

// Child of PanelGlass. Registration follows the Qt scene, including
// lazy loaders, reparenting and stand-alone Settings windows.
class GlassAnchor : public QQuickItem {
    Q_OBJECT
    Q_PROPERTY(bool overWindow READ overWindow NOTIFY overWindowChanged)
    bool covered = false;
Q_SIGNALS:
    void overWindowChanged();
public:
    bool overWindow() const { return covered; }
    void setOverWindow(bool value) {
        if (covered == value) return;
        covered = value;
        Q_EMIT overWindowChanged();
    }
    explicit GlassAnchor(QQuickItem *parent = nullptr);
};

void installGlassHosts();
