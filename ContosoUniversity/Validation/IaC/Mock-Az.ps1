# Offline executable boundary for Test-Infrastructure.ps1. NEVER invokes Azure CLI.
# With no harness-owned fixture directory this fails closed.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$directory = $env:CONTOSO_IAC_MOCK_DIRECTORY
if (-not $directory -or -not (Test-Path -LiteralPath (Join-Path $directory 'outputs.json'))) { exit 98 }
$record = [ordered]@{
    arguments = @($args)
    cliDirectory = $env:AZURE_CONFIG_DIR
    telemetry = $env:AZURE_CORE_COLLECT_TELEMETRY
    versionCheck = $env:AZURE_CORE_CHECK_VERSION
    extensions = $env:AZURE_EXTENSION_USE_DYNAMIC_INSTALL
}
$templateIndex = [Array]::IndexOf($args, '--template-file')
if ($templateIndex -ge 0) {
    $path = $args[$templateIndex + 1]
    $record.templatePath = $path
    $record.templateExists = Test-Path -LiteralPath $path -PathType Leaf
    $record.templateExtension = [IO.Path]::GetExtension($path)
    $parameterIndex = [Array]::IndexOf($args, '--parameters')
    if ($parameterIndex -lt 0 -or -not $args[$parameterIndex + 1].StartsWith('@')) { exit 95 }
    $record.parameterPath = $args[$parameterIndex + 1].Substring(1)
    $record.parameters = (Get-Content -LiteralPath $record.parameterPath -Raw | ConvertFrom-Json).parameters
}
[IO.File]::AppendAllText((Join-Path $directory 'calls.jsonl'), (($record | ConvertTo-Json -Compress -Depth 10) + [Environment]::NewLine))
if ($env:CONTOSO_IAC_MOCK_FAIL -eq $args[0]) { exit 97 }
if ($args[0] -eq 'deployment') {
    Get-Content -LiteralPath (Join-Path $directory 'outputs.json') -Raw
    exit 0
}
if ($args[0] -in @('group', 'webapp')) { exit 0 }
# A hidden probe/login/query is always a test failure.
exit 96
