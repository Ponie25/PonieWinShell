"""Original Python backend. Only the dedicated bench.py desktop may run this scenario."""
import ctypes as c
import json
import os
import sys
import time
from pathlib import Path

u=c.windll.user32
u.GetThreadDesktop.restype=c.c_void_p
desktop=c.c_void_p(u.GetThreadDesktop(c.windll.kernel32.GetCurrentThreadId()))
name=c.create_unicode_buffer(256)
assert u.GetUserObjectInformationW(desktop,2,name,c.sizeof(name),None)
assert name.value==os.environ['PONIE_TEST_DESKTOP'] and name.value.startswith('PonieShell-Test-')
out=Path(os.environ['PONIE_TEST_OUTPUT'])
assert Path(os.environ['PONIESHELL_RICE_DIR'])==out/'rice'
sys.path.insert(0,str(Path(__file__).resolve().parents[2]))
from PyQt6.QtCore import QEvent, QTimer, Qt, QUrl, QMetaObject, Q_ARG, QPoint, QPointF
from PyQt6.QtGui import QGuiApplication, QFontDatabase, QKeyEvent, QWheelEvent
from PyQt6.QtQml import QQmlApplicationEngine, qmlRegisterSingletonInstance
from ponieshell.backend import komorebi_wm as wm
from ponieshell.backend.capture import FrozenScreen
from ponieshell.backend.config_bridge import ConfigBridge
from ponieshell.backend.audio import AudioBridge
from ponieshell.backend.media import MediaBridge,MediaArtProvider
from ponieshell.backend.system_stats import SystemStatsBridge

app=QGuiApplication([])
app.setQuitOnLastWindowClosed(False)
qml=Path(__file__).resolve().parents[2]/'ponieshell/qml'
for family,file in [('JetBrainsMono Nerd Font','JetBrainsMonoNerdFont-Regular.ttf'),
                    ('Material Symbols Rounded','MaterialSymbolsRounded.ttf')]:
    if family not in QFontDatabase.families():QFontDatabase.addApplicationFont(str(qml/'fonts'/file))

u.CreateWindowExW.restype=c.c_void_p
hwnd=u.CreateWindowExW(0x08000080,'STATIC','Fixture',0x80000000,0,0,1280,720,None,None,None,None)
assert hwnd
u.ShowWindow(c.c_void_p(hwnd),4)
ring=lambda *v:dict(elements=list(v),focused=0)
window=dict(hwnd=hwnd,title='Fixture',exe='sample.exe',rect=dict(left=4200,top=0,right=1280,bottom=720))
first=dict(containers=ring(dict(windows=ring(window))))
empty=dict(containers=ring())
state=dict(monitors=ring(dict(size=dict(left=0,top=0,right=3840,bottom=2160),workspaces=ring(first,empty,empty,empty))))
(out/'state.json').write_text(json.dumps(state,indent=4))


def fixture(msg,*args,**kw):
    if msg['type']=='State':return (out/'state.json').read_text()
    if msg['type']=='FocusWorkspacePreview':return json.dumps({str(msg['content'][1]):20})
    if msg['type']=='MoveWorkspacePreview':return 'true'
    raise ValueError(msg['type'])


wm.send_komorebi_message=fixture
bridge=wm.KomorebiWmBridge()
config=ConfigBridge()
audio=AudioBridge()
media=MediaBridge(MediaArtProvider(),rice_dir=out/'rice')
stats=SystemStatsBridge(rice_dir=out/'rice')
for n,obj in [('Wm',bridge),('Config',config),('Stats',stats),('Media',media),('Audio',audio)]:
    qmlRegisterSingletonInstance('PonieShell.Backend',1,0,n+'Backend',obj)
engine=QQmlApplicationEngine()
engine.addImageProvider('frozen',FrozenScreen())
engine.addImportPath(str(qml))
engine.load(QUrl.fromLocalFile(str(qml/'Overview.qml')))
w=engine.rootObjects()[0]
host=dict(screenX=0,screenY=0,screenW=2560,screenH=1440)
stage=0
t=time.perf_counter_ns()
def log(name):
    print(name,time.perf_counter_ns()-t,flush=True)
w.frameSwapped.connect(lambda:log('swap'),Qt.ConnectionType.DirectConnection)
w.afterAnimating.connect(lambda:log('gui'))


def present():
    log('present')
    QMetaObject.invokeMethod(w,'present',Q_ARG('QVariant',host))


def key(k,mod=Qt.KeyboardModifier.NoModifier,text=''):
    for code in (QEvent.Type.KeyPress,QEvent.Type.KeyRelease):
        app.sendEvent(w,QKeyEvent(code,k,mod,text))


def wheel(n):
    app.sendEvent(w,QWheelEvent(QPointF(100,100),QPointF(100,100),QPoint(),QPoint(0,n),
                               Qt.MouseButton.NoButton,Qt.KeyboardModifier.NoModifier,Qt.ScrollPhase.NoScrollPhase,False))


def check():
    global stage
    if time.perf_counter_ns()-t>15e9:
        print('timeout',stage,flush=True)
        app.exit(24)
        return
    prop=w.property
    if stage in (0,5):
        if not prop('opened') or prop('progress')!=1:return
        if not w.activeFocusItem():w.requestActivate();return
        if stage==0:
            assert prop('selected')==0 and prop('zoom')==.5
            if not os.getenv('PONIE_TEST_PERF'):w.grabWindow().save(str(out/'overview.png'))
            key(Qt.Key.Key_Down,Qt.KeyboardModifier.MetaModifier)
            assert prop('selected')==1 and bridge.focusedId==1
            key(Qt.Key.Key_Down,Qt.KeyboardModifier.MetaModifier|Qt.KeyboardModifier.ControlModifier)
        else:
            tile=prop('wins').property(0)
            QMetaObject.invokeMethod(w,'moveNow',Q_ARG('QVariant',tile),Q_ARG('QVariant',1))
    elif stage==1:
        if prop('position')!=1:return
        key(Qt.Key.Key_Up,Qt.KeyboardModifier.MetaModifier)
        assert prop('selected')==0
    elif stage==2:
        if prop('position')!=0:return
        wheel(-120)
        assert prop('selected')==1
    elif stage==3:
        if prop('position')!=1:return
        wheel(120)
        assert prop('selected')==0
        key(Qt.Key.Key_F,text='f')
        assert prop('query')=='f'
        key(Qt.Key.Key_Return)
    elif stage==4:
        if w.isVisible():return
        present()
    elif stage==6:
        if prop('movingTile'):return
        assert prop('wins').property(0).property('ws').toInt()==1
        u.DestroyWindow(c.c_void_p(hwnd))
        key(Qt.Key.Key_Escape)
    elif stage==7:
        if w.isVisible():return
        print('Overview reopen PASS',flush=True)
        app.quit()
        return
    log('stage '+str(stage))
    stage+=1


timer=QTimer()
timer.timeout.connect(check)
timer.start(30)
present()
code=app.exec()
from PyQt6 import sip
sip.delete(engine)
bridge.stop()
audio.stop()
media.stop()
sys.exit(code)
