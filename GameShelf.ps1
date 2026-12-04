<#
    GameShelf - Estante gamer para el escritorio de Windows
    -------------------------------------------------------
    Lee los accesos directos de juegos del escritorio, descarga la portada oficial
    (y el logo con la tipografía original) y los muestra como portadas clickeables.

    Uso: doble clic en "Iniciar GameShelf.cmd".
    Internet (búsquedas y descargas) corre en un proceso aparte (-Preparar): la ventana nunca se congela.
    Clic derecho sobre cualquier caja = menú (tamaño, columnas, ocultar íconos, etc.).
    Ctrl + arrastrar = mover el estante.
#>
param([switch]$Instalar, [switch]$Desinstalar, [switch]$Preparar)

Set-StrictMode -Off
$ErrorActionPreference = 'Continue'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}

$ScriptPath      = $MyInvocation.MyCommand.Path
$ScriptDir       = Split-Path -Parent $ScriptPath
$AppDir          = Join-Path $env:LOCALAPPDATA 'GameShelf'
$CacheDir        = Join-Path $AppDir 'cache'
$ConfigPath      = Join-Path $AppDir 'config.json'
$SearchCachePath = Join-Path $CacheDir 'busquedas_v2.json'
$LogPath         = Join-Path $AppDir 'gameshelf.log'
$StartupLnk      = Join-Path ([Environment]::GetFolderPath('Startup')) 'GameShelf.lnk'
$EstantePath     = Join-Path $CacheDir 'estante.json'
$PowerShellExe   = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
$ConhostExe      = Join-Path $env:WINDIR 'System32\conhost.exe'
# Windows Terminal ignora -WindowStyle Hidden y deja una ventana negra abierta;
# "conhost --headless" ejecuta PowerShell sin ninguna ventana (Windows 10 2004+ / 11)
$UseHeadless     = (Test-Path -LiteralPath $ConhostExe) -and ([Environment]::OSVersion.Version.Build -ge 19041)
function Get-HiddenLaunch([string]$extra = '') {
    $psArgs = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$ScriptPath`""
    if ($extra) { $psArgs += " $extra" }
    if ($UseHeadless) { return @{ Exe = $ConhostExe; Args = "--headless `"$PowerShellExe`" $psArgs" } }
    return @{ Exe = $PowerShellExe; Args = $psArgs }
}
function Set-GSShortcut([string]$path) {
    $h = Get-HiddenLaunch
    $l = (New-Object -ComObject WScript.Shell).CreateShortcut($path)
    $l.TargetPath = $h.Exe
    $l.Arguments = $h.Args
    $l.WorkingDirectory = $ScriptDir
    $l.WindowStyle = 7
    $l.IconLocation = "$PowerShellExe,0"
    $l.Description = 'GameShelf'
    $l.Save()
}
New-Item -ItemType Directory -Force -Path $CacheDir | Out-Null

function Write-Log([string]$m) {
    try { Add-Content -Path $LogPath -Value ("{0:yyyy-MM-dd HH:mm:ss}  {1}" -f (Get-Date), $m) -Encoding UTF8 } catch {}
}

# ---------------------------------------------------------------- inicio con Windows
function Set-Autostart([bool]$on) {
    if ($on) {
        # acceso directo sin VBScript y sin ventana de consola
        Set-GSShortcut $StartupLnk
    } else {
        Remove-Item -LiteralPath $StartupLnk -ErrorAction SilentlyContinue
    }
}
if ($Instalar)    { Set-Autostart $true;  Write-Host 'GameShelf se va a iniciar con Windows.'; return }
if ($Desinstalar) { Set-Autostart $false; Write-Host 'Se quitó el inicio automático de GameShelf.'; return }

# ---------------------------------------------------------------- una sola instancia
$createdNew = $false
$MutexName = if ($Preparar) { 'Local\GameShelf_Preparar' } else { 'Local\GameShelf_SingleInstance' }
$script:Mutex = New-Object System.Threading.Mutex($true, $MutexName, [ref]$createdNew)
if (-not $createdNew) { return }

# La interfaz (WPF y las funciones de Windows) solo se carga en el proceso visible, no en el de descargas
if (-not $Preparar) {
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Drawing, System.Xaml

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class GSNative {
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string cls, string win);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string win);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll", EntryPoint = "GetWindowLong")]    static extern int    GetWindowLong32(IntPtr h, int i);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongPtr")] static extern IntPtr GetWindowLongPtr64(IntPtr h, int i);
    [DllImport("user32.dll", EntryPoint = "SetWindowLong")]    static extern int    SetWindowLong32(IntPtr h, int i, int v);
    [DllImport("user32.dll", EntryPoint = "SetWindowLongPtr")] static extern IntPtr SetWindowLongPtr64(IntPtr h, int i, IntPtr v);
    public delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr l);

    static IntPtr GetLong(IntPtr h, int i) { return IntPtr.Size == 8 ? GetWindowLongPtr64(h, i) : new IntPtr(GetWindowLong32(h, i)); }
    static void SetLong(IntPtr h, int i, IntPtr v) { if (IntPtr.Size == 8) SetWindowLongPtr64(h, i, v); else SetWindowLong32(h, i, v.ToInt32()); }

    public static IntPtr GetDefView() {
        IntPtr prog = FindWindow("Progman", null);
        IntPtr dv = FindWindowEx(prog, IntPtr.Zero, "SHELLDLL_DefView", null);
        if (dv != IntPtr.Zero) return dv;
        IntPtr found = IntPtr.Zero;
        EnumWindows(delegate (IntPtr h, IntPtr l) {
            IntPtr d = FindWindowEx(h, IntPtr.Zero, "SHELLDLL_DefView", null);
            if (d != IntPtr.Zero) { found = d; return false; }
            return true;
        }, IntPtr.Zero);
        return found;
    }

    // Igual que clic derecho en el escritorio > Ver > Mostrar iconos del escritorio
    public static void ToggleDesktopIcons() {
        IntPtr dv = GetDefView();
        if (dv != IntPtr.Zero) SendMessage(dv, 0x111, new IntPtr(0x7402), IntPtr.Zero);
    }

    // Deja la ventana "pegada" al escritorio: sin barra de tareas, sin Alt+Tab, siempre al fondo
    public static void PinToDesktop(IntPtr h) {
        IntPtr prog = FindWindow("Progman", null);
        if (prog != IntPtr.Zero) SetLong(h, -8, prog);            // GWLP_HWNDPARENT (dueño)
        long ex = GetLong(h, -20).ToInt64();                       // GWL_EXSTYLE
        ex |= 0x80L;          // WS_EX_TOOLWINDOW
        ex |= 0x08000000L;    // WS_EX_NOACTIVATE
        ex &= ~0x40000L;      // sin WS_EX_APPWINDOW
        SetLong(h, -20, new IntPtr(ex));
        SendToBottom(h);
    }

    public static void SendToBottom(IntPtr h) {
        SetWindowPos(h, new IntPtr(1), 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0010); // HWND_BOTTOM, NOSIZE|NOMOVE|NOACTIVATE
    }
}
'@
}

# ---------------------------------------------------------------- configuración
$DefaultConfig = [ordered]@{
    anchoPortada  = 96             # ancho de cada caja en píxeles (un ícono grande de Windows mide 96)
    columnas      = 8
    separacion    = 14
    posX          = 40
    posY          = 60
    etiqueta      = 'logo'         # logo | texto | ninguna
    lomo          = $false         # franja del costado izquierdo (lomo de la caja)
    bandaSuperior = $false         # franja negra "PC DVD-ROM" arriba (desactivada: solo la portada)
    textoBanda    = 'PC DVD-ROM'
    colorCaja     = '#FF0B0B0E'    # plástico negro; probá '#FF0D2A6E' para el azul clásico
    soloJuegos    = $true          # ignorar accesos directos que no se reconozcan como juego
    carpetasExtra = @()            # otras carpetas con accesos directos a juegos
    excluir       = @()            # nombres de accesos directos a ignorar
    forzar        = [ordered]@{}   # "Nombre del acceso": nombre del juego, id de Steam (número) o ruta de una imagen
    buscarEnWeb   = $true          # si no está en Steam, buscar la carátula en Wikipedia
    steamGridDbKey = ''            # opcional: clave gratuita de steamgriddb.com para más portadas y logos
    panelHardware  = $false        # panel con los componentes de la PC abajo a la derecha (opcional)
    tamanoHardware = 22            # alto de los logos del panel
    margenHardware = 28
    logosBlancos   = $true         # logos de marcas en blanco (quedan mejor sobre fondos oscuros)
    hardware       = [ordered]@{}  # se completa sola; editá los textos. [marca] = logo
    logos          = [ordered]@{}  # "Nombre del juego": URL o ruta de un logo propio
    alineacion     = 'centro-arriba'  # centro-arriba | manual (Ctrl + arrastrar la pasa a manual)
    margenSuperior = 24
    opacidad       = 0.72          # transparencia de las cajas (1 = sólidas); al pasar el mouse quedan sólidas
    proporcion     = 1.5           # alto/ancho de las portadas (1.5 = formato de Steam; 1.42 = caja de DVD)
    escalaHover    = 1.5           # cuánto se agranda la caja con el mouse encima (1.5 = 50% más)
    botones        = $true         # botones de carpeta y desinstalar en cada caja
    vistaPrevia    = $true         # video corto del juego al dejar el mouse quieto encima
    demoraVistaPrevia = 3          # segundos
}

function Get-Config {
    $cfg = [ordered]@{}
    foreach ($k in $DefaultConfig.Keys) { $cfg[$k] = $DefaultConfig[$k] }
    if (Test-Path $ConfigPath) {
        try {
            $j = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($p in $j.PSObject.Properties) { $cfg[$p.Name] = $p.Value }
        } catch { Write-Log "config.json inválido, uso valores por defecto: $_" }
    }
    $f = [ordered]@{}
    if ($cfg.forzar) {
        if ($cfg.forzar -is [System.Collections.IDictionary]) { foreach ($k in $cfg.forzar.Keys) { $f[$k] = $cfg.forzar[$k] } }
        else { foreach ($p in $cfg.forzar.PSObject.Properties) { $f[$p.Name] = $p.Value } }
    }
    $cfg.forzar        = $f
    $hw = [ordered]@{}
    if ($cfg.hardware) {
        if ($cfg.hardware -is [System.Collections.IDictionary]) { foreach ($k in $cfg.hardware.Keys) { $hw[$k] = $cfg.hardware[$k] } }
        else { foreach ($p in $cfg.hardware.PSObject.Properties) { $hw[$p.Name] = $p.Value } }
    }
    $cfg.hardware      = $hw
    $lg = [ordered]@{}
    if ($cfg.logos) {
        if ($cfg.logos -is [System.Collections.IDictionary]) { foreach ($k in $cfg.logos.Keys) { $lg[$k] = $cfg.logos[$k] } }
        else { foreach ($p in $cfg.logos.PSObject.Properties) { $lg[$p.Name] = $p.Value } }
    }
    $cfg.logos         = $lg
    $cfg.opacidad      = [Math]::Max(0.2, [Math]::Min(1.0, [double]$cfg.opacidad))
    $cfg.carpetasExtra = @($cfg.carpetasExtra | Where-Object { $_ })
    $cfg.excluir       = @($cfg.excluir | Where-Object { $_ })
    $cfg.anchoPortada  = [Math]::Max(48, [Math]::Min(260, [int]$cfg.anchoPortada))
    $cfg.columnas      = [Math]::Max(1, [int]$cfg.columnas)
    return $cfg
}

function Save-Config($cfg) {
    try { ($cfg | ConvertTo-Json -Depth 5) | Set-Content -LiteralPath $ConfigPath -Encoding UTF8 } catch { Write-Log "No pude guardar config: $_" }
}

# ---------------------------------------------------------------- utilidades
function ConvertTo-Key([string]$s) {
    if (-not $s) { return '' }
    $s = $s.ToLowerInvariant().Normalize([Text.NormalizationForm]::FormD)
    return ($s -replace '[^a-z0-9]', '')
}

function Get-SteamPath {
    try { $p = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction Stop).SteamPath; if ($p) { return ($p -replace '/', '\') } } catch {}
    foreach ($k in 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam', 'HKLM:\SOFTWARE\Valve\Steam') {
        try { $p = (Get-ItemProperty $k -ErrorAction Stop).InstallPath; if ($p) { return $p } } catch {}
    }
    return $null
}

# Juegos de Steam instalados: carpeta de instalación -> id
$script:SteamDirs = @{}
function Get-SteamInstalled($steam) {
    $map = @{}
    if (-not $steam) { return $map }
    $libs = @($steam)
    $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
    if (Test-Path $vdf) {
        foreach ($m in [regex]::Matches((Get-Content -LiteralPath $vdf -Raw), '"path"\s+"([^"]+)"')) {
            $libs += ($m.Groups[1].Value -replace '\\\\', '\')
        }
    }
    foreach ($lib in ($libs | Select-Object -Unique)) {
        $sa = Join-Path $lib 'steamapps'
        if (-not (Test-Path $sa)) { continue }
        foreach ($acf in Get-ChildItem -LiteralPath $sa -Filter 'appmanifest_*.acf' -ErrorAction SilentlyContinue) {
            $t   = Get-Content -LiteralPath $acf.FullName -Raw
            $id  = [regex]::Match($t, '"appid"\s+"(\d+)"').Groups[1].Value
            $dir = [regex]::Match($t, '"installdir"\s+"([^"]+)"').Groups[1].Value
            if ($id -and $dir) {
                $map[$dir.ToLower()] = [int]$id
                $script:SteamDirs[[int]$id] = Join-Path $sa "common\$dir"     # para el botón de carpeta
            }
        }
    }
    return $map
}

# ---------------------------------------------------------------- búsqueda en la tienda de Steam
$script:SearchCache = @{}
function Read-SearchCache {
    $script:SearchCache = @{}
    if (Test-Path $SearchCachePath) {
        try {
            $j = Get-Content -LiteralPath $SearchCachePath -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($p in $j.PSObject.Properties) { $script:SearchCache[$p.Name] = "$($p.Value)" }
        } catch {}
    }
}

# --- nombres: "re4 - Acceso directo" no dice nada; la carpeta del juego sí
$IgnoredFolders = @(
    'binaries', 'win64', 'win32', 'x64', 'x86', 'bin', 'bin64', 'bin32', 'retail', 'game', 'games', 'juegos', 'jogos',
    'steam', 'steamapps', 'common', 'steamlibrary', 'program files', 'program files (x86)', 'archivos de programa',
    'epic games', 'gog games', 'gog galaxy', 'ubisoft', 'ubisoft game launcher', 'ea games', 'electronic arts',
    'rockstar games', 'xboxgames', 'windowsapps', 'launcher', 'client', 'release', 'shipping', 'content',
    'windows', 'windowsnoeditor', 'users', 'desktop', 'escritorio', 'apps', 'app', 'data', 'exe', 'dist'
)

function Get-CleanName([string]$n) {
    $n = $n -replace '(?i)\s*-\s*(acceso directo|shortcut|copia|copy|verkn.pfung|raccourci)\b.*$', ''
    $n = $n -replace '\s*\(\d+\)\s*$', ''
    $n = $n -replace '(?i)([-_ ]?win(64|32))?[-_ ]?shipping$', ''
    $n = $n -replace '[_]+', ' '
    return $n.Trim()
}

function Remove-Years([string]$n) { return (($n -replace '\b(19[89]\d|20[0-4]\d)\b', '') -replace '\s{2,}', ' ').Trim() }

# Carpetas que nunca se mandan a internet como posible nombre de juego
$PrivateFolders = @('appdata', 'local', 'locallow', 'roaming', 'programs', 'programdata', 'microsoft', 'onedrive', 'documents',
                    'documentos', 'downloads', 'descargas', 'pictures', 'imágenes', 'videos', 'music', 'música', 'application',
                    'temp', 'tmp', 'public', 'default') + @($env:USERNAME, $env:COMPUTERNAME | Where-Object { $_ } | ForEach-Object { $_.ToLower() })

# ¿Se puede buscar este acceso directo en internet? Solo programas (.exe) fuera de Windows y de las carpetas de apps del usuario
function Test-SearchAllowed([string]$target) {
    if (-not $target) { return $false }
    if ($target -notmatch '(?i)\.exe$') { return $false }                     # documentos, carpetas, etc.: nunca
    if (Test-LooksLikeGame $target) { return $true }
    foreach ($d in @($env:WINDIR, $env:APPDATA, $env:LOCALAPPDATA, "$env:ProgramFiles\WindowsApps", "$env:ProgramData\Microsoft") | Where-Object { $_ }) {
        if ($target.StartsWith($d.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { return $false }
    }
    return $true
}

function Get-NameCandidates([string]$shortName, [string]$target) {
    $list = New-Object System.Collections.Generic.List[string]
    $short = New-Object System.Collections.Generic.List[string]
    if ($target) {
        # privacidad: nunca se usan las carpetas de tu perfil de usuario (tu nombre, AppData, Documentos...)
        $t2 = ($target -replace '/', '\')
        if ($env:USERPROFILE -and $t2.StartsWith($env:USERPROFILE.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) {
            $t2 = 'X:\' + $t2.Substring($env:USERPROFILE.TrimEnd('\').Length + 1)
        }
        $segs = @($t2 -split '\\' | Where-Object { $_ })
        $parts = if ($segs.Count -ge 3) { $segs[1..($segs.Count - 2)] } else { @() }   # sin unidad ni .exe
        foreach ($p in $parts) {                      # de la raíz hacia adentro: "Clair Obscur Expedition 33" antes que "Sandfall"
            if ($IgnoredFolders -contains $p.ToLower() -or $PrivateFolders -contains $p.ToLower()) { continue }
            if ((ConvertTo-Key $p).Length -lt 4) { $short.Add($p) } else { $list.Add($p) }
        }
    }
    $clean = Get-CleanName $shortName
    if ((ConvertTo-Key $clean).Length -lt 4) { $short.Add($clean) } else { $list.Add($clean) }
    foreach ($s in $short) { $list.Add($s) }
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($c in $list) {
        foreach ($v in @($c, (Remove-Years $c))) {
            if ($v -and -not ($out | Where-Object { (ConvertTo-Key $_) -eq (ConvertTo-Key $v) })) { $out.Add($v) }
        }
    }
    return , @($out | Select-Object -First 5)
}

function Test-LooksLikeGame([string]$target) {
    if (-not $target) { return $false }
    return ($target -match '(?i)\\(games|juegos|steamapps|steamlibrary|epic games|gog games|xboxgames|riot games|ubisoft game launcher)\\' -or
            $target -match '(?i)\\binaries\\win(64|32)\\' -or $target -match '(?i)-shipping\.exe$')
}
function Save-SearchCache {
    try { ($script:SearchCache | ConvertTo-Json) | Set-Content -LiteralPath $SearchCachePath -Encoding UTF8 } catch {}
}

# Devuelve @{ id; name } o $null
function Find-SteamApp([string]$name) {
    $key = ConvertTo-Key $name
    if ($key.Length -lt 2) { return $null }
    if (-not $script:SearchCache.ContainsKey($key)) {
        $val = '0|'
        try {
            $url = 'https://store.steampowered.com/api/storesearch/?term=' + [uri]::EscapeDataString($name) + '&l=english&cc=US'
            $r = Invoke-RestMethod -Uri $url -TimeoutSec 8 -UseBasicParsing -ErrorAction Stop
            $keyNoYear = ConvertTo-Key (Remove-Years $name)
            foreach ($it in @($r.items)) {
                $n = ConvertTo-Key $it.name
                if (-not $n) { continue }
                $nNoYear = ConvertTo-Key (Remove-Years $it.name)
                $ok = ($n -eq $key) -or ($nNoYear -and $nNoYear -eq $keyNoYear)
                if (-not $ok) {
                    $short = [Math]::Min($n.Length, $key.Length); $long = [Math]::Max($n.Length, $key.Length)
                    $ok = ($n.StartsWith($key) -or $key.StartsWith($n)) -and $short -ge 4 -and ($short / $long) -ge 0.6
                }
                if ($ok) { $val = "$([int]$it.id)|$($it.name)"; break }
            }
        } catch {
            Write-Log "Falló la búsqueda de '$name': $_"
            return $null      # sin red: no lo guardo, se reintenta la próxima vez
        }
        $script:SearchCache[$key] = $val
    }
    $parts = $script:SearchCache[$key].Split('|', 2)
    if ([int]$parts[0] -gt 0) { return @{ id = [int]$parts[0]; name = (($parts[1] -replace '[™®©]', '').Trim()) } }
    return $null
}

# ---------------------------------------------------------------- portadas y logos
# ---------------------------------------------------------------- descargas seguras
# $script:NetFailed se activa si algo falló por la conexión (sin internet, DNS, timeout, error del servidor):
# en ese caso NO se marca la imagen como inexistente, así se vuelve a intentar cuando haya internet.
$script:NetFailed = $false
$MaxBytes = @{ image = 15MB; video = 40MB; font = 2MB }

function Test-NetError($err) {
    $ex = $err.Exception
    while ($ex -and -not ($ex -is [System.Net.WebException])) { $ex = $ex.InnerException }
    if (-not $ex) { return $true }
    $resp = $ex.Response
    if (-not $resp) { return $true }                         # nadie respondió: sin internet, DNS, timeout
    $code = [int]$resp.StatusCode
    return ($code -ge 500 -or $code -eq 429 -or $code -eq 408)
}

function Set-MissMarker([string]$miss) {
    if (-not $script:NetFailed) { New-Item -ItemType File -Path $miss -Force | Out-Null }
}

# ¿El archivo es realmente lo que esperamos? (mira los primeros bytes)
function Test-FileKind([string]$path, [string]$kind) {
    $b = New-Object byte[] 12
    $fs = [IO.File]::OpenRead($path)
    try { $n = $fs.Read($b, 0, 12) } finally { $fs.Dispose() }
    if ($n -lt 12) { return $false }
    $hex = ($b | ForEach-Object { $_.ToString('X2') }) -join ''
    switch ($kind) {
        'image' { return ($hex.StartsWith('FFD8FF') -or $hex.StartsWith('89504E47') -or $hex.StartsWith('47494638') -or $hex.StartsWith('424D') -or
                          ($hex.StartsWith('52494646') -and $hex.Substring(16, 8) -eq '57454250')) }
        'video' { return ($hex.Substring(8, 8) -eq '66747970' -or $hex.StartsWith('1A45DFA3')) }
        'font'  { return ($hex.StartsWith('00010000') -or $hex.StartsWith('4F54544F') -or $hex.StartsWith('74727565')) }
        default { return $true }
    }
}

# Descarga con límite de tamaño, verificación del tipo de archivo y (opcional) de su huella SHA-256
function Get-RemoteFile([string[]]$urls, [string]$dest, [string]$kind = 'image', [string]$sha256 = '') {
    $max = if ($MaxBytes.ContainsKey($kind)) { $MaxBytes[$kind] } else { 15MB }
    foreach ($u in $urls) {
        if (-not $u) { continue }
        $tmp = "$dest.tmp"
        try {
            $req = [System.Net.HttpWebRequest]::Create($u)
            $req.UserAgent = $UserAgent; $req.Timeout = 15000; $req.ReadWriteTimeout = 20000
            $resp = $req.GetResponse()
            try {
                if ($resp.ContentLength -gt $max) { throw 'GS_TOO_BIG' }
                $in = $resp.GetResponseStream(); $out = [IO.File]::Create($tmp)
                try {
                    $buf = New-Object byte[] 65536; $total = 0
                    while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
                        $total += $n
                        if ($total -gt $max) { throw 'GS_TOO_BIG' }
                        $out.Write($buf, 0, $n)
                    }
                } finally { $out.Dispose(); $in.Dispose() }
            } finally { $resp.Close() }
            $ok = ((Get-Item -LiteralPath $tmp).Length -gt 1024) -and (Test-FileKind $tmp $kind)
            if ($ok -and $sha256) { $ok = ((Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash -ieq $sha256) }
            if ($ok) { Move-Item -LiteralPath $tmp -Destination $dest -Force; return $dest }
            Write-Log "Descarga descartada (no es un $kind válido o no coincide la huella): $u"
        } catch {
            if ("$_" -match 'GS_TOO_BIG') { Write-Log "Descarga descartada (supera $([int]($max / 1MB)) MB): $u" }
            elseif (Test-NetError $_) { $script:NetFailed = $true }
        }
        Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue
    }
    return $null
}

# Steam guarda las imágenes de la biblioteca en appcache\librarycache (formato viejo y nuevo)
function Find-LocalArt($steam, [int]$id, [string]$file) {
    if (-not $steam) { return $null }
    $base = Join-Path $steam 'appcache\librarycache'
    $flat = Join-Path $base ("{0}_{1}" -f $id, $file)
    if (Test-Path -LiteralPath $flat) { return $flat }
    $dir = Join-Path $base "$id"
    if (Test-Path -LiteralPath $dir) {
        $f = Get-ChildItem -LiteralPath $dir -Recurse -File -Filter $file -ErrorAction SilentlyContinue |
             Sort-Object Length -Descending | Select-Object -First 1
        if ($f) { return $f.FullName }
    }
    return $null
}

# La API pública de Steam devuelve las rutas exactas (los juegos nuevos usan rutas con hash)
$script:AssetCache = @{}
function Get-StoreAssets([int]$id) {
    if ($script:AssetCache.ContainsKey($id)) { return $script:AssetCache[$id] }
    $res = @{}
    try {
        $json = '{"ids":[{"appid":' + $id + '}],"context":{"language":"english","country_code":"US"},"data_request":{"include_assets":true}}'
        $url = 'https://api.steampowered.com/IStoreBrowseService/GetItems/v1/?input_json=' + [uri]::EscapeDataString($json)
        $r = Invoke-RestMethod -Uri $url -TimeoutSec 10 -UseBasicParsing -ErrorAction Stop
        $a = @($r.response.store_items)[0].assets
        if ($a -and $a.asset_url_format) {
            $fmt = 'https://shared.akamai.steamstatic.com/store_item_assets/' + $a.asset_url_format
            foreach ($k in 'library_capsule_2x', 'library_capsule', 'library_logo', 'header', 'library_header') {
                $v = $a.$k
                if ($v) { $res[$k] = $fmt.Replace('${FILENAME}', $v) }
            }
        }
    } catch { if (Test-NetError $_) { $script:NetFailed = $true }; Write-Log "No pude consultar los assets de $id : $_"; return $res }
    $script:AssetCache[$id] = $res
    return $res
}

function Get-Art($steam, [int]$id, [string]$kind, [string[]]$localNames, [string[]]$remoteNames, [string]$ext, [string[]]$assetKeys) {
    $dest = Join-Path $CacheDir ("{0}_{1}.{2}" -f $id, $kind, $ext)
    if (Test-Path -LiteralPath $dest) { return $dest }
    foreach ($n in $localNames) {
        $loc = Find-LocalArt $steam $id $n
        if ($loc) { Copy-Item -LiteralPath $loc -Destination $dest -Force; return $dest }
    }
    $miss = "$dest.none"
    if ((Test-Path -LiteralPath $miss) -and ((Get-Date) - (Get-Item -LiteralPath $miss).LastWriteTime).TotalDays -lt 7) { return $null }
    $script:NetFailed = $false
    $urls = @()
    $assets = Get-StoreAssets $id
    foreach ($k in $assetKeys) { if ($assets[$k]) { $urls += $assets[$k] } }
    foreach ($n in $remoteNames) {
        $urls += "https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/$id/$n"
        $urls += "https://cdn.cloudflare.steamstatic.com/steam/apps/$id/$n"
    }
    $got = Get-RemoteFile $urls $dest
    if (-not $got) { Set-MissMarker $miss }
    return $got
}

function Get-GameArt($steam, [int]$id) {
    $res = @{ cover = $null; logo = $null; horizontal = $false }
    $res.cover = Get-Art $steam $id 'cover' @('library_600x900_2x.jpg', 'library_600x900.jpg') @('library_600x900_2x.jpg', 'library_600x900.jpg') 'jpg' @('library_capsule_2x', 'library_capsule')
    if (-not $res.cover) {
        $res.cover = Get-Art $steam $id 'header' @('header.jpg', 'library_header.jpg') @('header.jpg') 'jpg' @('header', 'library_header')
        if ($res.cover) { $res.horizontal = $true }
    }
    $res.logo = Get-Art $steam $id 'logo' @('logo.png') @('logo_2x.png', 'logo.png') 'png' @('library_logo')
    return $res
}

# ---------------------------------------------------------------- portadas de internet (juegos que no están en Steam)
$UserAgent = 'GameShelf/1.4 (Windows desktop game shelf; personal, low-volume use) PowerShell/5.1'

# Wikimedia limita las consultas seguidas: pausa corta entre cada una y un reintento si se queja
$script:LastWiki = [datetime]::MinValue
function Invoke-Wiki([string]$url) {
    for ($try = 0; $try -lt 2; $try++) {
        $wait = 400 - ((Get-Date) - $script:LastWiki).TotalMilliseconds
        if ($wait -gt 0) { Start-Sleep -Milliseconds ([int]$wait) }
        $script:LastWiki = Get-Date
        try { return Invoke-RestMethod -Uri $url -UserAgent $UserAgent -TimeoutSec 10 -UseBasicParsing -ErrorAction Stop }
        catch {
            if ($try -eq 0 -and "$_" -match '(?i)too many requests|429') { Start-Sleep -Seconds 3; continue }
            throw
        }
    }
}

function Get-TitleKey([string]$t) { return ConvertTo-Key (Remove-Years ($t -replace '\s*\([^)]*\)\s*$', '')) }

function Get-WebArt([string]$name, $cfg) {
    $res = @{ cover = $null; logo = $null; horizontal = $false }
    $key = ConvertTo-Key $name
    if ($key.Length -lt 3) { return $res }
    $cover = Join-Path $CacheDir "web_${key}_cover.jpg"
    $logo  = Join-Path $CacheDir "web_${key}_logo.png"
    if (Test-Path -LiteralPath $cover) {
        $res.cover = $cover
        if (Test-Path -LiteralPath $logo) { $res.logo = $logo }
        return $res
    }
    $miss = "$cover.none"
    if ((Test-Path -LiteralPath $miss) -and ((Get-Date) - (Get-Item -LiteralPath $miss).LastWriteTime).TotalDays -lt 7) { return $res }
    $script:NetFailed = $false

    # 1) SteamGridDB (opcional: clave gratis en steamgriddb.com > Preferencias > API)
    if ($cfg.steamGridDbKey) {
        try {
            $h = @{ Authorization = "Bearer $($cfg.steamGridDbKey)" }
            $base = 'https://www.steamgriddb.com/api/v2'
            $s = Invoke-RestMethod -Uri "$base/search/autocomplete/$([uri]::EscapeDataString($name))" -Headers $h -UserAgent $UserAgent -TimeoutSec 10 -UseBasicParsing -ErrorAction Stop
            $gid = @($s.data)[0].id
            if ($gid) {
                $g = Invoke-RestMethod -Uri "$base/grids/game/${gid}?dimensions=600x900" -Headers $h -UserAgent $UserAgent -TimeoutSec 10 -UseBasicParsing -ErrorAction Stop
                $u = @($g.data)[0].url
                if ($u) { $res.cover = Get-RemoteFile @($u) $cover }
                try {
                    $l = Invoke-RestMethod -Uri "$base/logos/game/$gid" -Headers $h -UserAgent $UserAgent -TimeoutSec 10 -UseBasicParsing -ErrorAction Stop
                    $lu = @($l.data)[0].url
                    if ($lu) { $res.logo = Get-RemoteFile @($lu) $logo }
                } catch {}
                Write-Log "SteamGridDB '$name' -> juego $gid, portada: $([bool]$res.cover)"
            }
        } catch { if (Test-NetError $_) { $script:NetFailed = $true }; Write-Log "SteamGridDB falló para '$name': $_" }
    }

    # 2) Wikipedia: la imagen principal del artículo del juego es la carátula
    if (-not $res.cover) {
        try {
            $nk = Get-TitleKey $name
            foreach ($lang in 'en', 'es') {
                $q = [uri]::EscapeDataString("$name video game")
                $url = "https://$lang.wikipedia.org/w/api.php?action=query&format=json&generator=search&gsrsearch=$q&gsrlimit=6&prop=pageimages%7Cdescription&piprop=original&pilicense=any"
                $r = Invoke-Wiki $url
                if (-not $r.query) { continue }
                $pages = @($r.query.pages.PSObject.Properties | ForEach-Object { $_.Value } | Sort-Object index)
                $pick = $pages | Where-Object {
                    $src = "$($_.original.source)"; $tk = Get-TitleKey $_.title
                    $src -and $src -notmatch '\.svg$' -and $tk.Length -ge 3 -and ($tk -eq $nk -or $tk.StartsWith($nk) -or $nk.StartsWith($tk)) -and
                    "$($_.description)" -match '(?i)video ?game|videojuego'          # solo artículos de videojuegos
                } | Sort-Object @{ e = { if ((Get-TitleKey $_.title) -eq $nk) { 0 } else { 1 } } }, index | Select-Object -First 1
                if ($pick) {
                    $res.cover = Get-RemoteFile @("$($pick.original.source)") $cover
                    if ($res.cover) {
                        $res.horizontal = ([int]$pick.original.width -gt [int]$pick.original.height)
                        Write-Log "Wikipedia ($lang) '$name' -> '$($pick.title)'"
                        break
                    }
                }
            }
            if (-not $res.cover) { Write-Log "Wikipedia: sin carátula para '$name'" }
        } catch { Write-Log "Wikipedia falló para '$name': $_"; return $res }   # sin red: se reintenta después
    }
    if (-not $res.cover) { Set-MissMarker $miss }
    return $res
}

# ---------------------------------------------------------------- Wikimedia Commons (logos)
function Get-CommonsThumb([string]$fileTitle, [int]$width) {
    $u = 'https://commons.wikimedia.org/w/api.php?action=query&format=json&prop=imageinfo&iiprop=url&iiurlwidth=' + $width +
         '&titles=' + [uri]::EscapeDataString("File:$fileTitle")
    $r = Invoke-Wiki $u
    $p = @($r.query.pages.PSObject.Properties | ForEach-Object { $_.Value })[0]
    $ii = @($p.imageinfo)[0]
    if ($ii.thumburl) { return "$($ii.thumburl)" }
    return "$($ii.url)"
}

# Siglas de un nombre: "Call of Duty: Modern Warfare 4" -> "codmw4"
function Get-Acronym([string]$name) {
    $words = @(($name -replace '[^\p{L}\p{N}]+', ' ').Trim() -split '\s+' | Where-Object { $_ })
    return (($words | ForEach-Object { if ($_ -match '^\d+$') { $_ } else { $_.Substring(0, 1) } }) -join '').ToLowerInvariant()
}

# Logo de un juego (con su tipografía) cuando Steam no lo tiene:
# 1) logo elegido por vos (config "logos"), 2) Wikipedia en inglés, 3) Wikimedia Commons
function Get-GameLogoWeb([string]$name, $cfg) {
    $key = ConvertTo-Key $name
    if ($key.Length -lt 3) { return $null }

    # 1) logos propios: "logos": { "Nombre del juego": "https://... o C:\ruta\logo.png" }
    foreach ($k in $cfg.logos.Keys) {
        if ((ConvertTo-Key $k) -ne $key) { continue }
        $v = "$($cfg.logos[$k])".Trim()
        if ($v -match '^https?://') {
            $dest = Join-Path $CacheDir "logo_propio_$key.img"
            if (Test-Path -LiteralPath $dest) { return $dest }
            $got = Get-RemoteFile @($v) $dest
            if ($got) { return $got }
        } elseif ($v -and (Test-Path -LiteralPath $v)) { return $v }
    }

    $dest = Join-Path $CacheDir "wlogo_$key.img"
    if (Test-Path -LiteralPath $dest) { return $dest }
    $miss = "$dest.none"
    if ((Test-Path -LiteralPath $miss) -and ((Get-Date) - (Get-Item -LiteralPath $miss).LastWriteTime).TotalDays -lt 7) { return $null }
    $nk = Get-TitleKey $name
    $acr = Get-Acronym (Remove-Years $name)
    $script:NetFailed = $false
    try {
        foreach ($api in 'https://en.wikipedia.org/w/api.php', 'https://commons.wikimedia.org/w/api.php') {
            $u = "$api" + '?action=query&format=json&list=search&srnamespace=6&srlimit=12&srsearch=' + [uri]::EscapeDataString("$name logo")
            $r = Invoke-Wiki $u
            foreach ($hit in @($r.query.search)) {
                $t = "$($hit.title)" -replace '^[^:]+:', ''
                if ($t -notmatch '(?i)logo|wordmark' -or $t -notmatch '(?i)\.(svg|png|webp)$') { continue }
                $base = ($t -replace '(?i)\.(svg|png|webp)$', '') -replace '(?i)\b(logo|primary|official|black|white|alt|wordmark|transparent|title|horizontal|vertical|colou?r|english|new|final|game)\b', ''
                $tk = ConvertTo-Key (Remove-Years $base)
                $ok = $tk -and ($tk -eq $nk -or ($acr.Length -ge 3 -and $tk -eq $acr) -or ($tk.StartsWith($nk) -and ($tk.Length - $nk.Length) -le 4))
                if (-not $ok) { continue }
                $iu = "$api" + '?action=query&format=json&prop=imageinfo&iiprop=url&iiurlwidth=700&titles=' + [uri]::EscapeDataString("File:$t")
                $ir = Invoke-Wiki $iu
                $ii = @(@($ir.query.pages.PSObject.Properties | ForEach-Object { $_.Value })[0].imageinfo)[0]
                $src = if ($ii.thumburl) { "$($ii.thumburl)" } else { "$($ii.url)" }
                if ($src -and (Get-RemoteFile @($src) $dest)) { Write-Log "Logo de '$name' desde $api : $t"; return $dest }
            }
        }
    } catch { Write-Log "Búsqueda de logo falló para '$name': $_"; return $null }
    Set-MissMarker $miss
    return $null
}

# ---------------------------------------------------------------- fuentes libres (Google Fonts, licencia OFL)
$FontDir = Join-Path $AppDir 'fuentes'
# Versión fija de google/fonts y huella SHA-256 de cada archivo: si no coincide, no se usa
$FontCommit = '4662aa00aa3cbe69de11428b65ead922c2ab9683'
$FontFiles = [ordered]@{
    'Rajdhani'     = @{ path = 'rajdhani/Rajdhani-Bold.ttf';              sha = '691470dd3286a14e9677940d0bf75796179841ba5215cbda1a2c8910a3226afd' }
    'Russo One'    = @{ path = 'russoone/RussoOne-Regular.ttf';           sha = 'bc0abcc660bd8b7ad3000ecb2898a27c58a29a50f7ec81652fa12e75148d09df' }
    'Michroma'     = @{ path = 'michroma/Michroma-Regular.ttf';           sha = 'b62301163788bc5b7f8fcac0b74b184e34e1827e577b499ecb724da065098f87' }
    'Chakra Petch' = @{ path = 'chakrapetch/ChakraPetch-BoldItalic.ttf';  sha = 'bf012ce1894ffcf7d32d3e6548b90df7c40f30161b5cc295eb54ff61c21fab19' }
    'Audiowide'    = @{ path = 'audiowide/Audiowide-Regular.ttf';         sha = 'c7c0f2b0f6fad8c623e31772ce79f94a4edb9321ffce9fce978ea892d20ae730' }
}
function Get-FontFile([string]$family) {
    if (-not $FontFiles.Contains($family)) { return $null }
    return Join-Path $FontDir (Split-Path -Leaf $FontFiles[$family].path)
}
function Initialize-Fonts {
    New-Item -ItemType Directory -Force -Path $FontDir | Out-Null
    foreach ($k in $FontFiles.Keys) {
        $dest = Get-FontFile $k
        $f = $FontFiles[$k]
        # si ya existe pero no coincide la huella (versión vieja o modificada), se reemplaza
        if ((Test-Path -LiteralPath $dest) -and ((Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash -ieq $f.sha)) { continue }
        Remove-Item -LiteralPath $dest -ErrorAction SilentlyContinue
        [void](Get-RemoteFile @("https://raw.githubusercontent.com/google/fonts/$FontCommit/ofl/$($f.path)") $dest 'font' $f.sha)
    }
}
# Aplica la fuente a un TextBlock (si no se pudo descargar, usa una de Windows)
function Set-Font($tb, [string]$family) {
    $file = Get-FontFile $family
    if ($file -and (Test-Path -LiteralPath $file)) {
        $tb.FontFamily = New-Object System.Windows.Media.FontFamily((New-Object Uri(('file:///' + $FontDir.Replace('\', '/') + '/'))), "./#$family")
        if ($family -eq 'Rajdhani' -or $family -eq 'Chakra Petch') { $tb.FontWeight = 'Bold' }
        if ($family -eq 'Chakra Petch') { $tb.FontStyle = 'Italic' }
    } else {
        $tb.FontFamily = 'Segoe UI Semibold'
    }
}

# ---------------------------------------------------------------- marcas de hardware
# file = archivo en Wikimedia Commons, font = fuente para el texto, k = escala del logo
$Brands = [ordered]@{
    intelarc  = @{ file = 'Intel Arc logo (white).svg';              font = 'Rajdhani';     k = 1.7; name = 'Intel Arc' }
    intel     = @{ file = 'Intel logo 2023.svg';                     font = 'Rajdhani';     k = 1.0; name = 'Intel' }
    ryzen     = @{ file = 'AMD ryzen stylized.svg';                  font = 'Chakra Petch'; k = 1.0; name = 'Ryzen' }
    amd       = @{ file = 'AMD Logo.svg';                            font = 'Chakra Petch'; k = 0.9; name = 'AMD' }
    nvidia    = @{ file = 'NVIDIA logo white.svg';                   font = 'Rajdhani';     k = 1.0; name = 'NVIDIA' }
    asus      = @{ file = 'Asus blue logo.svg';                      font = 'Russo One';    k = 0.9; name = 'ASUS' }
    rog       = @{ file = 'ASUS ROG 2007 logo.svg';                  font = 'Russo One';    k = 1.6; name = 'ROG' }
    asrock    = @{ file = 'ASRock logo.svg';                         font = 'Rajdhani';     k = 0.9; name = 'ASRock' }
    msi       = @{ file = 'Micro-Star International logo2020.svg';   font = 'Rajdhani';     k = 1.0; name = 'MSI' }
    gigabyte  = @{ file = 'Gigabyte Technology Logo.svg';            font = 'Rajdhani';     k = 0.9; name = 'GIGABYTE' }
    zotac     = @{ file = 'Logo of Zotac International.svg';         font = 'Rajdhani';     k = 0.9; name = 'ZOTAC' }
    sapphire  = @{ file = 'Sapphire wordmark.svg';                   font = 'Rajdhani';     k = 0.8; name = 'SAPPHIRE' }
    adata     = @{ file = 'Adata wordmark.svg';                      font = 'Michroma';     k = 0.75; name = 'ADATA' }
    kingston  = @{ file = 'Kingston Technology Corporation logo.png'; font = 'Rajdhani';    k = 1.0; name = 'Kingston' }
    crucial   = @{ file = 'Crucial Logo.png';                        font = 'Rajdhani';     k = 1.2; name = 'Crucial' }
    corsair   = @{ file = 'Corsair 2020 logo.svg';                   font = 'Rajdhani';     k = 1.0; name = 'CORSAIR' }
    hyperx    = @{ file = 'HyperX logo-for-DIGITAL-use.png';         font = 'Rajdhani';     k = 1.0; name = 'HyperX' }
    samsung   = @{ file = 'Samsung Orig Wordmark BLACK RGB.png';     font = 'Rajdhani';     k = 0.8; name = 'SAMSUNG' }
    wd        = @{ file = 'Western Digital logo.svg';                font = 'Rajdhani';     k = 1.1; name = 'WD' }
    seagate   = @{ file = 'Seagate logo.svg';                        font = 'Rajdhani';     k = 1.0; name = 'Seagate' }
    patriot   = @{ file = 'Patriot Memory logo.svg';                 font = 'Rajdhani';     k = 1.0; name = 'Patriot' }
    teamgroup = @{ file = 'Team Group LOGO.png';                     font = 'Rajdhani';     k = 0.9; name = 'TEAMGROUP' }
    lexar     = @{ file = 'Lexar.svg';                               font = 'Rajdhani';     k = 1.0; name = 'Lexar' }
    gskill    = @{ file = '';                                        font = 'Audiowide';    k = 1.0; name = 'G.SKILL' }
}
$LogoDir = Join-Path $AppDir 'logos'

function Get-BrandLogo([string]$key, [switch]$SoloCache) {
    $b = $Brands[$key]
    if (-not $b) { return $null }
    New-Item -ItemType Directory -Force -Path $LogoDir | Out-Null
    $dest = Join-Path $LogoDir "$key.png"          # podés reemplazar este archivo por tu propio logo
    if (Test-Path -LiteralPath $dest) { return $dest }
    if ($SoloCache -or -not $b.file) { return $null }
    $miss = "$dest.none"
    if ((Test-Path -LiteralPath $miss) -and ((Get-Date) - (Get-Item -LiteralPath $miss).LastWriteTime).TotalDays -lt 7) { return $null }
    $script:NetFailed = $false
    try {
        $got = Get-RemoteFile @((Get-CommonsThumb $b.file 500)) $dest
    } catch { Write-Log "No pude bajar el logo de $key : $_"; return $null }
    if (-not $got) { Set-MissMarker $miss }
    return $got
}

function Find-Brand([string]$text) {
    $t = " $text "
    $rules = [ordered]@{
        rog = '(?i)\bROG\b|republic of gamers'; asus = '(?i)asus'; asrock = '(?i)asrock'; msi = '(?i)\bmsi\b|micro-star'
        gigabyte = '(?i)gigabyte|\baorus\b'; zotac = '(?i)zotac'; sapphire = '(?i)sapphire'
        hyperx = '(?i)hyperx|\bK?HX\d'
        adata = '(?i)adata|\bxpg\b|\bA[XD][45][A-Z0-9]'; kingston = '(?i)kingston|\bKF\d|\bKVR|\bSA400|\bSNV|\bSKC'; crucial = '(?i)crucial|\bCT\d|\bBL\d'; corsair = '(?i)corsair|\bCM[KTWHSDNG]\d'
        gskill = '(?i)g\.?\s?skill|\bF[345]-\d'; samsung = '(?i)samsung|\bM37[18]|\bM47[13]|\bMZ-'
        wd = '(?i)western digital|\bWDC?\b|\bWDS\d'; seagate = '(?i)seagate|\bST\d{3,}'; patriot = '(?i)patriot|\bPVS?\d'
        teamgroup = '(?i)team\s?group|\bT-FORCE|\bTEAM\b|\bTF\d|\bTED\d'; lexar = '(?i)lexar'
    }
    foreach ($k in $rules.Keys) { if ($t -match $rules[$k]) { return $k } }
    return $null
}

function Format-Size([double]$bytes) {
    # los fabricantes usan GB/TB decimales (1 TB = 10^12 bytes)
    if ($bytes -ge 0.95e12) { return ('{0:0.#} TB' -f [Math]::Round($bytes / 1e12, 1)) -replace ',', '.' }
    $gb = $bytes / 1e9
    $best = 120, 128, 240, 250, 256, 480, 500, 512, 960 | Sort-Object { [Math]::Abs($gb - $_) } | Select-Object -First 1
    if ([Math]::Abs($gb - $best) / $best -lt 0.08) { return "$best GB" }
    return ('{0:0} GB' -f $gb)
}

# Devuelve filas "TIPO" -> "[logo] texto [logo] texto"
function Get-HardwareRows {
    $rows = [ordered]@{}
    $clean = { param($s) (("$s" -replace '\((R|TM|C)\)', '' -replace '[®™©]', '') -replace '\s{2,}', ' ').Trim() }

    try {   # placa de video
        $gpus = @(Get-CimInstance Win32_VideoController -ErrorAction Stop | Where-Object {
            $_.PNPDeviceID -match '^PCI\\' -and $_.Name -notmatch '(?i)basic|virtual|parsec|remote|idd|mirror|displaylink' })
        $gpu = $gpus | Where-Object { $_.Name -notmatch '(?i)UHD|Iris|HD Graphics|Radeon\(TM\) Graphics|Vega \d+ Graphics|^AMD Radeon Graphics$' } | Select-Object -First 1
        if (-not $gpu) { $gpu = $gpus | Select-Object -First 1 }
        if ($gpu) {
            $n = & $clean $gpu.Name
            if ($n -match '(?i)\bArc\b\s*(.*)$')          { $s = '[intelarc] ' + ($Matches[1] -replace '(?i)\s*graphics$', '') }
            elseif ($n -match '(?i)NVIDIA\s+(.*)$')       { $s = '[nvidia] ' + $Matches[1] }
            elseif ($n -match '(?i)(AMD\s+)?(Radeon.*)$') { $s = '[amd] ' + $Matches[2] }
            else { $s = $n }
            $partners = @{ '1043' = 'asus'; '1462' = 'msi'; '1458' = 'gigabyte'; '1849' = 'asrock'; '19DA' = 'zotac'; '174B' = 'sapphire'; '1DA2' = 'sapphire' }
            if ($gpu.PNPDeviceID -match 'SUBSYS_[0-9A-F]{4}([0-9A-F]{4})') {
                $p = $partners[$Matches[1].ToUpper()]
                if ($p) { $s += " [$p]" }
            }
            $rows['GPU'] = $s.Trim()
        }
    } catch { Write-Log "No pude leer la GPU: $_" }

    try {   # procesador
        $cpu = Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1
        $n = & $clean $cpu.Name
        $n = ($n -replace '(?i)\s+\d+-Core Processor.*$', '' -replace '(?i)\s+with Radeon.*$', '' -replace '(?i)\s+Processor.*$', '' -replace '(?i)\s+CPU\s*@.*$', '').Trim()
        if ($n -match '(?i)^AMD\s+Ryzen\s+(.*)$')   { $rows['CPU'] = '[ryzen] ' + $Matches[1] }
        elseif ($n -match '(?i)^AMD\s+(.*)$')       { $rows['CPU'] = '[amd] ' + $Matches[1] }
        elseif ($n -match '(?i)^Intel\s+(.*)$')     { $rows['CPU'] = '[intel] ' + $Matches[1] }
        else { $rows['CPU'] = $n }
    } catch { Write-Log "No pude leer el CPU: $_" }

    try {   # placa madre
        $bb = Get-CimInstance Win32_BaseBoard -ErrorAction Stop | Select-Object -First 1
        $prod = & $clean $bb.Product
        if ($prod -and $prod -notmatch '(?i)to be filled|default string|^none$') {
            $b = Find-Brand "$($bb.Manufacturer) $prod"
            if ($b -eq 'asus' -and $prod -match '(?i)\bROG\b') { $b = 'rog' }
            $txt = ($prod -replace '(?i)^(ASUS|ASRock|MSI|GIGABYTE)\s+', '').Trim()
            $rows['PLACA'] = if ($b) { "[$b] $txt" } else { "$($bb.Manufacturer) $txt".Trim() }
        }
    } catch { Write-Log "No pude leer la placa madre: $_" }

    try {   # memoria RAM
        $mods = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction Stop)
        if ($mods.Count) {
            $total = ($mods | Measure-Object Capacity -Sum).Sum
            $speed = ($mods | ForEach-Object { if ($_.ConfiguredClockSpeed) { $_.ConfiguredClockSpeed } else { $_.Speed } } | Measure-Object -Maximum).Maximum
            $type = switch ([int]$mods[0].SMBIOSMemoryType) { 34 { 'DDR5' } 26 { 'DDR4' } 24 { 'DDR3' } default { if ($speed -ge 4400) { 'DDR5' } elseif ($speed -ge 2133) { 'DDR4' } else { '' } } }
            $manu = "$($mods[0].Manufacturer)".Trim(); $part = "$($mods[0].PartNumber)".Trim()
            $jedec = @{ '04CD' = 'gskill'; '029E' = 'corsair'; '0198' = 'kingston'; '859B' = 'crucial'; '04CB' = 'adata'; '04EF' = 'teamgroup'; '0215' = 'corsair'; 'CE00' = 'samsung'; '00CE' = 'samsung' }
            $b = Find-Brand "$manu $part"
            if (-not $b) { foreach ($j in $jedec.Keys) { if ($manu -match $j) { $b = $jedec[$j]; break } } }
            $cfgTxt = if ($mods.Count -gt 1) { "$($mods.Count)x$([int]($mods[0].Capacity / 1GB))" } else { '' }
            $txt = ('{0} GB {1} {2}' -f [int]($total / 1GB), $type, $speed).Trim() -replace '\s{2,}', ' '
            if ($cfgTxt) { $txt += " ($cfgTxt)" }
            $rows['RAM'] = if ($b) { "[$b] $txt" } elseif ($manu -and $manu -notmatch '^[0-9A-F]{4}') { "$manu $txt" } else { $txt }
        }
    } catch { Write-Log "No pude leer la RAM: $_" }

    try {   # discos (sin USB)
        $disks = @()
        try {
            $disks = @(Get-PhysicalDisk -ErrorAction Stop | Where-Object { "$($_.BusType)" -ne 'USB' } | Sort-Object DeviceId |
                       ForEach-Object { [pscustomobject]@{ Name = $_.FriendlyName; Size = $_.Size; Ssd = ("$($_.MediaType)" -ne 'HDD') } })
        } catch {
            $disks = @(Get-CimInstance Win32_DiskDrive | Where-Object { $_.InterfaceType -ne 'USB' } |
                       ForEach-Object { [pscustomobject]@{ Name = $_.Model; Size = $_.Size; Ssd = ($_.Model -notmatch '(?i)\bST\d|WD\d{2}EZ') } })
        }
        $i = 0
        foreach ($d in ($disks | Select-Object -First 3)) {
            $i++
            $n = & $clean $d.Name
            $b = Find-Brand $n
            $txt = ($n -replace '(?i)^(ADATA|Kingston|Samsung|Crucial|WDC?|Western Digital|Seagate|Lexar|Patriot|TEAMGROUP|Team|Corsair)\s+', '').Trim()
            $label = if ($d.Ssd) { 'SSD' } else { 'HDD' }
            if ($i -gt 1) { $label += " $i" }
            $rows[$label] = ("{0} {1} · {2}" -f $(if ($b) { "[$b]" } else { '' }), $txt, (Format-Size $d.Size)).Trim()
        }
    } catch { Write-Log "No pude leer los discos: $_" }

    return $rows
}

# ---------------------------------------------------------------- vistas previas (microtrailers de Steam)
function Find-PreviewFile([int]$id) {
    foreach ($ext in 'mp4', 'webm') {
        $f = Join-Path $CacheDir "${id}_preview.$ext"
        if (Test-Path -LiteralPath $f) { return $f }
    }
    return $null
}

function Get-PreviewCandidates([int]$id) {
    $list = New-Object System.Collections.Generic.List[string]
    $movieIds = New-Object System.Collections.Generic.List[string]
    $bases = 'https://video.akamai.steamstatic.com/store_trailers/', 'https://shared.akamai.steamstatic.com/store_item_assets/', 'https://cdn.akamai.steamstatic.com/'
    # 1) API de la tienda (la misma que usa steam para los videos al pasar el mouse)
    try {
        $json = '{"ids":[{"appid":' + $id + '}],"context":{"language":"english","country_code":"US"},"data_request":{"include_trailers":true}}'
        $r = Invoke-RestMethod -Uri ('https://api.steampowered.com/IStoreBrowseService/GetItems/v1/?input_json=' + [uri]::EscapeDataString($json)) -TimeoutSec 15 -UseBasicParsing -ErrorAction Stop
        $tr = @($r.response.store_items)[0].trailers
        $dump = ($tr | ConvertTo-Json -Depth 6 -Compress)
        Write-Log ("Trailers de ${id}: " + $dump.Substring(0, [Math]::Min(1200, $dump.Length)))
        foreach ($t in (@($tr.highlights) + @($tr.other_trailers) | Where-Object { $_ })) {
            if ($t.trailerid) { $movieIds.Add("$($t.trailerid)") }
            $fmt = "$($t.trailer_url_format)"
            foreach ($f in (@($t.microtrailer) + @($t.trailer_480p) | Where-Object { $_.filename })) {
                if ($fmt -match '^https?://') { $list.Add($fmt.Replace('${FILENAME}', $f.filename)) }
                elseif ($fmt) { foreach ($b in $bases) { $list.Add($b + $fmt.Replace('${FILENAME}', $f.filename)) } }
            }
        }
    } catch { if (Test-NetError $_) { $script:NetFailed = $true }; Write-Log "Trailers (API) de $id fallaron: $_" }
    # 2) API clásica de la tienda
    try {
        $r = Invoke-RestMethod -Uri "https://store.steampowered.com/api/appdetails?appids=$id&filters=movies" -TimeoutSec 15 -UseBasicParsing -ErrorAction Stop
        foreach ($m in @($r."$id".data.movies)) {
            if ($m.id) { $movieIds.Add("$($m.id)") }
            foreach ($u in @($m.mp4.'480', $m.webm.'480')) { if ($u) { $list.Add("$u") } }
        }
    } catch { if (Test-NetError $_) { $script:NetFailed = $true }; Write-Log "Trailers (appdetails) de $id fallaron: $_" }
    # 3) rutas conocidas de los microtrailers a partir del id del video
    foreach ($mid in ($movieIds | Select-Object -Unique | Select-Object -First 3)) {
        foreach ($b in $bases) {
            foreach ($f in 'microtrailer.mp4', 'microtrailer.webm') { $list.Add("${b}steam/apps/$mid/$f"); $list.Add("$b$mid/$f") }
        }
    }
    # primero microtrailers MP4 (cortos y compatibles), después WebM, después trailers enteros
    return @($list | Select-Object -Unique | Sort-Object @{ e = { $s = 0; if ($_ -notmatch 'micro') { $s += 2 }; if ($_ -notmatch '\.mp4') { $s += 1 }; $s } })
}

function Get-PreviewVideo([int]$id, [switch]$Descargar) {
    $have = Find-PreviewFile $id
    if ($have -or -not $Descargar) { return $have }
    $miss = Join-Path $CacheDir "${id}_preview.none"
    if ((Test-Path -LiteralPath $miss) -and ((Get-Date) - (Get-Item -LiteralPath $miss).LastWriteTime).TotalDays -lt 7) { return $null }
    $script:NetFailed = $false
    foreach ($u in (Get-PreviewCandidates $id)) {
        $ext = if ($u -match '\.webm') { 'webm' } else { 'mp4' }
        $dest = Join-Path $CacheDir "${id}_preview.$ext"
        if (Get-RemoteFile @($u) $dest 'video') { Write-Log "Vista previa de $id descargada: $u"; return $dest }
    }
    Write-Log "Sin vista previa para $id"
    Set-MissMarker $miss
    return $null
}


function Get-IconPng($game) {
    $png = Join-Path $CacheDir ("icon_" + (ConvertTo-Key $game.Name) + ".png")
    if (Test-Path -LiteralPath $png) { return $png }
    try {
        $src = if ($game.Target -and (Test-Path -LiteralPath $game.Target)) { $game.Target } else { $game.Path }
        $ico = [System.Drawing.Icon]::ExtractAssociatedIcon($src)
        $bmp = $ico.ToBitmap()
        $bmp.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
        $bmp.Dispose(); $ico.Dispose()
        return $png
    } catch { return $null }
}

# ---------------------------------------------------------------- escaneo del escritorio
function Get-ShortcutFolders($cfg) {
    $list = @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('CommonDesktopDirectory')) + @($cfg.carpetasExtra)
    return @($list | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique)
}

function Get-DesktopSignature($cfg) {
    $parts = foreach ($f in (Get-ShortcutFolders $cfg)) {
        Get-ChildItem -LiteralPath $f -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Extension -in '.lnk', '.url' } |
            ForEach-Object { $_.Name + '@' + $_.LastWriteTimeUtc.Ticks }
    }
    $rel = [ordered]@{}
    foreach ($k in 'forzar', 'logos', 'excluir', 'carpetasExtra', 'soloJuegos', 'buscarEnWeb', 'steamGridDbKey', 'etiqueta', 'vistaPrevia', 'panelHardware', 'hardware') { $rel[$k] = $cfg[$k] }
    return ((@($parts) | Sort-Object) -join '|') + '#' + ($rel | ConvertTo-Json -Depth 5 -Compress)
}

function Get-DesktopGames($cfg, $steam, $installed) {
    Read-SearchCache
    $excl  = @($cfg.excluir | ForEach-Object { ConvertTo-Key $_ })
    $sh    = New-Object -ComObject WScript.Shell
    $games = New-Object System.Collections.ArrayList
    $seen  = @{}
    foreach ($folder in (Get-ShortcutFolders $cfg)) {
        $files = Get-ChildItem -LiteralPath $folder -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.lnk', '.url' }
        foreach ($file in $files) {
            $name = $file.BaseName
            $nkey = ConvertTo-Key $name
            if ($excl -contains $nkey -or $seen.ContainsKey($nkey)) { continue }
            $id = 0; $kind = 'otro'; $custom = $null; $target = $null; $forcedName = $null

            $fkey = if ($cfg.forzar.Contains($name)) { $name } elseif ($cfg.forzar.Contains((Get-CleanName $name))) { Get-CleanName $name } else { $null }
            if ($fkey) {
                $v = "$($cfg.forzar[$fkey])".Trim()
                if ($v -match '^\d+$') { $id = [int]$v; $kind = 'forzado' }
                elseif ($v -match '^[a-zA-Z]:\\|^\\\\' -and (Test-Path -LiteralPath $v)) { $custom = $v; $kind = 'forzado' }
                elseif ($v) { $forcedName = $v; $kind = 'forzado' }      # nombre escrito a mano
            }

            if ($file.Extension -eq '.url') {
                $txt = Get-Content -LiteralPath $file.FullName -Raw -ErrorAction SilentlyContinue
                $u = [regex]::Match("$txt", '(?im)^URL=(.+)$').Groups[1].Value.Trim()
                if ($u -match '^steam://(?:rungameid|run|launch)/(\d+)') {
                    if (-not $id) { $id = [int]$Matches[1] }
                    if ($kind -eq 'otro') { $kind = 'steam' }
                } elseif ($u -match '^(com\.epicgames\.launcher|uplay|ubisoft|goggalaxy|origin2?|eadm|link2ea|battlenet|amazon-games|heroic)://') {
                    if ($kind -eq 'otro') { $kind = 'launcher' }
                } elseif ($kind -eq 'otro') {
                    continue    # acceso a una página web común: no es un juego
                }
            } else {
                $argsLnk = ''
                try { $l = $sh.CreateShortcut($file.FullName); $target = $l.TargetPath; $argsLnk = $l.Arguments } catch {}
                if (-not $id -and $argsLnk -match '-applaunch\s+(\d+)') { $id = [int]$Matches[1]; $kind = 'steam' }
                elseif (-not $id -and $target -match '\\steamapps\\common\\([^\\]+)') {
                    $d = $Matches[1].ToLower()
                    if ($installed.ContainsKey($d)) { $id = $installed[$d]; $kind = 'steam' }
                }
            }

            $candidates = if ($forcedName) { @($forcedName) } else { Get-NameCandidates $name $target }
            $display = if ($candidates.Count) { $candidates[0] } else { Get-CleanName $name }
            # privacidad: solo se busca en internet lo que puede ser un juego (nunca documentos, Windows ni apps de AppData)
            $allowWeb = [bool]$forcedName -or $file.Extension -eq '.url' -or (Test-SearchAllowed $target)
            if (-not $id -and -not $custom -and $allowWeb) {
                foreach ($cand in $candidates) {
                    $hit = Find-SteamApp $cand
                    if ($hit) { $id = $hit.id; $display = $hit.name; if ($kind -eq 'otro') { $kind = 'busqueda' }; break }
                }
            }
            if ($kind -eq 'otro' -and (Test-LooksLikeGame $target)) { $kind = 'carpeta' }   # juego fuera de Steam: caja genérica
            if ($kind -eq 'otro' -and $cfg.buscarEnWeb -and $allowWeb) {
                # ¿Wikipedia lo conoce como videojuego? (ej. inFamous Second Son, que no está en Steam)
                foreach ($cand in ($candidates | Select-Object -First 2)) {
                    if ((Get-WebArt $cand $cfg).cover) { $display = $cand; $kind = 'web'; break }
                }
            }
            if ($kind -eq 'otro' -and $cfg.soloJuegos) { Write-Log "Ignorado (no parece un juego): $name -> $target"; continue }

            $dkey = ConvertTo-Key $display
            if ($excl -contains $dkey -or ($dkey -and $seen.ContainsKey($dkey))) { continue }
            $seen[$nkey] = 1; if ($dkey) { $seen[$dkey] = 1 }
            $webName = if ($forcedName) { $forcedName } else { $display }
            [void]$games.Add([pscustomobject]@{ Name = $display; Key = $name; WebName = $webName; Path = $file.FullName; Target = $target; AppId = $id; Custom = $custom; Kind = $kind; AllowWeb = $allowWeb })
        }
    }
    Save-SearchCache
    $sorted = @($games | Sort-Object Name)
    return , $sorted
}

# ---------------------------------------------------------------- interfaz (WPF)
function New-Brush([string]$hex) { return (New-Object System.Windows.Media.BrushConverter).ConvertFromString($hex) }
function New-Thickness([double]$l, [double]$t, [double]$r, [double]$b) { return New-Object System.Windows.Thickness($l, $t, $r, $b) }

function New-Bitmap([string]$path, [int]$decodeW) {
    if (-not $path -or -not (Test-Path -LiteralPath $path)) { return $null }
    try {
        $b = New-Object System.Windows.Media.Imaging.BitmapImage
        $b.BeginInit()
        $b.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $b.CreateOptions = [System.Windows.Media.Imaging.BitmapCreateOptions]::IgnoreImageCache
        $b.UriSource = New-Object Uri($path)
        if ($decodeW -gt 0) { $b.DecodePixelWidth = $decodeW }
        $b.EndInit(); $b.Freeze()
        return $b
    } catch { Write-Log "No pude abrir imagen $path : $_"; return $null }
}

function New-Gradient([string[]]$colors, [double[]]$offsets, [double]$x1, [double]$y1, [double]$x2, [double]$y2) {
    $g = New-Object System.Windows.Media.LinearGradientBrush
    $g.StartPoint = New-Object System.Windows.Point($x1, $y1)
    $g.EndPoint   = New-Object System.Windows.Point($x2, $y2)
    for ($i = 0; $i -lt $colors.Count; $i++) {
        $c = [System.Windows.Media.ColorConverter]::ConvertFromString($colors[$i])
        $g.GradientStops.Add((New-Object System.Windows.Media.GradientStop($c, $offsets[$i])))
    }
    return $g
}

function New-Shadow([double]$blur, [double]$depth, [double]$opacity) {
    $s = New-Object System.Windows.Media.Effects.DropShadowEffect
    $s.BlurRadius = $blur; $s.ShadowDepth = $depth; $s.Opacity = $opacity; $s.Direction = 290
    $s.Color = [System.Windows.Media.Colors]::Black
    return $s
}

# ---------------------------------------------------------------- botones: carpeta y desinstalar
function New-CaseButton([string]$glyph, [string]$tip, [string]$action, $game, [double]$sz, [string]$hoverColor) {
    $b = New-Object System.Windows.Controls.Border
    $b.Width = $sz; $b.Height = $sz
    $b.CornerRadius = New-Object System.Windows.CornerRadius($sz / 2)
    $b.Background = New-Brush '#B8101014'
    $b.BorderBrush = New-Brush '#70FFFFFF'; $b.BorderThickness = New-Thickness 1 1 1 1
    $b.Margin = New-Thickness 3 0 0 0
    $b.Cursor = [System.Windows.Input.Cursors]::Hand
    $b.ToolTip = $tip
    $b.Tag = @{ action = $action; game = $game; hover = $hoverColor }
    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = $glyph
    $t.FontFamily = 'Segoe Fluent Icons, Segoe MDL2 Assets'
    $t.FontSize = [Math]::Round($sz * 0.52)
    $t.Foreground = [System.Windows.Media.Brushes]::White
    $t.HorizontalAlignment = 'Center'; $t.VerticalAlignment = 'Center'
    $b.Child = $t
    $b.Add_MouseEnter({ param($s, $e) $s.Background = New-Brush $s.Tag.hover })
    $b.Add_MouseLeave({ param($s, $e) $s.Background = New-Brush '#B8101014' })
    $b.Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true })        # que no abra el juego
    $b.Add_MouseLeftButtonUp({
        param($s, $e)
        $e.Handled = $true
        try {
            if ($s.Tag.action -eq 'carpeta') { Open-GameFolder $s.Tag.game } else { Uninstall-Game $s.Tag.game }
        } catch { Write-Log "Error en el botón $($s.Tag.action): $_" }
    })
    return $b
}

# Ventanita de aviso/confirmación que siempre queda adelante
function Show-Confirm([string]$title, [string]$text, [string]$yes, [string]$no) {
    $d = New-Object System.Windows.Window
    $d.Title = $title; $d.SizeToContent = 'WidthAndHeight'; $d.ResizeMode = 'NoResize'
    $d.WindowStartupLocation = 'CenterScreen'; $d.Topmost = $true
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = New-Thickness 20 18 20 16; $sp.MaxWidth = 460
    $tb = New-Object System.Windows.Controls.TextBlock; $tb.Text = $text; $tb.TextWrapping = 'Wrap'; $tb.FontSize = 13
    $bp = New-Object System.Windows.Controls.StackPanel
    $bp.Orientation = 'Horizontal'; $bp.HorizontalAlignment = 'Right'; $bp.Margin = New-Thickness 0 16 0 0
    $ok = New-Object System.Windows.Controls.Button; $ok.Content = $yes; $ok.Padding = New-Thickness 14 4 14 4
    $ok.Add_Click({ [System.Windows.Window]::GetWindow($this).DialogResult = $true })
    [void]$bp.Children.Add($ok)
    if ($no) {
        $c = New-Object System.Windows.Controls.Button; $c.Content = $no; $c.IsCancel = $true; $c.IsDefault = $true
        $c.Padding = New-Thickness 14 4 14 4; $c.Margin = New-Thickness 8 0 0 0
        [void]$bp.Children.Add($c)
    } else { $ok.IsDefault = $true }
    [void]$sp.Children.Add($tb); [void]$sp.Children.Add($bp)
    $d.Content = $sp
    return ($d.ShowDialog() -eq $true)
}

function Get-SteamIdOf($game) {
    if ($game.Kind -eq 'steam' -and $game.AppId) { return [int]$game.AppId }
    if ($game.Target -match '(?i)\\steamapps\\common\\' -and $game.AppId) { return [int]$game.AppId }
    if ($game.Path -match '(?i)\.url$') {
        $u = [regex]::Match((Get-Content -LiteralPath $game.Path -Raw -ErrorAction SilentlyContinue), '(?im)^URL=steam://\w+/(\d+)').Groups[1].Value
        if ($u) { return [int]$u }
    }
    return 0
}

# Subcarpetas típicas DENTRO de un juego (para subir desde el .exe hasta la carpeta del juego)
$GameSubFolders = @('binaries', 'win64', 'win32', 'x64', 'x86', 'bin', 'bin64', 'bin32', 'retail', 'shipping', 'release',
                    'game', 'client', 'exe', 'windows', 'windowsnoeditor', 'dist', 'app', 'data', 'steam', 'launcher')
# Carpetas que CONTIENEN varios juegos o programas: nunca se tratan como "la carpeta de un juego"
$ContainerFolders = @('games', 'game', 'juegos', 'jogos', 'jeux', 'spiele', 'pc', 'pc games', 'juegos pc', 'mis juegos', 'steam', 'steamapps',
                      'common', 'steamlibrary', 'steam library', 'program files', 'program files (x86)', 'archivos de programa',
                      'epic games', 'gog games', 'gog galaxy', 'ubisoft', 'ubisoft game launcher', 'ea games', 'ea app', 'electronic arts',
                      'rockstar games', 'xboxgames', 'windowsapps', 'users', 'desktop', 'escritorio', 'downloads', 'descargas',
                      'documents', 'documentos', 'apps', 'programs', 'programas', 'software', 'installed', 'instalados', 'repacks')

# Carpeta principal del juego, subiendo desde el .exe solo por subcarpetas internas conocidas:
#   C:\Games\Batman Arkham Knight\Binaries\Win64\BatmanAK.exe            -> C:\Games\Batman Arkham Knight
#   C:\Games\Clair Obscur Expedition 33\Sandfall\Binaries\Win64\x.exe   -> C:\Games\Clair Obscur Expedition 33 (Unreal)
#   D:\Juegos\PC\Elden Ring\Game\eldenring.exe                          -> D:\Juegos\PC\Elden Ring
function Get-GameRoot([string]$target, $game) {
    if (-not $target) { return $null }
    $segs = @(($target -replace '/', '\') -split '\\' | Where-Object { $_ })
    if ($segs.Count -lt 3) { return $null }                      # hace falta al menos unidad\carpeta\juego.exe
    $i = $segs.Count - 2                                         # carpeta del .exe
    while ($i -gt 1 -and ($GameSubFolders -contains $segs[$i].ToLower())) { $i-- }
    # Unreal Engine: <Juego>\<Proyecto>\Binaries\Win64 y <Juego>\Engine -> subir al <Juego>
    if ($i -gt 1) {
        $parent = ($segs[0..($i - 1)] -join '\')
        $dir = ($segs[0..$i] -join '\')
        if ((Test-Path -LiteralPath "$parent\Engine") -and -not (Test-Path -LiteralPath "$dir\Engine")) { $i-- }
        # C:\Games\Stellar Blade\SB\... -> "SB" no dice nada, la carpeta de arriba sí lleva el nombre del juego
        elseif ($game -and -not (Test-FolderMatchesGame $segs[$i] $game) -and (Test-FolderMatchesGame $segs[$i - 1] $game) -and
                $ContainerFolders -notcontains $segs[$i - 1].ToLower()) { $i-- }
    }
    return ($segs[0..$i] -join '\')
}

# ¿El nombre de la carpeta corresponde a este juego? ("Resident Evil 4 2023" ~ "Resident Evil 4", "PBZ" ~ "Phantom Blade Zero")
function Test-FolderMatchesGame([string]$folderName, $game) {
    $fk = ConvertTo-Key (Remove-Years $folderName)
    if ($fk.Length -lt 3) { return $false }
    foreach ($n in @($game.Name, $game.WebName, (Get-CleanName $game.Key)) | Where-Object { $_ }) {
        $nk = ConvertTo-Key (Remove-Years $n)
        if (-not $nk) { continue }
        if ($fk -eq $nk) { return $true }
        if ($fk.Length -ge 4 -and $nk.Length -ge 4 -and ($nk.StartsWith($fk) -or $fk.StartsWith($nk))) {
            # lo que sobra no puede ser un número ni un número romano: "Portal" no es "Portal 2"
            $long = if ($fk.Length -ge $nk.Length) { $fk } else { $nk }
            $extra = $long.Substring([Math]::Min($fk.Length, $nk.Length))
            if ($extra -notmatch '^\d' -and $extra -notmatch '^(i{1,3}|iv|vi{0,3}|ix|x{1,3})(\d|$)') { return $true }
        }
        if ($fk -eq (Get-Acronym (Remove-Years $n))) { return $true }
    }
    return $false
}

# Solo se puede tocar una carpeta si es claramente la de ESTE juego y no contiene a otro juego del estante
function Test-SafeGameRoot([string]$root, $game) {
    if (-not $root -or -not (Test-Path -LiteralPath $root -PathType Container)) { return $false }
    $r = $root.TrimEnd('\')
    $segs = @($r -split '\\' | Where-Object { $_ })
    if ($segs.Count -lt 2) { return $false }                                     # nunca una unidad entera
    if ($ContainerFolders -contains $segs[-1].ToLower()) { return $false }      # nunca una carpeta contenedora
    $protected = @($env:WINDIR, $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, $env:USERPROFILE, $env:APPDATA,
                   $env:LOCALAPPDATA, [Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('MyDocuments'),
                   "$env:USERPROFILE\Downloads") | Where-Object { $_ }
    foreach ($p in $protected) {
        $pp = $p.TrimEnd('\')
        if ($r -ieq $pp -or $pp.StartsWith($r + '\', [StringComparison]::OrdinalIgnoreCase)) { return $false }
    }
    if ($game.Target -and -not $game.Target.StartsWith($r + '\', [StringComparison]::OrdinalIgnoreCase)) { return $false }
    if (-not (Test-FolderMatchesGame $segs[-1] $game)) { return $false }
    foreach ($other in @($script:Games)) {                                       # otro juego del estante adentro -> no
        if (-not $other -or $other.Path -eq $game.Path -or -not $other.Target) { continue }
        if ($other.Target.StartsWith($r + '\', [StringComparison]::OrdinalIgnoreCase)) { return $false }
    }
    return $true
}

function Open-GameFolder($game) {
    $sid = Get-SteamIdOf $game
    if ($game.Target -and (Test-Path -LiteralPath $game.Target)) {
        Start-Process explorer.exe -ArgumentList "/select,`"$($game.Target)`""
    } elseif ($game.SteamDir -and (Test-Path -LiteralPath $game.SteamDir)) {
        Start-Process explorer.exe -ArgumentList "`"$($game.SteamDir)`""
    } else {
        [void](Show-Confirm 'GameShelf' "No sé en qué carpeta está instalado $($game.Name).`nSi es de Epic, EA, Ubisoft u otra tienda, buscalo desde su launcher." 'Entendido' $null)
    }
}

function Find-Uninstaller($game) {
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
    $names = @($game.Name, $game.WebName) | Where-Object { $_ } | ForEach-Object { ConvertTo-Key (Remove-Years $_) } | Where-Object { $_.Length -ge 3 }
    $byLoc = $null; $byLocLen = 0; $byName = $null
    foreach ($e in (Get-ItemProperty -Path $keys -ErrorAction SilentlyContinue)) {
        if (-not $e.UninstallString) { continue }
        $loc = "$($e.InstallLocation)".Trim().Trim('"').TrimEnd('\')
        # por ubicación: la carpeta registrada MÁS específica que contiene al juego, y que sea la del juego
        if ($loc -and $game.Target -and $loc.Length -gt 3 -and $game.Target.StartsWith($loc + '\', [StringComparison]::OrdinalIgnoreCase)) {
            $leaf = Split-Path -Leaf $loc
            $ok = (Test-FolderMatchesGame $leaf $game) -or (Test-FolderMatchesGame "$($e.DisplayName)" $game)
            if ($ok -and $ContainerFolders -notcontains $leaf.ToLower() -and $loc.Length -gt $byLocLen) { $byLoc = $e; $byLocLen = $loc.Length }
        }
        # por nombre: solo coincidencia EXACTA ("Portal" no es "Portal 2")
        $dk = ConvertTo-Key (Remove-Years "$($e.DisplayName)")
        if ($dk -and ($names -contains $dk)) { $byName = $e }
    }
    if ($byLoc) { return $byLoc }
    return $byName
}

function Uninstall-Game($game) {
    # 1) Steam: Steam pide su propia confirmación
    $sid = Get-SteamIdOf $game
    if ($sid -and ($game.Kind -eq 'steam' -or $game.Path -match '(?i)\.url$')) {
        Start-Process "steam://uninstall/$sid"
        return
    }
    if (-not $game.Target -and $game.Path -match '(?i)\.url$') {
        [void](Show-Confirm 'GameShelf' "$($game.Name) es de un launcher (Epic, EA, Ubisoft…).`nDesinstalalo desde ese launcher; cuando se borre el acceso directo, la caja desaparece sola." 'Entendido' $null)
        return
    }
    # 2) desinstalador registrado en Windows (Aplicaciones instaladas) o 3) uno dentro de la carpeta del juego
    $exe = $null; $argStr = ''; $label = ''
    $u = Find-Uninstaller $game
    if ($u) {
        $cmd = "$($u.UninstallString)".Trim()
        if ($cmd -match '(?i)msiexec') {
            $exe = 'msiexec.exe'; $argStr = '/x ' + [regex]::Match($cmd, '\{[0-9A-F\-]+\}', 'IgnoreCase').Value
        } elseif ($cmd -match '^"([^"]+)"\s*(.*)$') { $exe = $Matches[1]; $argStr = $Matches[2].Trim() }
        elseif ($cmd -match '^(.+?\.exe)\s*(.*)$') { $exe = $Matches[1]; $argStr = $Matches[2].Trim() }
        else { $exe = $cmd }
        if ($exe -ne 'msiexec.exe' -and -not (Test-Path -LiteralPath $exe)) {
            Write-Log "El desinstalador registrado no existe: $exe"; $exe = $null
        } else { $label = "$($u.DisplayName)" }
    }
    $root = Get-GameRoot $game.Target $game
    $rootSafe = Test-SafeGameRoot $root $game
    if (-not $exe -and $rootSafe) {
        $root0 = $root
        if ($root0) {
            $cand = Get-ChildItem -LiteralPath $root0 -Filter '*.exe' -File -Depth 2 -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -match '(?i)^(unins\d*|uninstall(er)?|desinstalar)[^\\]*\.exe$' } |
                    Sort-Object { $_.FullName.Length } | Select-Object -First 1
            if ($cand) { $exe = $cand.FullName; $label = $cand.FullName }
        }
    }
    if ($exe) {
        if (-not (Show-Confirm 'Desinstalar' "¿Desinstalar $($game.Name)?`n`nSe va a abrir el desinstalador:`n$label" 'Desinstalar' 'Cancelar')) { return }
        try {
            $wd = if ($exe -ne 'msiexec.exe') { Split-Path -Parent $exe } else { $env:WINDIR }
            if ($argStr) { Start-Process -FilePath $exe -ArgumentList $argStr -WorkingDirectory $wd }
            else         { Start-Process -FilePath $exe -WorkingDirectory $wd }
            Write-Log "Desinstalador lanzado para $($game.Name): $exe $argStr"
        } catch {
            Write-Log "No se pudo abrir el desinstalador ($exe): $_"
            [void](Show-Confirm 'GameShelf' "No se pudo abrir el desinstalador:`n$exe`n`n$($_.Exception.Message)" 'Entendido' $null)
        }
        return
    }
    # 4) sin desinstalador (juego portable): mandar la carpeta a la Papelera, solo si es claramente la de este juego
    if (-not $rootSafe) {
        $where = if ($root) { "`n`nCarpeta detectada: $root" } else { '' }
        [void](Show-Confirm 'GameShelf' ("No encontré un desinstalador para $($game.Name) y no puedo confirmar que la carpeta sea solo de este juego, así que no borro nada.$where`n`nSi querés, borralo a mano desde el Explorador (botón de carpeta).") 'Entendido' $null)
        return
    }
    $msg = "No encontré un desinstalador para $($game.Name).`n`n¿Mandar esta carpeta a la Papelera de reciclaje?`n$root`n`nTambién se quita el acceso directo del escritorio. Si es muy grande, Windows puede avisarte que no entra en la Papelera y que se borrará definitivamente."
    if (-not (Show-Confirm 'Desinstalar' $msg 'Mandar a la Papelera' 'Cancelar')) { return }
    Add-Type -AssemblyName Microsoft.VisualBasic
    try {
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($root, 'AllDialogs', 'SendToRecycleBin')
        if (Test-Path -LiteralPath $game.Path) { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($game.Path, 'OnlyErrorDialogs', 'SendToRecycleBin') }
        Write-Log "Carpeta de $($game.Name) enviada a la Papelera: $root"
        Update-Shelf
    } catch { Write-Log "No se borró $root : $_" }
}

function New-GameCase($game, $art, $cfg) {
    $W     = [double]$cfg.anchoPortada
    $H     = [Math]::Round($W * [double]$cfg.proporcion)   # 1.5 = portadas de Steam (600x900): no se recorta nada
    $spine = if ($cfg.lomo) { [Math]::Max(5, [Math]::Round($W * 0.075)) } else { 0 }
    $dpiW  = [int]($W * 2.2)

    $root = New-Object System.Windows.Controls.StackPanel
    $root.Margin = New-Thickness ($cfg.separacion / 2) ($cfg.separacion / 2) ($cfg.separacion / 2) ($cfg.separacion / 2)
    $root.Width = $W + 10
    $root.Background = New-Brush '#01000000'          # casi transparente, pero clickeable
    $root.Cursor = [System.Windows.Input.Cursors]::Hand
    $root.Tag = $game
    $root.RenderTransformOrigin = New-Object System.Windows.Point(0.5, 0)
    $root.RenderTransform = New-Object System.Windows.Media.ScaleTransform(1, 1)
    # se dibuja una sola vez (con sombras y todo) a la resolución de la caja agrandada;
    # el agrandado y la transparencia solo mueven esa imagen: animación fluida y nítida
    $bc = New-Object System.Windows.Media.BitmapCache([Math]::Max(1.0, [double]$cfg.escalaHover))
    $bc.SnapsToDevicePixels = $true
    $root.CacheMode = $bc

    # --- caja de plástico
    $case = New-Object System.Windows.Controls.Border
    $case.Width = $W; $case.Height = $H
    $case.CornerRadius = New-Object System.Windows.CornerRadius(3)
    $case.Background = New-Brush $cfg.colorCaja
    $case.BorderBrush = New-Brush '#59FFFFFF'
    $case.BorderThickness = New-Thickness 1 1 1 1
    $case.HorizontalAlignment = 'Center'
    $case.Effect = New-Shadow 12 4 0.7
    $case.RenderTransformOrigin = New-Object System.Windows.Point(0.5, 1)
    $case.RenderTransform = New-Object System.Windows.Media.ScaleTransform(1, 1)

    $grid = New-Object System.Windows.Controls.Grid
    $c0 = New-Object System.Windows.Controls.ColumnDefinition; $c0.Width = New-Object System.Windows.GridLength($spine)
    $c1 = New-Object System.Windows.Controls.ColumnDefinition
    $grid.ColumnDefinitions.Add($c0); $grid.ColumnDefinitions.Add($c1)

    # lomo con relieve
    $sp = New-Object System.Windows.Controls.Border
    $sp.CornerRadius = New-Object System.Windows.CornerRadius(2, 0, 0, 2)
    $sp.Background = New-Gradient @('#FF050506', '#FF4A4A52', '#FF151518', '#FF3A3A40', '#FF0C0C0E', '#FF2A2A2F') @(0, 0.25, 0.45, 0.62, 0.82, 1) 0 0 1 0
    [System.Windows.Controls.Grid]::SetColumn($sp, 0)
    [void]$grid.Children.Add($sp)

    # zona de la portada (debajo del "plástico")
    $art_ = New-Object System.Windows.Controls.Grid
    $art_.Margin = New-Thickness 1 2 2 2
    $art_.ClipToBounds = $true
    [System.Windows.Controls.Grid]::SetColumn($art_, 1)

    $bmp = New-Bitmap $art.cover $dpiW
    if ($bmp -and -not $art.horizontal) {
        $img = New-Object System.Windows.Controls.Image
        $img.Source = $bmp; $img.Stretch = 'UniformToFill'
        [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($img, 'HighQuality')
        [void]$art_.Children.Add($img)
    } elseif ($bmp) {
        # solo hay imagen horizontal: fondo desenfocado + imagen centrada
        $bg = New-Object System.Windows.Controls.Image
        $bg.Source = $bmp; $bg.Stretch = 'UniformToFill'
        $blur = New-Object System.Windows.Media.Effects.BlurEffect; $blur.Radius = 14; $bg.Effect = $blur; $bg.Opacity = 0.85
        $fg = New-Object System.Windows.Controls.Image
        $fg.Source = $bmp; $fg.Stretch = 'Uniform'; $fg.VerticalAlignment = 'Center'
        $fg.Effect = New-Shadow 10 0 0.8
        [void]$art_.Children.Add($bg); [void]$art_.Children.Add($fg)
    } else {
        # sin portada: diseño genérico con el ícono del juego
        $art_.Background = New-Gradient @('#FF1B1F3A', '#FF2C1240', '#FF0A0A12') @(0, 0.55, 1) 0 0 1 1
        $stack = New-Object System.Windows.Controls.StackPanel
        $stack.VerticalAlignment = 'Center'
        $ib = New-Bitmap (Get-IconPng $game) 0
        if ($ib) {
            $ic = New-Object System.Windows.Controls.Image
            $ic.Source = $ib; $ic.Width = [Math]::Round($W * 0.42); $ic.Height = $ic.Width
            $ic.Effect = New-Shadow 10 0 0.9
            [void]$stack.Children.Add($ic)
        }
        $t = New-Object System.Windows.Controls.TextBlock
        $t.Text = $game.Name.ToUpper(); $t.Foreground = New-Brush '#FFEDEDF5'
        $t.FontFamily = 'Segoe UI Black'; $t.FontSize = [Math]::Max(9, $W * 0.1)
        $t.TextWrapping = 'Wrap'; $t.TextAlignment = 'Center'; $t.Margin = New-Thickness 4 8 4 0
        [void]$stack.Children.Add($t)
        [void]$art_.Children.Add($stack)
    }

    if ($cfg.bandaSuperior) {
        $band = New-Object System.Windows.Controls.Border
        $band.VerticalAlignment = 'Top'
        $band.Height = [Math]::Max(9, [Math]::Round($W * 0.105))
        $band.Background = New-Gradient @('#F2000000', '#E61A1A1F', '#F2000000') @(0, 0.5, 1) 0 0 0 1
        $bt = New-Object System.Windows.Controls.TextBlock
        $bt.Text = $cfg.textoBanda; $bt.Foreground = New-Brush '#FFF2F2F2'
        $bt.FontFamily = 'Arial Black'; $bt.FontSize = [Math]::Max(6, $W * 0.068)
        $bt.HorizontalAlignment = 'Center'; $bt.VerticalAlignment = 'Center'
        $band.Child = $bt
        [void]$art_.Children.Add($band)
    }

    # brillo del plástico
    $gloss = New-Object System.Windows.Shapes.Rectangle
    $gloss.IsHitTestVisible = $false
    $gloss.Fill = New-Gradient @('#55FFFFFF', '#14FFFFFF', '#00FFFFFF', '#00FFFFFF', '#18FFFFFF') @(0, 0.34, 0.35, 0.85, 1) 0 0 1 1
    [void]$art_.Children.Add($gloss)
    $edge = New-Object System.Windows.Controls.Border
    $edge.BorderBrush = New-Brush '#30FFFFFF'; $edge.BorderThickness = New-Thickness 1 1 0 0; $edge.IsHitTestVisible = $false
    [void]$art_.Children.Add($edge)

    # botones chiquitos abajo a la derecha: carpeta y desinstalar
    if ($cfg.botones) {
        $bp = New-Object System.Windows.Controls.StackPanel
        $bp.Orientation = 'Horizontal'; $bp.HorizontalAlignment = 'Right'; $bp.VerticalAlignment = 'Bottom'
        $bp.Margin = New-Thickness 0 0 4 4
        $sz = [Math]::Max(16, [Math]::Round($W * 0.19))
        [void]$bp.Children.Add((New-CaseButton ([string][char]0xE838) 'Abrir la carpeta del juego' 'carpeta' $game $sz '#E62A6FDB'))
        [void]$bp.Children.Add((New-CaseButton ([string][char]0xE74D) 'Desinstalar el juego' 'desinstalar' $game $sz '#E6C83232'))
        [void]$art_.Children.Add($bp)
    }

    [void]$grid.Children.Add($art_)
    $case.Child = $grid
    $game | Add-Member -NotePropertyName ArtGrid -NotePropertyValue $art_ -Force     # acá se muestra la vista previa
    $game | Add-Member -NotePropertyName RootEl -NotePropertyValue $root -Force
    [void]$root.Children.Add($case)

    # --- nombre: logo oficial (tipografía original) o texto
    $logoBmp = $null
    if ($cfg.etiqueta -eq 'logo') { $logoBmp = New-Bitmap $art.logo ([int]($W * 2.5)) }
    if ($logoBmp) {
        $lg = New-Object System.Windows.Controls.Image
        $lg.Source = $logoBmp; $lg.Stretch = 'Uniform'
        $lg.MaxWidth = $W + 10; $lg.MaxHeight = [Math]::Round($W * 0.4)
        $lg.Margin = New-Thickness 0 7 0 0
        $lg.Effect = New-Shadow 6 1 0.9
        [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($lg, 'HighQuality')
        [void]$root.Children.Add($lg)
    } elseif ($cfg.etiqueta -ne 'ninguna') {
        $tb = New-Object System.Windows.Controls.TextBlock
        $tb.Text = $game.Name.ToUpper(); $tb.Foreground = [System.Windows.Media.Brushes]::White
        Set-Font $tb 'Rajdhani'; $tb.FontSize = 13.5
        $tb.TextWrapping = 'Wrap'; $tb.TextAlignment = 'Center'; $tb.TextTrimming = 'CharacterEllipsis'
        $tb.MaxHeight = 34; $tb.Margin = New-Thickness 0 6 0 0
        $tb.Effect = New-Shadow 3 1 1
        [void]$root.Children.Add($tb)
    }

    # --- efectos y acciones: semitransparente en reposo, sólida y un poco más grande con el mouse encima
    $root.Opacity = [double]$cfg.opacidad
    $root.Add_MouseEnter({
        param($s, $e)
        # la caja agrandada queda por encima de las vecinas
        if ($script:TopRoot -and $script:TopRoot -ne $s) {
            [System.Windows.Controls.Panel]::SetZIndex($script:TopRoot, 0)
            if ($script:TopRoot.Parent) { [System.Windows.Controls.Panel]::SetZIndex($script:TopRoot.Parent, 0) }
        }
        [System.Windows.Controls.Panel]::SetZIndex($s, 10)
        if ($s.Parent) { [System.Windows.Controls.Panel]::SetZIndex($s.Parent, 10) }
        $script:TopRoot = $s
        $tr = $s.RenderTransform
        $a = New-Object System.Windows.Media.Animation.DoubleAnimation([double]$script:Cfg.escalaHover, [TimeSpan]::FromMilliseconds(200))
        $ease = New-Object System.Windows.Media.Animation.CubicEase; $ease.EasingMode = 'EaseOut'; $a.EasingFunction = $ease
        [System.Windows.Media.Animation.Timeline]::SetDesiredFrameRate($a, 60)
        $tr.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, $a)
        $tr.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, $a)
        $o = New-Object System.Windows.Media.Animation.DoubleAnimation(1.0, [TimeSpan]::FromMilliseconds(150))
        $s.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $o)
        # vista previa: arranca si el mouse queda encima unos segundos
        $script:HoverTarget = $s.Tag
        if ($script:HoverTimer) { $script:HoverTimer.Stop(); $script:HoverTimer.Start() }
    })
    $root.Add_MouseLeave({
        param($s, $e)
        $tr = $s.RenderTransform
        $a = New-Object System.Windows.Media.Animation.DoubleAnimation(1.0, [TimeSpan]::FromMilliseconds(200))
        $ease = New-Object System.Windows.Media.Animation.CubicEase; $ease.EasingMode = 'EaseOut'; $a.EasingFunction = $ease
        [System.Windows.Media.Animation.Timeline]::SetDesiredFrameRate($a, 60)
        $tr.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, $a)
        $tr.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, $a)
        $o = New-Object System.Windows.Media.Animation.DoubleAnimation([double]$script:Cfg.opacidad, [TimeSpan]::FromMilliseconds(300))
        $s.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $o)
        if ($script:HoverTimer) { $script:HoverTimer.Stop() }
        $script:HoverTarget = $null
        Stop-Preview
    })
    $root.Add_MouseMove({
        param($s, $e)
        if (-not $script:Playing -and $script:HoverTimer -and $script:HoverTarget) { $script:HoverTimer.Stop(); $script:HoverTimer.Start() }
    })
    $root.Add_PreviewMouseRightButtonDown({ param($s, $e) $script:MenuTarget = $s.Tag })
    $root.Add_MouseLeftButtonDown({
        param($s, $e)
        if ($script:CtrlAtDown) {
            $script:SuppressClick = $true
            try { $script:Window.DragMove() } catch {}
            $script:Cfg.posX = [int]$script:Window.Left; $script:Cfg.posY = [int]$script:Window.Top
            $script:Cfg.alineacion = 'manual'
            Save-Config $script:Cfg
            $script:CfgStamp = Get-FileStamp $ConfigPath
            $e.Handled = $true
        } else { $script:SuppressClick = $false }
    })
    $root.Add_MouseLeftButtonUp({
        param($s, $e)
        if ($script:SuppressClick) { $script:SuppressClick = $false; return }
        try { Start-Process -FilePath $s.Tag.Path } catch { Write-Log "No pude abrir $($s.Tag.Path): $_" }
    })
    return $root
}

# ---------------------------------------------------------------- panel de hardware
function Test-HasTransparency($bmp) {
    try {
        $f = New-Object System.Windows.Media.Imaging.FormatConvertedBitmap($bmp, [System.Windows.Media.PixelFormats]::Bgra32, $null, 0)
        $px = New-Object byte[] 4; $opaque = 0
        foreach ($pt in @(@(0, 0), @($f.PixelWidth - 1, 0), @(0, $f.PixelHeight - 1), @($f.PixelWidth - 1, $f.PixelHeight - 1))) {
            $f.CopyPixels((New-Object System.Windows.Int32Rect($pt[0], $pt[1], 1, 1)), $px, 4, 0)
            if ($px[3] -gt 200) { $opaque++ }
        }
        return ($opaque -lt 3)
    } catch { return $false }
}

function New-LogoElement([string]$path, [double]$h, [bool]$white) {
    $bmp = New-Bitmap $path 0
    if (-not $bmp) { return $null }
    $ratio = $bmp.PixelWidth / [Math]::Max(1, $bmp.PixelHeight)
    $w = $h * $ratio
    if ($w -gt $h * 6.5) { $w = $h * 6.5; $h = $w / $ratio }       # logos muy anchos: un poco más bajos
    if ($white -and (Test-HasTransparency $bmp)) {
        $r = New-Object System.Windows.Shapes.Rectangle
        $r.Width = $w; $r.Height = $h; $r.Fill = [System.Windows.Media.Brushes]::White
        $ib = New-Object System.Windows.Media.ImageBrush($bmp); $ib.Stretch = 'Uniform'
        $r.OpacityMask = $ib
        $el = $r
    } else {
        $el = New-Object System.Windows.Controls.Image
        $el.Source = $bmp; $el.Width = $w; $el.Height = $h; $el.Stretch = 'Uniform'
        [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($el, 'HighQuality')
    }
    $el.VerticalAlignment = 'Center'
    $el.Margin = New-Thickness 0 0 9 0
    return $el
}

function New-HwRow([string]$tipo, [string]$spec, $cfg) {
    $H = [double]$cfg.tamanoHardware
    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Right'
    $row.Margin = New-Thickness 0 4 0 4

    $cap = New-Object System.Windows.Controls.TextBlock
    $cap.Text = $tipo; Set-Font $cap 'Rajdhani'; $cap.FontSize = [Math]::Max(9, $H * 0.5)
    $cap.Foreground = New-Brush '#99FFFFFF'; $cap.VerticalAlignment = 'Center'
    $cap.Width = $H * 2.6; $cap.TextAlignment = 'Right'; $cap.Margin = New-Thickness 0 0 12 0
    [void]$row.Children.Add($cap)

    $font = 'Rajdhani'
    $m = [regex]::Match($spec, '\[([a-z0-9]+)\]')
    if ($m.Success -and $Brands[$m.Groups[1].Value]) { $font = $Brands[$m.Groups[1].Value].font }

    foreach ($tok in [regex]::Matches($spec, '\[([a-z0-9]+)\]|([^\[]+)')) {
        if ($tok.Groups[1].Success) {
            $key = $tok.Groups[1].Value; $b = $Brands[$key]
            $logo = if ($b) { Get-BrandLogo $key -SoloCache } else { $null }
            $el = if ($logo) { New-LogoElement $logo ($H * $b.k) ([bool]$cfg.logosBlancos) } else { $null }
            if (-not $el) {
                $el = New-Object System.Windows.Controls.TextBlock
                $el.Text = if ($b) { $b.name } else { $key.ToUpper() }
                Set-Font $el $(if ($b) { $b.font } else { $font }); $el.FontSize = $H * 0.95
                $el.Foreground = [System.Windows.Media.Brushes]::White; $el.VerticalAlignment = 'Center'
                $el.Margin = New-Thickness 0 0 9 0
            }
            [void]$row.Children.Add($el)
        } else {
            $t = $tok.Groups[2].Value.Trim()
            if (-not $t) { continue }
            $tb = New-Object System.Windows.Controls.TextBlock
            $tb.Text = $t; Set-Font $tb $font; $tb.FontSize = $H * 0.9
            $tb.Foreground = [System.Windows.Media.Brushes]::White; $tb.VerticalAlignment = 'Center'
            $tb.Margin = New-Thickness 0 0 9 0
            [void]$row.Children.Add($tb)
        }
    }
    return $row
}

function Set-HwPosition {
    $w = $script:HwWindow
    if (-not $w -or -not $w.IsVisible) { return }
    $wa = [System.Windows.SystemParameters]::WorkArea
    $m = [double]$script:Cfg.margenHardware
    $w.Left = $wa.Right - $w.ActualWidth - $m
    $w.Top  = $wa.Bottom - $w.ActualHeight - $m
}

function Update-HwPanel {
    try {
        $cfg = $script:Cfg
        if (-not $cfg.panelHardware) { if ($script:HwWindow.IsVisible) { $script:HwWindow.Hide() }; return }
        $hw = $cfg.hardware
        if (-not $hw -or $hw.Count -eq 0) {
            $hw = Get-HardwareRows
            $cfg.hardware = $hw
            Save-Config $cfg
            $script:CfgStamp = Get-FileStamp $ConfigPath
            Write-Log ("Hardware detectado: " + (($hw.Keys | ForEach-Object { "$_=$($hw[$_])" }) -join ' | '))
        }
        $script:HwPanel.Children.Clear()
        foreach ($k in $hw.Keys) {
            $spec = "$($hw[$k])"
            if ($spec) { [void]$script:HwPanel.Children.Add((New-HwRow $k $spec $cfg)) }
        }
        if (-not $script:HwWindow.IsVisible) { $script:HwWindow.Show() }
        $script:HwWindow.UpdateLayout()
        Set-HwPosition
    } catch { Write-Log "Error en el panel de hardware: $_" }
}

function Start-Preview($game) {
    Stop-Preview
    if (-not $game -or -not $game.AppId -or -not $game.ArtGrid) { return }
    $file = Find-PreviewFile ([int]$game.AppId)
    if (-not $file) { return }
    # el video va dentro de un lienzo recortado: se escala a la altura de la caja y se centra,
    # así se ve la parte central del video sin bandas negras
    $canvas = New-Object System.Windows.Controls.Canvas
    $canvas.ClipToBounds = $true; $canvas.IsHitTestVisible = $false
    $me = New-Object System.Windows.Controls.MediaElement
    $me.LoadedBehavior = 'Manual'; $me.UnloadedBehavior = 'Close'
    $me.IsMuted = $true; $me.Stretch = 'Fill'; $me.IsHitTestVisible = $false
    $me.Opacity = 0
    $me.Tag = $canvas
    $me.Add_MediaOpened({
        param($s, $e)
        $c = $s.Tag
        $aw = $c.ActualWidth; $ah = $c.ActualHeight
        $vw = [double]$s.NaturalVideoWidth; $vh = [double]$s.NaturalVideoHeight
        if ($aw -gt 0 -and $ah -gt 0 -and $vw -gt 0 -and $vh -gt 0) {
            $scale = [Math]::Max($aw / $vw, $ah / $vh)            # llenar todo el rectángulo
            $s.Width = $vw * $scale; $s.Height = $vh * $scale
            [System.Windows.Controls.Canvas]::SetLeft($s, ($aw - $s.Width) / 2)
            [System.Windows.Controls.Canvas]::SetTop($s, ($ah - $s.Height) / 2)
        }
        $a = New-Object System.Windows.Media.Animation.DoubleAnimation(1.0, [TimeSpan]::FromMilliseconds(350))
        $s.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $a)
    })
    $me.Add_MediaEnded({ param($s, $e) $s.Position = [TimeSpan]::Zero; $s.Play() })        # en bucle, como un gif
    $me.Add_MediaFailed({
        param($s, $e)
        Write-Log "No se pudo reproducir la vista previa: $($e.ErrorException.Message)"
        Stop-Preview
    })
    if ($game.RootEl) { $game.RootEl.CacheMode = $null }
    $me.Source = New-Object Uri($file)
    [void]$canvas.Children.Add($me)
    $game.ArtGrid.Children.Insert(1, $canvas)        # arriba de la portada, debajo del brillo y los botones
    $script:Playing = @{ me = $me; grid = $game.ArtGrid; canvas = $canvas; root = $game.RootEl }
    $me.Play()
}

function Stop-Preview {
    $p = $script:Playing
    $script:Playing = $null
    if (-not $p) { return }
    try { $p.me.Stop(); $p.me.Close() } catch {}
    try { [void]$p.grid.Children.Remove($p.canvas) } catch {}
    if ($p.root) {
        $bc = New-Object System.Windows.Media.BitmapCache([Math]::Max(1.0, [double]$script:Cfg.escalaHover))
        $bc.SnapsToDevicePixels = $true
        $p.root.CacheMode = $bc
    }
}

function Set-ShelfPosition {
    $w = $script:Window
    if (-not $w) { return }
    if ($script:Cfg.alineacion -eq 'centro-arriba') {
        $wa = [System.Windows.SystemParameters]::WorkArea
        $w.Left = $wa.Left + [Math]::Max(0, ($wa.Width - $w.ActualWidth) / 2)
        $w.Top  = $wa.Top + [double]$script:Cfg.margenSuperior
    } elseif ([Math]::Abs($w.Left - $script:Cfg.posX) -gt 1 -or [Math]::Abs($w.Top - $script:Cfg.posY) -gt 1) {
        $w.Left = [double]$script:Cfg.posX; $w.Top = [double]$script:Cfg.posY
    }
}

# ---------------------------------------------------------------- preparar el estante (proceso aparte, con internet)
function Get-GameArtAll($g, $cfg, $steam) {
    $art = @{ cover = $null; logo = $null; horizontal = $false }
    if ($g.Custom)    { $art.cover = $g.Custom }
    elseif ($g.AppId) { $art = Get-GameArt $steam $g.AppId }
    if ($g.AllowWeb -and $cfg.buscarEnWeb -and $g.WebName -and (-not $art.cover -or (-not $art.logo -and $cfg.steamGridDbKey))) {
        $web = Get-WebArt $g.WebName $cfg
        if (-not $art.cover -and $web.cover) { $art.cover = $web.cover; $art.horizontal = $web.horizontal }
        if (-not $art.logo -and $web.logo) { $art.logo = $web.logo }
    }
    $wk = ConvertTo-Key $g.WebName
    $hasOwn = @($cfg.logos.Keys | Where-Object { (ConvertTo-Key $_) -eq $wk }).Count -gt 0
    if ($cfg.etiqueta -eq 'logo' -and ($hasOwn -or (-not $art.logo -and $cfg.buscarEnWeb -and $g.AllowWeb))) {
        $l = Get-GameLogoWeb $g.WebName $cfg
        if ($l) { $art.logo = $l }
    }
    return $art
}

function Build-ShelfData {
    $cfg = Get-Config
    $steam = Get-SteamPath
    $installed = Get-SteamInstalled $steam
    $games = Get-DesktopGames $cfg $steam $installed
    $items = New-Object System.Collections.ArrayList
    foreach ($g in $games) {
        if (-not $g) { continue }
        $art = Get-GameArtAll $g $cfg $steam
        $sdir = if ($g.AppId -and $script:SteamDirs.ContainsKey([int]$g.AppId)) { $script:SteamDirs[[int]$g.AppId] } else { $null }
        [void]$items.Add([ordered]@{
            Name = $g.Name; Key = $g.Key; WebName = $g.WebName; Path = $g.Path; Target = $g.Target; AppId = [int]$g.AppId
            Custom = $g.Custom; Kind = $g.Kind; AllowWeb = [bool]$g.AllowWeb; SteamDir = $sdir
            Cover = $art.cover; Logo = $art.logo; Horizontal = [bool]$art.horizontal
        })
    }
    $data = [ordered]@{ signature = (Get-DesktopSignature $cfg); created = (Get-Date).ToString('o'); games = @($items) }
    $tmp = "$EstantePath.tmp"
    ($data | ConvertTo-Json -Depth 6) | Set-Content -LiteralPath $tmp -Encoding UTF8
    Move-Item -LiteralPath $tmp -Destination $EstantePath -Force                 # se reemplaza de una vez
    Write-Log ("Estante preparado: {0} juegos" -f $items.Count)
    return , @($items)
}

# Borra lo que ya no se usa: videos de juegos que no están, marcas viejas y archivos sin uso hace 60 días
function Clear-OldCache($items) {
    $keep = @{}; $ids = @{}
    foreach ($i in $items) {
        foreach ($p in @($i.Cover, $i.Logo)) { if ($p) { $keep[([IO.Path]::GetFileName($p)).ToLower()] = 1 } }
        if ($i.AppId) { $ids["$($i.AppId)"] = 1 }
    }
    foreach ($f in (Get-ChildItem -LiteralPath $CacheDir -File -ErrorAction SilentlyContinue)) {
        $n = $f.Name.ToLower()
        if ($n -match '^(busquedas|estante)' -or $n -like 'propia_*' -or $n -like 'logo_propio_*' -or $keep.ContainsKey($n)) { continue }
        $age = ((Get-Date) - $f.LastWriteTime).TotalDays
        $drop = $false
        if ($n -match '^(\d+)_preview\.(mp4|webm)$') { $drop = -not $ids.ContainsKey($Matches[1]) }
        elseif ($n -like '*.none') { $drop = $age -gt 7 }
        elseif ($n -like '*.tmp')  { $drop = $age -gt 1 }
        else { $drop = $age -gt 60 }
        if ($drop) { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue }
    }
}

# ---------------------------------------------------------------- modo "preparar" (proceso aparte, sin ventana)
if ($Preparar) {
    try {
        Initialize-Fonts
        $items = Build-ShelfData
        $cfg = Get-Config
        if ($cfg.panelHardware) {
            foreach ($v in $cfg.hardware.Values) { foreach ($m in [regex]::Matches("$v", '\[([a-z0-9]+)\]')) { [void](Get-BrandLogo $m.Groups[1].Value) } }
        }
        if ($cfg.vistaPrevia) {
            foreach ($id in (@($items | Where-Object { $_.AppId } | ForEach-Object { [int]$_.AppId }) | Select-Object -Unique)) {
                try { [void](Get-PreviewVideo $id -Descargar) } catch { Write-Log "Vista previa $id falló: $_" }
            }
        }
        Clear-OldCache $items
    } catch { Write-Log "Error al preparar el estante: $_" }
    try { $script:Mutex.ReleaseMutex() } catch {}
    return
}

# ---------------------------------------------------------------- dibujar el estante (sin internet: solo caché)
function Read-ShelfData {
    if (-not (Test-Path -LiteralPath $EstantePath)) { return $null }
    try { return (Get-Content -LiteralPath $EstantePath -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
}

function Get-FileStamp([string]$p) { if (Test-Path -LiteralPath $p) { return (Get-Item -LiteralPath $p).LastWriteTimeUtc.Ticks } else { return 0 } }

function Test-PrepRunning {
    $m = $null
    if ([System.Threading.Mutex]::TryOpenExisting('Local\GameShelf_Preparar', [ref]$m)) { $m.Dispose(); return $true }
    return $false
}

function Start-Prep([switch]$Force) {
    if (Test-PrepRunning) { return }
    if (-not $Force -and $script:PrepStarted -and ((Get-Date) - $script:PrepStarted).TotalSeconds -lt 45) { return }   # no insistir en bucle
    $script:PrepStarted = Get-Date
    $h = Get-HiddenLaunch '-Preparar'
    try { Start-Process -FilePath $h.Exe -ArgumentList $h.Args -WindowStyle Hidden } catch { Write-Log "No pude iniciar la preparación: $_" }
}

function New-HintBox([string]$text) {
    $hint = New-Object System.Windows.Controls.Border
    $hint.Background = New-Brush '#CC101014'; $hint.CornerRadius = New-Object System.Windows.CornerRadius(6)
    $hint.Padding = New-Thickness 14 9 14 9; $hint.HorizontalAlignment = 'Center'
    $ht = New-Object System.Windows.Controls.TextBlock
    $ht.Foreground = [System.Windows.Media.Brushes]::White; $ht.FontSize = 13
    $ht.Text = $text
    $hint.Child = $ht
    return $hint
}

function Render-Shelf {
    try {
        $cfg = $script:Cfg
        Stop-Preview
        $script:TopRoot = $null
        $script:Panel.Children.Clear()
        # espacio libre alrededor para que la caja agrandada no se corte (es transparente: los clics pasan)
        $Wc = [double]$cfg.anchoPortada; $Hc = [Math]::Round($Wc * [double]$cfg.proporcion)
        $ext = [Math]::Max(0, [double]$cfg.escalaHover - 1)
        $side = ($Wc + 10) * $ext / 2 + 20
        $script:Panel.Margin = New-Thickness $side 4 $side (($Hc + $Wc * 0.5 + 24) * $ext + 30)
        $games = if ($script:Data) { @($script:Data.games | Where-Object { $_ }) } else { @() }
        $script:Games = $games
        $rowPanel = $null; $n = 0
        foreach ($g in $games) {
            if ($n % [int]$cfg.columnas -eq 0) {          # filas centradas
                $rowPanel = New-Object System.Windows.Controls.StackPanel
                $rowPanel.Orientation = 'Horizontal'; $rowPanel.HorizontalAlignment = 'Center'
                [void]$script:Panel.Children.Add($rowPanel)
            }
            $n++
            $art = @{ cover = $g.Cover; logo = $g.Logo; horizontal = [bool]$g.Horizontal }
            [void]$rowPanel.Children.Add((New-GameCase $g $art $cfg))
        }
        if (-not $script:Data) {
            [void]$script:Panel.Children.Add((New-HintBox "GameShelf está preparando tu estante…`nLa primera vez tarda un poco: busca las portadas y los logos de tus juegos."))
        } elseif ($games.Count -eq 0) {
            [void]$script:Panel.Children.Add((New-HintBox "GameShelf: no encontré accesos directos de juegos en el escritorio.`nClic derecho aquí para abrir la configuración."))
        }
        $script:Window.UpdateLayout()
        Set-ShelfPosition
        if ($script:HwWindow) { Update-HwPanel }
    } catch { Write-Log "Error al dibujar el estante: $_" }
}

# Relee configuración y caché, dibuja, y si cambió el escritorio o la configuración pide una nueva preparación
function Update-Shelf([switch]$Force) {
    $script:Cfg = Get-Config
    $script:CfgStamp = Get-FileStamp $ConfigPath
    $script:Data = Read-ShelfData
    $script:DataStamp = Get-FileStamp $EstantePath
    Render-Shelf
    if ($Force -or -not $script:Data -or $script:Data.signature -ne (Get-DesktopSignature $script:Cfg)) { Start-Prep -Force:$Force }
}

# ---------------------------------------------------------------- ventana
$script:Steam = Get-SteamPath
$script:Cfg = Get-Config
if (-not (Test-Path $ConfigPath)) { Save-Config $script:Cfg }

$script:Window = New-Object System.Windows.Window
$win = $script:Window
$win.Title = 'GameShelf'
$win.WindowStyle = 'None'
$win.AllowsTransparency = $true
$win.Background = [System.Windows.Media.Brushes]::Transparent
$win.ShowInTaskbar = $false
$win.ShowActivated = $false
$win.ResizeMode = 'NoResize'
$win.SizeToContent = 'WidthAndHeight'
$win.WindowStartupLocation = 'Manual'
$vsL = [System.Windows.SystemParameters]::VirtualScreenLeft; $vsT = [System.Windows.SystemParameters]::VirtualScreenTop
$vsW = [System.Windows.SystemParameters]::VirtualScreenWidth; $vsH = [System.Windows.SystemParameters]::VirtualScreenHeight
$win.Left = [Math]::Min([Math]::Max([double]$script:Cfg.posX, $vsL), $vsL + $vsW - 120)
$win.Top  = [Math]::Min([Math]::Max([double]$script:Cfg.posY, $vsT), $vsT + $vsH - 160)
[System.Windows.Media.TextOptions]::SetTextFormattingMode($win, 'Display')

$script:Panel = New-Object System.Windows.Controls.StackPanel
$script:Panel.Orientation = 'Vertical'
$win.Content = $script:Panel
$win.Add_SizeChanged({ if ($script:Cfg.alineacion -eq 'centro-arriba') { Set-ShelfPosition } })

# --- ventana del panel de hardware (abajo a la derecha)
$script:HwWindow = New-Object System.Windows.Window
$hwin = $script:HwWindow
$hwin.Title = 'GameShelf Hardware'
$hwin.WindowStyle = 'None'; $hwin.AllowsTransparency = $true
$hwin.Background = New-Brush '#01000000'                 # casi invisible, pero recibe el clic derecho
$hwin.ShowInTaskbar = $false; $hwin.ShowActivated = $false
$hwin.ResizeMode = 'NoResize'; $hwin.SizeToContent = 'WidthAndHeight'
$hwin.WindowStartupLocation = 'Manual'; $hwin.Left = -3000; $hwin.Top = -3000
$script:HwPanel = New-Object System.Windows.Controls.StackPanel
$script:HwPanel.Margin = New-Thickness 10 6 4 6
$script:HwPanel.Effect = New-Shadow 8 2 0.95
$hwin.Content = $script:HwPanel
$hwin.Add_SourceInitialized({
    $h = (New-Object System.Windows.Interop.WindowInteropHelper($script:HwWindow)).Handle
    [GSNative]::PinToDesktop($h)
})
$hwin.Add_SizeChanged({ Set-HwPosition })
$hwin.Add_PreviewMouseRightButtonDown({ $script:MenuTarget = $null })

# --- menú contextual
function New-MenuItem([string]$header, [scriptblock]$action) {
    $mi = New-Object System.Windows.Controls.MenuItem
    $mi.Header = $header
    if ($action) { $mi.Add_Click($action) }
    return $mi
}
function Set-ConfigValue([string]$key, $value) {
    $script:Cfg[$key] = $value
    Save-Config $script:Cfg
    Update-Shelf
}

function Show-NameDialog([string]$current, [string]$shortcut) {
    $d = New-Object System.Windows.Window
    $d.Title = 'GameShelf - ¿Qué juego es?'
    $d.SizeToContent = 'WidthAndHeight'; $d.ResizeMode = 'NoResize'
    $d.WindowStartupLocation = 'CenterScreen'; $d.Topmost = $true
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = New-Thickness 18 16 18 16
    $t1 = New-Object System.Windows.Controls.TextBlock
    $t1.Text = "Acceso directo: $shortcut"; $t1.Foreground = New-Brush '#FF666666'
    $t2 = New-Object System.Windows.Controls.TextBlock
    $t2.Text = 'Escribí el nombre del juego. Se busca en Steam y, si no está, en Wikipedia.'
    $t2.Margin = New-Thickness 0 8 0 6
    $tb = New-Object System.Windows.Controls.TextBox
    $tb.Text = $current; $tb.Width = 380; $tb.FontSize = 14; $tb.Padding = New-Thickness 4 3 4 3
    $bp = New-Object System.Windows.Controls.StackPanel
    $bp.Orientation = 'Horizontal'; $bp.HorizontalAlignment = 'Right'; $bp.Margin = New-Thickness 0 14 0 0
    $ok = New-Object System.Windows.Controls.Button; $ok.Content = 'Buscar portada'; $ok.IsDefault = $true; $ok.Padding = New-Thickness 12 4 12 4
    $cancel = New-Object System.Windows.Controls.Button; $cancel.Content = 'Cancelar'; $cancel.IsCancel = $true; $cancel.Padding = New-Thickness 12 4 12 4; $cancel.Margin = New-Thickness 8 0 0 0
    $ok.Add_Click({ [System.Windows.Window]::GetWindow($this).DialogResult = $true })
    [void]$bp.Children.Add($ok); [void]$bp.Children.Add($cancel)
    foreach ($c in $t1, $t2, $tb, $bp) { [void]$sp.Children.Add($c) }
    $d.Content = $sp
    $d.Add_ContentRendered({ $tb.Focus(); $tb.SelectAll() }.GetNewClosure())
    if ($d.ShowDialog() -eq $true) { return $tb.Text.Trim() }
    return $null
}

function Set-Forced([string]$key, $value) {
    if ($null -eq $value) { $script:Cfg.forzar.Remove($key) } else { $script:Cfg.forzar[$key] = $value }
    Save-Config $script:Cfg
    Update-Shelf
}

$script:MenuTarget = $null
$menu = New-Object System.Windows.Controls.ContextMenu
$title = New-MenuItem 'GameShelf   ·   Ctrl + arrastrar para mover' $null
$title.IsEnabled = $false
[void]$menu.Items.Add($title)
[void]$menu.Items.Add((New-Object System.Windows.Controls.Separator))

# --- opciones de la caja sobre la que hiciste clic derecho
$miGame = New-MenuItem 'Elegir el juego de esta caja…' {
    $t = $script:MenuTarget; if (-not $t) { return }
    $n = Show-NameDialog $t.Name $t.Key
    if ($n) { Set-Forced $t.Key $n }
}
$miImage = New-MenuItem 'Usar una imagen propia…' {
    $t = $script:MenuTarget; if (-not $t) { return }
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Title = "Portada para $($t.Name)"
    $dlg.Filter = 'Imágenes|*.jpg;*.jpeg;*.png;*.bmp;*.webp|Todos los archivos|*.*'
    if ($dlg.ShowDialog() -eq $true) {
        $dest = Join-Path $CacheDir ('propia_' + (ConvertTo-Key $t.Key) + [IO.Path]::GetExtension($dlg.FileName))
        Copy-Item -LiteralPath $dlg.FileName -Destination $dest -Force
        Set-Forced $t.Key $dest
    }
}
$miLogo = New-MenuItem 'Usar un logo propio…' {
    $t = $script:MenuTarget; if (-not $t) { return }
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Title = "Logo para $($t.Name) (ideal: PNG con fondo transparente)"
    $dlg.Filter = 'Imágenes|*.png;*.webp;*.jpg;*.jpeg;*.bmp|Todos los archivos|*.*'
    if ($dlg.ShowDialog() -eq $true) {
        $dest = Join-Path $CacheDir ('propia_logo_' + (ConvertTo-Key $t.WebName) + [IO.Path]::GetExtension($dlg.FileName))
        Copy-Item -LiteralPath $dlg.FileName -Destination $dest -Force
        $script:Cfg.logos[$t.WebName] = $dest
        Save-Config $script:Cfg; Update-Shelf
    }
}
$miReset = New-MenuItem 'Volver a la detección automática' {
    $t = $script:MenuTarget; if (-not $t) { return }
    foreach ($k in @($script:Cfg.logos.Keys)) { if ((ConvertTo-Key $k) -eq (ConvertTo-Key $t.WebName)) { $script:Cfg.logos.Remove($k) } }
    Set-Forced $t.Key $null
}
$miHide = New-MenuItem 'Quitar del estante' {
    $t = $script:MenuTarget; if (-not $t) { return }
    $script:Cfg.excluir = @($script:Cfg.excluir) + $t.Key
    Save-Config $script:Cfg; Update-Shelf
}
$sepGame = New-Object System.Windows.Controls.Separator
foreach ($m in $miGame, $miImage, $miLogo, $miReset, $miHide, $sepGame) { [void]$menu.Items.Add($m) }
$menu.Add_Opened({
    $t = $script:MenuTarget
    $vis = if ($t) { 'Visible' } else { 'Collapsed' }
    foreach ($m in $miGame, $miImage, $miLogo, $miReset, $miHide, $sepGame) { $m.Visibility = $vis }
    if ($t) {
        $title.Header = "$($t.Name)   ·   Ctrl + arrastrar para mover"
        $miReset.IsEnabled = $script:Cfg.forzar.Contains($t.Key) -or @($script:Cfg.logos.Keys | Where-Object { (ConvertTo-Key $_) -eq (ConvertTo-Key $t.WebName) }).Count -gt 0
    } else { $title.Header = 'GameShelf   ·   Ctrl + arrastrar para mover' }
})
[void]$menu.Items.Add((New-MenuItem 'Actualizar ahora' { Update-Shelf -Force }))
[void]$menu.Items.Add((New-MenuItem 'Volver a descargar portadas' {
    Get-ChildItem -LiteralPath $CacheDir -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notlike 'propia_*' } | Remove-Item -Force -ErrorAction SilentlyContinue
    Update-Shelf -Force
}))
[void]$menu.Items.Add((New-Object System.Windows.Controls.Separator))
[void]$menu.Items.Add((New-MenuItem 'Vista previa (video) sí / no' { Set-ConfigValue 'vistaPrevia' (-not $script:Cfg.vistaPrevia) }))
[void]$menu.Items.Add((New-MenuItem 'Centrar arriba' { $script:Cfg.alineacion = 'centro-arriba'; Save-Config $script:Cfg; Update-Shelf }))
[void]$menu.Items.Add((New-MenuItem 'Más transparencia'  { Set-ConfigValue 'opacidad' ([Math]::Round([Math]::Max(0.2, [double]$script:Cfg.opacidad - 0.1), 2)) }))
[void]$menu.Items.Add((New-MenuItem 'Menos transparencia' { Set-ConfigValue 'opacidad' ([Math]::Round([Math]::Min(1.0, [double]$script:Cfg.opacidad + 0.1), 2)) }))
[void]$menu.Items.Add((New-MenuItem 'Cajas más grandes' { Set-ConfigValue 'anchoPortada' ([int]$script:Cfg.anchoPortada + 8) }))
[void]$menu.Items.Add((New-MenuItem 'Cajas más chicas'  { Set-ConfigValue 'anchoPortada' ([int]$script:Cfg.anchoPortada - 8) }))
[void]$menu.Items.Add((New-MenuItem 'Más columnas'      { Set-ConfigValue 'columnas' ([int]$script:Cfg.columnas + 1) }))
[void]$menu.Items.Add((New-MenuItem 'Menos columnas'    { Set-ConfigValue 'columnas' ([Math]::Max(1, [int]$script:Cfg.columnas - 1)) }))
$miLabel = New-MenuItem 'Nombre: logo / texto / ninguno' {
    $next = switch ($script:Cfg.etiqueta) { 'logo' { 'texto' } 'texto' { 'ninguna' } default { 'logo' } }
    Set-ConfigValue 'etiqueta' $next
}
[void]$menu.Items.Add($miLabel)
[void]$menu.Items.Add((New-MenuItem 'Franja "PC DVD-ROM" sí / no' { Set-ConfigValue 'bandaSuperior' (-not $script:Cfg.bandaSuperior) }))
[void]$menu.Items.Add((New-Object System.Windows.Controls.Separator))
[void]$menu.Items.Add((New-MenuItem 'Panel de hardware sí / no' { Set-ConfigValue 'panelHardware' (-not $script:Cfg.panelHardware) }))
[void]$menu.Items.Add((New-MenuItem 'Volver a detectar el hardware' {
    $script:Cfg.hardware = [ordered]@{}
    Get-ChildItem -LiteralPath $LogoDir -Filter '*.none' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    Save-Config $script:Cfg; Update-Shelf
}))
[void]$menu.Items.Add((New-MenuItem 'Mostrar / ocultar íconos del escritorio' { [GSNative]::ToggleDesktopIcons() }))
$miAuto = New-MenuItem 'Iniciar con Windows' {
    param($s, $e)
    Set-Autostart ([bool]$s.IsChecked)
}
$miAuto.IsCheckable = $true
$miAuto.IsChecked = Test-Path -LiteralPath $StartupLnk
[void]$menu.Items.Add($miAuto)
[void]$menu.Items.Add((New-MenuItem 'Editar configuración…' { Save-Config $script:Cfg; Start-Process notepad.exe -ArgumentList "`"$ConfigPath`"" }))
[void]$menu.Items.Add((New-MenuItem 'Abrir carpeta de portadas' { Start-Process explorer.exe -ArgumentList "`"$CacheDir`"" }))
[void]$menu.Items.Add((New-Object System.Windows.Controls.Separator))
[void]$menu.Items.Add((New-MenuItem 'Salir' { $script:Window.Close() }))
$win.ContextMenu = $menu
$hwin.ContextMenu = $menu
$win.Add_PreviewMouseRightButtonDown({ $script:MenuTarget = $null })   # se completa en la caja (evento hijo)

$script:MouseHook = [System.Windows.Interop.HwndSourceHook] {
    param([IntPtr]$hwnd, [int]$msg, [IntPtr]$wParam, [IntPtr]$lParam, [ref]$handled)
    if ($msg -eq 0x0201) { $script:CtrlAtDown = (($wParam.ToInt64() -band 0x0008) -ne 0) }    # WM_LBUTTONDOWN + MK_CONTROL
    return [IntPtr]::Zero
}
$win.Add_SourceInitialized({
    $h = (New-Object System.Windows.Interop.WindowInteropHelper($script:Window)).Handle
    [GSNative]::PinToDesktop($h)
    try { [System.Windows.Interop.HwndSource]::FromHwnd($h).AddHook($script:MouseHook) } catch { Write-Log "No pude leer Ctrl del clic: $_" }
})
$win.Add_Activated({
    $h = (New-Object System.Windows.Interop.WindowInteropHelper($script:Window)).Handle
    [GSNative]::SendToBottom($h)
})

# vigila el escritorio: si agregás o borrás un juego, el estante se actualiza solo
$script:Timer = New-Object System.Windows.Threading.DispatcherTimer
$script:Timer.Interval = [TimeSpan]::FromSeconds(3)
$script:Timer.Add_Tick({
    try {
        $cs = Get-FileStamp $ConfigPath
        $ds = Get-FileStamp $EstantePath
        if ($cs -ne $script:CfgStamp -or $ds -ne $script:DataStamp) { Update-Shelf; return }   # cambió la configuración o terminó una preparación
        if (-not $script:Data -or $script:Data.signature -ne (Get-DesktopSignature $script:Cfg)) { Start-Prep }   # cambió el escritorio
    } catch {}
})
$script:HoverTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:HoverTimer.Interval = [TimeSpan]::FromSeconds([Math]::Max(1, [double]$script:Cfg.demoraVistaPrevia))
$script:HoverTimer.Add_Tick({
    $script:HoverTimer.Stop()
    if ($script:Cfg.vistaPrevia -and $script:HoverTarget) { try { Start-Preview $script:HoverTarget } catch { Write-Log "Vista previa: $_" } }
})

try {
    if (Test-Path -LiteralPath $StartupLnk) {
        $old = (New-Object -ComObject WScript.Shell).CreateShortcut($StartupLnk)
        $want = (Get-HiddenLaunch).Exe
        if ($old.TargetPath -ne $want -or $old.Arguments -notmatch [regex]::Escape($ScriptPath)) { Set-Autostart $true; Write-Log 'Inicio automático actualizado (sin ventana)' }
    }
    $menuLnk = Join-Path ([Environment]::GetFolderPath('Programs')) 'GameShelf.lnk'
    $needMenu = -not (Test-Path -LiteralPath $menuLnk)
    if (-not $needMenu) { $m = (New-Object -ComObject WScript.Shell).CreateShortcut($menuLnk); $needMenu = $m.TargetPath -ne (Get-HiddenLaunch).Exe }
    if ($needMenu) { Set-GSShortcut $menuLnk }
} catch { Write-Log "No pude crear los accesos de inicio: $_" }

Update-Shelf
$script:Timer.Start()
Write-Log 'GameShelf iniciado'
[void]$win.ShowDialog()
$script:Timer.Stop()
try { $script:Mutex.ReleaseMutex() } catch {}
