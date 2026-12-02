$ErrorActionPreference='Stop'
$r=[ordered]@{timestampUtc=[DateTime]::UtcNow.ToString('o');phase='stopped-site-configuration'}
try {
    if($env:WEBSITE_SITE_NAME -ne 'app-live-c4rhbhclrcezu' -or
       $env:WEBSITE_HOSTNAME -ne 'app-live-c4rhbhclrcezu.azurewebsites.net') {throw 'WrongSite'}
    Add-Type -AssemblyName System.Data
    Add-Type -AssemblyName System.Configuration
    $r.connectionStringEnvironmentEntryPresent = -not [string]::IsNullOrWhiteSpace($env:SQLAZURECONNSTR_DefaultConnection)
    if(-not $r.connectionStringEnvironmentEntryPresent) {throw 'ConnectionEntryNotProjected'}
    $b=New-Object System.Data.SqlClient.SqlConnectionStringBuilder($env:SQLAZURECONNSTR_DefaultConnection)
    $r.intendedServer=$b.DataSource -eq 'tcp:sqlmi-live-c4rhbhclrcezu.7b66cc21e3ab.database.windows.net,1433'
    $r.intendedCatalog=$b.InitialCatalog -eq 'ContosoUniversity'
    $r.encrypted=$b.Encrypt
    $r.validatedCertificate= -not $b.TrustServerCertificate
    $r.boundedTimeout= $b.ConnectTimeout -gt 0 -and $b.ConnectTimeout -le 30
    $r.noPooling= -not $b.Pooling
    $r.noCompetingCredentials= -not ($b.IntegratedSecurity -or $b.UserID -or $b.Password -or
        $b.ShouldSerialize('Authentication') -or $b.ShouldSerialize('Integrated Security') -or
        $b.ShouldSerialize('User ID') -or $b.ShouldSerialize('Password'))
    $r.initializationFalse=$env:APPSETTING_DatabaseInitializationEnabled -eq 'false'
    $r.explicitSystemIdentity=$env:APPSETTING_AzureCredentialMode -eq 'ManagedIdentity'
    $r.intendedStage=$env:APPSETTING_DemoStage -eq 'live'
    $entry=[Configuration.ConfigurationManager]::ConnectionStrings['DefaultConnection']
    $r.standaloneConfigurationManagerEntryPresent= $null -ne $entry
    $r.mainAspNetHostStarted=$false
    $r.hostedConfigurationManagerVerification='Not claimed; no gate artifact deployed or ASP.NET host started'
    $r.success=$r.intendedServer -and $r.intendedCatalog -and $r.encrypted -and
        $r.validatedCertificate -and $r.boundedTimeout -and $r.noPooling -and
        $r.noCompetingCredentials -and $r.initializationFalse -and $r.explicitSystemIdentity -and $r.intendedStage
} catch {
    $r.success=$false
    $r.errorType=$_.Exception.GetType().FullName
    $r.errorScriptLine=$_.InvocationInfo.ScriptLineNumber
}
$r | ConvertTo-Json -Depth 6 -Compress
