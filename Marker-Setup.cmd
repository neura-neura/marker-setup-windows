@echo off
setlocal
set "MARKER_SETUP_ENTRY=%~f0"
powershell.exe -NoProfile -Command "$ErrorActionPreference='Stop'; $source=[IO.File]::ReadAllText($env:MARKER_SETUP_ENTRY); $split=[regex]::Split($source, '(?m)^# MARKER MENU SCRIPT\r?\n'); $menu=[regex]::Split($split[1], '(?m)^# MARKER INSTALLER PAYLOAD\r?\n')[0]; [scriptblock]::Create($menu).Invoke()"
if errorlevel 1 pause
exit /b

# MARKER MENU SCRIPT
param([ValidateSet('Menu','Install','Open','CheckOllama','StartOllama','InstallOllama')][string]$Action = 'Menu')
$ErrorActionPreference = 'Stop'
$root = Join-Path $env:LOCALAPPDATA 'MarkerPDF'
$python = Join-Path $root 'env\Scripts\python.exe'
$app = Join-Path $root 'marker_app.py'
$api = 'http://127.0.0.1:11434'

Add-Type -AssemblyName System.Net.Http
$handler = New-Object System.Net.Http.HttpClientHandler
$handler.UseProxy = $false
$handler.AllowAutoRedirect = $false
$client = New-Object System.Net.Http.HttpClient -ArgumentList $handler
$client.Timeout = [TimeSpan]::FromSeconds(2)
$Host.UI.RawUI.WindowTitle = 'Marker PDF Setup'

function Read-OllamaApi([string]$Path) {
    try { return ($client.GetStringAsync("$api$Path").GetAwaiter().GetResult() | ConvertFrom-Json) }
    catch { return $null }
}

function Find-Ollama {
    $command = Get-Command ollama.exe -CommandType Application -ErrorAction SilentlyContinue
    if ($command) { return $command.Source }
    $installed = Join-Path $env:LOCALAPPDATA 'Programs\Ollama\ollama.exe'
    if (Test-Path -LiteralPath $installed -PathType Leaf) { return $installed }
}

function Show-Models([string]$Label, $Response) {
    if ($null -eq $Response -or $Response.PSObject.Properties.Name -notcontains 'models') {
        Write-Host "${Label}: unavailable"
        return
    }
    $models = @($Response.models | Where-Object { $_.name })
    Write-Host "${Label}: $($models.Count)"
    foreach ($model in $models) { Write-Host "  $($model.name)" }
}

function Show-Ollama {
    Write-Host 'Ollama health check' -ForegroundColor Cyan
    $exe = Find-Ollama
    if ($exe) { Write-Host "[OK] Client found: $exe" -ForegroundColor Green }
    else { Write-Host '[INFO] Ollama client not installed.' }
    $version = Read-OllamaApi '/api/version'
    if ($version.version) {
        Write-Host "[OK] Local API responding at $api" -ForegroundColor Green
        Write-Host "Version: $($version.version)"
        Show-Models 'Installed models' (Read-OllamaApi '/api/tags')
        Show-Models 'Loaded models' (Read-OllamaApi '/api/ps')
    } else {
        Write-Host '[INFO] Ollama is not responding on the default local port.'
        if ($exe) { Write-Host 'Choose option 4 to start the server.' }
    }
    Write-Host 'Marker OCR runs independently with Surya.'
}

function Start-LocalOllama {
    if ((Read-OllamaApi '/api/version').version) { Show-Ollama; return }
    $exe = Find-Ollama
    if (-not $exe) { throw 'Ollama was not found. Choose option 5 to install it.' }
    $previous = $env:OLLAMA_HOST
    try {
        $env:OLLAMA_HOST = '127.0.0.1:11434'
        $server = Start-Process -FilePath $exe -ArgumentList 'serve' -WindowStyle Hidden -PassThru
    } finally {
        $env:OLLAMA_HOST = $previous
    }
    $until = (Get-Date).AddSeconds(25)
    do {
        if ((Read-OllamaApi '/api/version').version) { Show-Ollama; return }
        if ($server.HasExited) { break }
        Start-Sleep -Milliseconds 400
    } while ((Get-Date) -lt $until)
    throw 'Ollama did not start on port 11434. Check the Ollama tray app or server log.'
}

function Open-Marker {
    if (-not (Test-Path -LiteralPath $python -PathType Leaf) -or
        -not (Test-Path -LiteralPath $app -PathType Leaf)) {
        throw 'Marker is not installed. Choose option 1 first.'
    }
    & $python $app --launch
    if ($LASTEXITCODE -ne 0) { throw "Marker could not open. See the logs in $root." }
}

function Invoke-SetupAction([string]$Name) {
    switch ($Name) {
        'Install' {
            $file = [IO.File]::ReadAllText($env:MARKER_SETUP_ENTRY)
            $parts = [regex]::Split($file, '(?m)^# MARKER INSTALLER PAYLOAD\r?\n')
            if ($parts.Length -ne 2) { throw 'The installer payload is missing or invalid.' }
            $directory = Join-Path ([IO.Path]::GetTempPath()) ('MarkerSetup-' + [Guid]::NewGuid().ToString('N'))
            [void][IO.Directory]::CreateDirectory($directory)
            $installer = Join-Path $directory 'Install-Marker.cmd'
            try {
                [IO.File]::WriteAllText($installer, $parts[1], (New-Object System.Text.UTF8Encoding($false)))
                Write-Host 'Installing Marker and preparing local OCR...' -ForegroundColor Cyan
                & $installer --no-open
                if ($LASTEXITCODE -ne 0) { throw 'Marker setup failed. See the details above.' }
            } finally {
                [IO.File]::Delete($installer)
                [IO.Directory]::Delete($directory)
            }
            Open-Marker
        }
        'Open' { Open-Marker }
        'CheckOllama' { Show-Ollama }
        'StartOllama' { Start-LocalOllama }
        'InstallOllama' {
            if (Find-Ollama) { Show-Ollama; return }
            $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
            if (-not $winget) { throw 'WinGet is unavailable. Visit https://ollama.com/download/windows.' }
            & $winget.Source install --id Ollama.Ollama --exact --source winget
            if ($LASTEXITCODE -ne 0) { throw 'WinGet did not complete the Ollama installation.' }
            Start-LocalOllama
        }
    }
}

try {
    if ($Action -ne 'Menu') {
        Invoke-SetupAction $Action
        return
    }
    $actions = @{ '1'='Install'; '2'='Open'; '3'='CheckOllama'; '4'='StartOllama'; '5'='InstallOllama' }
    while ($true) {
        Clear-Host
        Write-Host 'MARKER PDF SETUP' -ForegroundColor Cyan
        Write-Host @'

[1] Install or repair Marker
[2] Open Marker
[3] Check Ollama
[4] Start Ollama locally
[5] Install Ollama with WinGet
[0] Exit

'@
        $choice = Read-Host 'Select an option'
        if ($choice -eq '0') { return }
        try {
            if ($actions.ContainsKey($choice)) { Invoke-SetupAction $actions[$choice] }
            else { Write-Host 'Choose a number from 0 to 5.' }
        } catch {
            Write-Host $_.Exception.Message -ForegroundColor Yellow
        }
        [void](Read-Host 'Press Enter to return')
    }
} finally {
    $client.Dispose()
}
# MARKER INSTALLER PAYLOAD
@echo off
setlocal
title Install Marker PDF
set "MARKER_PY_ARGS="
set "MARKER_PYTHON=%LOCALAPPDATA%\MarkerPDF\python\python.exe"
if exist "%MARKER_PYTHON%" goto run
set "MARKER_PYTHON=%LOCALAPPDATA%\Programs\Python\Python312\python.exe"
if exist "%MARKER_PYTHON%" goto run
py -3.12 -c "import platform, venv; assert platform.machine() == 'AMD64'" >nul 2>&1
if not errorlevel 1 (
    set "MARKER_PYTHON=py"
    set "MARKER_PY_ARGS=-3.12"
    goto run
)
py -3.13 -c "import platform, venv; assert platform.machine() == 'AMD64'" >nul 2>&1
if not errorlevel 1 (
    set "MARKER_PYTHON=py"
    set "MARKER_PY_ARGS=-3.13"
    goto run
)
if /I not "%PROCESSOR_ARCHITECTURE%"=="AMD64" if /I not "%PROCESSOR_ARCHITEW6432%"=="AMD64" (
    echo This installer requires Windows x64.
    goto fail
)
echo Downloading Python 3.13.17 from Python.org...
set "MARKER_PY_SETUP=%LOCALAPPDATA%\MarkerPDF\downloads\python-3.13.17-amd64.exe"
if not exist "%LOCALAPPDATA%\MarkerPDF\downloads" mkdir "%LOCALAPPDATA%\MarkerPDF\downloads"
curl.exe --fail --location --retry 3 --connect-timeout 20 --progress-bar "https://www.python.org/ftp/python/3.13.17/python-3.13.17-amd64.exe" --output "%MARKER_PY_SETUP%.part"
if errorlevel 1 goto fail
powershell.exe -NoProfile -Command "$p=$env:MARKER_PY_SETUP + '.part'; if ((Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash -ne '5da012101ba2e17113a9a1cd901e9ce1441086f2b7ecb5de06ec94163899a190') { throw 'The Python download did not match the published hash.' }; Move-Item -LiteralPath $p -Destination $env:MARKER_PY_SETUP -Force"
if errorlevel 1 goto fail
echo Installing Python for the current user...
start "" /wait "%MARKER_PY_SETUP%" /quiet InstallAllUsers=0 PrependPath=0 Include_launcher=0 Include_test=0 Include_doc=0 Shortcuts=0 "TargetDir=%LOCALAPPDATA%\MarkerPDF\python"
if errorlevel 1 goto fail
set "MARKER_PYTHON=%LOCALAPPDATA%\MarkerPDF\python\python.exe"

:run
"%MARKER_PYTHON%" %MARKER_PY_ARGS% -X utf8 -c "import pathlib,sys; p=pathlib.Path(sys.argv.pop(1)); sys.argv[0]=str(p); code=p.read_text(encoding='utf-8').split(chr(10)+'# --- MARKER INSTALLER PYTHON ---'+chr(10),1)[1]; exec(compile(code,str(p),'exec'),{'__name__':'__main__','__file__':str(p)})" "%~f0" %*
if errorlevel 1 goto fail
if "%~1"=="" timeout /t 3 /nobreak >nul
exit /b 0

:fail
echo.
echo Marker setup could not finish. See the details above.
if "%~1"=="" pause
exit /b 1

# --- MARKER INSTALLER PYTHON ---
import argparse
from contextlib import contextmanager
import ctypes
import hashlib
import json
import msvcrt
import os
from pathlib import Path
import platform
import shutil
import socket
import subprocess
import sys
import time
import traceback
from urllib.error import URLError
from urllib.request import ProxyHandler, Request, build_opener
from zipfile import ZipFile


MARKER_VERSION = '2.2.1'
MODEL_ID = 'datalab-to/surya-ocr-2.5'
MODEL_NAME = 'surya-2.5-Q8_0.gguf'
PROJECTOR_NAME = 'surya-2.5-mmproj.gguf'
MODEL_SOURCE = 'https://huggingface.co/datalab-to/surya-ocr-2.5-gguf/resolve/eb78671ae9af9bdddfac2e25507c55337b6098e2/'
RUNTIME_TAG = 'b12900'
RUNTIME_SOURCE = f'https://github.com/ggml-org/llama.cpp/releases/download/{RUNTIME_TAG}/'
ASSETS = {
    MODEL_NAME: (MODEL_SOURCE + MODEL_NAME, '5ab34c76845f66d2882ec5c89735894b700e0a7decd08898ab962b2afb9aca57', MODEL_NAME),
    PROJECTOR_NAME: (MODEL_SOURCE + PROJECTOR_NAME, 'f245dbf784cf73683a273a37fefae0d0d7983b083a5d2fecf9309476f861f659', PROJECTOR_NAME),
    f'llama-{RUNTIME_TAG}-bin-win-cpu-x64.zip': (RUNTIME_SOURCE + f'llama-{RUNTIME_TAG}-bin-win-cpu-x64.zip', 'a42bf47b04636cc41a7bde6f3c8da2ce42435d8d8f5403123dc172aaf64316cc', None),
    f'llama-{RUNTIME_TAG}-bin-win-cuda-12.4-x64.zip': (RUNTIME_SOURCE + f'llama-{RUNTIME_TAG}-bin-win-cuda-12.4-x64.zip', '2425c09f4dfe5883c48130494448c01d76693b0d469f2ef8fa5be209a6d89039', 'llama-cuda.zip'),
    'cudart-llama-bin-win-cuda-12.4-x64.zip': (RUNTIME_SOURCE + 'cudart-llama-bin-win-cuda-12.4-x64.zip', '8c79a9b226de4b3cacfd1f83d24f962d0773be79f1e7b75c6af4ded7e32ae1d6', 'llama-runtime.zip'),
}
HTTP = build_opener(ProxyHandler({}))  # Requests here target loopback only.


def say(message):
    if sys.stdout is not None:
        print(message, flush=True)


def run(*args, **options):
    return subprocess.run([str(arg) for arg in args], check=True, **options)


def write_state(file, value):
    temporary = file.with_suffix('.tmp')
    temporary.write_text(json.dumps(value, indent=2), encoding='utf-8')
    temporary.replace(file)


def read_state(file):
    try:
        return json.loads(file.read_text(encoding='utf-8'))
    except (OSError, ValueError):
        return {}


@contextmanager
def lock(file):
    with file.open('a+b') as stream:
        stream.seek(0, 2)
        if not stream.tell():
            stream.write(b'\0')
            stream.flush()
        for _ in range(180):
            stream.seek(0)
            try:
                msvcrt.locking(stream.fileno(), msvcrt.LK_NBLCK, 1)
                break
            except OSError:
                time.sleep(1)
        else:
            raise TimeoutError('Marker setup is already running in another window.')
        try:
            yield
        finally:
            stream.seek(0)
            msvcrt.locking(stream.fileno(), msvcrt.LK_UNLCK, 1)


def nvidia_gpu():
    command = shutil.which('nvidia-smi')
    if not command:
        return None
    try:
        result = run(command, '--query-gpu=index,name,memory.total,memory.free,driver_version',
                     '--format=csv,noheader,nounits', capture_output=True, text=True,
                     timeout=8, creationflags=subprocess.CREATE_NO_WINDOW)
        devices = []
        for line in result.stdout.splitlines():
            index, name, total, free, driver = [part.strip() for part in line.split(',')]
            if int(total) >= 5000 and tuple(map(int, driver.split('.')[:2])) >= (551, 61):
                devices.append((int(free), int(index), name))
        return max(devices, default=None)
    except (OSError, ValueError, subprocess.SubprocessError):
        return None


def matches(path, digest):
    if not path.is_file():
        return False
    with path.open('rb') as source:
        return hashlib.file_digest(source, 'sha256').hexdigest() == digest


def download(destination, reuse=None):
    url, digest, prior_name = ASSETS[destination.name]
    if matches(destination, digest):
        say(f'Already available: {destination.name}')
        return destination
    if reuse and prior_name and matches(reuse / prior_name, digest):
        say(f'Reusing {destination.name}')
        temporary = destination.with_suffix(destination.suffix + '.part')
        shutil.copyfile(reuse / prior_name, temporary)
        temporary.replace(destination)
        return destination

    say(f'Downloading {destination.name}...')
    temporary = destination.with_suffix(destination.suffix + '.part')
    if not matches(temporary, digest):
        command = ['curl.exe', '--fail', '--location', '--retry', '3', '--connect-timeout', '20',
                   '--progress-bar', '--output', temporary, url]
        completed = subprocess.run([str(arg) for arg in [*command[:1], '--continue-at', '-', *command[1:]]])
        if completed.returncode in (22, 33, 36):
            run(*command)
        elif completed.returncode:
            raise OSError(f'Descarga interrumpida de {destination.name}. Vuelve a ejecutar el instalador para retomarla.')
        if not matches(temporary, digest):
            run(*command)
        if not matches(temporary, digest):
            raise OSError(f'El SHA-256 no coincide para {destination.name}.')
    temporary.replace(destination)
    return destination


def extract_runtimes(root, use_gpu, reuse):
    for kind in ('cpu', 'cuda') if use_gpu else ('cpu',):
        target = root / f'llama-{RUNTIME_TAG}-{kind}'
        ready = target / 'verified.txt'
        if ready.is_file() and (target / 'llama-server.exe').is_file():
            continue
        target.mkdir(parents=True, exist_ok=True)
        names = [f'llama-{RUNTIME_TAG}-bin-win-cpu-x64.zip'] if kind == 'cpu' else [
            f'llama-{RUNTIME_TAG}-bin-win-cuda-12.4-x64.zip', 'cudart-llama-bin-win-cuda-12.4-x64.zip']
        for name in names:
            with ZipFile(download(root / 'downloads' / name, reuse)) as package:
                # Install the files next to llama-server even when upstream adds an enclosing folder.
                for entry in package.infolist():
                    if entry.is_dir():
                        continue
                    filename = Path(entry.filename).name
                    if Path(filename).suffix.lower() not in {'.exe', '.dll', '.txt', '.md'}:
                        continue
                    with package.open(entry) as source, (target / filename).open('wb') as output:
                        shutil.copyfileobj(source, output)
        if not (target / 'llama-server.exe').is_file():
            raise RuntimeError(f'llama-server was not found in the {kind} package.')
        ready.write_text(RUNTIME_TAG, encoding='ascii')


def prepare_visual_cpp(root):
    system = Path(os.environ['SystemRoot']) / 'System32'
    libraries = ('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')
    if all((system / name).is_file() for name in libraries):
        return
    say('Installing the official Microsoft Visual C++ runtime. Windows may ask for approval.')
    installer = root / 'downloads' / 'vc_redist.x64.exe'
    run('curl.exe', '--fail', '--location', '--retry', '3', '--connect-timeout', '20',
        '--output', installer, 'https://aka.ms/vc14/vc_redist.x64.exe')
    command = r'''
$ErrorActionPreference = 'Stop'
$signature = Get-AuthenticodeSignature -LiteralPath $env:MARKER_VC_INSTALLER
if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(?:^|,\s*)O=Microsoft Corporation(?:,|$)') {
    throw 'Could not verify the Microsoft Visual C++ signature.'
}
$installer = Start-Process -FilePath $env:MARKER_VC_INSTALLER -ArgumentList '/install','/quiet','/norestart' -Verb RunAs -Wait -PassThru
if ($installer.ExitCode -notin 0,3010,1638) { exit $installer.ExitCode }
'''
    run('powershell.exe', '-NoProfile', '-NonInteractive', '-Command', command,
        env=dict(os.environ, MARKER_VC_INSTALLER=str(installer)))
    if not all((system / name).is_file() for name in libraries):
        raise RuntimeError('Visual C++ is not ready yet. If Windows requested a restart, restart and reopen setup.')


def request(port, path, data=None, headers=None, timeout=2):
    with HTTP.open(Request(f'http://127.0.0.1:{port}{path}', data, headers or {}), timeout=timeout) as response:
        return json.load(response)


def probe(port, path):
    if not port:
        return {}
    try:
        return request(port, path)
    except (OSError, ValueError, URLError):
        return {}


def free_port(preferred):
    for port in [*preferred, 0]:
        with socket.socket() as candidate:
            try:
                candidate.bind(('127.0.0.1', port))
                return candidate.getsockname()[1]
            except OSError:
                continue
    raise OSError('No available local port was found.')


def log_tail(path):
    return '\n'.join(path.read_text(encoding='utf-8', errors='replace').splitlines()[-8:])


def start_process(command, log_name, ready, env=None, seconds=90):
    with log_name.open('wb') as log:
        child = subprocess.Popen([str(arg) for arg in command], stdout=log, stderr=subprocess.STDOUT,
                                 env=env, creationflags=subprocess.CREATE_NO_WINDOW)
    try:
        for _ in range(seconds * 2):
            if child.poll() is not None:
                break
            if ready():
                return child
            time.sleep(.5)
        raise RuntimeError(f'No pudo iniciar {Path(command[0]).name}.\n{log_tail(log_name)}')
    except BaseException:
        if child.poll() is None:
            child.terminate()
            child.wait(timeout=8)
        raise


def marker_environment(root, backend):
    port, model_id, parallel, token_limit = backend
    return dict(os.environ, SURYA_INFERENCE_BACKEND='llamacpp',
                SURYA_INFERENCE_URL=f'http://127.0.0.1:{port}/v1', SURYA_MODEL_CHECKPOINT=model_id,
                SURYA_INFERENCE_PARALLEL=str(parallel), SURYA_INFERENCE_LOGPROBS='false',
                SURYA_MAX_TOKENS_FULL_PAGE=str(token_limit), PYTHONUTF8='1',
                TEMP=str(root / 'temp'), TMP=str(root / 'temp'), HF_HOME=str(root / 'model-cache'))


def model_ids(port):
    return [item.get('id') for item in probe(port, '/v1/models').get('data', [])]


def start_backend(root, config, state, force_cpu=False):
    if not force_cpu:
        previous = state.get('backend')
        if previous and previous[1] in model_ids(previous[0]):
            return previous, None, state.get('device', 'local')
        if config.get('reuse_server'):
            for alias in model_ids(17861):
                if alias == MODEL_ID or Path(alias or '').name == MODEL_NAME:
                    return [17861, alias, 8, 2500], None, 'CUDA existente'

    gpu = nvidia_gpu() if config.get('gpu') and not force_cpu else None
    for kind in ('cuda', 'cpu') if gpu and gpu[0] >= 1800 else ('cpu',):
        port = free_port(range(17861, 17870))
        slots = 2 if kind == 'cuda' and gpu[0] >= 3100 else 1
        context = 8192 * slots
        command = [root / f'llama-{RUNTIME_TAG}-{kind}' / 'llama-server.exe', '--host', '127.0.0.1',
                   '--port', port, '--alias', MODEL_ID, '--model', root / 'models' / MODEL_NAME,
                   '--mmproj', root / 'models' / PROJECTOR_NAME, '--n-gpu-layers', 99 if kind == 'cuda' else 0,
                   '--parallel', slots, '--ctx-size', context, '--special', '--no-webui',
                   '--sleep-idle-seconds', 300, '--threads', max(2, min(8, (os.cpu_count() or 4) // 2))]
        env = os.environ.copy()
        if kind == 'cuda':
            env['CUDA_VISIBLE_DEVICES'] = str(gpu[1])
            command += ['--flash-attn', 'on']
        try:
            process = start_process(command, root / f'surya-{kind}.log',
                                    lambda: probe(port, '/health').get('status') == 'ok', env)
        except (OSError, RuntimeError) as error:
            if kind == 'cpu':
                raise
            say(f'CUDA could not start. Trying the same model on CPU. {error}')
            continue
        return [port, MODEL_ID, slots, 4500], process, kind.upper()
    raise RuntimeError('No compatible backend was available.')


def check_ocr(root, port, mode):
    # A tiny image-only PDF exercises the same route as a user upload, with no personal data.
    code = ('from PIL import Image, ImageDraw, ImageFont; import sys; '
            'im=Image.new("RGB",(1200,800),"white"); '
            'ImageDraw.Draw(im).text((100,240),"MARKER OCR TEST",font=ImageFont.truetype("arial.ttf",75),fill="black"); '
            'im.save(sys.argv[1],"PDF",resolution=150)')
    sample = root / 'temp' / 'test.pdf'
    run(root / 'env' / 'Scripts' / 'python.exe', '-c', code, sample)
    upload = request(port, '/upload', sample.read_bytes(), {'X-Filename': 'test.pdf'}, timeout=30)
    payload = json.dumps({'id': upload['id'], 'n': 0, 'opts': {'mode': mode, 'dpi': 150}}).encode()
    page = request(port, '/page', payload, {'Content-Type': 'application/json'}, timeout=300)
    content = page.get('markdown', '').upper()
    if 'MARKER' not in content or 'TEST' not in content:
        raise RuntimeError('Marker opened, but the OCR check did not find the expected text.')


def launch(root, open_browser=True, verify=False, force_cpu=False):
    state_file = root / 'running.json'
    with lock(root / 'startup.lock'):
        config = read_state(root / 'settings.json')
        state = read_state(state_file)
        port = state.get('port')
        mode = config.get('mode', 'vllm')
        previous_healthy = (probe(port, '/info').get('version') == MARKER_VERSION and state.get('backend')
                            and state['backend'][1] in model_ids(state['backend'][0]))
        if not previous_healthy or force_cpu:
            backend, backend_process, device = start_backend(root, config, state, force_cpu)
            port = free_port(range(8000, 8010))
            command = [root / 'env' / 'Scripts' / 'marker_gui.exe', '--host', '127.0.0.1', '--port', port,
                       '--mode', mode, '--dpi', 150, '--max-pages', 100000]
            viewer = None
            try:
                viewer = start_process(command, root / 'viewer.log',
                                       lambda: probe(port, '/info').get('version') == MARKER_VERSION,
                                       marker_environment(root, backend))
                if verify:
                    say(f'Verifying local OCR on {device}...')
                    check_ocr(root, port, mode)
                write_state(state_file, {'port': port, 'backend': backend, 'device': device,
                                         'viewer_pid': viewer.pid})
            except BaseException:
                for child in (viewer, backend_process):
                    if child and child.poll() is None:
                        child.terminate()
                        child.wait(timeout=8)
                raise
        elif verify:
            check_ocr(root, port, mode)
        url = f'http://127.0.0.1:{port}/'
        say(f'Ready. Marker is available at {url}')
        if open_browser:
            os.startfile(url)


def shortcuts(root):
    environment = dict(os.environ, MARKER_INSTALLED_DIR=str(root))
    command = r'''
$shell = New-Object -ComObject WScript.Shell
$root = $env:MARKER_INSTALLED_DIR
foreach ($folder in @([Environment]::GetFolderPath('DesktopDirectory'), [Environment]::GetFolderPath('Programs'))) {
    if (-not $folder) { continue }
    [IO.Directory]::CreateDirectory($folder) | Out-Null
    $shortcut = $shell.CreateShortcut((Join-Path $folder 'Marker PDF.lnk'))
    $shortcut.TargetPath = Join-Path $root 'env\Scripts\pythonw.exe'
    $shortcut.Arguments = '"' + (Join-Path $root 'marker_app.py') + '" --launch'
    $shortcut.WorkingDirectory = $root
    $shortcut.Description = 'Open Marker PDF to scan and download Markdown'
    $shortcut.IconLocation = "$env:SystemRoot\System32\imageres.dll,0"
    $shortcut.Save()
}
'''
    run('powershell.exe', '-NoProfile', '-NonInteractive', '-Command', command, env=environment)


def install(root, arguments):
    if platform.machine() != 'AMD64' or ctypes.sizeof(ctypes.c_void_p) != 8:
        raise RuntimeError('Windows x64 and 64-bit Python are required.')
    root.mkdir(parents=True, exist_ok=True)
    gpu = nvidia_gpu()
    say(f'Windows x64 · Python {platform.python_version()} · {gpu[2] if gpu else "CPU"}')
    with lock(root / 'install.lock'):
        for folder in ('models', 'downloads', 'temp'):
            (root / folder).mkdir(exist_ok=True)
        prepare_visual_cpp(root)
        marker_python = root / 'env' / 'Scripts' / 'python.exe'
        if not marker_python.is_file():
            run(sys.executable, '-m', 'venv', root / 'env')
        say('Installing Marker and its dependencies...')
        run(marker_python, '-m', 'pip', 'install', '--disable-pip-version-check',
            f'marker-pdf=={MARKER_VERSION}', 'indra-ocr==1.2.0', 'surya-ocr==0.24.0')
        run(marker_python, '-m', 'pip', 'check')
        for name in (MODEL_NAME, PROJECTOR_NAME):
            download(root / 'models' / name, arguments.reuse)
        extract_runtimes(root, False, arguments.reuse)
        if gpu:
            try:
                extract_runtimes(root, True, arguments.reuse)
            except (OSError, RuntimeError, subprocess.SubprocessError) as error:
                say(f'CUDA setup failed. Continuing with CPU. {error}')
                gpu = None
        source = Path(__file__)
        body = source.read_text(encoding='utf-8')
        delimiter = '\n# --- MARKER INSTALLER PYTHON ---\n'
        if source.suffix.lower() == '.cmd':
            body = body.split(delimiter, 1)[1]
        (root / 'marker_app.py').write_text(body, encoding='utf-8')
        # Full-page Surya OCR is deterministic across CPU/CUDA and starts with all weights present.
        write_state(root / 'settings.json', {'gpu': gpu is not None, 'reuse_server': bool(arguments.reuse), 'mode': 'vllm'})
        launch(root, open_browser=not arguments.no_open, verify=True, force_cpu=arguments.force_cpu)
        if not arguments.no_shortcuts:
            shortcuts(root)
            say('Marker PDF shortcuts are ready on the desktop and Start menu.')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--install-dir', type=Path, default=Path(os.environ['LOCALAPPDATA']) / 'MarkerPDF')
    parser.add_argument('--reuse', type=Path)
    parser.add_argument('--no-open', action='store_true')
    parser.add_argument('--no-shortcuts', action='store_true')
    parser.add_argument('--force-cpu', action='store_true')
    parser.add_argument('--launch', action='store_true')
    args = parser.parse_args()
    root = (Path(__file__).resolve().parent if args.launch else args.install_dir.resolve())
    try:
        if args.launch:
            launch(root, open_browser=not args.no_open, force_cpu=args.force_cpu)
        else:
            install(root, args)
    except Exception as error:
        detail = f'Marker could not start.\n\n{error}\n\nDiagnostic logs: {root}'
        if sys.stdout is None:
            with (root / 'startup-error.log').open('a', encoding='utf-8') as log:
                traceback.print_exc(file=log)
            ctypes.windll.user32.MessageBoxW(None, detail, 'Marker PDF', 0x10)
        else:
            say(detail)
        return 1
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
