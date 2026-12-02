$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$r = [ordered]@{ timestampUtc=[DateTime]::UtcNow.ToString('o'); phase='context' }
try {
    if ($env:WEBSITE_SITE_NAME -ne 'app-live-c4rhbhclrcezu' -or
        $env:WEBSITE_HOSTNAME -ne 'app-live-c4rhbhclrcezu.azurewebsites.net' -or
        $env:WEBSITE_PRIVATE_IP -notmatch '^10\.42\.1\.(\d+)$' -or
        [int]$Matches[1] -gt 63) { throw 'SiteBindingMismatch' }
    $r.site = $env:WEBSITE_SITE_NAME
    $r.privateIp = $env:WEBSITE_PRIVATE_IP
    $r.identityEndpointPresent = [bool]($env:IDENTITY_ENDPOINT -and $env:IDENTITY_HEADER)
    $h = 'sqlmi-live-c4rhbhclrcezu.7b66cc21e3ab.database.windows.net'
    $dns = [Net.Dns]::GetHostAddressesAsync($h)
    if (-not $dns.Wait(5000)) { throw 'DnsTimeout' }
    $ips = @($dns.Result | ForEach-Object { $_.IPAddressToString })
    if ($ips.Count -eq 0) { throw 'NoDnsAnswers' }
    foreach ($ip in $ips) {
        if ($ip -notmatch '^10\.42\.0\.(\d+)$' -or [int]$Matches[1] -gt 63) {
            throw 'UnexpectedDnsAnswer'
        }
        $c = New-Object Net.Sockets.TcpClient
        try {
            if (-not $c.ConnectAsync($ip,1433).Wait(5000)) { throw 'TcpTimeout' }
            if (-not $c.Connected) { throw 'TcpFailed' }
        } finally { $c.Dispose() }
    }
    $r.dns = $ips
    $r.tcp1433 = $true
    $r.sqlBytesSent = 0
    $r.providerFiles = @(Get-ChildItem 'D:\home\site\wwwroot\bin' -Filter '*.dll' -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^(Microsoft\.Data\.SqlClient|Azure\.(Core|Identity)|Microsoft\.Bcl\.AsyncInterfaces|System\.(Memory|Threading\.Tasks\.Extensions|Diagnostics\.DiagnosticSource|Numerics\.Vectors|Runtime\.CompilerServices\.Unsafe))\.dll$' } |
        ForEach-Object { [ordered]@{ name=$_.Name; version=[Reflection.AssemblyName]::GetAssemblyName($_.FullName).Version.ToString() } })
    $r.nativeSniFiles = @(Get-ChildItem 'D:\home\site\wwwroot\bin' -Recurse -Filter '*SNI*.dll' -ErrorAction SilentlyContinue |
        ForEach-Object { $_.FullName.Substring('D:\home\site\wwwroot\'.Length) })
    $r.success = $true
} catch {
    $r.success = $false
    $r.errorType = $_.Exception.GetType().FullName
    # Never emit raw exception messages or environment values.
}
$r | ConvertTo-Json -Depth 8 -Compress
