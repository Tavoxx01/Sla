@echo off
setlocal EnableExtensions
title Cloud PC PRO

if not defined senha_anydesk set "senha_anydesk=TROQUE_ESTA_SENHA"

echo ==========================================
echo           CLOUD PC PRO
echo ==========================================
echo.

echo [1/7] Ativando tema escuro...
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" /v AppsUseLightTheme /t REG_DWORD /d 0 /f >nul
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" /v SystemUsesLightTheme /t REG_DWORD /d 0 /f >nul

echo [2/7] Otimizando visual...
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects" /v VisualFXSetting /t REG_DWORD /d 2 /f >nul
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v TaskbarAnimations /t REG_DWORD /d 0 /f >nul
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v ListviewAlphaSelect /t REG_DWORD /d 0 /f >nul
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v ListviewShadow /t REG_DWORD /d 0 /f >nul
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" /v DisablePreviewDesktop /t REG_DWORD /d 1 /f >nul
reg add "HKCU\Control Panel\Desktop" /v MenuShowDelay /t REG_SZ /d 0 /f >nul
reg add "HKCU\Control Panel\Desktop\WindowMetrics" /v MinAnimate /t REG_SZ /d 0 /f >nul
reg add "HKCU\Control Panel\Desktop" /v AutoEndTasks /t REG_SZ /d 1 /f >nul

echo [3/7] Limpando temporarios...
del /f /q /s "%TEMP%\*" >nul 2>&1
del /f /q /s "%SystemRoot%\Temp\*" >nul 2>&1
ipconfig /flushdns >nul 2>&1

echo [4/7] Papel de parede, atalhos, area de trabalho e audio...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0ajustes.ps1"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0audio.ps1"

echo [5/7] Verificando Tailscale...
set "TAILSCALE=%ProgramFiles%\Tailscale\tailscale.exe"
if not exist "%TAILSCALE%" set "TAILSCALE=%ProgramFiles(x86)%\Tailscale\tailscale.exe"
if not exist "%TAILSCALE%" set "TAILSCALE=%ProgramData%\chocolatey\bin\tailscale.exe"
if not exist "%TAILSCALE%" (
    echo Tailscale nao encontrado. Rode o instalacao.bat antes.
    goto ANYDESK
)
net start Tailscale >nul 2>&1
"%TAILSCALE%" status

:ANYDESK
echo.
echo [6/7] Iniciando AnyDesk...
set "ANYDESK=%ProgramFiles(x86)%\AnyDesk\AnyDesk.exe"
if not exist "%ANYDESK%" set "ANYDESK=%ProgramFiles%\AnyDesk\AnyDesk.exe"
if not exist "%ANYDESK%" set "ANYDESK=%ProgramData%\chocolatey\bin\AnyDesk.exe"
if not exist "%ANYDESK%" (
    echo AnyDesk nao encontrado. Rode o instalacao.bat antes.
    goto REFRESH
)

start "" "%ANYDESK%"
timeout /t 8 /nobreak >nul
echo %senha_anydesk%| "%ANYDESK%" --set-password

set "ID="
for /f "delims=" %%A in ('"%ANYDESK%" --get-id 2^>nul') do set "ID=%%A"

:REFRESH
echo.
echo [7/7] Atualizando Explorer...
taskkill /f /im explorer.exe >nul 2>&1
start explorer.exe
timeout /t 3 /nobreak >nul

echo.
echo ==========================================
echo           CLOUD PC PRONTO
echo ==========================================
echo.
if defined ID echo ID DO ANYDESK: %ID%
echo INFO: %LOCALAPPDATA%\CloudPC\CloudPC_INFO.txt
echo LOG DE AUDIO: %LOCALAPPDATA%\CloudPC\audio.log
echo.

endlocal
exit /b 0