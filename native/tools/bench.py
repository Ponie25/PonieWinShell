"""Windows-only test runner. Requires psutil, a profile copy and a --features ui-tests executable."""
import argparse
import ctypes as c
from ctypes import wintypes as w
import hashlib
import json
import math
import os
from pathlib import Path
import shutil
import statistics
import subprocess
import time
import uuid

import psutil

user = c.WinDLL('user32', use_last_error=True)
kernel = c.WinDLL('kernel32', use_last_error=True)
user.CreateDesktopW.restype = w.HANDLE
user.CreateDesktopW.argtypes = [w.LPCWSTR, w.LPCWSTR, c.c_void_p, w.DWORD, w.DWORD, c.c_void_p]
user.CloseDesktop.argtypes = [w.HANDLE]


def hashes(root):
    return {str(p.relative_to(root)): hashlib.sha256(p.read_bytes()).hexdigest()
            for p in root.rglob('*') if p.is_file()}


def frames(intervals):
    a = sorted(intervals)
    n = len(a)
    if not n:
        return {}
    return dict(count=n, fps=1000/statistics.mean(a), median=statistics.median(a),
                p95=a[math.ceil(n*.95)-1], p99=a[math.ceil(n*.99)-1], worst=a[-1],
                low=1000/statistics.mean(a[-math.ceil(n*.01):]),
                over4=sum(t>4.165 for t in a), over8=sum(t>8.33 for t in a),
                over16=sum(t>16.67 for t in a))


def measure(args, directory, desktop, iteration):
    d = directory / str(iteration)
    shutil.copytree(args.profile, d/'rice')
    assert hashes(d/'rice') == hashes(args.profile)
    (d/'tmp').mkdir()
    if args.fps is not None:
        path = d/'rice/windows-overrides.json'
        data = json.loads(path.read_text('utf-8-sig'))
        data['animation_fps'] = args.fps
        path.write_text(json.dumps(data), encoding='utf-8')
    env = dict(os.environ, TEMP=str(d/'tmp'), TMP=str(d/'tmp'), USERPROFILE=str(d),
               PONIESHELL_RICE_DIR=str(d/'rice'), PONIE_TEST_OUTPUT=str(d),
               PONIE_TEST_DESKTOP=desktop, QT_FORCE_STDERR_LOGGING='1',
               QSG_INFO='1', QSG_RHI_BACKEND='d3d11', QML_DISK_CACHE_PATH=str(directory/'cache'),
               PATH=str(args.qt)+r';C:\Windows\System32;C:\Windows')
    if args.mode!='idle':
        env['PONIE_TEST_'+args.mode.upper()]='1'
    if iteration:
        env['PONIE_TEST_PERF']='1'
    argv = [str(args.exe), 'shell']
    if args.python:
        assert args.mode=='overview'
        argv=[str(args.python),'-B',str(Path(__file__).with_name('overview_reference.py'))]
        env['PATH']=r'C:\Windows\System32;C:\Windows'
    if args.mode=='idle':
        argv.extend(['--exit-after',str(args.seconds*1000)])
    # STARTUPINFO.lpDesktop is not exposed by subprocess on every Windows Python.
    class Startup(c.Structure):
        _fields_=[('cb',w.DWORD),('reserved',w.LPWSTR),('desktop',w.LPWSTR),('title',w.LPWSTR),
                  ('xy',w.DWORD*7),('flags',w.DWORD),('show',w.WORD),('n',w.WORD),
                  ('extra',c.c_void_p),('stdin',w.HANDLE),('stdout',w.HANDLE),('stderr',w.HANDLE)]
    class Process(c.Structure):
        _fields_=[('proc',w.HANDLE),('thread',w.HANDLE),('pid',w.DWORD),('tid',w.DWORD)]
    import msvcrt
    records=[]
    with (d/'run.log').open('wb') as log, open(os.devnull,'rb') as inp:
        info=Startup()
        info.cb=c.sizeof(info)
        info.desktop=desktop
        info.flags=0x100
        info.stdin=msvcrt.get_osfhandle(inp.fileno())
        info.stdout=info.stderr=msvcrt.get_osfhandle(log.fileno())
        for h in (info.stdout,info.stdin):
            os.set_handle_inheritable(h,True)
        pi=Process()
        cmd=c.create_unicode_buffer(subprocess.list2cmdline(argv))
        block=c.create_unicode_buffer('\0'.join(k+'='+v for k,v in sorted(env.items()))+'\0')
        start=time.perf_counter()
        if not kernel.CreateProcessW(None,cmd,None,None,True,0x8000400,block,None,c.byref(info),c.byref(pi)):
            raise c.WinError(c.get_last_error())
        kernel.CloseHandle(w.HANDLE(pi.thread))
        handle=w.HANDLE(pi.proc)
        try:
            proc=psutil.Process(pi.pid)
            proc.cpu_percent()
            while kernel.WaitForSingleObject(handle,250)==258:
                t=time.perf_counter()-start
                if t>max(65,args.seconds+20):
                    kernel.TerminateProcess(handle,124)  # only this private child
                    raise TimeoutError(d)
                try:
                    counters=(c.c_size_t*12)()
                    counters[0]=c.sizeof(counters)
                    if not c.windll.psapi.GetProcessMemoryInfo(handle,c.byref(counters),c.sizeof(counters)):
                        continue
                    records.append(dict(t=t,cpu=proc.cpu_percent()/psutil.cpu_count(),
                                        ws=counters[2]/2**20,private_ws=counters[10]/2**20,
                                        private=counters[9]/2**20,handles=proc.num_handles(),threads=proc.num_threads()))
                except psutil.NoSuchProcess:
                    break
            code=w.DWORD()
            kernel.GetExitCodeProcess(handle,c.byref(code))
        finally:
            kernel.CloseHandle(handle)
    (d/'usage.json').write_text(json.dumps(records))
    print(iteration, code.value, round(time.perf_counter()-start,3),flush=True)
    if code.value:
        raise RuntimeError(d)


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    for name in ('exe','profile','out','qt'):
        parser.add_argument('--'+name,required=True,type=Path)
    parser.add_argument('--mode',choices=['idle','overview','shell'],default='overview')
    parser.add_argument('--seconds',type=int,default=30)
    parser.add_argument('--python',type=Path,help='Python reference runtime for Overview only')
    parser.add_argument('--runs',type=int,default=1)
    parser.add_argument('--fps',type=int,choices=[0,30,60,120])
    args=parser.parse_args()
    if args.exe.name.lower()!='test-engine.exe':
        raise ValueError('Use an isolated copy of the ui-tests build named test-engine.exe')
    live=Path.home()/'.config/rice'
    before=hashes(live)
    assert args.profile.resolve()!=live.resolve() and before and before==hashes(args.profile)
    desktop='PonieShell-Test-'+uuid.uuid4().hex
    desk=user.CreateDesktopW(desktop,None,None,0,0x1ff,None)
    if not desk:
        raise c.WinError(c.get_last_error())
    try:
        args.out.mkdir()
        for i in range(args.runs):
            measure(args,args.out,desktop,i)
    finally:
        user.CloseDesktop(desk)
        assert hashes(live)==hashes(args.profile)==before
