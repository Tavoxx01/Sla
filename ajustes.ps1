$ErrorActionPreference = 'SilentlyContinue'

$pasta = Join-Path $env:LOCALAPPDATA 'CloudPC'
New-Item -ItemType Directory -Force -Path $pasta | Out-Null

$img = Join-Path $pasta 'wallpaper.png'
Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/Tavoxx01/Sla/refs/heads/main/Gatito.png' -OutFile $img -UseBasicParsing

$reg = 'HKCU:\Control Panel\Desktop'
Set-ItemProperty $reg -Name Wallpaper -Value $img
Set-ItemProperty $reg -Name WallpaperStyle -Value '2'
Set-ItemProperty $reg -Name TileWallpaper -Value '0'

Add-Type -TypeDefinition @"
using System.Runtime.InteropServices;
public static class wp { [DllImport("user32.dll", CharSet=CharSet.Auto)] public static extern bool SystemParametersInfo(int a, int b, string c, int d); }
"@
[wp]::SystemParametersInfo(20, 0, $img, 3) | Out-Null

$desk = [Environment]::GetFolderPath('Desktop')
$ws = New-Object -ComObject WScript.Shell

function atalho($caminho, $alvo) {
    $l = $ws.CreateShortcut($caminho)
    $l.TargetPath = $alvo
    $l.IconLocation = "$alvo,0"
    $l.Save()
}

$steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam').SteamExe
if ($steam) { $steam = $steam -replace '/', '\' }
if (-not $steam -or -not (Test-Path $steam)) { $steam = "${env:ProgramFiles(x86)}\Steam\steam.exe" }

$chrome = @(
    "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
    "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
    "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1

$specs = "$env:SystemRoot\System32\msinfo32.exe"
$explorer = "$env:SystemRoot\explorer.exe"

atalho (Join-Path $desk 'Steam.lnk') $steam
if ($chrome) { atalho (Join-Path $desk 'Google Chrome.lnk') $chrome }
atalho (Join-Path $desk 'Especificacoes do PC.lnk') $specs
atalho (Join-Path $pasta 'Explorador.lnk') $explorer

$manter = 'Steam.lnk', 'Google Chrome.lnk', 'Especificacoes do PC.lnk'
$oculto = Join-Path $env:USERPROFILE 'Desktop_oculto'
New-Item -ItemType Directory -Force -Path $oculto | Out-Null
Get-ChildItem -LiteralPath $desk | Where-Object { $manter -notcontains $_.Name } | ForEach-Object {
    Move-Item -LiteralPath $_.FullName -Destination $oculto -Force
}

function fixar($caminho) {
    $shell = New-Object -ComObject Shell.Application
    $pasta_lnk = $shell.Namespace((Split-Path $caminho))
    $item = $pasta_lnk.ParseName((Split-Path $caminho -Leaf))
    $verbo = $item.Verbs() | Where-Object {
        $n = $_.Name -replace '&', ''
        $n -match '(?i)(fixar|pin).*(barra|taskbar)'
    } | Select-Object -First 1
    if ($verbo) { $verbo.DoIt() }
}

fixar (Join-Path $pasta 'Explorador.lnk')
fixar (Join-Path $desk 'Steam.lnk')
if ($chrome) { fixar (Join-Path $desk 'Google Chrome.lnk') }

$info = @(
    '==========================================',
    '              CLOUD PC INFO',
    '==========================================',
    '',
    "COMPUTADOR: $env:COMPUTERNAME",
    "USUARIO: $env:USERNAME",
    "SISTEMA: $((Get-CimInstance Win32_OperatingSystem).Caption)",
    "CPU: $((Get-CimInstance Win32_Processor | Select-Object -First 1).Name)",
    "RAM: $([math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory/1GB,2)) GB",
    "DISCO C LIVRE: $([math]::Round((Get-PSDrive C).Free/1GB,2)) GB",
    "DATA: $(Get-Date -Format 'dd/MM/yyyy HH:mm')"
)
$info | Set-Content -Path (Join-Path $pasta 'CloudPC_INFO.txt') -Encoding UTF8
