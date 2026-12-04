#requires -Version 5.1
param([string]$BicepPath = (Join-Path $HOME '.azure\bin\bicep.exe'))
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$temporary = Join-Path ([IO.Path]::GetTempPath()) ('contoso-auth-checks-' + [Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($temporary)
$savedPath = $env:PATH
try {
    $references = @('/r:System.dll','/r:System.Core.dll','/r:System.Web.dll','/r:System.Configuration.dll')
    foreach ($dll in Get-ChildItem (Join-Path $root 'bin') -Filter '*.dll' -File) {
        try { [void][Reflection.AssemblyName]::GetAssemblyName($dll.FullName) }
        catch [BadImageFormatException] { continue }
        [IO.File]::Copy($dll.FullName,(Join-Path $temporary $dll.Name))
        $references += '/r:' + $dll.FullName
    }
    $runtime = ([xml][IO.File]::ReadAllText((Join-Path $root 'Web.config'))).configuration.runtime.OuterXml
    [IO.File]::WriteAllText((Join-Path $temporary 'AuthenticationChecks.exe.config'),"<configuration>$runtime</configuration>")
    $compiler = 'C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\MSBuild\Current\Bin\Roslyn\csc.exe'
    $exe = Join-Path $temporary 'AuthenticationChecks.exe'
    & $compiler /nologo /target:exe /langversion:latest "/out:$exe" @references (Join-Path $PSScriptRoot 'AuthenticationChecks.cs')
    if ($LASTEXITCODE) { throw 'Authentication check compilation failed.' }
    & $exe
    if ($LASTEXITCODE) { throw 'Authentication checks failed.' }
    & node --test (Join-Path $PSScriptRoot 'notifications.test.js')
    if ($LASTEXITCODE) { throw 'Notification browser checks failed.' }
    foreach ($file in @((Join-Path $root 'infra\Invoke-EntraAuthentication.ps1'),$PSCommandPath)) {
        $tokens = $null; $errors = $null
        $null = [Management.Automation.Language.Parser]::ParseFile($file,[ref]$tokens,[ref]$errors)
        if ($errors.Count) { throw "PowerShell parser failed: $file" }
    }
    $mock = Join-Path $temporary 'az.cmd'
    [IO.File]::WriteAllText($mock,"@echo off`r`necho UnexpectedAzureCall>""$temporary\azure-call.txt""`r`nexit /b 99`r`n")
    $env:PATH = $temporary + ';' + $savedPath
    & (Join-Path $root 'infra\Invoke-EntraAuthentication.ps1') -BicepPath $BicepPath -Mode Validate | Out-Null
    & (Join-Path $root 'infra\Invoke-EntraAuthentication.ps1') -BicepPath $BicepPath -Mode Prepare -WhatIf | Out-Null
    & (Join-Path $root 'infra\Invoke-EntraAuthentication.ps1') -BicepPath $BicepPath -Mode Enable -WhatIf | Out-Null
    if (Test-Path -LiteralPath (Join-Path $temporary 'azure-call.txt')) { throw 'Offline mode called Azure CLI.' }
    $arm = ((& $BicepPath build (Join-Path $root 'infra\entra-authentication.bicep') --stdout --no-restore) -join "`n") | ConvertFrom-Json
    if ($LASTEXITCODE) { throw 'Authentication template compile failed.' }
    $resources = @($arm.resources)
    $auth = @($resources | Where-Object name -match 'authsettingsV2')[0]
    if (-not $auth.condition -or -not $auth.properties.globalValidation.requireAuthentication -or
        $auth.properties.identityProviders.azureActiveDirectory.registration.clientSecretSettingName -ne 'OVERRIDE_USE_MI_FIC_ASSERTION_CLIENTID' -or
        -not $auth.properties.login.tokenStore.enabled) { throw 'Authentication template contract failed.' }
    if (@($resources | Where-Object {$_.type -notin @('Microsoft.ManagedIdentity/userAssignedIdentities','Microsoft.Web/sites/config')}).Count) {
        throw 'Authentication template would redeploy unrelated resources.'
    }
    Write-Output 'PASS auth infrastructure: parser, Bicep build/lint, secretless contract, offline Validate/WhatIf'
} finally {
    $env:PATH = $savedPath
    Remove-Item -LiteralPath $temporary -Recurse -Force
}
