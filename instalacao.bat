@echo off
setlocal
title Cloud PC - Instalacao

net session >nul 2>&1
if errorlevel 1 (
    echo Execute como administrador.
    exit /b 1
)

echo ==========================================
echo       PREPARANDO O WINDOWS
echo ==========================================
echo.

set "CHOCO=%ProgramData%\chocolatey\bin\choco.exe"

if not exist "%CHOCO%" (
    echo Instalando Chocolatey...
    powershell -NoProfile -ExecutionPolicy Bypass -Command "[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor 3072; iex ((New-Object System.Net.WebClient).DownloadString('https://community.chocolatey.org/install.ps1'))"
    if not exist "%CHOCO%" (
        echo ERRO: Falha ao instalar o Chocolatey.
        exit /b 1
    )
)

echo.
echo Instalando AnyDesk...
"%CHOCO%" install anydesk -y --no-progress --ignore-checksums
if errorlevel 1 (
    echo ERRO: Falha ao instalar o AnyDesk.
    exit /b 1
)

echo.
echo Instalando Tailscale...
"%CHOCO%" install tailscale -y --no-progress
if errorlevel 1 (
    echo ERRO: Falha ao instalar o Tailscale.
    exit /b 1
)

echo.
echo Instalando Steam...
"%CHOCO%" install steam -y --no-progress --ignore-checksums
if errorlevel 1 (
    echo ERRO: Falha ao instalar a Steam.
    exit /b 1
)

echo.
echo Instalando driver de audio virtual (VB-Audio Virtual Cable)...
"%CHOCO%" install vb-cable -y --no-progress
if errorlevel 1 if not errorlevel 3010 (
    echo ERRO: Falha ao instalar o VB-Cable.
    exit /b 1
)

echo.
echo ==========================================
echo       INSTALACAO CONCLUIDA
echo ==========================================
exit /b 0