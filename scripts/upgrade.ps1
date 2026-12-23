# Upgrade the existing bridge in place, without creating another venv or downloading packages.
[CmdletBinding()]
param([switch]$DryRun, [string]$PythonExe = '', [string]$ConfigPath = '')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$deploy = Join-Path $PSScriptRoot 'deploy.ps1'
$register = Join-Path $PSScriptRoot 'register_client.py'
$package = Join-Path $root 'acrgispro_mcp.esriAddinX'
$checksum = (Get-Content -LiteralPath (Join-Path $root 'SHA256SUMS.txt') -Raw).Split(' ')[0]
if ((Get-FileHash -LiteralPath $package -Algorithm SHA256).Hash -ine $checksum) {
    throw 'Add-in checksum mismatch. Extract a clean package.'
}
if ($ConfigPath -and !$DryRun) { throw 'A custom configuration is allowed only for a dry run.' }
$config = if ($ConfigPath) { $ConfigPath } else { Join-Path $env:LOCALAPPDATA 'GIS-Agent\bridge.config.json' }
if (!(Test-Path -LiteralPath $config -PathType Leaf)) { throw 'No existing bridge. Use scripts/install.ps1 for first installation.' }
$plan = & $deploy -PackagePath $package -ConfigPath $config | ConvertFrom-Json
$runtime = $plan.runtime
$old = Get-Content -LiteralPath (Join-Path $runtime 'runtime-manifest.json') -Encoding UTF8 -Raw | ConvertFrom-Json
if ($old.adapter_version -notin @('0.7.5','0.7.6')) { throw 'This package upgrades 0.7.5 or repairs 0.7.6 only.' }
if (!$PythonExe) {
    $parent = Split-Path -Parent $runtime
    foreach ($candidate in @((Join-Path $runtime '.venv\Scripts\python.exe'),
                             (Join-Path $parent 'GIS-Agent\.venv\Scripts\python.exe'))) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { $PythonExe = $candidate; break }
    }
}
if (!$PythonExe) { throw 'Specify the existing MCP virtual environment with -PythonExe.' }
# Detect incompatible client settings before replacing any file.
& $PythonExe -B $register --runtime-root $root --python-exe $PythonExe --dry-run
if ($LASTEXITCODE -ne 0) { throw 'Client registration preflight failed.' }
if ($DryRun) { $plan; return }
$backup = & $deploy -PackagePath $package -Apply
try {
    & $PythonExe -B $register --runtime-root $runtime --python-exe $PythonExe
    if ($LASTEXITCODE -ne 0) { throw 'Codex registration failed.' }
} catch {
    $failure = $_
    & $deploy -Rollback -Apply -BackupDirectory $backup | Out-Null
    throw $failure
}
Write-Output "Upgraded to 0.7.6. Backup: $backup"
Write-Output 'Restart Codex / ChatGPT and open ArcGIS Pro. Verify bridge_status shows 0.6.8.'
