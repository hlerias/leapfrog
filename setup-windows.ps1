# Leapfrog Labs - https://leapfrog.lerias.org - MIT licensed
#
# Windows setup: run a local model (Qwen) on THIS computer, on its graphics card
# when it has one, then run the Invoice Workflow demo.
#
# Made for beginners and for locked-down company laptops:
#   - no admin rights needed: everything installs for your user only
#   - every step is skipped if it is already done, so it is safe to re-run
#   - it uses your company proxy automatically if there is one
#   - if VirtualBox is installed, it can also let your Linux VM use this model
#     (a VM cannot use the graphics card itself; this is how it gets the speed)
#
# Two ways to start it:
#   - double-click setup-windows.cmd in the leapfrog folder, or
#   - paste this in PowerShell:
#       irm https://raw.githubusercontent.com/hlerias/leapfrog/main/setup-windows.ps1 | iex
#
# Optional settings (set them in PowerShell before running):
#   $env:LLM_MODEL = 'qwen2.5:7b'      use a different model
#   $env:LEAPFROG_TARGET = 'vm'        'windows' or 'vm': skip the question
#   $env:LEAPFROG_SKIP_DEMO = '1'      set everything up but don't run the demo
#
# Keep this file plain ASCII: Windows PowerShell 5.1 misreads UTF-8 without a BOM.

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'   # the PS 5.1 progress bar makes downloads 10x slower

$RepoZip    = 'https://github.com/hlerias/leapfrog/archive/refs/heads/main.zip'
$RepoGit    = 'https://github.com/hlerias/leapfrog.git'
$OllamaUrl  = 'http://127.0.0.1:11434'
$GpuModel   = 'qwen2.5:3b'     # ~2 GB, fast on almost any graphics card
$CpuModel   = 'qwen2.5:1.5b'   # ~1 GB, the quickest choice when there is no usable GPU
$PythonUrl  = 'https://www.python.org/ftp/python/3.12.10/python-3.12.10-amd64.exe'
$StateDir   = Join-Path $env:LOCALAPPDATA 'leapfrog'

# --- screen helpers ----------------------------------------------------------
function Say([string]$m)  { Write-Host ''; Write-Host '==> ' -ForegroundColor Cyan -NoNewline; Write-Host $m -ForegroundColor White }
function Info([string]$m) { Write-Host "    $m" }
function Good([string]$m) { Write-Host "    [OK] $m" -ForegroundColor Green }
function Warn([string]$m) { Write-Host "    [!]  $m" -ForegroundColor Yellow }

function Box([string]$title, [string[]]$lines, [string]$color = 'Yellow') {
    $w = 66
    Write-Host ''
    Write-Host ('+-- ' + $title + ' ' + ('-' * [Math]::Max(2, $w - $title.Length - 5)) + '+') -ForegroundColor $color
    foreach ($l in $lines) { Write-Host ('|  ' + $l) -ForegroundColor $color }
    Write-Host ('+' + ('-' * ($w - 1)) + '+') -ForegroundColor $color
}

function Ask([string]$question, [string]$default) {
    $a = Read-Host $question
    if ([string]::IsNullOrWhiteSpace($a)) { return $default }
    return $a.Trim()
}

function Refresh-Path {
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'User') + ';' +
                [Environment]::GetEnvironmentVariable('Path', 'Machine')
}

# --- network helpers ---------------------------------------------------------
function Use-CompanyProxy {
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}
    try { [Net.WebRequest]::DefaultWebProxy.Credentials = [Net.CredentialCache]::DefaultNetworkCredentials } catch {}
    # Talking to the local model must never go through a proxy.
    $env:NO_PROXY = 'localhost,127.0.0.1'
    if ($env:HTTPS_PROXY) { return }
    try {
        $target = [Uri]'https://pypi.org/'
        $proxy = [Net.WebRequest]::GetSystemWebProxy().GetProxy($target)
        if ($proxy -and $proxy.AbsoluteUri -ne $target.AbsoluteUri) {
            # pip, git and ollama read these, so they go through the same proxy as your browser
            $env:HTTPS_PROXY = $proxy.AbsoluteUri.TrimEnd('/')
            $env:HTTP_PROXY = $env:HTTPS_PROXY
            Info "Using your network's proxy: $($env:HTTPS_PROXY)"
        }
    } catch {}
}

# Download with whatever this machine allows: BITS (uses the Windows proxy and
# shows progress), then curl.exe, then plain PowerShell.
function Get-File([string]$url, [string]$dest, [string]$what) {
    Info "Downloading $what ..."
    $tmp = "$dest.part"
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    $ok = $false
    try {
        Start-BitsTransfer -Source $url -Destination $tmp -DisplayName "Leapfrog: $what" -ErrorAction Stop
        $ok = $true
    } catch {}
    if (-not $ok -and (Get-Command curl.exe -ErrorAction SilentlyContinue)) {
        & curl.exe -fL --retry 2 --progress-bar -o $tmp $url | Out-Host
        if ($LASTEXITCODE -eq 0) { $ok = $true }
    }
    if (-not $ok) {
        try { Invoke-WebRequest -Uri $url -OutFile $tmp -UseBasicParsing -ErrorAction Stop; $ok = $true } catch {}
    }
    if (-not $ok -or -not (Test-Path $tmp)) { return $false }
    Move-Item $tmp $dest -Force
    return $true
}

# Call the local Ollama API directly (never through a proxy).
function Invoke-Ollama([string]$path, [string]$body = '', [int]$timeoutSec = 5) {
    $req = [Net.WebRequest]::Create("$OllamaUrl$path")
    $req.Proxy = $null
    $req.Timeout = $timeoutSec * 1000
    $req.ReadWriteTimeout = $timeoutSec * 1000
    if ($body) {
        $req.Method = 'POST'
        $req.ContentType = 'application/json'
        $bytes = [Text.Encoding]::UTF8.GetBytes($body)
        $s = $req.GetRequestStream(); $s.Write($bytes, 0, $bytes.Length); $s.Close()
    }
    $resp = $req.GetResponse()
    $reader = New-Object IO.StreamReader($resp.GetResponseStream())
    $text = $reader.ReadToEnd()
    $reader.Close(); $resp.Close()
    return ($text | ConvertFrom-Json)
}

function Test-OllamaUp {
    try { $null = Invoke-Ollama '/api/version'; return $true } catch { return $false }
}

# --- 1. this machine ---------------------------------------------------------
function Get-Gpu {
    $gpu = [pscustomobject]@{ Kind = 'none'; Name = ''; VramGB = 0; Usable = $false }
    $smi = $null
    $c = Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
    if ($c) { $smi = $c.Source }
    elseif (Test-Path "$env:SystemRoot\System32\nvidia-smi.exe") { $smi = "$env:SystemRoot\System32\nvidia-smi.exe" }
    if ($smi) {
        $line = & $smi --query-gpu=name,memory.total --format=csv,noheader,nounits 2>$null | Select-Object -First 1
        if ($line -and "$line".Contains(',')) {
            $parts = $line.Split(',')
            $gpu.Kind = 'nvidia'; $gpu.Name = $parts[0].Trim(); $gpu.Usable = $true
            try { $gpu.VramGB = [Math]::Round([double]$parts[1].Trim() / 1024, 1) } catch {}
            return $gpu
        }
    }
    $names = @()
    try { $names = @(Get-CimInstance Win32_VideoController -ErrorAction Stop | ForEach-Object { $_.Name }) } catch {}
    $nv = $names | Where-Object { $_ -match 'NVIDIA' } | Select-Object -First 1
    if ($nv) { $gpu.Kind = 'nvidia'; $gpu.Name = $nv; return $gpu }   # card present, driver missing/broken
    $amd = $names | Where-Object { $_ -match 'Radeon (RX|PRO|Pro)' } | Select-Object -First 1
    if ($amd) { $gpu.Kind = 'amd'; $gpu.Name = $amd; $gpu.Usable = $true; return $gpu }
    return $gpu
}

function Show-Machine($gpu) {
    Say 'Looking at this computer'
    $ramGB = 0
    try { $ramGB = [Math]::Round((Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).TotalPhysicalMemory / 1GB) } catch {}
    if ($ramGB) { Info "Memory: $ramGB GB" }
    try {
        $drive = (Split-Path $env:LOCALAPPDATA -Qualifier).TrimEnd(':')
        $freeGB = [Math]::Round((Get-PSDrive $drive -ErrorAction Stop).Free / 1GB)
        Info "Free disk space on ${drive}: $freeGB GB"
        if ($freeGB -lt 6) { Warn 'Less than 6 GB free. The model and tools need about 4 GB, so free some space if a download fails.' }
    } catch {}
    switch ($gpu.Kind) {
        'nvidia' {
            if ($gpu.Usable) { Good "Graphics card: $($gpu.Name) ($($gpu.VramGB) GB) - the model will run on it." }
            else {
                Warn "Graphics card: $($gpu.Name), but its NVIDIA driver isn't working."
                Info 'Everything will still work on the processor, just slower. To use the card later,'
                Info 'install the driver from https://www.nvidia.com/drivers (or ask IT), then run this again.'
            }
        }
        'amd'  { Good "Graphics card: $($gpu.Name) - the model will try to use it." }
        default { Info 'No separate graphics card found - the model will run on the processor (slower, but fine).' }
    }
    Good 'You do not need admin rights for any of this.'
}

# --- 2. where will the labs run? ---------------------------------------------
function Find-VBoxManage {
    $c = @()
    if ($env:VBOX_MSI_INSTALL_PATH) { $c += (Join-Path $env:VBOX_MSI_INSTALL_PATH 'VBoxManage.exe') }
    $c += "$env:ProgramFiles\Oracle\VirtualBox\VBoxManage.exe"
    foreach ($p in $c) { if (Test-Path $p) { return $p } }
    return $null
}

function Get-VMs($vbm) {
    $vms = @()
    foreach ($line in (& $vbm list vms 2>$null)) {
        if ($line -match '^"(.+)" \{([0-9a-fA-F-]+)\}$') { $vms += [pscustomobject]@{ Name = $Matches[1]; Id = $Matches[2] } }
    }
    return ,$vms
}

function Choose-Target($vbm) {
    if ($env:LEAPFROG_TARGET -in @('windows', 'vm')) { return $env:LEAPFROG_TARGET }
    if (-not $vbm) { return 'windows' }
    $vms = Get-VMs $vbm
    if ($vms.Count -eq 0) { return 'windows' }
    Box 'Where do you run the labs?' @(
        'You have VirtualBox installed. Where will you run the Leapfrog labs?',
        '',
        '  1  In my VirtualBox VM (Ubuntu)',
        '     The model runs here on Windows, using this computer''s graphics',
        '     card, and the VM talks to it. Nothing else is installed here.',
        '',
        '  2  Here on Windows',
        '     Installs Python too and runs the demo in this window.'
    ) 'Cyan'
    $a = Ask '  Type 1 or 2 and press Enter [1]' '1'
    if ($a -eq '2') { return 'windows' }
    return 'vm'
}

# --- 3. Ollama: the program that runs the model --------------------------------
function Find-Ollama {
    $c = Get-Command ollama.exe -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    foreach ($p in @("$env:LOCALAPPDATA\Programs\Ollama\ollama.exe",
                     "$env:ProgramFiles\Ollama\ollama.exe",
                     "$StateDir\ollama\ollama.exe")) {
        if (Test-Path $p) { return $p }
    }
    return $null
}

function Install-Ollama {
    Box 'Heads up: big download' @(
        'Ollama (the program that runs the model) is about 1.7 GB.',
        'First time only - it can take a few minutes. Progress shows below.'
    )
    New-Item -ItemType Directory -Force $StateDir | Out-Null
    # a) the normal installer: installs for this user only, no admin
    $setup = Join-Path $env:TEMP 'OllamaSetup.exe'
    if (Get-File 'https://ollama.com/download/OllamaSetup.exe' $setup 'Ollama') {
        Info 'Installing Ollama for your user (no admin needed) ...'
        try {
            $p = Start-Process -FilePath $setup -ArgumentList '/VERYSILENT', '/NORESTART', '/SUPPRESSMSGBOXES', '/SP-' -PassThru -ErrorAction Stop
            # Not -Wait: in PS 5.1 it also waits for the Ollama app the installer
            # starts at the end, which never exits.
            $p.WaitForExit()
            Refresh-Path
            $exe = Find-Ollama
            if ($exe) { Good 'Ollama installed.'; return $exe }
            Warn "The Ollama installer finished with code $($p.ExitCode) but Ollama wasn't found."
        } catch {
            Warn 'Windows blocked the Ollama installer (common on company laptops). Trying the no-install version ...'
        }
    }
    # b) the portable zip: nothing to install, just unpack into your profile
    $zip = Join-Path $env:TEMP 'ollama-windows-amd64.zip'
    if (Get-File 'https://ollama.com/download/ollama-windows-amd64.zip' $zip 'Ollama (portable)') {
        try {
            Expand-Archive -Path $zip -DestinationPath "$StateDir\ollama" -Force -ErrorAction Stop
            $exe = "$StateDir\ollama\ollama.exe"
            if (Test-Path $exe) { Good "Ollama unpacked to $StateDir\ollama"; return $exe }
        } catch { Warn "Could not unpack Ollama: $($_.Exception.Message)" }
    }
    return $null
}

function Start-Ollama([string]$exe) {
    if (Test-OllamaUp) { return $true }
    Info 'Starting Ollama ...'
    $app = Join-Path (Split-Path $exe) 'ollama app.exe'
    if (Test-Path $app) {
        # the tray app: keeps the model available and starts again with Windows
        Start-Process -FilePath $app | Out-Null
        for ($i = 0; $i -lt 30; $i++) { Start-Sleep -Seconds 1; if (Test-OllamaUp) { return $true } }
    }
    Start-Process -FilePath $exe -ArgumentList 'serve' -WindowStyle Hidden | Out-Null
    for ($i = 0; $i -lt 30; $i++) { Start-Sleep -Seconds 1; if (Test-OllamaUp) { return $true } }
    return $false
}

function Test-ModelPulled([string]$model) {
    $want = $model; if (-not $want.Contains(':')) { $want = "${want}:latest" }
    try {
        $tags = Invoke-Ollama '/api/tags'
        foreach ($m in $tags.models) { if ($m.name -eq $want) { return $true } }
    } catch {}
    return $false
}

# Load the model once and ask Ollama where it put it: GPU, CPU, or a mix.
function Test-Placement([string]$model) {
    $body = @{ model = $model; prompt = 'Say OK.'; stream = $false; options = @{ num_predict = 2 } } | ConvertTo-Json -Compress
    try { $null = Invoke-Ollama '/api/generate' $body 600 } catch { return -1 }
    try {
        $ps = Invoke-Ollama '/api/ps'
        foreach ($m in $ps.models) {
            if (($m.name -eq $model -or $m.name -eq "${model}:latest") -and $m.size -gt 0) {
                return [int][Math]::Round(100.0 * $m.size_vram / $m.size)
            }
        }
    } catch {}
    return -1
}

# --- 4. VirtualBox: let the VM reach this model ---------------------------------
# A VirtualBox VM reaches its host at 10.0.2.2. VirtualBox 7+ blocks that address
# from reaching programs that only listen on this PC (like Ollama) unless the VM
# has "localhost reachable" switched on. We switch it on for the VM you pick.
# This keeps Ollama private to this PC: nothing is opened to your network.
function Connect-VM([string]$vbm) {
    Say 'Connecting your VirtualBox VM to this model'
    $ver = (& $vbm --version 2>$null | Select-Object -First 1)
    if ($ver -match '^(\d+)\.' -and [int]$Matches[1] -lt 7) {
        Good "VirtualBox $ver already lets VMs reach this PC - nothing to change."
        return
    }
    $vms = Get-VMs $vbm
    if ($vms.Count -eq 0) { Warn 'No VMs found in VirtualBox.'; return }
    New-Item -ItemType Directory -Force $StateDir | Out-Null

    $pick = @($vms)
    if ($vms.Count -gt 1) {
        Info 'Which VM do you run the labs in?'
        for ($i = 0; $i -lt $vms.Count; $i++) { Info ("  {0}  {1}" -f ($i + 1), $vms[$i].Name) }
        $default = 1
        for ($i = 0; $i -lt $vms.Count; $i++) { if ($vms[$i].Name -match 'leapfrog') { $default = $i + 1; break } }
        $a = Ask "  Type its number and press Enter [$default]" "$default"
        $n = 0
        if (-not [int]::TryParse($a, [ref]$n) -or $n -lt 1 -or $n -gt $vms.Count) { $n = $default }
        $pick = @($vms[$n - 1])
    }

    foreach ($vm in $pick) {
        $marker = Join-Path $StateDir "vbox-$($vm.Id).done"
        if (Test-Path $marker) { Good "VM '$($vm.Name)' is already connected."; continue }

        # VirtualBox can only change this while the VM is switched off.
        while ((& $vbm list runningvms 2>$null) -match [regex]::Escape("{$($vm.Id)}")) {
            Box 'Please shut down your VM for a moment' @(
                "The VM '$($vm.Name)' is running. This one-time change needs it off.",
                '',
                '  1. In the VM (Ubuntu), click the top-right corner > Power Off.',
                '     (Do not use "Save state" - it must really shut down.)',
                '  2. Come back here and press Enter.',
                '',
                'Type S and press Enter to skip this for now.'
            )
            $a = Read-Host '  Press Enter when the VM is off'
            if ($a -match '^[sS]') { Warn "Skipped. Run this again later to connect '$($vm.Name)'."; return }
        }

        & $vbm modifyvm $vm.Id --nat-localhostreachable1 on 2>$null | Out-Host
        if ($LASTEXITCODE -ne 0) { & $vbm modifyvm $vm.Id --natlocalhostreachable1 on 2>$null | Out-Host }
        if ($LASTEXITCODE -eq 0) {
            Set-Content -Path $marker -Value (Get-Date -Format s)
            Good "VM '$($vm.Name)' can now use this model at http://10.0.2.2:11434"
        } else {
            Warn "VirtualBox wouldn't change '$($vm.Name)'. If the VM uses 'Bridged' networking,"
            Warn 'switch it to NAT (VM Settings > Network) and run this again.'
        }
    }
}

# --- 5. Python + the demo (only when running the labs on Windows) ---------------
function Test-Python([string]$exe, [string[]]$pre) {
    try {
        $v = & $exe @pre -c 'import sys;print(sys.version_info[0]*100+sys.version_info[1])' 2>$null
        if ($LASTEXITCODE -eq 0 -and "$v" -match '^\d+$' -and [int]"$v" -ge 309) { return $true }
    } catch {}
    return $false
}

function Find-Python {
    # The "python" in a fresh Windows only opens the Microsoft Store; the version
    # check above rejects it, so we never mistake it for a real Python.
    if (Test-Python 'py' @('-3')) { return [pscustomobject]@{ Exe = 'py'; Pre = @('-3') } }
    foreach ($n in @('python', 'python3')) {
        if (Test-Python $n @()) { return [pscustomobject]@{ Exe = $n; Pre = @() } }
    }
    $local = Get-ChildItem "$env:LOCALAPPDATA\Programs\Python\Python3*\python.exe" -ErrorAction SilentlyContinue |
             Sort-Object FullName -Descending
    foreach ($f in $local) {
        if (Test-Python $f.FullName @()) { return [pscustomobject]@{ Exe = $f.FullName; Pre = @() } }
    }
    return $null
}

function Install-Python {
    if (Get-Command winget -ErrorAction SilentlyContinue) {
        Info 'Installing Python 3.12 for your user (no admin needed) ...'
        & winget install -e --id Python.Python.3.12 --scope user --silent --accept-package-agreements --accept-source-agreements --disable-interactivity | Out-Host
        Refresh-Path
        $py = Find-Python
        if ($py) { return $py }
    }
    $exe = Join-Path $env:TEMP 'leapfrog-python-3.12.exe'
    if (Get-File $PythonUrl $exe 'Python 3.12 (about 25 MB)') {
        Info 'Installing Python for your user (no admin needed) ...'
        try {
            $p = Start-Process -FilePath $exe -PassThru -ErrorAction Stop -ArgumentList '/quiet', 'InstallAllUsers=0',
                'PrependPath=1', 'Include_launcher=0', 'Include_test=0', 'Shortcuts=0'
            $p.WaitForExit()
        } catch { Warn 'Windows blocked the Python installer.' }
        Refresh-Path
        return (Find-Python)
    }
    return $null
}

function Get-Repo {
    foreach ($c in @($PSScriptRoot, (Join-Path $HOME 'leapfrog'))) {
        if ($c -and (Test-Path (Join-Path $c 'demos\invoice-workflow\invoice_workflow.py'))) { return (Resolve-Path $c).Path }
    }
    $dest = Join-Path $HOME 'leapfrog'
    if (Test-Path $dest) { $dest = Join-Path $HOME 'leapfrog-labs' }
    Say "Getting the Leapfrog labs into $dest"
    if (Get-Command git -ErrorAction SilentlyContinue) {
        & git clone --depth 1 $RepoGit $dest | Out-Host
        if ($LASTEXITCODE -eq 0) { return $dest }
    }
    $zip = Join-Path $env:TEMP 'leapfrog-main.zip'
    if (-not (Get-File $RepoZip $zip 'the Leapfrog labs')) { return $null }
    $tmp = Join-Path $env:TEMP 'leapfrog-unzip'
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    Expand-Archive -Path $zip -DestinationPath $tmp -Force
    Move-Item (Join-Path $tmp 'leapfrog-main') $dest
    Get-ChildItem $dest -Recurse -File | Unblock-File -ErrorAction SilentlyContinue
    return $dest
}

function Setup-Python([string]$demo) {
    Say 'Setting up Python'
    $venvPy = Join-Path $demo '.venv\Scripts\python.exe'
    if (-not (Test-Path $venvPy)) {
        $py = Find-Python
        if (-not $py) { $py = Install-Python }
        if (-not $py) {
            Box 'Python could not be installed' @(
                'This computer blocks installing Python, even for just your user.',
                'Ask IT for "Python 3.12" (most company software portals have it),',
                'then run this again. The model itself is ready and working.'
            ) 'Red'
            return $null
        }
        Good "Found Python ($($py.Exe))"
        $pre = $py.Pre
        & $py.Exe @pre -m venv (Join-Path $demo '.venv') | Out-Host
        if (-not (Test-Path $venvPy)) { Warn 'Could not create the Python environment.'; return $null }
    }
    & $venvPy -c 'import requests' 2>$null
    if ($LASTEXITCODE -ne 0) {
        Info 'Installing the demo''s Python packages ...'
        & $venvPy -m pip install --disable-pip-version-check -q -r (Join-Path $demo 'requirements.txt') | Out-Host
        if ($LASTEXITCODE -ne 0) {
            Warn 'pip could not download packages. On a company network this usually means a proxy:'
            Warn 'set $env:HTTPS_PROXY = "http://your-proxy:port" in PowerShell and run this again.'
            return $null
        }
    }
    Good 'Python is ready.'
    return $venvPy
}

# Plan B when Ollama can't be installed or downloaded: run the model inside
# Python with Hugging Face transformers. Bigger download, but often allowed.
function Setup-Transformers([string]$venvPy, $gpu) {
    Say 'Plan B: running the model inside Python (Hugging Face)'
    & $venvPy -c 'import torch, transformers' 2>$null
    if ($LASTEXITCODE -eq 0) { return $true }
    Box 'Heads up: this next step takes a while' @(
        'It downloads PyTorch, the engine that runs the model. It is big',
        '(1-3 GB) and pip can look frozen while it unpacks. That is normal.',
        'It only happens once.'
    )
    if ($gpu.Kind -eq 'nvidia' -and $gpu.Usable) {
        & $venvPy -m pip install --disable-pip-version-check torch --index-url https://download.pytorch.org/whl/cu128 | Out-Host
    }
    & $venvPy -c 'import torch' 2>$null
    if ($LASTEXITCODE -ne 0) { & $venvPy -m pip install --disable-pip-version-check torch | Out-Host }
    & $venvPy -m pip install --disable-pip-version-check 'transformers>=4.44' | Out-Host
    & $venvPy -c 'import torch, transformers' 2>$null
    return ($LASTEXITCODE -eq 0)
}

# --- main --------------------------------------------------------------------
function Main {
    Write-Host ('-' * 60) -ForegroundColor DarkGray
    Write-Host '  Leapfrog Labs - Windows setup' -ForegroundColor Cyan
    Write-Host '  The book is the why. This is where you build.' -ForegroundColor DarkGray
    Write-Host '  https://leapfrog.lerias.org' -ForegroundColor DarkGray
    Write-Host ('-' * 60) -ForegroundColor DarkGray

    Use-CompanyProxy
    $gpu = Get-Gpu
    Show-Machine $gpu

    $vbm = Find-VBoxManage
    $target = Choose-Target $vbm

    $model = $env:LLM_MODEL
    if (-not $model) { if ($gpu.Usable) { $model = $GpuModel } else { $model = $CpuModel } }

    # The model program
    Say 'Setting up Ollama (runs the model on this computer)'
    $ollama = Find-Ollama
    if ($ollama) { Good "Ollama is installed ($ollama)" } else { $ollama = Install-Ollama }
    $ollamaOk = $false
    if ($ollama) {
        if (Start-Ollama $ollama) { $ollamaOk = $true; Good 'Ollama is running.' }
        else { Warn 'Ollama is installed but would not start. Your antivirus or company policy may be blocking it.' }
    }

    if ($ollamaOk) {
        Say "Getting the model '$model'"
        if (Test-ModelPulled $model) {
            Good 'Already downloaded.'
        } else {
            Info 'First time only: about 1-2 GB. Progress shows below.'
            & $ollama pull $model
            if (-not (Test-ModelPulled $model)) {
                Warn "The model download failed. Your network may block ollama.com's model registry."
                $ollamaOk = $false
            }
        }
    }

    if ($ollamaOk) {
        Say 'Checking where the model runs'
        Info 'Loading it once (the first load can take up to a minute) ...'
        $pct = Test-Placement $model
        if ($pct -ge 90)    { Good "The model runs on your graphics card ($pct% on the GPU). Fast!" }
        elseif ($pct -gt 0) { Warn "The model runs partly on the graphics card ($pct%), the rest on the processor." }
        elseif ($pct -eq 0) {
            Info 'The model runs on the processor. That works - it is just slower.'
            if ($gpu.Kind -eq 'nvidia') { Info 'Updating your NVIDIA driver (nvidia.com/drivers) usually lets it use the card.' }
        }
        else { Warn 'The model did not answer the test. Continuing anyway.' }

        # Every lab reads these, in any new terminal, so they "just work".
        [Environment]::SetEnvironmentVariable('LLM_BASE_URL', "$OllamaUrl/v1", 'User')
        [Environment]::SetEnvironmentVariable('LLM_API_KEY', 'ollama', 'User')
        [Environment]::SetEnvironmentVariable('LLM_MODEL', $model, 'User')
    }

    # ----- the labs run in the VM ----------------------------------------------
    if ($target -eq 'vm') {
        if (-not $ollamaOk) {
            Box 'The model is not running on Windows' @(
                'Ollama could not be installed or started here, so the VM cannot use',
                'this computer''s graphics card. The VM still works on its own:',
                'in the VM, run ./run.sh and it will use the VM''s processor.'
            ) 'Red'
            return
        }
        Connect-VM $vbm
        Box 'All set - now go back to your VM' @(
            'Start the VM (if it is off), open a terminal there, and run:',
            '',
            '    cd ~/leapfrog/demos/invoice-workflow',
            '    ./run.sh',
            '',
            'It finds the model on Windows by itself. Keep Ollama running here',
            '(its llama icon sits in the system tray, next to the clock).'
        ) 'Green'
        return
    }

    # ----- the labs run here on Windows ---------------------------------------
    $repo = Get-Repo
    if (-not $repo) {
        Box 'Could not download the labs' @(
            'Download them by hand: open https://github.com/hlerias/leapfrog,',
            'click Code > Download ZIP, unzip it, and double-click',
            'setup-windows.cmd inside the folder.'
        ) 'Red'
        return
    }
    $demo = Join-Path $repo 'demos\invoice-workflow'
    $venvPy = Setup-Python $demo
    if (-not $venvPy) { return }

    $env:PYTHONUTF8 = '1'   # the demo prints box-drawing characters
    if ($ollamaOk) {
        $env:LLM_BACKEND = 'ollama'
        $env:LLM_BASE_URL = "$OllamaUrl/v1"
        $env:LLM_API_KEY = 'ollama'
        $env:LLM_MODEL = $model
    } else {
        if (-not (Setup-Transformers $venvPy $gpu)) {
            Box 'No way to run a model on this computer (yet)' @(
                'Both Ollama and the Python route were blocked by this network.',
                'You can still see the whole pipeline with canned answers:',
                "    $venvPy $demo\invoice_workflow.py --offline",
                'Or ask IT to allow ollama.com or pypi.org, then run this again.'
            ) 'Red'
            return
        }
        $env:LLM_BACKEND = 'transformers'
        if ($gpu.Usable) { $env:HF_MODEL = 'Qwen/Qwen2.5-1.5B-Instruct' } else { $env:HF_MODEL = 'Qwen/Qwen2.5-0.5B-Instruct' }
    }

    if ($env:LEAPFROG_SKIP_DEMO -eq '1') { Good 'Setup finished.'; return }

    Say 'Running the Invoice Workflow demo'
    Push-Location $demo
    try { & $venvPy invoice_workflow.py } finally { Pop-Location }

    Box 'Done - run it again any time' @(
        'Double-click setup-windows.cmd in the leapfrog folder. It skips',
        'everything already installed and goes straight to the demo.',
        '',
        "Your labs are in: $repo"
    ) 'Green'
}

try { Main }
catch {
    Box 'Something went wrong' @(
        $_.Exception.Message,
        '',
        'Run this again - it continues where it stopped. If it keeps failing,',
        'copy the text in this window into an issue at',
        'https://github.com/hlerias/leapfrog/issues'
    ) 'Red'
}
