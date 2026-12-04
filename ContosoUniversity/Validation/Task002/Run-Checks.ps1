$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$evidence=Join-Path $root '.github\modernize\code-migration\20261130132116'
$sandbox=Join-Path $env:TEMP 'contoso-task002-checks'
[IO.Directory]::CreateDirectory($sandbox) | Out-Null
$references=@()
foreach($dll in (Get-ChildItem "$root\bin" -File -Filter '*.dll')) {
    try { [void][Reflection.AssemblyName]::GetAssemblyName($dll.FullName) }
    catch [BadImageFormatException] {continue}
    [IO.File]::Copy($dll.FullName,(Join-Path $sandbox $dll.Name),$true)
    if($dll.Name -notmatch '^(ContosoUniversity|Microsoft\.EntityFrameworkCore).*\.dll$') { $references+="/r:$($dll.FullName)" }
}
$runtime=([xml][IO.File]::ReadAllText("$root\Web.config")).configuration.runtime.OuterXml
[IO.File]::WriteAllText("$sandbox\NotificationChecks.exe.config",("<configuration>"+$runtime+"</configuration>"))
$compiler='C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\MSBuild\Current\Bin\Roslyn\csc.exe'
$sources=@("$PSScriptRoot\NotificationChecks.cs","$root\Services\NotificationService.cs","$root\Services\ServiceBusNotificationTransport.cs",
    "$root\Services\AzureClientConfiguration.cs","$root\Services\TeachingMaterialReference.cs","$root\Services\AppUserIdentity.cs","$root\Services\AppAuthorizeAttribute.cs","$root\Models\Notification.cs",
    "$root\Controllers\BaseController.cs","$root\Controllers\NotificationsController.cs")
$compile=@(& $compiler /nologo /target:exe /define:TRACE /langversion:latest "/out:$sandbox\NotificationChecks.exe" /r:System.Configuration.dll /r:System.ComponentModel.DataAnnotations.dll /r:System.Web.dll /r:System.Web.Extensions.dll /r:System.Web.Abstractions.dll /r:System.Web.Routing.dll /r:System.Xml.Linq.dll /r:System.Net.Http.dll @references @sources 2>&1)
$exit=$LASTEXITCODE
[IO.File]::WriteAllLines("$evidence\notification-compile.log",[string[]]$compile)
$compile | Write-Output
if($exit) {exit $exit}
$output=@(& "$sandbox\NotificationChecks.exe" $root 2>&1)
$exit=$LASTEXITCODE
[IO.File]::WriteAllLines("$evidence\notification-checks.log",[string[]]$output)
$output | Write-Output
exit $exit
