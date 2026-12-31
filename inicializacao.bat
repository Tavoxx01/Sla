@echo off
setlocal EnableExtensions DisableDelayedExpansion
title Cloud PC - Inicializacao

rem Este BAT e autocontido: o PowerShell fica abaixo dos marcadores.
rem Restaurar backup: inicializacao.bat -Restore -BackupId <id>
set "CPC_SELF=%~f0"
set "CPC_PAYLOAD=%TEMP%\CloudPC-init-%RANDOM%-%RANDOM%.ps1"
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$src=[IO.File]::ReadAllLines($env:CPC_SELF); $b=[Array]::IndexOf($src,'#--CLOUDPC-PS-BEGIN--'); $e=[Array]::IndexOf($src,'#--CLOUDPC-PS-END--'); if($b -lt 0 -or $e -le $b){Write-Error 'Marcadores do PowerShell ausentes ou invalidos.'; exit 2}; $body=$src[($b+1)..($e-1)]; [IO.File]::WriteAllLines($env:CPC_PAYLOAD,$body,[Text.UTF8Encoding]::new($false))"
if errorlevel 1 (
  echo ERRO: nao foi possivel extrair o PowerShell embutido.
  exit /b 2
)
if not exist "%CPC_PAYLOAD%" (
  echo ERRO: arquivo temporario do PowerShell nao foi criado.
  exit /b 2
)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%CPC_PAYLOAD%" %*
set "CPC_RC=%ERRORLEVEL%"
del /f /q "%CPC_PAYLOAD%" >nul 2>&1
exit /b %CPC_RC%

#--CLOUDPC-PS-BEGIN--
param(
    [switch]$Restore,
    [string]$BackupId
)
$ErrorActionPreference = 'Stop'
$script:Errors = [System.Collections.Generic.List[string]]::new()
$script:Warnings = [System.Collections.Generic.List[string]]::new()
$script:BackupBase = Join-Path $env:LOCALAPPDATA 'CloudPC\DesktopBackups'
$script:Manifest = $null
$script:ManifestPath = $null
$script:PolicyKey = 'HKCU:\Software\Policies\Microsoft\Windows\Explorer'
$script:TaskbarPolicyValue = 'StartLayoutFile'

function Add-Problem([string]$Message) {
    [void]$script:Errors.Add($Message)
    Write-Host "ERRO: $Message" -ForegroundColor Red
}
function Add-Warning([string]$Message) {
    [void]$script:Warnings.Add($Message)
    Write-Host "AVISO: $Message" -ForegroundColor Yellow
}
function Save-Manifest {
    if ($script:Manifest -and $script:ManifestPath) {
        $json = $script:Manifest | ConvertTo-Json -Depth 8
        $temp = $script:ManifestPath + '.' + [Guid]::NewGuid().ToString('N') + '.tmp'
        try {
            [IO.File]::WriteAllText($temp, $json, [Text.UTF8Encoding]::new($false))
            if ([IO.File]::Exists($script:ManifestPath)) { [IO.File]::Replace($temp, $script:ManifestPath, $null) }
            else { [IO.File]::Move($temp, $script:ManifestPath) }
        } finally { if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) } }
    }
}
function Get-DesktopFolders {
    $user = [Environment]::GetFolderPath([Environment+SpecialFolder]::DesktopDirectory)
    $common = [Environment]::GetFolderPath([Environment+SpecialFolder]::CommonDesktopDirectory)
    $list = @()
    if (-not [string]::IsNullOrWhiteSpace($user)) { $list += [pscustomobject]@{ Name='User'; Path=[IO.Path]::GetFullPath($user) } }
    if (-not [string]::IsNullOrWhiteSpace($common) -and ($common -ne $user)) { $list += [pscustomobject]@{ Name='Public'; Path=[IO.Path]::GetFullPath($common) } }
    return $list
}
function New-BackupSet {
    New-Item -ItemType Directory -Path $script:BackupBase -Force | Out-Null
    $id = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,8)
    $root = Join-Path $script:BackupBase $id
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    foreach ($scope in @('User','Public')) { New-Item -ItemType Directory -Path (Join-Path $root $scope) -Force | Out-Null }
    $script:ManifestPath = Join-Path $root 'manifest.json'
    $script:Manifest = [ordered]@{
        Schema = 1; BackupId = $id; CreatedUtc = [DateTime]::UtcNow.ToString('o')
        BackupRoot = $root; Entries = [System.Collections.Generic.List[object]]::new(); GeneratedShortcuts = [System.Collections.Generic.List[object]]::new(); RegistrySettings = $null; TaskbarPolicy = [ordered]@{ Applied = $false; XmlPath = $null }
    }
    Save-Manifest
    Write-Host "Backup reversivel: $root"
    return $root
}
function Get-DesktopRegistrySettings {
    $advanced = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    $newPanel = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel'
    $classic = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\ClassicStartMenu'
    $settings = [System.Collections.Generic.List[object]]::new()
    $settings.Add([pscustomobject]@{ Path=$advanced; Name='HideIcons'; AppliedValue=0 })
    $desktop = 'HKCU:\Control Panel\Desktop'
    foreach ($name in @('Wallpaper','WallpaperStyle','TileWallpaper')) { $settings.Add([pscustomobject]@{ Path=$desktop; Name=$name; AppliedValue=$null }) }
    $virtualIds = @(
        '{645FF040-5081-101B-9F08-00AA002F954E}', # Recycle Bin
        '{20D04FE0-3AEA-1069-A2D8-08002B30309D}', # This PC
        '{F02C1A0D-BE21-4350-88B0-7367FC96EF3C}', # Network
        '{59031a47-3f72-44a7-89c5-5595fe6b30ee}', # User files
        '{5399E694-6CE5-4D6C-8FCE-1D8870FDCBA0}'  # Control Panel
    )
    foreach ($path in @($newPanel,$classic)) {
        foreach ($id in $virtualIds) { $settings.Add([pscustomobject]@{ Path=$path; Name=$id; AppliedValue=1 }) }
    }
    return $settings.ToArray()
}
function Apply-DesktopRegistrySettings {
    $cloudDir = Join-Path $env:LOCALAPPDATA 'CloudPC'
    New-Item -ItemType Directory -Path $cloudDir -Force | Out-Null
    $statePath = Join-Path $cloudDir 'desktop-settings-state.json'
    $state = $null
    if (Test-Path -LiteralPath $statePath -PathType Leaf) {
        try { $state = @(Get-Content -LiteralPath $statePath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop) }
        catch { Add-Problem "respaldo de configuracoes do Desktop invalido; valores nao alterados: $($_.Exception.Message)"; return }
    } else {
        $stateList = [System.Collections.Generic.List[object]]::new()
        foreach ($spec in (Get-DesktopRegistrySettings)) {
            $existed = $false; $originalValue = $null; $originalKind = $null
            try {
                $key = Get-Item -LiteralPath $spec.Path -ErrorAction Stop
                if ($key.GetValueNames() -contains $spec.Name) {
                    $existed = $true
                    $originalValue = $key.GetValue($spec.Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                    $originalKind = [string]$key.GetValueKind($spec.Name)
                }
            } catch {}
            $stateList.Add([pscustomobject]@{ Path=$spec.Path; Name=$spec.Name; Existed=$existed; OriginalValue=$originalValue; OriginalKind=$originalKind; AppliedValue=$spec.AppliedValue })
        }
        $state = $stateList.ToArray()
        # Write baseline first, so interruption cannot leave settings changed without a reversible record.
        [IO.File]::WriteAllText($statePath, ($state | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))
    }
    $script:Manifest.RegistrySettings = $state
    Save-Manifest
    foreach ($setting in $state) {
        if ($null -eq $setting.AppliedValue) { continue }
        try {
            New-Item -Path ([string]$setting.Path) -Force -ErrorAction Stop | Out-Null
            New-ItemProperty -LiteralPath ([string]$setting.Path) -Name ([string]$setting.Name) -PropertyType DWord -Value ([int]$setting.AppliedValue) -Force -ErrorAction Stop | Out-Null
        } catch { Add-Problem "nao foi possivel ajustar registro do Desktop $($setting.Name): $($_.Exception.Message)" }
    }
    Write-Host 'Arquivos/atalhos do Desktop habilitados; icones virtuais padrao ocultados. Tema escuro nao foi alterado.'
}
function Restore-DesktopRegistrySettings($Settings) {
    if (-not $Settings) { return }
    foreach ($setting in @($Settings)) {
        if ($null -eq $setting.AppliedValue) { continue }
        try {
            $key = Get-Item -LiteralPath ([string]$setting.Path) -ErrorAction SilentlyContinue
            $hasCurrent = $key -and ($key.GetValueNames() -contains [string]$setting.Name)
            if (-not $hasCurrent) { Add-Warning "configuracao $($setting.Name) mudou/foi removida depois; nao alterei ao restaurar."; continue }
            $current = $key.GetValue([string]$setting.Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            if ([string]$current -ne [string]$setting.AppliedValue) { Add-Warning "configuracao $($setting.Name) foi alterada depois; preservei o valor atual."; continue }
            if ($setting.Existed) {
                $kind = [Microsoft.Win32.RegistryValueKind]([string]$setting.OriginalKind)
                New-ItemProperty -LiteralPath ([string]$setting.Path) -Name ([string]$setting.Name) -PropertyType $kind -Value $setting.OriginalValue -Force -ErrorAction Stop | Out-Null
            } else {
                Remove-ItemProperty -LiteralPath ([string]$setting.Path) -Name ([string]$setting.Name) -ErrorAction Stop
            }
            Write-Host "Configuracao restaurada: $($setting.Name)"
        } catch { Add-Problem "falha ao restaurar registro do Desktop $($setting.Name): $($_.Exception.Message)" }
    }
}
function Backup-DesktopItems([string]$Root) {
    foreach ($folder in (Get-DesktopFolders)) {
        if (-not (Test-Path -LiteralPath $folder.Path -PathType Container)) {
            Add-Warning "Desktop $($folder.Name) indisponivel: $($folder.Path)"
            continue
        }
        $destDir = Join-Path $Root $folder.Name
        try {
            $items = @(Get-ChildItem -LiteralPath $folder.Path -Force -ErrorAction Stop)
        } catch {
            Add-Problem "nao foi possivel listar $($folder.Name) ($($folder.Path)): $($_.Exception.Message)"
            continue
        }
        foreach ($item in $items) {
            $dest = Join-Path $destDir $item.Name
            $record = [ordered]@{ Scope=$folder.Name; Source=$item.FullName; Backup=$dest; Moved=$false; Error=$null }
            [void]$script:Manifest.Entries.Add($record)
            try {
                # Grave intencao antes do movimento; em caso de falha no update, Restore infere pelos caminhos.
                Save-Manifest
                if (Test-Path -LiteralPath $dest) { throw "destino de backup ja existe: $dest" }
                if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'item reparse point/junction ignorado para nao seguir o alvo; original preservado' }
                $sourceVolume = [IO.Path]::GetPathRoot($item.FullName)
                $backupVolume = [IO.Path]::GetPathRoot($destDir)
                if (-not [string]::Equals($sourceVolume,$backupVolume,[StringComparison]::OrdinalIgnoreCase)) { throw "backup em outro volume ($backupVolume); item mantido no Desktop para evitar copia/movimento nao atomico" }
                # Mesmo volume: renomeia o item de primeiro nivel; nao percorre nem segue reparse points.
                Move-Item -LiteralPath $item.FullName -Destination $dest -ErrorAction Stop
                $record.Moved = $true
                Save-Manifest
                Write-Host "Salvo no backup: $($item.Name) [$($folder.Name)]"
            } catch {
                $record.Error = $_.Exception.Message
                try { Save-Manifest } catch { Add-Problem "manifesto nao atualizado: $($_.Exception.Message)" }
                Add-Problem "nao foi possivel guardar '$($item.FullName)': $($_.Exception.Message)"
            }
        }
    }
}
function Find-Executable([string]$Name) {
    $candidates = [System.Collections.Generic.List[string]]::new()
    if ($Name -eq 'Chrome') {
        foreach ($base in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:LOCALAPPDATA)) {
            if ($base) { $candidates.Add((Join-Path $base 'Google\Chrome\Application\chrome.exe')) }
        }
        foreach ($key in @('HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe','HKLM:\Software\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe','HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe')) {
            try { $v=(Get-ItemProperty -LiteralPath $key -Name '(default)' -ErrorAction Stop).'(default)'; if ($v) { $candidates.Add([string]$v) } } catch {}
        }
    } elseif ($Name -eq 'Steam') {
        foreach ($key in @('HKCU:\Software\Valve\Steam','HKLM:\Software\Valve\Steam','HKLM:\Software\WOW6432Node\Valve\Steam')) {
            try { $p=Get-ItemProperty -LiteralPath $key -ErrorAction Stop; foreach ($prop in @('SteamExe','InstallPath','SteamPath')) { if ($p.$prop) { if ($prop -eq 'SteamExe') { $candidates.Add([string]$p.$prop) } else { $candidates.Add((Join-Path ([string]$p.$prop) 'steam.exe')) } } } } catch {}
        }
        foreach ($base in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) { if ($base) { $candidates.Add((Join-Path $base 'Steam\steam.exe')) } }
    }
    foreach ($candidate in ($candidates | Select-Object -Unique)) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return (Get-Item -LiteralPath $candidate).FullName }
    }
    return $null
}
function New-DesktopShortcut([string]$Desktop, [string]$Name, [string]$Target, [string]$Arguments='') {
    $path = Join-Path $Desktop ($Name + '.lnk')
    if (Test-Path -LiteralPath $path) { throw "atalho ja existe; recusando sobrescrita: $path" }
    $tempPath = Join-Path $Desktop ('.CloudPC-' + [Guid]::NewGuid().ToString('N') + '.lnk')
    try {
        $shell = New-Object -ComObject WScript.Shell
        $shortcut = $shell.CreateShortcut($tempPath)
        $shortcut.TargetPath = $Target
        if ($Arguments) { $shortcut.Arguments = $Arguments }
        $shortcut.WorkingDirectory = Split-Path -Parent $Target
        $shortcut.IconLocation = "$Target,0"
        $shortcut.Save()
        if (Test-Path -LiteralPath $path) { throw "atalho criado por outro processo; nao sobrescrevi: $path" }
        [IO.File]::Move($tempPath, $path) # Move sem replace; corrida nao sobrescreve dado alheio.
        return $path
    } finally { if ([IO.File]::Exists($tempPath)) { [IO.File]::Delete($tempPath) } }
}
function Register-GeneratedShortcut([string]$Path) {
    $hash = $null
    try {
        $hash = (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash
        [void]$script:Manifest.GeneratedShortcuts.Add([pscustomobject]@{ Path=[IO.Path]::GetFullPath($Path); SHA256=$hash })
        Save-Manifest
        return $true
    } catch {
        Add-Problem "atalho criado, mas nao consegui registra-lo para restauracao segura: $($_.Exception.Message)"
        try {
            if ($hash -and (Test-Path -LiteralPath $Path -PathType Leaf) -and (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -eq $hash) { Remove-Item -LiteralPath $Path -Force -ErrorAction Stop; Add-Warning 'atalho temporario removido porque nao foi possivel salvar sua referencia reversivel.' }
        } catch { Add-Problem "nao consegui limpar atalho sem manifesto; confira manualmente: $Path" }
        return $false
    }
}
function Set-ManifestRegistryAppliedValue([string]$Path, [string]$Name, $Value) {
    foreach ($setting in @($script:Manifest.RegistrySettings)) {
        if ([string]::Equals([string]$setting.Path,$Path,[StringComparison]::OrdinalIgnoreCase) -and [string]::Equals([string]$setting.Name,$Name,[StringComparison]::OrdinalIgnoreCase)) {
            $setting.AppliedValue = $Value
            Save-Manifest
            return
        }
    }
    throw "registro sem snapshot reversivel: $Name"
}
function Set-Wallpaper {
    $uri = 'https://raw.githubusercontent.com/Tavoxx01/Sla/refs/heads/main/Gatito.png'
    $folder = Join-Path $env:LOCALAPPDATA 'CloudPC'
    $target = $null
    $temp = $null
    try {
        New-Item -ItemType Directory -Path $folder -Force -ErrorAction Stop | Out-Null
        $temp = Join-Path $folder ('Gatito.' + [Guid]::NewGuid().ToString('N') + '.download')
        try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}
        Invoke-WebRequest -Uri $uri -OutFile $temp -UseBasicParsing -TimeoutSec 45 -ErrorAction Stop
        $bytes = [IO.File]::ReadAllBytes($temp)
        $signature = @(137,80,78,71,13,10,26,10)
        if ($bytes.Length -lt 24) { throw 'arquivo muito pequeno para um PNG valido' }
        for ($i=0; $i -lt $signature.Count; $i++) { if ($bytes[$i] -ne $signature[$i]) { throw 'resposta nao tem assinatura PNG (possivel pagina de erro)' } }
        if ([Text.Encoding]::ASCII.GetString($bytes,12,4) -ne 'IHDR') { throw 'cabecalho IHDR PNG ausente' }
        $contentHash = (Get-FileHash -LiteralPath $temp -Algorithm SHA256 -ErrorAction Stop).Hash
        $target = Join-Path $folder ('Gatito-' + $contentHash.Substring(0,16) + '.png')
        if (Test-Path -LiteralPath $target -PathType Leaf) {
            if ((Get-FileHash -LiteralPath $target -Algorithm SHA256 -ErrorAction Stop).Hash -ne $contentHash) { $target = Join-Path $folder ('Gatito-' + $contentHash.Substring(0,16) + '-' + [Guid]::NewGuid().ToString('N') + '.png'); Move-Item -LiteralPath $temp -Destination $target -ErrorAction Stop }
        } else { Move-Item -LiteralPath $temp -Destination $target -ErrorAction Stop }
        foreach ($name in @('Wallpaper','WallpaperStyle','TileWallpaper')) {
            if (-not (@($script:Manifest.RegistrySettings) | Where-Object { $_.Path -eq 'HKCU:\Control Panel\Desktop' -and $_.Name -eq $name })) { throw "snapshot reversivel ausente para $name; registro do wallpaper preservado." }
        }
        Set-ManifestRegistryAppliedValue 'HKCU:\Control Panel\Desktop' 'Wallpaper' $target
        Set-ItemProperty -Path 'HKCU:\Control Panel\Desktop' -Name Wallpaper -Value $target -ErrorAction Stop
        Set-ManifestRegistryAppliedValue 'HKCU:\Control Panel\Desktop' 'WallpaperStyle' '2'
        Set-ItemProperty -Path 'HKCU:\Control Panel\Desktop' -Name WallpaperStyle -Value '2' -ErrorAction Stop
        Set-ManifestRegistryAppliedValue 'HKCU:\Control Panel\Desktop' 'TileWallpaper' '0'
        Set-ItemProperty -Path 'HKCU:\Control Panel\Desktop' -Name TileWallpaper -Value '0' -ErrorAction Stop
        $apiSource = @'
using System;
using System.Runtime.InteropServices;
public static class CloudPcWallpaperApi {
  [DllImport("user32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
  public static extern bool SystemParametersInfo(uint action, uint param, string value, uint flags);
}
'@
        Add-Type -TypeDefinition $apiSource -ErrorAction Stop
        if (-not [CloudPcWallpaperApi]::SystemParametersInfo(20,0,$target,3)) { Add-Warning 'Wallpaper salvo e configurado no registro, mas o Windows nao confirmou a atualizacao visual da sessao.' }
        Write-Host "Wallpaper Gatito validado e aplicado: $target"
    } catch {
        Add-Problem "wallpaper nao aplicado: $($_.Exception.Message)"
    } finally {
        if ($temp -and (Test-Path -LiteralPath $temp)) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
    }
}
function Apply-TaskbarXml([string]$ChromeLink, [string]$SteamLink, [string]$Root) {
    $xmlFolder = Join-Path $env:LOCALAPPDATA 'CloudPC'
    $escChrome = [Security.SecurityElement]::Escape($ChromeLink)
    $escSteam = [Security.SecurityElement]::Escape($SteamLink)
    $xml = @"
<?xml version="1.0" encoding="utf-8"?>
<LayoutModificationTemplate xmlns="http://schemas.microsoft.com/Start/2014/LayoutModification" xmlns:defaultlayout="http://schemas.microsoft.com/Start/2014/FullDefaultLayout" xmlns:start="http://schemas.microsoft.com/Start/2014/StartLayout" xmlns:taskbar="http://schemas.microsoft.com/Start/2014/TaskbarLayout" Version="1">
  <CustomTaskbarLayoutCollection PinListPlacement="Replace">
    <defaultlayout:TaskbarLayout>
      <taskbar:TaskbarPinList>
        <taskbar:DesktopApp DesktopApplicationLinkPath="$escChrome" />
        <taskbar:DesktopApp DesktopApplicationID="Microsoft.Windows.Explorer" />
        <taskbar:DesktopApp DesktopApplicationLinkPath="$escSteam" />
      </taskbar:TaskbarPinList>
    </defaultlayout:TaskbarLayout>
  </CustomTaskbarLayoutCollection>
</LayoutModificationTemplate>
"@
    try {
        [xml]$parsed = $xml
        New-Item -ItemType Directory -Path $xmlFolder -Force -ErrorAction Stop | Out-Null
        $sha = [Security.Cryptography.SHA256]::Create()
        try { $xmlHash = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($xml)))).Replace('-','') } finally { $sha.Dispose() }
        $xmlPath = Join-Path $xmlFolder ('TaskbarLayout-' + $xmlHash + '.xml')
        if (Test-Path -LiteralPath $xmlPath -PathType Leaf) {
            if ([IO.File]::ReadAllText($xmlPath) -cne $xml) { throw 'arquivo de layout existente diverge; nao sobrescrevi.' }
        } else {
            $xmlTemp = $xmlPath + '.' + [Guid]::NewGuid().ToString('N') + '.tmp'
            try { [IO.File]::WriteAllText($xmlTemp, $xml, [Text.UTF8Encoding]::new($false)); [IO.File]::Move($xmlTemp, $xmlPath) }
            finally { if ([IO.File]::Exists($xmlTemp)) { [IO.File]::Delete($xmlTemp) } }
        }
        # Start Layout e uma politica oficial de utilizador; nao sobrescreve politica local/organizacional preexistente.
        $existing = $null
        try { $existing = (Get-ItemProperty -LiteralPath $script:PolicyKey -Name $script:TaskbarPolicyValue -ErrorAction Stop).StartLayoutFile } catch {}
        $policyObject = $null
        try { $policyObject = Get-ItemProperty -LiteralPath $script:PolicyKey -ErrorAction Stop } catch {}
        $machinePolicy = $null
        try { $machinePolicy = Get-ItemProperty -LiteralPath 'HKLM:\Software\Policies\Microsoft\Windows\Explorer' -ErrorAction Stop } catch {}
        $hasUserPolicy = $policyObject -and (($policyObject.PSObject.Properties.Name -contains $script:TaskbarPolicyValue) -or ($policyObject.PSObject.Properties.Name -contains 'LockedStartLayout'))
        $hasMachinePolicy = $machinePolicy -and (($machinePolicy.PSObject.Properties.Name -contains $script:TaskbarPolicyValue) -or ($machinePolicy.PSObject.Properties.Name -contains 'LockedStartLayout'))
        if ($hasUserPolicy -or $hasMachinePolicy) {
            Add-Warning "politica de layout preexistente ($existing); XML foi salvo, mas nao sobrescrevi politica local/organizacional."
            return
        }
        New-Item -Path $script:PolicyKey -Force | Out-Null
        try {
            New-ItemProperty -LiteralPath $script:PolicyKey -Name $script:TaskbarPolicyValue -PropertyType ExpandString -Value $xmlPath -Force -ErrorAction Stop | Out-Null
            New-ItemProperty -LiteralPath $script:PolicyKey -Name 'LockedStartLayout' -PropertyType DWord -Value 1 -Force -ErrorAction Stop | Out-Null
        } catch {
            try { Remove-ItemProperty -LiteralPath $script:PolicyKey -Name $script:TaskbarPolicyValue -ErrorAction SilentlyContinue } catch {}
            try { Remove-ItemProperty -LiteralPath $script:PolicyKey -Name 'LockedStartLayout' -ErrorAction SilentlyContinue } catch {}
            throw
        }
        $script:Manifest.TaskbarPolicy.Applied = $true
        $script:Manifest.TaskbarPolicy.XmlPath = $xmlPath
        $script:Manifest.TaskbarPolicy.RegistryKey = $script:PolicyKey
        $script:Manifest.TaskbarPolicy.RegistryValue = $script:TaskbarPolicyValue
        $script:Manifest.TaskbarPolicy.LockValue = 'LockedStartLayout'
        Save-Manifest
        Write-Host 'Politica XML da barra configurada: Chrome, Explorer, Steam (aplica no proximo logon/ciclo de politica).'
        Add-Warning 'PinListPlacement=Replace remove pins padrao. A politica Start Layout pode restringir alteracoes no Iniciar; -Restore remove so os valores que este script criou. Sem reiniciar Explorer.'
    } catch {
        Add-Problem "nao foi possivel configurar XML/politica da barra: $($_.Exception.Message)"
        Add-Warning 'A aplicacao da politica pode falhar por permissoes, edicao/versao do Windows ou politicas administradas; nenhuma politica preexistente foi sobrescrita intencionalmente.'
    }
}
function Find-RemoteExe([string]$Name) {
    $paths = [System.Collections.Generic.List[string]]::new()
    if ($Name -eq 'AnyDesk') {
        foreach ($p in @((Join-Path ${env:ProgramFiles(x86)} 'AnyDesk\AnyDesk.exe'),(Join-Path $env:ProgramFiles 'AnyDesk\AnyDesk.exe'),(Join-Path $env:LOCALAPPDATA 'Programs\AnyDesk\AnyDesk.exe'),(Join-Path $env:ProgramData 'chocolatey\bin\AnyDesk.exe'))) { if ($p) { $paths.Add($p) } }
    } elseif ($Name -eq 'Tailscale') {
        foreach ($p in @((Join-Path $env:ProgramFiles 'Tailscale\tailscale.exe'),(Join-Path ${env:ProgramFiles(x86)} 'Tailscale\tailscale.exe'),(Join-Path $env:ProgramData 'chocolatey\bin\tailscale.exe'))) { if ($p) { $paths.Add($p) } }
    }
    try { $cmd = Get-Command ($Name + '.exe') -ErrorAction Stop; if ($cmd.Source) { $paths.Add($cmd.Source) } } catch {}
    foreach ($p in ($paths | Select-Object -Unique)) { if ($p -and (Test-Path -LiteralPath $p -PathType Leaf)) { return (Get-Item -LiteralPath $p).FullName } }
    return $null
}
function Start-RemoteAccess {
    $anyDesk = Find-RemoteExe 'AnyDesk'
    if (-not $anyDesk) { Add-Warning 'AnyDesk nao encontrado; pulei inicializacao e consulta do ID.' }
    else {
        try {
            $adProcess = Start-Process -FilePath $anyDesk -PassThru -ErrorAction Stop
            Write-Host "AnyDesk iniciado (PID $($adProcess.Id)); nenhuma senha ou permissao de acesso foi alterada."
            # Consulta de ID isolada com timeout; configuracao de credenciais nao e alterada.
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = $anyDesk; $psi.Arguments = '--get-id'; $psi.UseShellExecute = $false
            $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
            $idProc = New-Object System.Diagnostics.Process; $idProc.StartInfo = $psi
            if ($idProc.Start()) {
                $outTask = $idProc.StandardOutput.ReadToEndAsync()
                $errTask = $idProc.StandardError.ReadToEndAsync()
                if ($idProc.WaitForExit(12000)) {
                    $idText = $outTask.GetAwaiter().GetResult().Trim()
                    [void]$errTask.GetAwaiter().GetResult()
                    if ($idProc.ExitCode -eq 0 -and $idText -match '^\d{6,}$') { Write-Host "AnyDesk ID: $idText" }
                    else { Add-Warning 'AnyDesk iniciou, mas nao retornou ID valido pelo --get-id.' }
                } else {
                    try { $idProc.Kill() } catch {}
                    Add-Warning 'Consulta do ID do AnyDesk excedeu 12 segundos; processo de consulta encerrado.'
                }
            } else { Add-Warning 'Nao foi possivel iniciar a consulta do ID do AnyDesk.' }
            $idProc.Dispose()
        } catch { Add-Warning "AnyDesk falhou ao iniciar/consultar ID: $($_.Exception.Message)" }
    }

    $tailscale = Find-RemoteExe 'Tailscale'
    if (-not $tailscale) { Add-Warning 'Tailscale nao encontrado; pulei configuracao de rede.'; return }
    try {
        try {
            $scPath = Join-Path $env:SystemRoot 'System32\sc.exe'
            $scProc = Start-Process -FilePath $scPath -ArgumentList @('start','Tailscale') -PassThru -WindowStyle Hidden -ErrorAction Stop
            if (-not $scProc.WaitForExit(10000)) { try { $scProc.Kill() } catch {}; Add-Warning 'Inicio do servico Tailscale excedeu 10 segundos; tentando tailscale up mesmo assim.' }
            elseif ($scProc.ExitCode -ne 0) { Add-Warning 'Servico Tailscale nao iniciou automaticamente; tentando tailscale up mesmo assim.' }
        } catch { Add-Warning 'Nao consegui solicitar inicio do servico Tailscale; tentando tailscale up mesmo assim.' }
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $tailscale
        $psi.Arguments = 'up --accept-routes --accept-dns --timeout=2m'
        $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
        $showLogin = ($env:CLOUDPC_SHOW_TAILSCALE_LOGIN -eq '1')
        # Somente com opt-in, herda o console e mostra a URL enquanto ainda ha tempo de autorizar.
        $psi.RedirectStandardOutput = -not $showLogin; $psi.RedirectStandardError = -not $showLogin
        if ($showLogin) { Add-Warning 'CLOUDPC_SHOW_TAILSCALE_LOGIN=1: link/saida de autenticacao sera exibido; logs do GitHub Actions podem ficar acessiveis a quem pode ler o job.' }
        $tsProc = New-Object System.Diagnostics.Process; $tsProc.StartInfo = $psi
        try {
            if (-not $tsProc.Start()) { throw 'processo tailscale nao iniciou' }
            if (-not $showLogin) {
                $outTask = $tsProc.StandardOutput.ReadToEndAsync()
                $errTask = $tsProc.StandardError.ReadToEndAsync()
            }
            if (-not $tsProc.WaitForExit(135000)) {
                try { $tsProc.Kill() } catch {}
                Add-Warning 'Tailscale excedeu 2m15s; processo encerrado.'
            } else {
                if (-not $showLogin) {
                    [void]$outTask.GetAwaiter().GetResult()
                    [void]$errTask.GetAwaiter().GetResult()
                }
                if ($tsProc.ExitCode -ne 0) {
                    if (-not $showLogin) { Add-Warning "Tailscale up falhou (codigo $($tsProc.ExitCode)); pode exigir autorizacao. Para exibir link: defina CLOUDPC_SHOW_TAILSCALE_LOGIN=1 (pode aparecer nos logs)." }
                    else { Add-Warning "Tailscale up falhou (codigo $($tsProc.ExitCode)); veja saida acima se foi exibida." }
                } else { Write-Host 'Tailscale conectado/configurado.' }
            }
        } finally { $tsProc.Dispose() }
    } catch { Add-Warning "Tailscale nao foi configurado: $($_.Exception.Message). Saida omitida para evitar expor informacao sensivel." }
}
function Restore-Backup([string]$Id) {
    if ([string]::IsNullOrWhiteSpace($Id)) { throw 'informe -BackupId ao usar -Restore' }
    if ($Id -notmatch '^[A-Za-z0-9-]+$') { throw 'BackupId invalido' }
    $root = Join-Path $script:BackupBase $Id
    $manifestPath = Join-Path $root 'manifest.json'
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) { throw "manifesto de backup nao encontrado: $manifestPath" }
    $m = Get-Content -LiteralPath $manifestPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    $known = Get-DesktopFolders | ForEach-Object { [IO.Path]::GetFullPath($_.Path).TrimEnd('\') }
    if ($m.GeneratedShortcuts) { foreach ($generated in @($m.GeneratedShortcuts)) {
        try {
            $generatedPath = [IO.Path]::GetFullPath([string]$generated.Path)
            $generatedParent = [IO.Path]::GetDirectoryName($generatedPath).TrimEnd('\')
            $insideDesktop = $false
            foreach ($d in $known) { if ([string]::Equals($generatedParent,$d,[StringComparison]::OrdinalIgnoreCase)) { $insideDesktop = $true } }
            if (-not $insideDesktop -or [IO.Path]::GetFileName($generatedPath) -notin @('Google Chrome.lnk','Steam.lnk') -or -not (Test-Path -LiteralPath $generatedPath -PathType Leaf)) { continue }
            $currentHash = (Get-FileHash -LiteralPath $generatedPath -Algorithm SHA256 -ErrorAction Stop).Hash
            if ($currentHash -eq [string]$generated.SHA256) {
                Remove-Item -LiteralPath $generatedPath -Force -ErrorAction Stop
                Write-Host "Atalho criado pelo script removido para restaurar o anterior: $generatedPath"
            } else { Add-Warning "atalho criado pelo script foi alterado; preservei e nao restaurei sobre ele: $generatedPath" }
        } catch { Add-Problem "falha ao verificar/restaurar atalho gerado '$($generated.Path)': $($_.Exception.Message)" }
    } }
    foreach ($entry in @($m.Entries)) {
        $source = [IO.Path]::GetFullPath([string]$entry.Source)
        $dest = [IO.Path]::GetFullPath([string]$entry.Backup)
        $wasMoved = ($entry.Moved -eq $true)
        if (-not $wasMoved) { $wasMoved = ( (Test-Path -LiteralPath $dest) -and -not (Test-Path -LiteralPath $source) ) }
        if (-not $wasMoved) { continue }
        $insideDesktop = $false
        foreach ($d in $known) { if ($source.StartsWith($d + '\',[StringComparison]::OrdinalIgnoreCase)) { $insideDesktop = $true } }
        $insideBackup = $dest.StartsWith([IO.Path]::GetFullPath($root).TrimEnd('\') + '\',[StringComparison]::OrdinalIgnoreCase)
        if (-not $insideDesktop -or -not $insideBackup) { Add-Problem "entrada ignorada por caminho fora dos limites: $source"; continue }
        try {
            if (-not (Test-Path -LiteralPath $dest)) { Add-Problem "item de backup ausente: $dest"; continue }
            if (Test-Path -LiteralPath $source) { Add-Problem "nao sobrescrevi item existente; restaure manualmente: $source"; continue }
            $parent = Split-Path -Parent $source
            New-Item -ItemType Directory -Path $parent -Force -ErrorAction Stop | Out-Null
            Move-Item -LiteralPath $dest -Destination $source -ErrorAction Stop
            Write-Host "Restaurado: $source"
        } catch { Add-Problem "falha ao restaurar '$source': $($_.Exception.Message)" }
    }
    if ($m.RegistrySettings) { Restore-DesktopRegistrySettings $m.RegistrySettings }
    if ($m.TaskbarPolicy -and $m.TaskbarPolicy.Applied -and $m.TaskbarPolicy.RegistryKey -eq $script:PolicyKey) {
        try {
            $policyNow = Get-ItemProperty -LiteralPath $script:PolicyKey -ErrorAction Stop
            $current = $policyNow.StartLayoutFile
            $lockNow = $policyNow.LockedStartLayout
            if ($current -eq $m.TaskbarPolicy.XmlPath -and [int]$lockNow -eq 1) {
                Remove-ItemProperty -LiteralPath $script:PolicyKey -Name $script:TaskbarPolicyValue -ErrorAction Stop
                Remove-ItemProperty -LiteralPath $script:PolicyKey -Name 'LockedStartLayout' -ErrorAction Stop
                Write-Host 'Politica da barra criada por este script removida; a mudanca visual depende da atualizacao de politica/logon.'
            } else { Add-Warning 'politica da barra mudou desde a execucao; nao a alterei durante a restauracao.' }
        } catch { Add-Problem "nao foi possivel restaurar/remover politica da barra: $($_.Exception.Message)" }
    }
    if ($script:Errors.Count -gt 0) { exit 1 }
    Write-Host 'Restauracao concluida; manifesto e pasta de backup foram mantidos.'
    exit 0
}

try {
    if ($Restore) { Restore-Backup $BackupId }
    Write-Host 'Cloud PC - configuracao inicial'
    if (-not $env:LOCALAPPDATA) { throw 'LOCALAPPDATA nao definido; execute em uma sessao Windows de usuario.' }
    $isCI = ($env:GITHUB_ACTIONS -eq 'true' -or $env:CI -eq 'true' -or [bool]$env:TF_BUILD -or [bool]$env:BUILD_BUILDID)
    if ($isCI) { Add-Warning 'CI detectada: a configuracao continua neste contexto, mas o runner pode executar como servico sem sessao grafica; Desktop, wallpaper e barra podem nao aparecer no desktop interativo.' }

    # O acesso remoto e wallpaper continuam mesmo se os apps estiverem ausentes ou houver colisao.
    Start-RemoteAccess
    $root = New-BackupSet
    try { Apply-DesktopRegistrySettings } catch { Add-Problem "nao foi possivel salvar/aplicar configuracoes reversiveis do Desktop: $($_.Exception.Message)" }
    # Wallpaper e tentado mesmo quando faltarem apps ou houver conflito nos atalhos.
    Set-Wallpaper

    # Conferir os dois alvos antes de mover qualquer item do Desktop.
    $chrome = Find-Executable 'Chrome'
    $steam = Find-Executable 'Steam'
    if (-not $chrome -or -not $steam) {
        if (-not $chrome) { Add-Problem 'Google Chrome nao encontrado; nenhum Desktop foi movido.' }
        if (-not $steam) { Add-Problem 'Steam nao encontrado; nenhum Desktop foi movido.' }
        Save-Manifest
        Write-Host "BackupId para restaurar configuracoes: $($script:Manifest.BackupId)"
        Write-Host 'Desktop intacto: instale os dois aplicativos e rode novamente.'
        exit 1
    }

    $folders = Get-DesktopFolders
    $userFolder = ($folders | Where-Object Name -eq 'User' | Select-Object -First 1).Path
    if (-not $userFolder) { Add-Problem 'Windows nao retornou a pasta Desktop do usuario; wallpaper e acesso remoto ja foram tentados.' }
    else {
        # Backup primeiro; atalhos do instalador sao movidos reversivelmente, nunca sobrescritos.
        Backup-DesktopItems $root
        $chromeLink = Join-Path $userFolder 'Google Chrome.lnk'
        $steamLink = Join-Path $userFolder 'Steam.lnk'
        $chromeReady = $false; $steamReady = $false
        if (Test-Path -LiteralPath $chromeLink) { Add-Problem "atalho Chrome ainda existe (nao movi/nao sobrescrevi): $chromeLink" }
        else {
            try { $chromeLink = New-DesktopShortcut $userFolder 'Google Chrome' $chrome; $chromeReady = [bool](Register-GeneratedShortcut $chromeLink); if ($chromeReady) { Write-Host "Atalho Chrome criado: $chromeLink" } }
            catch { Add-Problem "falha ao criar/registrar atalho Chrome: $($_.Exception.Message)" }
        }
        if (Test-Path -LiteralPath $steamLink) { Add-Problem "atalho Steam ainda existe (nao movi/nao sobrescrevi): $steamLink" }
        else {
            try { $steamLink = New-DesktopShortcut $userFolder 'Steam' $steam; $steamReady = [bool](Register-GeneratedShortcut $steamLink); if ($steamReady) { Write-Host "Atalho Steam criado: $steamLink" } }
            catch { Add-Problem "falha ao criar/registrar atalho Steam: $($_.Exception.Message)" }
        }
        if ($chromeReady -and $steamReady) { Apply-TaskbarXml $chromeLink $steamLink $root }
        else { Add-Warning 'politica da barra nao configurada: atalhos nao puderam ser criados/registrados; wallpaper e acesso remoto continuam.' }
    }
    Save-Manifest
    Write-Host "BackupId para restaurar os itens movidos: $($script:Manifest.BackupId)"
    Write-Host 'AnyDesk e Tailscale tratados sem senha fixa; a sessao grafica depende do tipo de runner.'
    if ($script:Errors.Count -gt 0) { Write-Host "Concluido com $($script:Errors.Count) falha(s); consulte as mensagens acima."; exit 1 }
    Write-Host 'Concluido sem falhas fatais.'
    exit 0
} catch {
    Write-Host "FALHA FATAL: $($_.Exception.Message)" -ForegroundColor Red
    if ($script:Manifest) { try { Save-Manifest; Write-Host "Itens ja movidos estao no backup: $($script:Manifest.BackupRoot)" } catch {} }
    exit 1
}
#--CLOUDPC-PS-END--
