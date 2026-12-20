@echo off
setlocal
title MicKey Native - Windows setup
set "MICKEY_SETUP=%~f0"
powershell.exe -NoLogo -NoProfile -Command "$ErrorActionPreference='Stop'; $dir=Join-Path ([IO.Path]::GetTempPath()) ('MicKey-'+[guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($dir); try { $env:MICKEY_SRC=$dir; $data=[IO.File]::ReadAllText($env:MICKEY_SETUP); $chunks=[regex]::Split($data,'(?m)^::MICKEY-FILE ([a-zA-Z0-9./_-]+)\r?\n'); if($chunks.Length -ne 23){throw 'Incomplete setup file'}; for($i=1;$i -lt $chunks.Length;$i+=2){$name=$chunks[$i]; if($name.Contains('..') -or $name.StartsWith('/')){throw 'Invalid name'}; $file=Join-Path $dir $name; [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($file)); [IO.File]::WriteAllText($file,$chunks[$i+1])}; & ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path $dir 'setup.ps1')))) } finally {Remove-Item -LiteralPath $dir -Recurse -Force}"
if errorlevel 1 (
 echo Setup stopped. Review the message above.
 pause
 exit /b 1
)
exit /b 0
::MICKEY-FILE setup.ps1
$ErrorActionPreference = 'Stop'
$src = $env:MICKEY_SRC
$dest = Join-Path $env:LOCALAPPDATA 'MicKeyNative'
$envFolder = Join-Path $dest 'runtime-13'
$python = Join-Path $envFolder 'Scripts\python.exe'
function Find-Python {
    foreach ($v in @('313','312','311','310')) {
        foreach ($path in @("$env:LOCALAPPDATA\Programs\Python\Python$v\python.exe","$env:ProgramFiles\Python$v\python.exe")) {
            if (Test-Path -LiteralPath $path) { return $path }
        }
    }
    if (Get-Command py.exe -ErrorAction SilentlyContinue) {
        $path = & py.exe -3 -I -c "import sys; print(sys.executable if (3,10)<=sys.version_info[:2]<=(3,13) else '')" 2>$null
        if ($path -and (Test-Path -LiteralPath $path)) { return $path }
    }
    foreach ($path in @("$env:USERPROFILE\miniconda3\python.exe","$env:USERPROFILE\anaconda3\python.exe")) {
        if (Test-Path -LiteralPath $path) {
            & $path -I -c "import sys;sys.exit(not (3,10)<=sys.version_info[:2]<=(3,13))"
            if ($LASTEXITCODE -eq 0) {return $path}
        }
    }
}
Write-Host 'MicKey Native 1.4   |   Windows setup' -ForegroundColor Cyan
Write-Host 'Installs for your account and starts at sign-in. Use Uninstall.cmd to remove.'
Write-Host '[1/3] Checking Python...'
if (!(Test-Path -LiteralPath $python)) {
    $base = Find-Python
    if (!$base) {
        if (!(Get-Command winget.exe -ErrorAction SilentlyContinue)) {
            throw 'Install Python 3.13 from python.org or enable App Installer, then run setup again.'
        }
        Write-Host 'Installing Python 3.13 with Windows Package Manager for this user...'
        & winget.exe install --id Python.Python.3.13 --exact --source winget --scope user --silent
        $base = Find-Python
        if (!$base) {throw 'Could not find Python 3.13. Install it from python.org and retry.'}
    }
    & $base -I -m venv $envFolder
    if ($LASTEXITCODE -ne 0) {throw 'Cannot create the private Python environment.'}
}
Write-Host '[2/3] Installing dependencies for desktop apps, Chrome and Edge...'
& $python -I -m pip --isolated install --disable-pip-version-check --only-binary=:all: --index-url https://pypi.org/simple hidapi==0.16.0 pycaw==20251023
if ($LASTEXITCODE -ne 0) {throw 'Cannot install hidapi. Check Internet access and Python architecture.'}
Write-Host '[3/3] Starting the remote listener...'
& $python -I (Join-Path $src 'bridge.py') --install
if ($LASTEXITCODE -ne 0) {throw 'Listener failed. Run Status.cmd for details.'}
::MICKEY-FILE bridge.py
"""MicKey for Windows. Receives only HID consumer reports. Controls remote endpoint mute without capturing samples."""
import os,sys,time,subprocess as sp,ctypes as C,shutil,threading,queue,traceback
from pathlib import Path
HOME=Path(os.environ.get("LOCALAPPDATA","."))/"MicKeyNative"
HERE=Path(__file__).resolve().parent

def log(msg):
    path=HOME/"status.txt"
    if path.exists() and path.stat().st_size>65536:
        path.replace(HOME/"previous.txt")
    with path.open("a",encoding="utf-8") as f:
        print(time.strftime("%m-%d %H:%M:%S"),msg,file=f)
class Trigger:
    def __init__(self):
        self.down=False
        self.last=-10
    def feed(self,raw,t):
        code=bytes(raw[:3])
        if code==b"\x02\x00\x00":
            self.down=False
        if code!=b"\x02\xcf\x00" or self.down or t-self.last<0.45:
            return False
        self.last=t
        self.down=True
        return True

def remote(hid):
    for d in hid.enumerate(0x1915,0x1025):
        if (d['usage_page'],d['usage'])==(12,1):
            return d['path']

def ps(cmd):
    return [str(Path(os.environ["SystemRoot"])/"System32/WindowsPowerShell/v1.0/powershell.exe"),
            "-NoProfile","-NonInteractive","-Command","$ErrorActionPreference='Stop'; "+cmd]
def worker():
    script=(HOME/"button.ps1").read_text(encoding="utf-8-sig")
    return sp.Popen(ps(script),stdin=sp.PIPE,stdout=sp.PIPE,stderr=sp.STDOUT,
                    creationflags=sp.CREATE_NO_WINDOW,cwd=HOME)
def response(p,timeout):
    q=queue.Queue()
    threading.Thread(target=lambda:q.put(p.stdout.readline()),daemon=True).start()
    try:
        line=q.get(timeout=timeout)
    except queue.Empty:
        raise TimeoutError('UI Automation timeout')
    if not line:
        raise RuntimeError("Button service stopped")
    return line.decode("utf-8","replace").strip()
def finish(p):
    if p is not None:
        try: p.stdin.close()
        except OSError: pass
        if p.poll() is None:
            p.terminate()
        p.wait()
        p.stdout.close()
def web_key(hwnd,fg,ending):
    user=C.windll.user32
    if fg()!=hwnd or any(user.GetAsyncKeyState(k)&0x8000 for k in (16,17,18,91,92)):
        return "SKIP window changed or modifier held"
    vk=0x83 if ending else 0x82  # F20 stop only; F19 start
    scan=user.MapVirtualKeyW(vk,0)
    user.keybd_event(vk,scan,0,0)
    user.keybd_event(vk,scan,2,0)
    return "WEB F20 stop requested" if ending else "WEB F19 start requested"


# The guard owns the Core Audio objects on one COM thread. It never captures audio.
def usb_remote(endpoint):
    import re
    cfg=C.windll.cfgmgr32
    node=C.c_ulong()
    instance=C.create_unicode_buffer("SWD\\MMDEVAPI\\"+endpoint)
    if cfg.CM_Locate_DevNodeW(C.byref(node),instance,0):return False
    for _ in range(12):
        name=C.create_unicode_buffer(512)
        if cfg.CM_Get_Device_IDW(node.value,name,len(name),0):return False
        if re.match(r"^USB\\VID_1915&PID_1025(?:&|\\)",name.value.upper()):return True
        parent=C.c_ulong()
        if cfg.CM_Get_Parent(C.byref(parent),node.value,0):break
        node=parent
    return False

def endpoints():
    from pycaw.pycaw import AudioUtilities
    return [d for d in AudioUtilities.GetAllDevices(data_flow=1,device_state=1)
            if usb_remote(d.id)]

def set_mute(v,mute):
    if bool(v.GetMute())!=mute:v.SetMute(int(mute),None)
    if bool(v.GetMute())!=mute:raise RuntimeError("mute readback mismatch")

def silence():
    matches=endpoints()
    ok=True
    for d in matches:
        try:set_mute(d.EndpointVolume,True)
        except Exception:ok=False
    if not ok or len(matches)!=1:raise RuntimeError("No unique verified remote mic")
    return matches[0].EndpointVolume

def marker(hwnd):
    import re
    buf=C.create_unicode_buffer(1024)
    C.windll.user32.GetWindowTextW(C.c_void_p(hwnd),buf,len(buf))
    m=re.search(r'\[MicKey:([a-f0-9]{12})\]',buf.value)
    return m.group(1) if m else ''

def allowed(owner,web,window,title,now,deadline,heartbeat):
    return owner==window and (not web or title==web) and now<deadline and now<heartbeat

def self_test():
    class Volume:
        def __init__(self):self.value=False
        def GetMute(self):return self.value
        def SetMute(self,state,_):self.value=bool(state)
    v=Volume()
    set_mute(v,True)
    assert v.value
    set_mute(v,False)
    assert not v.value
    v.SetMute=lambda *args:None
    try:set_mute(v,True)
    except RuntimeError:pass
    else:raise RuntimeError('Mute verification failed')
    assert allowed(1,'tag',1,'tag',1,60,2)
    assert not allowed(1,'tag',2,'tag',1,60,2)
    assert not allowed(1,'tag',1,'changed',1,60,2)
    assert not allowed(1,'',1,'',60,60,65)
    assert not allowed(1,'',1,'',2,60,2)
    print('Mute readback, focus, tab, timer and heartbeat checks passed')

def guard():
    from ctypes import wintypes as W
    fg=C.windll.user32.GetForegroundWindow
    fg.restype=W.HWND
    inbox=queue.Queue()
    def read():
        try:
            for line in sys.stdin:inbox.put(line.strip())
        finally:inbox.put("EXIT")
    threading.Thread(target=read,daemon=True).start()
    def reply(text):
        print(text,flush=True)
    vol=None
    owner=None
    web=''
    deadline=heartbeat=refresh=0
    status=''
    touched=0
    def state(s):
        nonlocal status,touched
        if status!=s or time.monotonic()-touched>2:
            if status!=s:log(s)
            touched=time.monotonic()
            status=s
            (HOME/'privacy.txt').write_text(time.strftime('%Y-%m-%d %H:%M:%S  ')+s,encoding='utf8')
    def close():
        nonlocal owner,web,vol
        owner=None
        web=''
        if vol is not None:
            try:
                set_mute(vol,True)
                state("MUTED - remote mute verified")
                return True
            except Exception:vol=None
        state("UNVERIFIED - cannot guarantee mute. Unplug receiver.")
        return False
    try:
        while True:
            try:cmd=inbox.get(timeout=.075)
            except queue.Empty:cmd=''
            if cmd=='EXIT':break
            now=time.monotonic()
            if owner:
                if cmd=='BEAT':heartbeat=now+1.8
                if cmd=='MUTE' or not allowed(owner,web,fg(),marker(owner) if web else '',now,deadline,heartbeat):
                    close()
                else:
                    try:
                        if vol.GetMute():close()
                        else:state("LIVE - remote unmuted (60s maximum)")
                    except Exception:close()
            if not owner:
                try:
                    if now>=refresh or cmd=='CHECK':
                        refresh=now+2
                        vol=silence()
                    if vol is None:raise RuntimeError("missing")
                    set_mute(vol,True)
                    state("MUTED - remote mute verified")
                except Exception:
                    close()
                    vol=None
                    state("UNVERIFIED - check USB 1915:1025; unplug if unsure")
                    if cmd=='':time.sleep(.22)
            if cmd in ('MUTE','CHECK'):
                reply('MUTED' if vol is not None and not owner else 'UNVERIFIED')
            elif cmd.startswith('OPEN '):
                _,h,token=cmd.split()
                hwnd=int(h)
                webid='' if token=='-' else token
                try:
                    if owner or vol is None or fg()!=hwnd or (webid and marker(hwnd)!=webid):
                        raise RuntimeError('stale request')
                    vol=silence()
                    if fg()!=hwnd or (webid and marker(hwnd)!=webid):raise RuntimeError('focus lost')
                    owner=hwnd
                    web=webid
                    deadline=now+60
                    heartbeat=now+1.8
                    set_mute(vol,False)
                    state("LIVE - remote unmuted (60s maximum)")
                    reply('LIVE')
                except Exception:
                    close()
                    reply('BLOCKED')
    finally:
        if not close():
            try:silence()
            except Exception:pass

def ask(g,line):
    g.stdin.write((line+'\n').encode())
    g.stdin.flush()
    return response(g,5)

def watch():
    return sp.Popen([sys.executable,'-I',str(HOME/'bridge.py'),'--guard'],
        stdin=sp.PIPE,stdout=sp.PIPE,stderr=sp.DEVNULL,creationflags=sp.CREATE_NO_WINDOW,cwd=HOME)

def end_guard(g):
    if g is None:return
    try:g.stdin.close()
    except Exception:pass
    try:g.wait(timeout=3)
    except sp.TimeoutExpired:pass
    try:silence()
    except Exception:log('UNVERIFIED at shutdown - check remote microphone')
def same_page(p,hwnd):
    p.stdin.write((str(hwnd)+' CHECK\n').encode())
    p.stdin.flush()
    try:return response(p,1)=='SAME'
    except Exception:
        finish(p)
        raise

def run():
    import hid
    from ctypes import wintypes as W
    fg=C.windll.user32.GetForegroundWindow
    fg.restype=W.HWND
    create=C.windll.kernel32.CreateMutexW
    create.restype=W.HANDLE
    lasterr=C.windll.kernel32.GetLastError
    mutex=create(None,False,"Local\\MicKeyNative_1915_1025")
    if not mutex or lasterr()==183:
        return
    stop=HOME/"stop.flag"
    stop.unlink(missing_ok=True)
    (HOME/"ready.flag").unlink(missing_ok=True)
    p=None
    last=""
    def state(s):
        nonlocal last
        if s!=last:
            log(s)
            last=s
    g=None
    warned=False
    try:
        while not stop.exists():
            dev=None
            live=None
            web=''
            try:
                if g is None or g.poll() is not None:
                    if g is not None:end_guard(g)
                    g=watch()
                verified=ask(g,"CHECK")=="MUTED"
                if p is None or p.poll() is not None:
                    (HOME/"ready.flag").unlink(missing_ok=True)
                    p=worker()
                    ready=response(p,15)
                    if ready!="READY":raise RuntimeError(ready)
                    state("MicKey 1.4 UI READY")
                    (HOME/"ready.flag").touch()
                path=remote(hid)
                if not path:
                    state("Waiting for USB 1915:1025")
                    time.sleep(1)
                    continue
                if not verified:
                    state("UNVERIFIED - listening disabled. Unplug the receiver.")
                    if not warned:
                        warned=True
                        C.windll.user32.MessageBoxW(None,"MicKey cannot verify the remote microphone mute. Unplug the receiver.\n无法确认遥控器静音，请拔掉接收器。","MicKey 1.4",0x30)
                    time.sleep(1)
                    continue
                warned=False
                dev=hid.device()
                dev.open_path(path)
                state("REMOTE CONNECTED - privacy guard active")
                trigger=Trigger()
                page=False
                beat=0
                while not stop.exists() and p.poll() is None and g.poll() is None:
                    raw=dev.read(64,80)
                    now=time.monotonic()
                    if live:
                        if fg()!=live or now>=until or (web and marker(live)!=web):
                            if ask(g,'MUTE')!='MUTED':raise RuntimeError('Mute failed')
                            live=None
                            web=''
                            log("Session expired or lost focus")
                        elif page and now>=beat and not same_page(p,live):
                            if ask(g,'MUTE')!='MUTED':raise RuntimeError('Mute failed')
                            live=None
                            page=False
                            log("Browser page changed or lost focus")
                        elif now>=beat:
                            g.stdin.write(b'BEAT\n')
                            g.stdin.flush()
                            beat=now+.35
                    if not raw or not trigger.feed(raw,now):continue
                    hwnd=fg()
                    ending=bool(live)
                    extension=bool(web)
                    page=False
                    live=None
                    web=''
                    if ask(g,'MUTE')!='MUTED':raise RuntimeError('Cannot confirm mute')
                    if not hwnd or hwnd!=fg():continue
                    old=marker(hwnd)
                    log("AI pressed - mute verified")
                    p.stdin.write((str(hwnd)+(' END EXT\n' if extension or old else ' END\n' if ending else ' START\n')).encode())
                    p.stdin.flush()
                    try:msg=response(p,7)
                    except Exception:
                        finish(p)
                        p=None
                        raise
                    if msg.startswith('WEB '):
                        ending=ending or bool(old)
                        msg=web_key(hwnd,fg,ending)
                        if not ending and msg.startswith('WEB '):
                            wait=time.monotonic()+1.5
                            while time.monotonic()<wait and fg()==hwnd and not stop.exists():
                                web=marker(hwnd)
                                if web:break
                                time.sleep(.04)
                            if not web:msg='SKIP no 1.4 browser acknowledgement; check extension'
                    if msg.startswith('PAGE ') and not ending:
                        page=same_page(p,hwnd)
                        if not page:msg='SKIP browser page changed before opening'
                    log(msg.split('mic labels=')[0])
                    if not ending and (web or msg.endswith('requested native microphone')) and not stop.exists():
                        if ask(g,'OPEN '+str(hwnd)+' '+(web or '-'))=='LIVE':
                            live=hwnd
                            until=time.monotonic()+59.7
                            beat=0
                        else:log("BLOCKED - microphone not opened")
            except Exception as ex:
                end_guard(g)
                g=None
                state("Guard retry: "+str(ex)[:140])
                if p is not None and not (HOME/"ready.flag").exists():
                    finish(p)
                    p=None
                time.sleep(.55)
            finally:
                if g:
                    try:
                        if ask(g,'MUTE')!='MUTED' and dev:state('UNVERIFIED - unplug remote')
                    except Exception:
                        end_guard(g)
                        g=None
                if dev:
                    try:dev.close()
                    except Exception:pass
    finally:
        end_guard(g)
        finish(p)
        (HOME/"ready.flag").unlink(missing_ok=True)
        log("Stopped")
def shortcut(remove=False):
    env=dict(os.environ,MICKEY_HOME=str(HOME),MICKEY_PY=str(Path(sys.executable).with_name("pythonw.exe")))
    s="""$f=Join-Path ([Environment]::GetFolderPath('Startup')) 'MicKeyNative.lnk'; """
    s+=("if(Test-Path -LiteralPath $f){Remove-Item -LiteralPath $f}" if remove else """
    $link=(New-Object -ComObject WScript.Shell).CreateShortcut($f)
    $link.TargetPath=$env:MICKEY_PY
    $link.Arguments='-I "' + $env:MICKEY_HOME + '\\bridge.py" --run'
    $link.WorkingDirectory=$env:MICKEY_HOME
    $link.Description='MicKey - native dictation button for USB remote'
    $link.Save()
    if(!(Test-Path -LiteralPath $f)){throw 'No shortcut'}
    """)
    sp.run(ps(s),env=env,check=True)
def stop_old():
    (HOME/"stop.flag").touch()
    for i in range(120):
        if not (HOME/"ready.flag").exists():
            break
        time.sleep(.1)
    (HOME/"ready.flag").unlink(missing_ok=True)
def install():
    import hid
    pyw=Path(sys.executable).with_name("pythonw.exe")
    if not pyw.exists(): raise FileNotFoundError(pyw)
    for f in ("manifest.json","mic.js"):
        if not (HERE/"Browser"/f).is_file(): raise FileNotFoundError("Extract the entire ZIP including Browser")
    stop_old()
    time.sleep(.6)
    (HOME/"Browser").mkdir(exist_ok=True)
    for f in ("manifest.json","mic.js"):
        if HOME.resolve()!=HERE: shutil.copyfile(HERE/"Browser"/f,HOME/"Browser"/f)
    for f in ("button.ps1","bridge.py","Uninstall.cmd","Status.cmd","README.txt","Welcome.html","MicTest.html","LICENSE"):
        if HOME.resolve()!=HERE:
            shutil.copyfile(HERE/f,HOME/f)
    (HOME/"privacy.txt").unlink(missing_ok=True)
    (HOME/"stop.flag").unlink(missing_ok=True)
    proc=sp.Popen([str(pyw),"-I",str(HOME/"bridge.py"),"--run"],cwd=HOME)
    for i in range(200):
        if (HOME/"ready.flag").exists():
            shortcut()
            print("Installed. Sign-in startup enabled.")
            print("Check privacy.txt before use. Unplug if mute is unverified.")
            if (HOME/'privacy.txt').exists():print((HOME/'privacy.txt').read_text())
            print("Remote detected." if remote(hid) else "Waiting for remote. Plug in USB receiver.")
            print("Chrome and Edge: focus a supported AI message box and press AI. No extension needed for accessible controls.")
            print("Optional fallback for other pages:",HOME/"Browser")
            try:os.startfile(str(HOME/"Welcome.html"))
            except OSError:print("Open",HOME/"Welcome.html")
            return
        if proc.poll() is not None: break
        time.sleep(.1)
    (HOME/"stop.flag").touch()
    raise RuntimeError("Startup failed. See Status.cmd")
if __name__=="__main__":
    HOME.mkdir(parents=True,exist_ok=True)
    if "--guard" in sys.argv:
        try:guard()
        except Exception:log(traceback.format_exc())
    elif "--run" in sys.argv:
        try: run()
        except Exception: log(traceback.format_exc())
    elif "--test" in sys.argv:self_test()
    elif "--install" in sys.argv:
        self_test()
        install()
    elif "--remove" in sys.argv:
        shortcut(True)
        stop_old()
        for f in ("extension-only.flag","bridge.py","privacy.txt","status.txt","previous.txt","button.ps1","README.txt","Welcome.html","MicTest.html","LICENSE","Status.cmd","Uninstall.cmd","stop.flag","ready.flag"):
            (HOME/f).unlink(missing_ok=True)
        for app in ("ChatGPT","Claude","Codex","Gemini","Copilot","Microsoft.Copilot","Perplexity","Grok","DeepSeek","Qwen","Kimi","Doubao","Poe","Mistral","ChatGLM","Yuanbao"): (HOME/(app+".mic")).unlink(missing_ok=True)
        for name in ("manifest.json","mic.js"): (HOME/"Browser"/name).unlink(missing_ok=True)
        try: (HOME/"Browser").rmdir()
        except OSError: pass
        try: HOME.rmdir()
        except OSError: pass
        print("MicKey removed.")
::MICKEY-FILE button.ps1
# Loaded as a command in a dedicated Windows PowerShell process.
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class MicForeground {
    [StructLayout(LayoutKind.Sequential)] public struct XY { public int X, Y; }
    [DllImport("user32.dll")] public static extern bool GetCursorPos(out XY point);
    [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int key);
    public static bool Held(int key) { return GetAsyncKeyState(key)<0; }
    public static XY Cursor() { XY point; GetCursorPos(out point); return point; }

    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd, out int proc);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
}
'@
$AE=[System.Windows.Automation.AutomationElement]
$CT=[System.Windows.Automation.ControlType]
$desc=[System.Windows.Automation.TreeScope]::Descendants
$invoke=[System.Windows.Automation.InvokePattern]::Pattern
$value=[System.Windows.Automation.ValuePattern]::Pattern
function Filter-Type($kind) {
    return [System.Windows.Automation.PropertyCondition]::new($AE::ControlTypeProperty,$kind)
}
$buttons=Filter-Type $CT::Button
function Get-Target($root) {
    $proc=(Get-Process -Id $root.Current.ProcessId).ProcessName
    if($proc -in @('ChatGPT','Claude','Gemini','Codex','Copilot','Microsoft.Copilot','Perplexity','Grok','DeepSeek','Qwen','Kimi','Doubao','Poe','Mistral','ChatGLM','Yuanbao')){return @($proc,$root)}
    return $null
}
$labels=@(
'Dictate','Voice input button','Start speech input','Dictate your message','Start dictating','Open dictation','语音录入','语音转文本','听写文本','开始听写文本','使用听写功能','启用听写','啟用聽寫','语音听写按钮','Start dictation','Dictation','Voice dictation','Start voice dictation','Dictate message',
'Dictate prompt','Dictate text','Voice input','Start voice input','Use voice input','Speech to text',
'Speech-to-text','Microphone','Use microphone','Turn on microphone',
'Voice typing','Start voice typing','听写','开始听写','语音听写','开始语音听写','语音输入','开始语音输入',
'使用麦克风','麦克风','开启麦克风','使用语音输入','语音转文字','聽寫','開始聽寫','語音輸入','使用麥克風',
'Dicter','Dictée','Démarrer la dictée','Utiliser le micro','Utiliser le microphone','Saisie vocale'
)
function Test-Label([string]$n,[string]$id) {
    $n=($n.Trim() -replace '\s*[（(][^()（）]{1,40}[)）]$','').Trim()
    if($n -match 'stop|cancel|send|submit|voice mode|voice call|voice chat|pause|停止|取消|通话|发送|语音模式|结束|完成'){return $false}
    if($script:custom -and $n -and $n -ceq $script:custom){return $true}
    return ($n -in $labels -or (!$n -and $id -in @('dictate-button','voice-dictation-button','speech-to-text-button')))
}
if(!(Test-Label 'Dictate' '') -or !(Test-Label '使用麦克风' '') -or (Test-Label 'Voice mode' '') -or (Test-Label 'Send' '') -or (Test-Label 'Stop dictation' '')){
    throw 'Button self-test failed'
}
$armedWindow=[IntPtr]::Zero
function Is-End([string]$n) {
    return ($n.Trim() -match '^(?:(?:stop|finish|end|confirm|submit|accept|complete) (?:voice )?(?:dictation|recording|voice input|voice typing)|transcribe(?: audio| recording)?|(?:停止|结束|完成|确认|提交|結束|確認)(?:语音听写|听写|语音输入|录音|聽寫|語音輸入|錄音)|转录|轉錄|terminer la dictée)$')
}
function Find-Mic($scope) {
    foreach($b in $scope.FindAll($desc,$buttons)){
        try {
            $cur=$b.Current
            if(!$cur.IsEnabled -or $cur.IsOffscreen){continue}
            $n=([string]$cur.Name).Trim()
            if(!$n){$n=([string]$cur.HelpText).Trim()}
            $script:visibleCount++
            if($n -match 'dictat|speech|microp|voice|听写|语音|麦克风|聽寫|語音|麥克風' -and $n.Length -lt 45){
                $script:hints+=([BitConverter]::ToString([Text.Encoding]::UTF8.GetBytes($n)))
            }
            if($script:wantEnd -and (Is-End $n)){$script:stops+=@($b)}
            if(Test-Label $n $cur.AutomationId){
                $b
            }
        } catch{}
    }
}
function Focus-Draft($scope,[IntPtr]$hw) {
    $filter=Filter-Type $CT::Edit
    for($i=0;$i -lt 5;$i++){
        Start-Sleep -Milliseconds 180
        if([MicForeground]::GetForegroundWindow() -ne $hw){return}
        $fields=@(foreach($e in $scope.FindAll($desc,$filter)){
            $c=$e.Current
            if($c.HasKeyboardFocus){return}
            if(!$c.IsOffscreen -and $c.IsEnabled -and $c.IsKeyboardFocusable -and !$c.IsPassword -and
              (($c.Name+' '+$c.AutomationId) -match 'prompt|message|composer|chat.input|消息|發送|输入|輸入|ask (chatgpt|claude|gemini|copilot)' ) -and $c.Name -notmatch 'search|搜索'){$e}
        })
        if($fields.Count -eq 1 -and [MicForeground]::GetForegroundWindow() -eq $hw){$fields[0].SetFocus();return}
    }
}
# Only accept a focused top-level document on an exact, supported HTTPS origin.
$sites=@('chatgpt.com','chat.openai.com','gemini.google.com','claude.ai','copilot.microsoft.com','grok.com','www.perplexity.ai','perplexity.ai','chat.deepseek.com','chat.mistral.ai','chat.qwen.ai','www.kimi.com','www.doubao.com','poe.com','www.meta.ai','aistudio.google.com','chat.z.ai','chatglm.cn','yuanbao.tencent.com','www.tongyi.com')
function Valid-Site([string]$url) {
    $u=$null
    if($url -notmatch '^https://[a-z0-9.-]+(:443)?(/|$)' -or ![Uri]::TryCreate($url,[UriKind]::Absolute,[ref]$u)){return $false}
    return ($u.Scheme -eq 'https' -and $u.IsDefaultPort -and !$u.UserInfo -and $u.Host -in $sites)
}
if(!(Valid-Site 'https://chatgpt.com/') -or (Valid-Site 'https://chatgpt.com.invalid/') -or (Valid-Site 'https://chatgpt.com@invalid.com/') -or (Valid-Site 'http://chatgpt.com/')){throw 'Origin test failed'}
function Active-Page([IntPtr]$hw) {
    if([MicForeground]::GetForegroundWindow() -ne $hw){return}
    $walker=[System.Windows.Automation.TreeWalker]::RawViewWalker
    $node=$AE::FocusedElement
    $doc=$null
    for($depth=0;$node -and $depth -lt 64;$depth++){
        if($node.Current.ControlType -eq $CT::Document){
            if($doc){return}
            $doc=$node
        }
        if($node.Current.NativeWindowHandle -eq $hw.ToInt64()){break}
        $node=$walker.GetParent($node)
    }
    if(!$doc -or !$node -or $depth -ge 64 -or $doc.Current.IsOffscreen){return}
    $url=[string]$doc.GetCurrentPropertyValue([System.Windows.Automation.ValuePattern]::ValueProperty,$true)
    if(!(Valid-Site $url)){
        # LegacyIAccessible.Value is exposed by some Chromium builds.
        $prop=[System.Windows.Automation.AutomationProperty]::LookupById(30093)
        if(!$prop){return}
        $url=[string]$doc.GetCurrentPropertyValue($prop,$true)
    }
    if(!(Valid-Site $url)){return}
    $id=$doc.GetRuntimeId() -join '.'
    if(!$id -or [MicForeground]::GetForegroundWindow() -ne $hw){return}
    return [pscustomobject]@{Scope=$doc;Key=($id+'|'+$url)}
}
$script:pageKey=''
function Same-Page([IntPtr]$hw) {
    $current=Active-Page $hw
    return ($current -and $script:pageKey -and $current.Key -ceq $script:pageKey)
}
function Press-Mic([IntPtr]$hw,[bool]$onlyStop,[bool]$extension) {
    if([MicForeground]::GetForegroundWindow() -ne $hw){return 'SKIP window changed'}
    $processId=0
    [void][MicForeground]::GetWindowThreadProcessId($hw,[ref]$processId)
    $exe=(Get-Process -Id $processId).ProcessName
    $browserUi=$exe -in @('chrome','msedge')
    if($browserUi){
        if($extension -or (Test-Path -LiteralPath '.\extension-only.flag')){return "WEB $exe"}
        try{$page=Active-Page $hw}catch{$page=$null}
        if(!$page){return "WEB $exe"}
        if($onlyStop -and $page.Key -cne $script:pageKey){return 'SKIP page changed'}
        if($script:pageKey -cne $page.Key){$script:armedWindow=[IntPtr]::Zero}
        $script:pageKey=$page.Key
        $app=$exe
        $scope=$page.Scope
    }else{
        if($exe -in @('brave','vivaldi','opera','arc','browser','dia','comet','chromium')){return "WEB $exe"}
        $window=$AE::FromHandle($hw)
        $target=Get-Target $window
        if(!$target){return "SKIP unsupported process: $exe"}
        $app=$target[0]
        $scope=$target[1]
    }
    $file=Join-Path (Get-Location).Path ($app+'.mic')
    $script:custom=''
    if(!$browserUi -and [MicForeground]::Held(17) -and [MicForeground]::Held(16)){
        if([MicForeground]::Held(18)){
            if(Test-Path -LiteralPath $file){Remove-Item -LiteralPath $file}
            return "OK $app binding cleared"
        }
        $pt=[MicForeground]::Cursor()
        $names=@(foreach($b in $scope.FindAll($desc,$buttons)){
            try {
                $cur=$b.Current
                if($cur.IsOffscreen -or !$cur.IsEnabled -or !$cur.BoundingRectangle.Contains([double]$pt.X,[double]$pt.Y)){continue}
                $name=([string]$cur.Name).Trim()
                if(!$name){$name=([string]$cur.HelpText).Trim()}
                if($name -and $name.Length -lt 65){$name}
            }catch{}
        })
        if($names.Count -ne 1){return "MISS $app - hover over a named button"}
        $script:custom=($names[0] -replace '\s*[（(][^()（）]{1,40}[)）]$','').Trim()
        if($script:custom -match 'send|submit|stop|cancel|finish|delete|call|live|voice mode|voice chat|pause|read aloud|confirm|accept|end|close|发送|提交|通话|语音模式|停止|取消|确认|删除|结束|关闭|完成|朗读'){return "SKIP unsafe binding"}
        if([MicForeground]::GetForegroundWindow() -ne $hw){return 'SKIP window changed'}
        [IO.File]::WriteAllText($file,$script:custom)
        return "OK $app microphone binding saved"
    }
    if(!$browserUi -and (Test-Path -LiteralPath $file)){$script:custom=[IO.File]::ReadAllText($file)}
    $script:visibleCount=0
    $script:hints=@()
    $script:wantEnd=($script:armedWindow -eq $hw)
    $script:stops=@()
    $found=@(Find-Mic $scope)
    $ending=($script:stops.Count -gt 0)
    if($ending){$found=$script:stops}
    if($browserUi -and !$onlyStop -and !$found.Count){return "WEB $exe"}
    if(!$found.Count){return "MISS $app - visible buttons=$script:visibleCount"}
    if($found.Count -ne 1){return "SKIP $app - ambiguous buttons"}
    $pattern=$null
    if(!$found[0].TryGetCurrentPattern($invoke,[ref]$pattern)){if($browserUi -and !$onlyStop){return "WEB $exe"};return "MISS $app - no InvokePattern"}
    if([MicForeground]::GetForegroundWindow() -ne $hw){return 'SKIP window changed'}
    if($found[0].Current.IsOffscreen -or !$found[0].Current.IsEnabled){return 'SKIP button changed'}
    $currentName=([string]$found[0].Current.Name).Trim()
    if(!$currentName){$currentName=([string]$found[0].Current.HelpText).Trim()}
    if($browserUi -and !(Same-Page $hw)){return 'SKIP browser focus changed'}
    if($ending){
        if(!(Is-End $currentName)){return 'SKIP finish control changed'}
        $pattern.Invoke()
        $script:armedWindow=[IntPtr]::Zero
        try {Focus-Draft $scope $hw} catch {}
        return "OK $app - requested end of dictation; OK uses native Enter" 
    }
    if(!(Test-Label $currentName $found[0].Current.AutomationId)){return 'SKIP control changed'}
    if($onlyStop){return "SKIP already muted; finish manually"}
    $pattern.Invoke()
    $script:armedWindow=$hw
    if($browserUi){return "PAGE $app - requested native microphone"}
    return "OK $app - requested native microphone" 
}
[Console]::WriteLine('READY')
while($null -ne ($line=[Console]::ReadLine())){
    try{
        $parts=$line.Split(' ')
        $hw=[IntPtr]([long]$parts[0])
        if($parts[1] -eq 'CHECK'){
            $answer=if(Same-Page $hw){'SAME'}else{'CHANGED'}
        }else{
            $answer=Press-Mic $hw ($parts[1] -eq 'END') ($parts[2] -eq 'EXT')
        }
        [Console]::WriteLine([string]$answer)
    } catch {
        [Console]::WriteLine('ERROR UIA '+$_.Exception.GetType().Name+' line '+$_.InvocationInfo.ScriptLineNumber)
    }
}
::MICKEY-FILE Status.cmd
@echo off
if exist "%LOCALAPPDATA%\MicKeyNative\status.txt" (
  start "" notepad.exe "%LOCALAPPDATA%\MicKeyNative\status.txt"
) else (
  echo No status file. Run MicKey-Setup.cmd first.
  pause
)
::MICKEY-FILE Uninstall.cmd
@echo off
setlocal
cd /d "%TEMP%"
set "APP=%LOCALAPPDATA%\MicKeyNative"
set "PY=%APP%\runtime-13\Scripts\python.exe"
if not exist "%PY%" (
 echo Cannot find the private environment. Run the installer to repair it first.
 pause
 exit /b 1
)
(
 "%PY%" -I "%APP%\bridge.py" --remove
 if errorlevel 1 (
  echo Could not finish removing MicKey. Check the error above.
 ) else (
  if exist "%APP%\runtime-13\pyvenv.cfg" rmdir /s /q "%APP%\runtime-13"
  rmdir "%APP%" 2>nul
  echo Please remove MicKey Native from your browser extensions.
 )
 pause
 exit /b
)
::MICKEY-FILE Welcome.html
<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>MicKey Native · Setup</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#edf4f2;font:16px/1.6 system-ui,"Microsoft YaHei",sans-serif;color:#153a37}main{max-width:770px;margin:auto;padding:40px 20px}header,.row{display:flex;justify-content:space-between;align-items:center;gap:12px;flex-wrap:wrap}article{border-radius:20px;background:#fff;padding:clamp(18px,5vw,38px);margin:22px 0}h1{font-size:clamp(26px,4vw,38px);line-height:1.2;margin:0 0 14px}h2{font-size:18px;margin:24px 0 10px}p{margin:8px 0;color:#436461}button,a{cursor:pointer;background:#096957;color:white;font:inherit;font-weight:600;border:0;text-decoration:none;border-radius:10px;padding:8px 14px}header button{background:#d7e9e4;color:#12594c}.row{background:#eef6f4;border-radius:12px;padding:10px}code{overflow-wrap:anywhere;font-size:14px}strong{letter-spacing:.04em}footer{font-size:14px}html:lang(en) [lang=zh],html:lang(zh) [lang=en]{display:none}
</style><main>
<header><strong>◉　MICKEY NATIVE　/　1.4</strong><button id="lang">中文 / English</button></header>
<article><p><strong>1.4 · Windows mute only / 仅软件静音</strong></p><p>先检查 <a href="privacy.txt">privacy.txt</a> 和系统静音状态。只有 MUTED 表示上次检查已静音。UNVERIFIED 或状态缺失请拔下接收器。请勿只凭页面提示判断静音。</p><p>Check Windows mute and privacy.txt before use. Disconnect if unverified. Maximum 60 seconds. The AI app may keep its audio session open.</p>
<h1 lang="en">MicKey is running.</h1><h1 lang="zh">MicKey 已启动</h1>
<p lang="zh">Chrome、Edge 和桌面应用共用一个后台程序，登录 Windows 后自动启动。先确认上方静音状态，再试用。</p>
<p lang="en">One listener handles Chrome, Edge and desktop apps at sign-in. Verify mute above before use.</p>
<h2 lang="zh">1　选好遥控器麦克风</h2><h2 lang="en">1　Choose the remote microphone</h2>
<p lang="zh">在应用或浏览器的麦克风设置中选择遥控器。网站首次请求时请自行确认权限。</p>
<p lang="en">Select the remote input in your app or browser. Review the site's microphone request on first use.</p>
<h2 lang="zh">2　打开聊天，点一下输入框</h2><h2 lang="en">2　Focus the message box</h2>
<p lang="zh">看到听写按钮后按 AI，等录音标志出现再说话。再按 AI 结束。看到转写文字并检查焦点后，按 OK 发送。单次开麦最多 60 秒。</p>
<p lang="en">With the dictation button visible, press AI and wait for the recording indicator. Press AI again to finish. Check the draft and focus before OK (Enter). Maximum 60 seconds.</p>
<details><summary style="cursor:pointer;margin:18px 0;color:#096957"><b>Chrome / Edge · No response? / 没反应？展开备用扩展安装步骤</b></summary>
<p lang="zh">仅当自动识别失败时使用。先复制对应地址到浏览器地址栏。已安装扩展的用户可重新加载并刷新 AI 页。</p>
<p lang="en">Optional fallback. Copy the matching address to your browser. If already installed, reload the extension and refresh the AI page.</p>
<div class="row"><code>chrome://extensions/</code><button data-copy>Chrome</button><code>edge://extensions/</code><button data-copy>Edge</button></div>
<p lang="en">Click the browser name to copy the address and paste it into the address bar. Upgrading? Reload MicKey, refresh the AI tab and skip to step 3.</p>
<p lang="zh">点击浏览器名称即可复制。旧版升级只需点 MicKey 的重新加载按钮，刷新 AI 网页后跳到第 3 步。</p>
<h2 lang="en">2　Enable Developer mode and select Load unpacked</h2><h2 lang="zh">2　开启开发者模式，点「加载已解压的扩展程序」</h2>
<div class="row"><code>%LOCALAPPDATA%\MicKeyNative\Browser</code><button data-copy>Copy / 复制</button></div>
<p lang="en">Paste the path into the folder picker and select the folder. Refresh ChatGPT, Gemini or Claude.</p><p lang="zh">粘贴上面的路径并选中该文件夹。刷新 ChatGPT、Gemini 或 Claude 网页。</p>
<p lang="zh">如需优先使用扩展，见下方帮助。请勿将发送或通话按钮绑定为听写。</p></details>
</article>
<footer class="row"><a href="MicTest.html">Mic test / 测试收音</a><a href="README.txt">Help / 帮助</a><a href="status.txt">Status / 状态</a></footer>
</main><script>
const page=document.documentElement;
page.lang=navigator.language.startsWith('zh')?'zh':'en';
document.querySelector('#lang').onclick=()=>page.lang=page.lang==='en'?'zh':'en';
for(const b of document.querySelectorAll('[data-copy]'))b.onclick=async()=>{
 const txt=b.previousElementSibling.textContent,old=b.textContent;
 try{await navigator.clipboard.writeText(txt);b.textContent='✓';setTimeout(()=>b.textContent=old,1600)}
 catch{prompt('Ctrl+C',txt)}
};
</script></html>
::MICKEY-FILE MicTest.html
<!doctype html><html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>MicKey · 麦克风测试</title>
<style>
body{font:17px/1.65 system-ui,"Microsoft YaHei";color:#163a3d;background:#eef5f4;margin:6vh auto;width:min(90%,720px)}
main{background:white;padding:32px;border-radius:20px}h1{margin:0;font-size:29px}p{color:#416468}button,select{border-radius:9px;border:1px solid #95aeae;padding:12px;font:inherit;max-width:100%;margin:6px 0}button{background:#006962;color:white;cursor:pointer}button:disabled{background:#829899}select{width:100%}#bar{background:#e6eeeb;border-radius:16px;overflow:hidden;margin-top:20px}#fill{height:22px;background:#00ab89;width:0}#msg{overflow-wrap:anywhere}#end{background:white;color:#164745}small{color:#496867}
</style><main><small>MICKEY 1.4　/　浏览器音频检查</small>
<h1>遥控器什么时候能收音？</h1>
<p>先结束 ChatGPT 录音。点开始并允许使用麦克风。查看实际设备，必要时从列表选择 Mic Device 重新测试。</p>
<select id="device"><option value="">浏览器默认输入</option></select>
<button id="go">开始测试</button> <button id="end" disabled>停止并释放麦克风</button>
<div id="bar"><div id="fill"></div></div>
<p id="level">等待测试</p><strong id="msg">尚未打开麦克风</strong>
<ol><li>不按键，对遥控器说“一二三”。</li><li>短按一次，松开后连续说话 5 秒。</li><li>按住 AI 键说话 5 秒，再松开继续说话。观察音量条何时变化。</li></ol>
<p>只在按住时有声音，就按住说话。短按后仍有声音，可以松手说。测试结束请点停止，再回到 ChatGPT。这里选择设备只影响此测试页。</p>
<small>仅在本页计算音量，不保存或上传声音。每次测试最长 15 秒，切换设备后需重新点开始。待机应为静音。</small></main>
<script>
const $=id=>document.getElementById(id);
let ctx,stream,frame,timeout,revision=0;
function stop(){
  revision++;cancelAnimationFrame(frame);clearTimeout(timeout);
  stream?.getTracks().forEach(t=>t.stop());stream=null;
  if(ctx)ctx.close();ctx=null;
  $('fill').style.width='0%';$('go').disabled=false;$('end').disabled=true;
  $('msg').textContent='已释放麦克风';$('level').textContent='测试已停止';
}
async function start(){
  stop();const rev=revision;$('go').disabled=true;$('end').disabled=false;$('msg').textContent='等待麦克风权限…';
  try{
    const id=$('device').value;
    ctx=new AudioContext();await ctx.resume();
    if(rev!==revision)return;
    const incoming=await navigator.mediaDevices.getUserMedia({audio:id?{deviceId:{exact:id}}:true});
    if(rev!==revision||document.hidden){incoming.getTracks().forEach(t=>t.stop());return}
    stream=incoming;
    timeout=setTimeout(stop,15000);
    const devices=await navigator.mediaDevices.enumerateDevices();if(rev!==revision)return;
    $('device').replaceChildren(new Option('浏览器默认输入',''));
    for(const d of devices)if(d.kind==='audioinput'&&d.deviceId)$('device').add(new Option(d.label||'未命名输入',d.deviceId));
    $('device').value=id;
    const track=stream.getAudioTracks()[0];
    $('msg').textContent='实际输入设备　'+track.label;
    const a=ctx.createAnalyser();a.fftSize=2048;
    const source=ctx.createMediaStreamSource(stream);source.connect(a);
    const samples=new Float32Array(a.fftSize);
    function tick(){
      a.getFloatTimeDomainData(samples);
      const rms=Math.sqrt(samples.reduce((s,v)=>s+v*v,0)/samples.length);
      const db=Math.round(20*Math.log10(Math.max(0.00001,rms)));
      $('fill').style.width=Math.max(0,(db+80)*1.35)+'%';
      $('level').textContent=track.muted?'设备暂未传送音频':db+' dBFS　'+(db < -75?'接近静音':'检测到信号');
      frame=requestAnimationFrame(tick);
    }
    tick();$('end').disabled=false;
  }catch(e){
    if(rev!==revision)return;stop();$('msg').textContent=e.name+'　'+({NotAllowedError:'浏览器或 Windows 未允许麦克风',NotReadableError:'无法读取，请关闭其他录音程序、检查设备后重试',NotFoundError:'没有发现麦克风',OverconstrainedError:'选定设备已断开'}[e.name]||e.message);
  }
}
$('go').onclick=start;$('end').onclick=stop;$('device').onchange=stop;window.addEventListener('pagehide',stop);
document.addEventListener('visibilitychange',()=>{if(document.hidden)stop()});
</script></html>
::MICKEY-FILE README.txt
1.4 整合版。Chrome 和 Edge 默认自动识别前台网页。请先点聊天输入框，再按 AI。
设备依赖 Windows 识别出遥控器录音端点的 USB 祖先。找不到时不会改用默认麦克风，也无法保证遥控器处于静音。请拔掉 USB，检查 status.txt。
静音会影响使用这支麦克风的所有软件。不要把耳机选成 AI 输入设备，否则它不受本工具控制。静音无法阻止硬件通电或独占访问。
仅遥控器 AI 键能申请解除静音。网页快捷键只能测试按钮。第二次按键、切换前台、超时等尝试恢复静音，不会强制提交录音。切回后可能需手动结束上次听写。
自动模式检查前台文档和网址。备用扩展用临时标题标记判断前台。按键无提示音。请等应用显示录音状态后再说话。
测试页仅检查静音效果，不会自行解除静音。退出后保持静音。卸载后需要自行解除静音。
MicKey Native 1.4 | Windows 10 / 11 | USB 1915:1025

升级和首次安装都只需运行 MicKey-Setup.cmd。如已安装备用扩展，请重新加载并刷新网页。
AI 开始 → AI 结束并保留文字 → 看到文字且输入框获得焦点后，按 OK（Enter）发送。若应用要求 Ctrl+Enter，请先在应用中改成 Enter 发送。备用扩展会将转写后的普通 Enter 视为 OK，Shift+Enter 仍可换行。
单击开始，听写状态下再单击尝试结束并转写。只在本工具发起录音后寻找结束按钮。不要在讲话过程中切换页面。没有暴露结束按钮的应用请手动结束。
仅备用扩展支持下列绑定。网页若无法识别结束按钮，在用 AI 键开始录音后，按住 Ctrl + Alt 单击结束录音的对勾，确认绑定，再按 AI。不要绑定发送。Ctrl + Shift + U 清除本网站两个绑定。
桌面只识别明确标为停止听写、结束录音、转录等含义的命名按钮，无法确定时请手动点对勾。
MicTest.html 是独立测试页，用 Chrome 打开，测试后请点停止。它不会改变浏览器或应用设置。

运行 MicKey-Setup.cmd。会尝试停止旧版、更新程序、立即运行并保留登录自启。不要同时运行 Air Mouse Remote 或旧 mic.py。
先检查已有 Python，缺少时尝试使用 WinGet 安装 Python 3.13，并在独立环境安装 hidapi。无需管理员权限。安装目录 %LOCALAPPDATA%\MicKeyNative。

Chrome / Edge 备用扩展（自动识别失败才需要）。如需强制使用扩展，在 %LOCALAPPDATA%\MicKeyNative 下创建空文件 extension-only.flag，删除文件可恢复自动模式。
1. 地址栏输入 chrome://extensions 或 edge://extensions 。启用开发者模式，选择“加载已解压的扩展程序”。
2. 在文件夹选择框粘贴 %LOCALAPPDATA%\MicKeyNative\Browser 并选中该目录。请勿选择下载目录。更新扩展时点扩展卡片的重新加载按钮。
3. 刷新已打开的 ChatGPT、Gemini、Claude 页面。加载后页面顶部短暂出现 MicKey 已就绪。保持页面在前台，等麦克风出现，按一下遥控器 AI 键。
4. 如出现手动绑定提示，按住 Alt + Shift，鼠标左键单击真正的听写麦克风（不要选波形图或发送），确认后再按 AI。Ctrl + Shift + U 清除本站绑定。
5. Ctrl + Shift + Y 可独立测试网页扩展。若快捷键可用、遥控器无反应，查看 Status.cmd 中有无 WEB F19 sent。请先单击页面空白处，确保焦点不在地址栏。

桌面版（不需要加载网页扩展）
按进程名识别 ChatGPT、Claude、Gemini、Codex、Copilot、Perplexity 等，调用 Windows 辅助功能中的听写按钮。仅适用于提供该按钮的图形界面。
如果找不到，鼠标停在听写麦克风上，按住键盘 Ctrl + Shift 再按遥控器 AI 键一次，松开组合键，单按 AI 测试。
绑定按按钮名称保存。Ctrl + Shift + Alt 加 AI 键可清除当前桌面应用的绑定。若没有可访问的命名按钮或不支持 Invoke，桌面版无法调用，请用网页版。
桌面程序会记录无法识别时的进程名和可见按钮数量。转发日志前请核对隐私。

通用
后台不录音、不调用 Windows 听写。AI 键不触发发送，OK 和普通 Enter 无法区分。请在应用中允许麦克风，选择 Mic Device。看到应用录音后再讲话。
处理和提交行为由应用控制。硬件如果只在按住时收音，讲话时需持续按住。
备用模式按 AI 会向该窗口发出 F19，其他网站也可能收到这个按键。扩展只在 Browser/manifest.json 列出的 20 个 AI 网站域名运行，包括 ChatGPT、Gemini、Claude、Copilot、Grok、Perplexity、DeepSeek、Kimi、豆包、通义等。
手动绑定在扩展本地存储中按网站保存按钮特征，不会上传。浏览器需允许扩展在目标网站运行。页面改版后可能需要重新绑定。
Status.cmd 查看状态。UI READY 表示桌面组件就绪，REMOTE CONNECTED 表示遥控器已连接。AI pressed 表示收到按键。
WEB F19 sent 只说明发出了按键，页面提示和录音状态才说明应用是否响应。MISS 表示没有匹配的按钮，SKIP 表示跳过。
卸载时先从浏览器扩展列表移除 MicKey Native，再运行安装目录的 Uninstall.cmd。会删除私有 Python 环境，保留系统 Python。
::MICKEY-FILE LICENSE
MIT License

Copyright (c) 2026 MicKey Native contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
::MICKEY-FILE Browser/manifest.json
{
  "manifest_version": 3,
  "name": "MicKey Native",
  "version": "1.4.0",
  "description": "Use a remote key to activate the current AI page's own dictation button.",
  "permissions": [
    "storage"
  ],
  "content_scripts": [
    {
      "matches": [
        "https://chatgpt.com/*",
        "https://chat.openai.com/*",
        "https://gemini.google.com/*",
        "https://claude.ai/*",
        "https://copilot.microsoft.com/*",
        "https://grok.com/*",
        "https://www.perplexity.ai/*",
        "https://perplexity.ai/*",
        "https://chat.deepseek.com/*",
        "https://chat.mistral.ai/*",
        "https://chat.qwen.ai/*",
        "https://www.kimi.com/*",
        "https://www.doubao.com/*",
        "https://poe.com/*",
        "https://www.meta.ai/*",
        "https://aistudio.google.com/*",
        "https://chat.z.ai/*",
        "https://chatglm.cn/*",
        "https://yuanbao.tencent.com/*",
        "https://www.tongyi.com/*"
      ],
      "js": [
        "mic.js"
      ],
      "run_at": "document_start"
    }
  ]
}
::MICKEY-FILE Browser/mic.js
(() => {
  'use strict';
  const key = 'mic-' + location.hostname;
  const selector = 'button,[role=button]';
  const blocked = /\b(send|submit|stop|cancel|finish|pause|resume|delete|discard|call|live|unmute|mute|conversation|voice mode|voice chat|read aloud|end|close|confirm|accept|transcribe)\b|提交|发送|傳送|傳送訊息|發送|停止|结束|結束|取消|删除|关闭|暫停|暂停|确认|通话|通話|朗读|语音模式|語音模式|语音聊天|语音对话|停止錄音|完成|静音|envoyer|annuler|arrêter|mode vocal/i;
  const direct = /^(?:(?:start |use |enable |open |activate )?(?:dictate(?: text| message| prompt)?|dictation|voice dictation|speech to text|voice input|voice typing|microphone|mic|speech input|dictate a message|start dictating|speech recognition)|(?:开始|开启|使用|啟用|開始)?(?:语音听写|语音输入|听写|麦克风|语音转文字|聽寫|麥克風|語音輸入|語音聽寫|语音录入|语音转文本|语音识别|语音转写|说话)|dicter|dictée|utiliser le micro(?:phone)?|saisie vocale)$/i;
  const norm = s => (s||'').trim().toLowerCase().replace(/\s*[（(][^()（）]{1,50}[)）]$/,'').replace(/[-_\s]+/g,' ').trim();
  let learned, finishSig, banner, timer, armed=false;
  const endKey='end-'+key;
  const stopName=/^(?:(?:stop|finish|end|confirm|accept|submit|complete) (?:voice )?(?:dictation|recording|voice input|voice typing|speech input|dictate a message|start dictating|speech recognition)|transcribe(?: audio| recording)?|(?:停止|结束|完成|确认|提交|結束|確認)(?:语音听写|听写|语音输入|录音|聽寫|語音輸入|錄音)|转录|轉錄|arrêter la dictée|terminer la dictée)$/i;
  const risky=/\b(send|cancel|delete|discard|stop generating|stop streaming|voice mode|voice chat|call|live|submit message|submit prompt)\b|发送|發送|取消|停止生成|删除|提交消息|语音模式|通话/i;
  const readyEnd=chrome.storage.local.get(endKey).then(o=>finishSig=o[endKey]).catch(()=>{});
  const ready=chrome.storage.local.get(key).then(o=>learned=o[key]).catch(()=>{});
  function show(text) {
    if(!banner || !banner.isConnected) {
      banner=document.createElement('div');
      banner.style.cssText='position:fixed;inset:16px auto auto 50%;transform:translateX(-50%);z-index:2147483647;background:#143b39;color:white;padding:10px 18px;border-radius:14px;font:14px system-ui;box-shadow:0 4px 14px #0003;pointer-events:none;';
      document.documentElement.appendChild(banner);
    }
    banner.textContent='MicKey · '+text;
    clearTimeout(timer); timer=setTimeout(()=>banner.remove(),3500);
  }
  function inspect(b) {
    if(b.matches(':disabled,[aria-disabled=true]')||b.closest('[inert],[aria-hidden=true]'))return;
    const r=b.getBoundingClientRect();
    if(r.width<4||r.height<4||r.right<0||r.bottom<0||r.top>=innerHeight||r.left>=innerWidth)return;
    const style=getComputedStyle(b);
    if(style.visibility!=='visible'||style.pointerEvents==='none'||style.opacity==='0')return;
    const center=document.elementFromPoint(r.x+r.width/2,r.y+r.height/2);
    if(!center||!b.contains(center))return;
    const attr=k=>norm(b.getAttribute(k));
    const refs=(b.getAttribute('aria-labelledby')||'').split(/\s+/).map(id=>document.getElementById(id)?.textContent).join(' ');
    const labels=[attr('aria-label'),attr('title'),attr('data-tooltip'),attr('mattooltip'),norm(refs),norm(b.innerText),norm(b.querySelector('svg title')?.textContent)].filter(x=>x&&x.length<100);
    const id=attr('data-testid')||attr('data-test-id');
    const icon=norm(b.querySelector('[data-mat-icon-name]')?.getAttribute('data-mat-icon-name'));
    const text=[...labels,id,icon].join(' ');
    const finish=[...labels,id].some(x=>stopName.test(x.replace(/ button$/,'')));
    if(risky.test(text)||((b.getAttribute('type')==='submit'||/\bsubmit\b|提交/i.test(text))&&!finish))return;
    const safeStart=!blocked.test(text)&&!finish;
    const simple=labels.some(l=>/^(?:confirm|done|accept|finish|确认|完成|確定|确定|確定錄音|terminer)$/.test(l));
    const exact=labels.some(x=>direct.test(x))||/^(?:composer )?(?:dictate|dictation|voice dictation|speech to text|mic|microphone|voice input)(?: button)?$/.test(id);
    const svg=b.querySelector('svg');
    const shape=svg?[...svg.querySelectorAll('path,use')].map(p=>p.getAttribute('d')||p.getAttribute('href')||'').join('|').slice(0,3000):'';
    const sig=JSON.stringify([labels[0]||'',id,icon,shape]);
    if(!labels.length&&!id&&!icon&&!shape)return;
    return {b,sig,exact:exact||(!labels.length&&icon==='mic'),safeStart,finish,simple};
  }
  function candidates(){return [...document.querySelectorAll(selector)].map(b=>inspect(b)).filter(Boolean)}
  // Follow this dictation only. The remote OK is a normal Enter key.
  let session=null;
  const editorSelector='textarea,[contenteditable=true],[contenteditable=plaintext-only],input[type=text][role=combobox]';
  function editor(){
    const fields=[...document.querySelectorAll(editorSelector)].filter(el=>
      el.isConnected && el.getClientRects().length && !el.matches(':disabled,[readonly],[aria-disabled=true]') &&
      !el.closest('[inert],[aria-hidden=true],dialog,[role=dialog],[role=search]') &&
      !/search|搜索|搜尋/i.test([el.id,el.getAttribute('placeholder'),el.getAttribute('aria-label')].join(' ')));
    const known=fields.filter(el=>el.matches('#prompt-textarea,#chat-input,#userInput,[data-testid=chat-input],.ProseMirror,.ql-editor'));
    return known.length===1?known[0]:fields.length===1?fields[0]:null;
  }
  function waitForDraft(){
    const ticket=session;
    let attempts=0;
    function check(){
      if(!ticket||session!==ticket||location.href!==ticket.url||document.hidden||!document.hasFocus()||++attempts>100)return;
      const el=editor(),a=document.activeElement;
      if(a && a!==document.body && a!==el && a.matches('input,textarea,[contenteditable=true]'))return;
      if(el && (el.value||el.textContent||'').trim()){
        el.focus({preventScroll:true});
        ticket.ready=el;
        show('请检查文字 · OK / Enter 发送');
        return;
      }
      setTimeout(check,250);
    }
    setTimeout(check,300);
  }
  // Only override Enter for a single identifiable Send button near the focused draft.
  window.addEventListener('keydown',e=>{
    if(!e.isTrusted||e.key!=='Enter'||e.isComposing||e.keyCode===229||e.shiftKey||e.ctrlKey||e.altKey||e.metaKey)return;
    const el=session?.ready;
    if(!el||armed||session.url!==location.href||!el.isConnected||!el.contains(e.target)||document.hidden||!document.hasFocus())return;
    if(!(el.value||el.textContent||'').trim())return;
    let scope=el.parentElement;
    for(let i=0;i<8 && scope && scope!==document.body;i++,scope=scope.parentElement){
      const send=[...scope.querySelectorAll(selector)].filter(b=>{
        if(!b.getClientRects().length||b.closest('[inert],[aria-hidden=true]')||b.matches(':disabled,[aria-disabled=true]'))return false;
        const name=norm(b.getAttribute('aria-label')||b.title||b.innerText);
        return /^(send|send message|send prompt|send query|submit prompt|发送|发送消息|發送|傳送|envoyer)$/.test(name)||(!name&&b.getAttribute('data-testid')==='send-button');
      });
      if(send.length>1)return;
      if(send.length===1){
        e.preventDefault();e.stopImmediatePropagation();
        if(!e.repeat){session=null;send[0].click()}
        return;
      }
      if(scope.tagName==='FORM')break;
    }
  },true);
  // Only a foreground tab with an actual dictation control signals a request.
  // The marker is a short-lived UI correlation value, never a credential.
  let badge='',expiry;
  function clearBadge(){
    clearTimeout(expiry);
    if(badge && document.title.startsWith(badge))document.title=document.title.slice(badge.length);
    badge='';
  }
  function mark(){
    clearBadge();
    if(document.hidden||!document.hasFocus())return;
    const bytes=crypto.getRandomValues(new Uint8Array(6));
    badge='[MicKey:'+Array.from(bytes,x=>x.toString(16).padStart(2,'0')).join('')+'] ';
    document.title=badge+document.title;
    expiry=setTimeout(clearBadge,60000);
  }
  window.addEventListener('blur',clearBadge);
  window.addEventListener('pagehide',clearBadge);
  document.addEventListener('visibilitychange',()=>{if(document.hidden)clearBadge()});
  window.addEventListener('click',e=>{
    if(e.isTrusted&&badge&&e.target.closest?.(selector)&&!e.altKey)clearBadge();
  },true);
  window.addEventListener('keydown',e=>{if(e.key==='Escape')clearBadge()},true);
  async function fire(stopOnly){
    if(stopOnly)clearBadge();
    await Promise.all([ready,readyEnd]);
    if(document.hidden||!document.hasFocus())return;
    if(session && session.url!==location.href){armed=false;session=null}
    const buttons=candidates();
    const all=buttons.filter(x=>x.safeStart);
    if(armed){
      let ends=finishSig?buttons.filter(x=>x.sig===finishSig):[];
      if(!ends.length)ends=buttons.filter(x=>x.finish);
      if(!ends.length && !all.some(x=>x.exact||x.sig===learned)){
        ends=buttons.filter(x=>x.simple && x.b.closest('form,[data-testid*=composer]')?.querySelector('[aria-label*="Cancel" i],[aria-label*="取消"]'));
      }
      if(ends.length===1){
        clearBadge();armed=false;
        ends[0].b.click();
        waitForDraft();
        return show('已点击结束听写，请检查转写结果');
      }
      if(ends.length>1)return show('有多个结束按钮，请手动确认');
    }
    if(stopOnly){armed=false;return show('已请求静音，请手动确认结束听写')}
    let hits=learned?all.filter(x=>x.sig===learned):[];
    if(!hits.length)hits=all.filter(x=>x.exact);
    if(hits.length!==1)return show(armed?'按住 Ctrl + Alt 单击录音对勾来绑定结束键':'按住 Alt + Shift 单击麦克风来绑定开始键');
    session={url:location.href,ready:null};
    armed=true;
    hits[0].b.click();
    mark();
    show('已请求应用开启听写');
  }
  window.addEventListener('keydown',e=>{
    const stopOnly=e.key==='F20'||e.code==='F20'||e.keyCode===131;
    if(!e.isTrusted||!(stopOnly||e.key==='F19'||e.code==='F19'||e.keyCode===130||(e.ctrlKey&&e.shiftKey&&e.code==='KeyY')))return;
    e.preventDefault();e.stopImmediatePropagation();
    if(!e.repeat)fire(stopOnly);
  },true);
  window.addEventListener('click',async e=>{
    const end=e.ctrlKey&&e.altKey&&!e.shiftKey;
    if(!e.isTrusted||!e.altKey||(!e.shiftKey&&!end)||e.button!==0)return;
    const b=e.target.closest?.(selector);
    if(!b)return;
    e.preventDefault();e.stopImmediatePropagation();
    const item=inspect(b);
    if(!item||(!end&&!item.safeStart)||(end&&(!armed||item.exact||item.sig===learned))||candidates().filter(x=>x.sig===item.sig).length!==1)return show('无法绑定，请用遥控器开始听写并选择正确的控件');
    if(!confirm(end?'这是结束录音并转写的对勾吗？请勿选择发送。':'确认这是听写麦克风？'))return;
    await Promise.all([ready,readyEnd]);
    await chrome.storage.local.set({[end?endKey:key]:item.sig});
    if(end)finishSig=item.sig;else learned=item.sig;
    show(end?'已记住结束键，现在按 AI 确认转写':'已记住开始键');
  },true);
  window.addEventListener('keydown',async e=>{
    if(e.isTrusted&&e.ctrlKey&&e.shiftKey&&e.code==='KeyU'){
      e.preventDefault();e.stopImmediatePropagation();
      await Promise.all([ready,readyEnd]);clearBadge();await chrome.storage.local.remove([key,endKey]);learned=finishSig=null;armed=false;session=null;show('已清除本网站的按键绑定');
    }
  },true);
  window.addEventListener('load',()=>show('1.4 已就绪 · 按 AI 开始，再按结束'),{once:true});
})();

