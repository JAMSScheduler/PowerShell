<#
.SYNOPSIS
    Captures a snapshot of a JAMS Scheduler environment to a CSV file.

.DESCRIPTION
    Get-JAMSEnvironment.ps1 gathers configuration details for the JAMS installation on the
    local server, with a focus on HA, certificate and Agent details that need to be considered
    when migrating the Scheduler application to another server. The script is read-only.
    Its only change to the system is creating the output file.

.INPUTS
    None. The script takes no parameters or pipeline input.

.OUTPUTS
    A CSV file at the path in $OutputFile.

.EXAMPLE
    .\Get-JAMSEnvironment.ps1

    Run from an elevated Windows PowerShell 5.1 prompt on the Scheduler server.

.NOTES
    Version:    02
    Author:     Ian Jones
    Date:       02/12/2026     

    Configuration
      Edit these variables at the top of the script before running:
        $OutputFile                Full path of the CSV file. The default is
                                   C:\temp\JAMSSupport-EnvironmentCapture-<yyyyMMdd_HHmmss>.csv.
                                   The script stops if the file cannot be created.
        $JAMSDefaultServer         Server used by the JAMS PowerShell cmdlets. The default is
                                   localhost.

    Requirements
      - Must be run with Run as administrator.
      - Windows PowerShell 5.1. The script uses Get-WmiObject, which isn't in PowerShell 7.
      - Run on the JAMS Scheduler server, with the JAMS PowerShell module available
        (Get-JAMSFailoverStatus, Get-JAMSAgent).
      - The IIS section needs the WebAdministration module. If it isn't present, that
        section records an error row and the script continues.

#>

$Timestamp = Get-Date -Format "yyyyMMdd_HHmmss"    
$OutputFile = "C:\temp\JAMSSupport-EnvironmentCapture-$Timestamp.csv"                    # Set output path for your environment
$JAMSDefaultServer = "localhost"
$DatabaseConnectionString = $null
$InformationPreference = "Continue"


Function NewReportLine {
    $ReportLine = New-Object psobject
    $ReportLine | Add-Member noteproperty ConfigItem ("")
    $ReportLine | Add-Member noteproperty Section ("")
    $ReportLine | Add-Member noteproperty Value ("")
    $ReportLine | Add-Member noteproperty Issuer ("")
    $ReportLine | Add-Member noteproperty Thumbprint ("")
    $ReportLine | Add-Member noteproperty Enabled ("")
    Return ,$ReportLine
}

function ConvertFrom-JamsKeyValue {
    param([Parameter(Mandatory, ValueFromPipeline)][AllowEmptyString()][string]$Text)

    if ([string]::IsNullOrWhiteSpace($Text)) {
        return
    }

    $section = $null
    $pattern = '(?m)^[ \t]*(?<Key>[^:\r\n]+?):(?:[ \t]+(?<Value>[^\r\n]*?))?[ \t]*\r?$'

    foreach ($m in [regex]::Matches($Text, $pattern)) {
        $key = $m.Groups['Key'].Value.Trim()

        # "Key:" with nothing after it is a section header
        if (-not $m.Groups['Value'].Success) { $section = $key; continue }

        $value = $m.Groups['Value'].Value

        [pscustomobject]@{ Section = $section; Key = $key; Value = $value;}
    }
}

Function ProcessErrorRecord {
    param([System.Management.Automation.ErrorRecord]$ErrorRecord)
    $CaughtException = $ErrorRecord.Exception
    while ($CaughtException.InnerException) { $CaughtException = $CaughtException.InnerException }
    Write-Warning $CaughtException.Message
    Return $CaughtException.Message
}

Function Invoke-NativeTool {
    param(
        [string]$Path,
        [string[]]$Arguments
    )

    $Output   = & $Path @Arguments 2>&1 | ForEach-Object { "$_" }
    $ExitCode = $LASTEXITCODE
    $ErrorRecord = $null

    if ($ExitCode -ne 0) {
        $Message = "$(Split-Path $Path -Leaf) $($Arguments -join ' ') exited with code $ExitCode. $($Output -join ' ')"
        $ErrorRecord = New-Object System.Management.Automation.ErrorRecord(
            (New-Object System.Exception($Message)),
            'NativeToolFailed',
            [System.Management.Automation.ErrorCategory]::NotSpecified,
            $Path)
    }

    [pscustomobject]@{ ExitCode = $ExitCode; Output = $Output; ErrorRecord = $ErrorRecord }
}

#### Check script was started with Run as administrator privileges
$CurrentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
$RunningAsAdmin = $CurrentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
Write-information "Checking script was started with Run as administrator privileges"
if (!$RunningAsAdmin){
    Throw "Insufficient privileges. Please run script with Run as administrator."
}

#### Check $Outputfile can be written to
Write-information "Checking write access to output file"
try {
    New-Item -Path $OutputFile -ItemType File -ErrorAction Stop | Out-Null
}
catch {
    $Exception = $_.Exception
    while ($Exception.InnerException) { $Exception = $Exception.InnerException }
    Throw "Unable to create output file '$OutputFile': $($Exception.Message)"
}

#### Initialise output array
$ReportLines = New-Object System.Collections.Generic.List[psobject]

#### Get ComputerInfo
Write-information "Getting Computer Info"
try {
    $ComputerInfo = Get-ComputerInfo
    $ReportLine = NewReportLine
    $ReportLine.ConfigItem = "ComputerInfo CsName"
    $ReportLine.Value = $ComputerInfo.CsName
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.ConfigItem = "ComputerInfo OsTotalVisibleMemorySize GB"
    $ReportLine.Value = [Math]::Round($ComputerInfo.OsTotalVisibleMemorySize / 1MB, 2)
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.ConfigItem = "ComputerInfo OsFreePhysicalMemory GB"
    $ReportLine.Value = [Math]::Round($ComputerInfo.OsFreePhysicalMemory / 1MB, 2)
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.ConfigItem = "ComputerInfo CsNumberOfLogicalProcessors"
    $ReportLine.Value = $ComputerInfo.CsNumberOfLogicalProcessors
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.ConfigItem = "ComputerInfo CsNumberOfProcessors"
    $ReportLine.Value = $ComputerInfo.CsNumberOfProcessors
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.ConfigItem = "ComputerInfo OsName"
    $ReportLine.Value = $ComputerInfo.OsName
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.ConfigItem = "ComputerInfo OSArchitecture"
    $ReportLine.Value = $ComputerInfo.OSArchitecture
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.ConfigItem = "ComputerInfo HyperVisorPresent"
    $ReportLine.Value = $ComputerInfo.HyperVisorPresent
    $ReportLines.Add($ReportLine)
} catch {
    $ReportLine = NewReportLine
    $ReportLine.ConfigItem = "Computer Info Error"
    $ReportLine.Value = ProcessErrorRecord $_
    $ReportLines.Add($ReportLine)
}

#### Get Scheduler install path
Write-information "Getting Scheduler install path"
$ReportLine = NewReportLine
$ReportLine.ConfigItem = "SchedulerInstallPath"
$SchedulerInstallPath = $null
try {
    $SchedulerInstallPath = ((Get-WmiObject win32_service | Where-Object{$_.Name -eq 'JAMSScheduler'}).Pathname).replace('"','')|Split-Path -Parent
    $ReportLine.Value = $SchedulerInstallPath 
} catch {
    $ReportLine.Value = "Not Found"    
}
$ReportLines.Add($ReportLine)

#### Get API install path
Write-information "Getting API install path"
$APIInstallPath = $null
$ReportLine = NewReportLine
$ReportLine.ConfigItem = "APIInstallPath"
Try {
    $APIInstallPath = ((Get-WmiObject win32_service | Where-Object{$_.Name -eq 'JAMS API'}).Pathname).replace('"','') | Split-Path -Parent
    $ReportLine.Value = $APIInstallPath 
} Catch {
    $ReportLine.Value = "Not Found"
}
$ReportLines.Add($ReportLine)

#### Get JAMSDBA config
Write-information "Getting JAMSDBA config"
try {
    $Result = Invoke-NativeTool "$SchedulerInstallPath\JAMSDBA.exe" @('get', 'config')
    if ($Result.ExitCode -ne 0) {
        $ReportLine = NewReportLine
        $ReportLine.ConfigItem = "JAMSDBA Error"
        $ReportLine.Value = ProcessErrorRecord $Result.ErrorRecord
        $ReportLines.Add($ReportLine)
    } else {
        $JAMSDBAConfigs = $Result.Output | Select-Object -skip 3 | Select-Object -SkipLast 1
        foreach ($JAMSDBAConfig in $JAMSDBAConfigs){
            $ReportLine = NewReportLine
            $ReportLine.ConfigItem = "JAMSDBA $([regex]::Match(($JAMSDBAConfig | Out-String), '^\s*(\S+)').Groups[1].Value)"
            $ReportLine.Value = [regex]::Matches(($JAMSDBAConfig | Out-String), '(?m)^\s*\S+[ \t]+(\S+)') | ForEach-Object { $_.Groups[1].Value }
            $ReportLines.Add($ReportLine)
        }
    }
} catch {
    $ReportLine = NewReportLine
    $ReportLine.ConfigItem = "JAMSDBA Error"
    $ReportLine.Value = ProcessErrorRecord $_
    $ReportLines.Add($ReportLine)
}

#### Check for HA config
Write-information "Checking for HA config"

try {
    $FailoverStatus = Get-JAMSFailoverStatus -ErrorAction Stop
    foreach ($Property in $FailoverStatus.PSObject.Properties) {
        $ReportLine = NewReportLine
        $ReportLine.ConfigItem = "HA $($Property.Name)"
        $ReportLine.Value = $Property.Value
        $ReportLines.Add($ReportLine)
    }
} catch {
    $ReportLine = NewReportLine
    $ReportLine.ConfigItem = "HA config Error"
    $ReportLine.Value = ProcessErrorRecord $_
    $ReportLines.Add($ReportLine)
}

#### Get JAMS Services (to check for New Web Client
Write-information "Getting JAMS Services"
try {
    $Services = Get-Service -Name "JAMS*"
    foreach ($Service in $Services) {
        $ReportLine = NewReportLine
        $ReportLine.ConfigItem = "Service $($Service.Name)"
        $ReportLine.Value = $Service.Status
        $ReportLines.Add($ReportLine)
    }
} catch {
    $ReportLine = NewReportLine
    $ReportLine.ConfigItem = "JAMS Services Error"
    $ReportLine.Value = ProcessErrorRecord $_
    $ReportLines.Add($ReportLine)
}

#### Check for Legacy Web Client
Write-information "Checking for Legacy Web Client"
try {
    Import-Module WebAdministration -ErrorAction Stop
    $AppPool = Get-Item "IIS:\AppPools\JAMSSite" -ErrorAction SilentlyContinue

    $ReportLine = NewReportLine
    $ReportLine.ConfigItem = "IISAppPool JAMSSite"

    if ($AppPool) {
        $ReportLine.Value = $AppPool.State
    } else {
        $ReportLine.Value = "Not Found"
    }
    $ReportLines.Add($ReportLine)
} catch {
    $ReportLine = NewReportLine
    $ReportLine.ConfigItem = "IIS AppPool Error"
    $ReportLine.Value = ProcessErrorRecord $_
    $ReportLines.Add($ReportLine)
}

#### Get Default root CA Certificate Details
Write-information "Getting Default root CA Certificate Details"
try {
    $JAMSRegisterResults = & "$SchedulerInstallPath\JAMSRegister.exe" list root ca /default
    if ($LASTEXITCODE -ne 0) {
        $ReportLine = NewReportLine
        $ReportLine.ConfigItem = "Default RootCA"
        $ReportLine.Value = "No default certificate"
        $ReportLines.Add($ReportLine)
    } else {
        $rows = ConvertFrom-JamsKeyValue ($JAMSRegisterResults | Out-String)
        foreach ($row in $rows) {
            $ReportLine = NewReportLine
            $ReportLine.ConfigItem = "RootCA/$($row.key)"
            $ReportLine.Value = $row.value
            if ($row.key -like "*Subject") {
                    $ReportLine.Issuer = [regex]::Match(($row.value),'.*?dnQualifier=([^,\r\n]+)').Groups[1].Value
            }
            $ReportLines.Add($ReportLine)
        }
    }
} catch {
    $ReportLine = NewReportLine
    $ReportLine.ConfigItem = "Default RootCA"
    $ReportLine.Value = ProcessErrorRecord $_
    $ReportLines.Add($ReportLine)
}

#### Get Executor Certificate Details
Write-information "Getting Executor Connector/Listener Certificate Details"
try {
    $Result = Invoke-NativeTool "$SchedulerInstallPath\JAMSRegister.exe" @('list', 'executor', 'configuration')
    if ($Result.ExitCode -ne 0) {
        $ReportLine = NewReportLine
        $ReportLine.ConfigItem = "Executor Connector/Listener Error"
        $ReportLine.Value = ProcessErrorRecord $Result.ErrorRecord
        $ReportLines.Add($ReportLine)
    } else {
        $rows = ConvertFrom-JamsKeyValue ($Result.Output | Out-String)
        foreach ($row in $rows) {
            $ReportLine = NewReportLine
            $ReportLine.ConfigItem = "Executor/$($row.key)"
            $ReportLine.Section = $row.section
            $ReportLine.Value = $row.value
            if ($row.key -like "*Issuer") {
                    $ReportLine.Issuer = [regex]::Match(($row.value),'.*?dnQualifier=([^,\r\n]+)').Groups[1].Value
            }
            $ReportLines.Add($ReportLine)
        }
    }
} catch {
    $ReportLine = NewReportLine
    $ReportLine.ConfigItem = "Executor Connector/Listener Error"
    $ReportLine.Value = ProcessErrorRecord $_
    $ReportLines.Add($ReportLine)
}

#### Get Scheduler Listener Certificate Details
Write-information "Getting Scheduler Listener Certificate Details"
try {
    $Result = Invoke-NativeTool "$SchedulerInstallPath\JAMSRegister.exe" @('list', 'scheduler', 'configuration')
    if ($Result.ExitCode -ne 0) {
        $ReportLine = NewReportLine
        $ReportLine.ConfigItem = "Scheduler Listener Error"
        $ReportLine.Value = ProcessErrorRecord $Result.ErrorRecord
        $ReportLines.Add($ReportLine)
    } else {
        $rows = ConvertFrom-JamsKeyValue ($Result.Output | Out-String)
        foreach ($row in $rows) {
            $ReportLine = NewReportLine
            $ReportLine.ConfigItem = "SchedulerListener/$($row.key)"
            $ReportLine.Section = $row.section
            $ReportLine.Value = $row.value
            if ($row.key -like "*Issuer") {
                    $ReportLine.Issuer = [regex]::Match(($row.value),'.*?dnQualifier=([^,\r\n]+)').Groups[1].Value
            }
            $ReportLines.Add($ReportLine)
        }
    }
} catch {
    $ReportLine = NewReportLine
    $ReportLine.ConfigItem = "Scheduler Listener Error"
    $ReportLine.Value = ProcessErrorRecord $_
    $ReportLines.Add($ReportLine)
}

#### Get WebClient and JAMSServer Scheduler Connector Certificate Details
Write-information "Getting WebClient Scheduler Connector Certificate Details"
try {
    if (-not $APIInstallPath) { Throw "JAMS API install path not found" }
    $Result = Invoke-NativeTool "$SchedulerInstallPath\JAMSRegister.exe" @('LIST', 'CLIENT', 'CONFIGURATION', "/CONFIGFOLDER=`"$APIInstallPath`"")
    if ($Result.ExitCode -ne 0) {
        $ReportLine = NewReportLine
        $ReportLine.ConfigItem = "WebClient Scheduler Connector Error"
        $ReportLine.Value = ProcessErrorRecord $Result.ErrorRecord
        $ReportLines.Add($ReportLine)
    } else {
        $rows = ConvertFrom-JamsKeyValue ($Result.Output | Out-String)
        foreach ($row in $rows) {
            $ReportLine = NewReportLine
            $ReportLine.ConfigItem = "WebClientConnector/$($row.key)"
            $ReportLine.Section = $row.section
            $ReportLine.Value = $row.value
            if ($row.key -like "*Issuer") {
                    $ReportLine.Issuer = [regex]::Match(($row.value),'.*?dnQualifier=([^,\r\n]+)').Groups[1].Value
            }
            $ReportLines.Add($ReportLine)
        }
    }
} catch {
    $ReportLine = NewReportLine
    $ReportLine.ConfigItem = "WebClient Scheduler Connector Error"
    $ReportLine.Value = ProcessErrorRecord $_
    $ReportLines.Add($ReportLine)
}

Write-information "Getting JAMSServer Scheduler Connector Certificate Details"
try {
    $Result = Invoke-NativeTool "$SchedulerInstallPath\JAMSRegister.exe" @('LIST', 'CLIENT', 'CONFIGURATION', "/CONFIGFOLDER=`"$SchedulerInstallPath`"")
    if ($Result.ExitCode -ne 0) {
        $ReportLine = NewReportLine
        $ReportLine.ConfigItem = "JAMSServer Scheduler Connector Error"
        $ReportLine.Value = ProcessErrorRecord $Result.ErrorRecord
        $ReportLines.Add($ReportLine)
    } else {
        $rows = ConvertFrom-JamsKeyValue ($Result.Output | Out-String)
        foreach ($row in $rows) {
            $ReportLine = NewReportLine
            $ReportLine.ConfigItem = "JAMSServerConnector/$($row.key)"
            $ReportLine.Section = $row.section
            $ReportLine.Value = $row.value
            if ($row.key -like "*Issuer") {
                    $ReportLine.Issuer = [regex]::Match(($row.value),'.*?dnQualifier=([^,\r\n]+)').Groups[1].Value
            }
            $ReportLines.Add($ReportLine)
        }
    }
} catch {
    $ReportLine = NewReportLine
    $ReportLine.ConfigItem = "JAMSServer Scheduler Connector Error"
    $ReportLine.Value = ProcessErrorRecord $_
    $ReportLines.Add($ReportLine)
}

#### Get Agent configurations
Write-information "Getting Agent configurations"
try {
    $Agents = Get-JAMSAgent -ErrorAction Stop | where-object {$_.IsExecutionagent}
    ForEach ($Agent in $Agents) {
        $ReportLine = NewReportLine
        $ReportLine.ConfigItem = "Agent/$($Agent.AgentName)"
        $ReportLine.Value = "$($Agent.AgentType) $($Agent.AgentPlatform)"
        $ReportLine.Thumbprint = $Agent.properties.getvalue("thumbprint")
        $ReportLine.Enabled = $Agent.enabled
        $ReportLines.Add($ReportLine)
    }
} catch {
    $ReportLine = NewReportLine
    $ReportLine.ConfigItem = "Agents Error"
    $ReportLine.Value = ProcessErrorRecord $_
    $ReportLines.Add($ReportLine)
}

#### Check for Encryption Key configuration in database, but only get key length, not value
Write-information "Checking for Encryption Key configuration in database"
$Query = @"
SELECT CfgName, LastChange, LastChangeBy, DATALENGTH(BinaryValue) AS BinaryValueLength
FROM dbo.CfgBinary
WHERE CfgName IN ('EKPrimary','EKSecondary')
"@

#### Get JAMS database connection string from Common.config
Write-information "Getting database connection string from Common.config"
try {
    $CommonConfigPath = Join-Path $SchedulerInstallPath 'Common.config'
    [xml]$CommonConfig = Get-Content -Path $CommonConfigPath -ErrorAction Stop
    $ConfigConnection = ($CommonConfig.appSettings.add | Where-Object { $_.key -eq 'ConnectionString' }).value
    if ($ConfigConnection) {
        $DatabaseConnectionString = $ConfigConnection.Trim()
    }
} catch {
    Write-Warning "Could not read Common.config"
}

try {
    $Connection = New-Object System.Data.SqlClient.SqlConnection("$DatabaseConnectionString")
    $Command = $Connection.CreateCommand()
    $Command.CommandText = $Query

    $Adapter = New-Object System.Data.SqlClient.SqlDataAdapter($Command)
    $Table = New-Object System.Data.DataTable
    [void]$Adapter.Fill($Table)

    if ($Table.Rows.Count -gt 0) {
        ForEach ($TableRow in $Table) {
            $ReportLine = NewReportLine
            $ReportLine.ConfigItem = $TableRow.CfgName
            if ($TableRow.BinaryValueLength -is [System.DBNull]) {
                $BinaryValueLength = "Null"
            } else {
                $BinaryValueLength = $TableRow.BinaryValueLength
            }
            $ReportLine.Value = "Length=$($BinaryValueLength)"
            $ReportLine.Enabled = "$($TableRow.LastChange)"
            $ReportLines.Add($ReportLine)
        }
    } else {
        $ReportLine = NewReportLine
        $ReportLine.ConfigItem = "EK Encryption Keys"
        $ReportLine.Value = "Default"
        $ReportLines.Add($ReportLine)
    }
} catch {
    $ReportLine = NewReportLine
    $ReportLine.ConfigItem = "Encryption Key Error"
    $ReportLine.Value = ProcessErrorRecord $_
    $ReportLines.Add($ReportLine)
} finally {
    if ($Connection) {
        $Connection.Dispose()
    }
}


Write-information "Writing csv output file to $OutputFile"
$ReportLines | export-csv -path $OutputFile -NoTypeInformation -Encoding UTF8
Write-information "Please send $OutputFile to JAMSSupport"
Import-csv -path $OutputFile | Out-GridView