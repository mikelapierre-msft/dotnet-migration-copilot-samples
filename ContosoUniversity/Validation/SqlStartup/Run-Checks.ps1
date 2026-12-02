param([string]$OutputPath)
$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$baseline=Join-Path $root '.github\modernize\restored-sqlmi-app-deployment\001-setupBaseline'
if (!$OutputPath) { $OutputPath=Join-Path $root '.github\modernize\restored-sqlmi-app-deployment\003-transform-safe-startup-and-existing-provider-auth' }
[IO.Directory]::CreateDirectory($OutputPath) | Out-Null
$sandbox=Join-Path $env:TEMP ('cu-sql-startup-'+[guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($sandbox) | Out-Null
$compiler='C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\MSBuild\Current\Bin\Roslyn\csc.exe'
try {
    $refs=@()
    foreach($dll in Get-ChildItem "$root\bin" -File -Filter '*.dll') {
        try { [void][Reflection.AssemblyName]::GetAssemblyName($dll.FullName) }
        catch [BadImageFormatException] { continue }
        [IO.File]::Copy($dll.FullName,(Join-Path $sandbox $dll.Name),$true)
        if ($dll.Name -ne 'ContosoUniversity.dll') { $refs+="/r:$($dll.FullName)" }
    }
    $web=([xml][IO.File]::ReadAllText("$root\Web.config")).configuration
    # A standalone Framework child reads its own .exe.config, not Web.config
    # or the calling PowerShell host's config. Preserve the real app sections.
    [IO.File]::WriteAllText("$sandbox\SqlAuthChecks.exe.config",
        ("<configuration>"+$web.appSettings.OuterXml+$web.connectionStrings.OuterXml+$web.runtime.OuterXml+"</configuration>"))
    # Preserve the frozen matrix, IDs, seed/save probes and original log. Only
    # adapt compile seams to the new factory and actual-connection direct guard.
    $stub=[IO.File]::ReadAllText("$baseline\StartupSafetyStubs.cs")
    $stub=$stub.Replace('public void EnsureCreated()', 'public OfflineConnection GetDbConnection() { return new OfflineConnection(); } public void EnsureCreated()')
    $stub=$stub.Replace('public sealed class SchoolContext : IDisposable',
        'public sealed class OfflineConnection { public string ConnectionString => System.Configuration.ConfigurationManager.Target; } public static class SchoolContextFactory { public static SchoolContext Create() { var b=new Microsoft.EntityFrameworkCore.DbContextOptionsBuilder<SchoolContext>(); Microsoft.EntityFrameworkCore.SqlServerDbContextOptionsExtensions.UseSqlServer(b,System.Configuration.ConfigurationManager.ConnectionStrings["DefaultConnection"].ConnectionString); return new SchoolContext(b.Options); } } public sealed class SchoolContext : IDisposable')
    # Approved 2026-12-02T09:27:49-05:00: TC-CU-014 needs exactly one
    # target-discriminating configuration read, still zero database actions.
    # Amend only the disposable candidate; baseline source/fixtures stay frozen.
    # Every early denial retains the default expectedReads=0.
    $amendment=[ordered]@{
        'bool existing=false,bool shared=false)'='bool existing=false,bool shared=false,int expectedReads=0)'
        ': Probe.Reads==0 && Probe.Options==0'=': Probe.Reads==expectedReads && Probe.Options==0'
        '"startup",null,"true",null,false,shared:true);'='"startup",null,"true",null,false,shared:true,expectedReads:1);'
    }
    foreach($change in $amendment.GetEnumerator()) {
        if ([regex]::Matches($stub,[regex]::Escape($change.Key)).Count -ne 1) {
            throw "Approved TC-CU-014 amendment seam changed: $($change.Key)"
        }
        $stub=$stub.Replace($change.Key,$change.Value)
    }
    $stub=$stub.Replace('expectedRed=22','originalExpectedRed=22')
    [IO.File]::WriteAllText("$sandbox\StartupSafetyStubs.cs",$stub)
    $sources=@("$sandbox\StartupSafetyStubs.cs","$root\Global.asax.cs","$root\Data\DbInitializer.cs","$root\Data\DatabaseStartupPolicy.cs")
    $sources+=@(Get-ChildItem "$root\Models" -Filter '*.cs' -File | ForEach-Object {$_.FullName})
    $sql="$root\packages\Microsoft.Data.SqlClient.2.1.4\lib\net46\Microsoft.Data.SqlClient.dll"
    $lines=@(& $compiler /noconfig /nologo /target:exe /langversion:latest "/out:$sandbox\StartupSafety.exe" /r:mscorlib.dll /r:System.dll /r:System.Core.dll /r:System.Data.dll /r:System.ComponentModel.DataAnnotations.dll "/r:$sql" @sources 2>&1)
    $code=$LASTEXITCODE
    [IO.File]::WriteAllLines("$OutputPath\startup-compile.log",[string[]]$lines)
    if ($code) { $lines | Write-Output; throw "Startup compile failed: $code" }
    $lines=@(& "$sandbox\StartupSafety.exe" 2>&1); $code=$LASTEXITCODE
    [IO.File]::WriteAllLines("$OutputPath\startup-approved-contract.log",[string[]]$lines)
    $lines | Write-Output
    $frozenCode=$code
    $sources=@("$PSScriptRoot\SqlAuthChecks.cs","$root\Data\DatabaseStartupPolicy.cs",
        "$root\Data\SchoolSqlConnection.cs","$root\Data\SchoolContextFactory.cs","$root\Data\SchoolContext.cs","$root\Data\DbInitializer.cs",
        "$root\Services\AzureClientConfiguration.cs","$root\Services\TeachingMaterialReference.cs")
    $sources+=@(Get-ChildItem "$root\Models" -Filter '*.cs' -File | ForEach-Object {$_.FullName})
    $lines=@(& $compiler /nologo /target:exe /langversion:latest "/out:$sandbox\SqlAuthChecks.exe" /r:System.Configuration.dll /r:System.Data.dll /r:System.Net.Http.dll /r:System.ComponentModel.DataAnnotations.dll @refs @sources 2>&1)
    $code=$LASTEXITCODE
    [IO.File]::WriteAllLines("$OutputPath\auth-compile.log",[string[]]$lines)
    if ($code) { $lines | Write-Output; throw "Auth compile failed: $code" }
    $lines=@(& "$sandbox\SqlAuthChecks.exe" $root 2>&1); $code=$LASTEXITCODE
    [IO.File]::WriteAllLines("$OutputPath\auth-checks.log",[string[]]$lines)
    $lines | Write-Output
    if ($code) { throw "Auth checks failed: $code" }
    if ($frozenCode) { throw 'Frozen matrix with the sole approved TC-CU-014 read amendment failed; see startup-approved-contract.log. Gate NOT cleared.' }
}
finally {
    # No services, network runners or child helpers are left running.
    Remove-Item -LiteralPath $sandbox -Recurse -Force
}
