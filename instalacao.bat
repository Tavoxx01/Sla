@echo off
setlocal EnableExtensions DisableDelayedExpansion

rem Instalador idempotente para execução interativa ou em CI (ex.: GitHub Actions).
rem Não remove dados nem ignora verificações de checksum.

pushd "%~dp0" >nul 2>&1
if errorlevel 1 (
    echo [ERRO] Nao foi possivel acessar a pasta deste script.
    exit /b 1
)

rem Confere elevacao sem depender do servico Server/net session.
powershell.exe -NoLogo -NoProfile -NonInteractive -Command "$p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent()); if ($p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { exit 0 } else { exit 1 }" >nul 2>&1
if errorlevel 1 (
    echo [ERRO] Execute este script em um terminal elevado como Administrador.
    popd
    exit /b 1
)

call :FindChocolatey
if not defined CHOCO_EXE (
    echo Chocolatey nao encontrado. Instalando pelo procedimento oficial com TLS 1.2...
    powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "$ErrorActionPreference = 'Stop'; Set-ExecutionPolicy Bypass -Scope Process -Force; [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor 3072; try { iex ((New-Object System.Net.WebClient).DownloadString('https://community.chocolatey.org/install.ps1')) } catch { Write-Error $_; exit 1 }"
    if errorlevel 1 (
        echo [ERRO] A instalacao oficial do Chocolatey falhou.
        popd
        exit /b 1
    )
    call :FindChocolatey
)

if not defined CHOCO_EXE (
    echo [ERRO] O instalador terminou, mas choco.exe nao foi encontrado.
    popd
    exit /b 1
)

rem Detecta a versao para selecionar sintaxe de listagem compativel.
set "CHOCO_MAJOR="
set "BAD_CHOCO_VERSION="
for /f "tokens=1 delims=." %%V in ('"%CHOCO_EXE%" --version 2^>nul') do set "CHOCO_MAJOR=%%V"
if not defined CHOCO_MAJOR (
    echo [ERRO] Nao foi possivel obter a versao do Chocolatey.
    popd
    exit /b 1
)
for /f "delims=0123456789" %%N in ("%CHOCO_MAJOR%") do set "BAD_CHOCO_VERSION=1"
if defined BAD_CHOCO_VERSION (
    echo [ERRO] Versao inesperada do Chocolatey: %CHOCO_MAJOR%
    popd
    exit /b 1
)

set "FAILED_PACKAGES="
set "VERIFY_FILE=%TEMP%\cloudpc-choco-verify-%RANDOM%-%RANDOM%.txt"

call :InstallPackage anydesk
call :InstallPackage tailscale
call :InstallPackage googlechrome
call :InstallPackage steam

if defined VERIFY_FILE if exist "%VERIFY_FILE%" del /q "%VERIFY_FILE%" >nul 2>&1

if defined FAILED_PACKAGES (
    echo [ERRO] Falha ou verificacao inconclusiva nos pacotes:%FAILED_PACKAGES%
    echo [ERRO] Confira a saida do Chocolatey acima e tente novamente.
    popd
    exit /b 1
)

echo [OK] AnyDesk, Tailscale, Google Chrome e Steam instalados e verificados.
popd
exit /b 0

:FindChocolatey
set "CHOCO_EXE="
for /f "delims=" %%C in ('where.exe choco.exe 2^>nul') do if not defined CHOCO_EXE set "CHOCO_EXE=%%C"
if not defined CHOCO_EXE if exist "%ProgramData%\chocolatey\bin\choco.exe" set "CHOCO_EXE=%ProgramData%\chocolatey\bin\choco.exe"
exit /b 0

:InstallPackage
set "PACKAGE=%~1"
echo.
if /i "%PACKAGE%"=="googlechrome" call :FindChrome
if /i "%PACKAGE%"=="googlechrome" if defined CHROME_EXE goto ChromeAlreadyPresent
echo Instalando %PACKAGE% se ainda nao estiver presente...
"%CHOCO_EXE%" install "%PACKAGE%" --yes --no-progress
if errorlevel 1 if /i "%PACKAGE%"=="googlechrome" goto ChromeFallback
if errorlevel 1 goto PackageFailed

rem Em v1, --local-only e exigido; v2+ ja lista apenas pacotes locais e removeu essa flag.
if %CHOCO_MAJOR% GEQ 2 goto VerifyPackageModern
"%CHOCO_EXE%" list --local-only --exact --limit-output "%PACKAGE%" > "%VERIFY_FILE%" 2>&1
if errorlevel 1 goto PackageFailed
goto CheckPackageListed

:VerifyPackageModern
"%CHOCO_EXE%" list --exact --limit-output "%PACKAGE%" > "%VERIFY_FILE%" 2>&1
if errorlevel 1 goto PackageFailed

:CheckPackageListed
findstr /i /b /c:"%PACKAGE%|" "%VERIFY_FILE%" >nul
if errorlevel 1 goto PackageFailed

echo [OK] %PACKAGE% consta como instalado no Chocolatey.
exit /b 0

:PackageFailed
echo [ERRO] Falha ou verificacao inconclusiva para %PACKAGE%.
set "FAILED_PACKAGES=%FAILED_PACKAGES% %PACKAGE%"
exit /b 1


:FindChrome
set "CHROME_EXE="
if exist "%ProgramFiles%\Google\Chrome\Application\chrome.exe" set "CHROME_EXE=%ProgramFiles%\Google\Chrome\Application\chrome.exe"
if not defined CHROME_EXE if defined ProgramFiles(x86) if exist "%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe" set "CHROME_EXE=%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe"
if not defined CHROME_EXE if exist "%LocalAppData%\Google\Chrome\Application\chrome.exe" set "CHROME_EXE=%LocalAppData%\Google\Chrome\Application\chrome.exe"
exit /b 0

:ChromeAlreadyPresent
echo [OK] Chrome ja esta presente: %CHROME_EXE%
exit /b 0

:ChromeFallback
echo [AVISO] Falha ao instalar Chrome pelo Chocolatey. Tentando instalador oficial assinado.
set "CLOUDPC_INSTALL_SCRIPT=%~f0"
powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "$lines = Get-Content -LiteralPath $env:CLOUDPC_INSTALL_SCRIPT; $code = ($lines | Where-Object { $_.StartsWith('::PS::') } | ForEach-Object { $_.Substring(6) }) -join [Environment]::NewLine; if (-not $code) { exit 1 }; Invoke-Expression $code"
if errorlevel 1 goto PackageFailed
call :FindChrome
if not defined CHROME_EXE goto PackageFailed
echo [OK] Chrome instalado pelo instalador oficial assinado: %CHROME_EXE%
exit /b 0

::PS:: $ErrorActionPreference = 'Stop'
::PS:: $dir = Join-Path $env:TEMP ('cloudpc-chrome-' + [guid]::NewGuid().ToString('N'))
::PS:: try {
::PS::     New-Item -Path $dir -ItemType Directory -ErrorAction Stop | Out-Null
::PS::     $msi = Join-Path $dir 'chrome.msi'
::PS::     [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
::PS::     (New-Object Net.WebClient).DownloadFile('https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi', $msi)
::PS::     $signature = Get-AuthenticodeSignature -LiteralPath $msi
::PS::     if ($signature.Status -ne 'Valid' -or -not $signature.SignerCertificate -or $signature.SignerCertificate.Subject -notmatch '(?:^|,\s*)CN=Google (?:LLC|Inc\.)\s*(?:,|$)') { throw 'Assinatura digital do Google ausente ou invalida. Instalacao bloqueada.' }
::PS::     Write-Host '[OK] Assinatura digital do Google validada.'
::PS::     $arguments = @('/i', ('"' + $msi + '"'), '/qn', '/norestart')
::PS::     $process = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') -ArgumentList $arguments -Wait -PassThru
::PS::     if ($process.ExitCode -ne 0 -and $process.ExitCode -ne 3010) { throw ('Instalador do Chrome retornou codigo ' + $process.ExitCode) }
::PS::     if ($process.ExitCode -eq 3010) { Write-Host '[AVISO] O Windows solicitou uma reinicializacao.' }
::PS:: } catch {
::PS::     Write-Error $_
::PS::     exit 1
::PS:: } finally {
::PS::     if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
::PS:: }
::PS:: exit 0
