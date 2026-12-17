#pragma once
#ifdef PONIE_DXGI_TEST
#include <QtGui/private/qrhid3d11_p.h>
#include <QSGRendererInterface>
#endif
static QMetaObject::Connection recordSwaps(QQuickWindow *w,const QElapsedTimer &timer){
    return QObject::connect(w,&QQuickWindow::frameSwapped,w,[w,timer]{
        const auto now=timer.nsecsElapsed();
        fprintf(stderr,"swap %lld\n",static_cast<long long>(now));
#ifdef PONIE_DXGI_TEST
        auto *ri=w->rendererInterface();
        if (ri->graphicsApi()!=QSGRendererInterface::Direct3D11) return;
        auto *base=static_cast<QRhiSwapChain *>(ri->getResource(w,QSGRendererInterface::RhiSwapchainResource));
        if(!base) return;
        auto *chain=static_cast<QD3D11SwapChain *>(base)->swapChain;
        if(!chain) return;
        UINT count=0;
        DXGI_FRAME_STATISTICS stats={};
        HRESULT last=chain->GetLastPresentCount(&count);
        HRESULT hr=chain->GetFrameStatistics(&stats);
        fprintf(stderr,"dxgi %lld %lx %u %lx %u %u %u %lld\n",static_cast<long long>(now),
            last,count,hr,stats.PresentCount,stats.PresentRefreshCount,stats.SyncRefreshCount,stats.SyncQPCTime.QuadPart);
#endif
    },Qt::DirectConnection);
}
