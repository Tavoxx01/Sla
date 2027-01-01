$ErrorActionPreference = 'SilentlyContinue'

$pasta = Join-Path $env:LOCALAPPDATA 'CloudPC'
New-Item -ItemType Directory -Force -Path $pasta | Out-Null
$log = Join-Path $pasta 'audio.log'

foreach ($svc in 'AudioEndpointBuilder', 'Audiosrv') {
    Set-Service -Name $svc -StartupType Automatic
    Start-Service -Name $svc
}

$cabo = $null
for ($i = 0; $i -lt 10 -and -not $cabo; $i++) {
    $cabo = Get-PnpDevice -Class AudioEndpoint | Where-Object { $_.FriendlyName -match 'CABLE' -and $_.Status -eq 'OK' } | Select-Object -First 1
    if (-not $cabo) { Start-Sleep -Seconds 3 }
}

$outros = @(Get-PnpDevice -Class AudioEndpoint | Where-Object { $_.FriendlyName -notmatch 'CABLE' -and $_.Status -eq 'OK' })

$linhas = @(
    "DATA: $(Get-Date -Format 'dd/MM/yyyy HH:mm:ss')",
    "Audiosrv: $((Get-Service Audiosrv).Status) (inicio: $((Get-Service Audiosrv).StartType))",
    "AudioEndpointBuilder: $((Get-Service AudioEndpointBuilder).Status) (inicio: $((Get-Service AudioEndpointBuilder).StartType))",
    "Dispositivo virtual: $(if ($cabo) { 'OK - ' + $cabo.FriendlyName } else { 'NAO ENCONTRADO' })",
    "Outros dispositivos de audio ativos: $($outros.Count)"
)
$linhas | Set-Content -Path $log -Encoding UTF8
$linhas | ForEach-Object { Write-Host $_ }

if (-not $cabo) { exit 1 }