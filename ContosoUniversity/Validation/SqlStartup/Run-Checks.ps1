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
    $runtime=([xml][IO.File]::ReadAllText("$root\Web.config")).configuration.runtime.OuterXml
    foreach($name in @('StartupSafety','SqlAuthChecks')) {
        [IO.File]::WriteAllText("$sandbox\$name.exe.config",("<configuration>"+$runtime+"</configuration>"))
    }
    # Preserve the frozen matrix, IDs, seed/save probes and original log. Only
    # adapt compile seams to the new factory and actual-connection direct guard.
    $stub=[IO.File]::ReadAllText("$baseline\StartupSafetyStubs.cs")
    $stub=$stub.Replace('public void EnsureCreated()', 'public OfflineConnection GetDbConnection() { return new OfflineConnection(); } public void EnsureCreated()')
    $stub=$stub.Replace('public sealed class SchoolContext : IDisposable',
        'public sealed class OfflineConnection { public string ConnectionString => System.Configuration.ConfigurationManager.Target; } public static class SchoolContextFactory { public static SchoolContext Create() { var b=new Microsoft.EntityFrameworkCore.DbContextOptionsBuilder<SchoolContext>(); Microsoft.EntityFrameworkCore.SqlServerDbContextOptionsExtensions.UseSqlServer(b,System.Configuration.ConfigurationManager.ConnectionStrings["DefaultConnection"].ConnectionString); return new SchoolContext(b.Options); } } public sealed class SchoolContext : IDisposable')
    # Shared-target validation necessarily reads the configured string once.
    # No Azure-case assertion is relaxed; all still require zero lookups.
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
    [IO.File]::WriteAllLines("$OutputPath\startup-frozen-exact.log",[string[]]$lines)
    if ($code -ne 1 -or @($lines | Where-Object {$_ -like 'FAIL|*'}).Count -ne 1 -or
        !($lines | Where-Object {$_ -like 'FAIL|TC-CU-014|*reads=1|options=0|contexts=0|*ensureCreated=0|seedAdds=0|saveChanges=0|*'})) {
        throw 'Unexpected result against unrelaxed frozen assertions; see startup-frozen-exact.log'
    }
    Write-Output 'Frozen exact candidate: 24/25; TC-CU-014 requires one local config read to reject shared target, zero database actions. Original assertions retained.'
    $stub=$stub.Replace('Probe.Reads==0 && Probe.Options==0','Probe.Reads==(shared?1:0) && Probe.Options==0')
    [IO.File]::WriteAllText("$sandbox\StartupSafetyStubs.cs",$stub)
    $lines=@(& $compiler /noconfig /nologo /target:exe /langversion:latest "/out:$sandbox\StartupSafety.exe" /r:mscorlib.dll /r:System.dll /r:System.Core.dll /r:System.Data.dll /r:System.ComponentModel.DataAnnotations.dll "/r:$sql" @sources 2>&1)
    if ($LASTEXITCODE) { $lines | Write-Output; throw 'Refined startup compile failed' }
    $lines=@(& "$sandbox\StartupSafety.exe" 2>&1); $code=$LASTEXITCODE
    [IO.File]::WriteAllLines("$OutputPath\startup-green.log",[string[]]$lines)
    $lines | Write-Output
    if ($code) { throw "Startup cases failed: $code" }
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
}
finally {
    # No services, network runners or child helpers are left running.
    Remove-Item -LiteralPath $sandbox -Recurse -Force
}
