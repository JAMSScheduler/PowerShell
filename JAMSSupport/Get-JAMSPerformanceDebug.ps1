<#
.SYNOPSIS
  Get-JAMSPerformanceDebug
  Exports key configuration and performance metrics from JAMS environment
  Run on JAMSScheduler server
  Adjust $OutputFile location to suit server environment if necessary
  Run As Administrator where possible, otherwise JAMDSBA step will be skipped
  Set $DisplayOutput to show results in gridview at end of script execution
  Set $SleepSeconds to the number of extra seconds of Verbose RequestPerformance to capture

.NOTES
  Version:		26
  Author:		Ian Jones
  Date:			14/12/2026
#>

# Disable PSUseDeclaredVarsMoreThanAssignments for VSCode to avoid false psscriptanalyer positives in scriptblocks
[Diagnostics.CodeAnalysis.SuppressMessageAttribute("PSUseDeclaredVarsMoreThanAssignments", "")]
param()

$OutputFile = "C:\Temp\JAMSSupport-PerformanceSummary.csv" # CSV output File.
$DisplayOutput = $true                                     # Display CSV file in Out-GridView at end of script execution?
$SleepSeconds = 0                                          # Number of additional seconds to wait for Verbose RequestPerformance capture.
$InformationPreference = "Continue"                        # Display Information messages during script execution?
$VerbosePreference = "SilentlyContinue"                    # Display Verbose messages during script execution?
$WarningPreference = "Continue"                            # Display Warning messages during script execution?

Import-Module JAMS
$JAMSDefaultServer = "localhost"
$ReportLines = New-Object System.Collections.Generic.List[psobject]

#### FUNCTIONS

# Define ProcessCaughtException Function
Function ProcessCaughtException {
    param([psobject]$Caught)
    Write-Warning "    Error:       $($Caught.Exception.Message)"
    Write-Warning "    Line Number: $($Caught.InvocationInfo.ScriptLineNumber)"
    Write-Warning "    Line:        $($Caught.InvocationInfo.Line)"
}

# Define NewReportLine Function
Function NewReportLine {
    $ReportLine = New-Object psobject
    $ReportLine | Add-Member noteproperty EventTimeUTC ([DateTime]::UtcNow.ToString('dd/MM/yyyy HH:mm:ss.fffffff'))
    $ReportLine | Add-Member noteproperty Type ("")
    $ReportLine | Add-Member noteproperty Item ("")
    $ReportLine | Add-Member noteproperty Value ("")
    $ReportLine | Add-Member noteproperty TimeTaken ("")
    Return ,$ReportLine
}

# Define ProcessEntry Function
function ProcessEntry {
    param([MVPSI.JAMS.Entry]$Entry,[String]$Type,[System.Collections.Generic.List[psobject]]$ReportLines)
    $LogFileStartTime = ""
    $LogFileCompletionTime = ""
    if (($Entry) -and (test-path $Entry.LogFileName)){
        $Logfile = get-content $Entry.LogFileName -Raw
        $regex = [regex]"Entry $($Entry.JAMSEntry) starting at\s+(.*?)(?=\r?\n)"
        $match = $regex.Match($LogFile)
        if ($match.Success){
            $LogFileStartTime = $match.Groups[1].Value
        }
        $regex = [regex]"Job Completed at:\s+(.*?)(?=\r?\n)"
        $match = $regex.Match($LogFile)
        if ($match.Success){
            $LogFileCompletionTime = $match.Groups[1].Value
        }
    }
    $ReportLine = NewReportLine
    $ReportLine.Type = "Entries"
    $ReportLine.Item = "$Type Entry"
    $ReportLine.Value = $Entry.JAMSEntry
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "Entries"
    $ReportLine.Item = "$Type Scheduled Time"
    $ReportLine.Value = $Entry.ScheduledTime
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "Entries"
    $ReportLine.Item = "$Type Hold Time"
    $ReportLine.Value = $Entry.HoldTime
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "Entries Job Log"
    $ReportLine.Item = "$Type Start Time"
    $ReportLine.Value  = $LogFileStartTime
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "Entries"
    $ReportLine.Item = "$Type Start Time"
    $ReportLine.Value = $Entry.StartTime
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "Entries Job Log"
    $ReportLine.Item = "$Type Completion Time"
    $ReportLine.Value  = $LogFileCompletionTime
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "Entries"
    $ReportLine.Item = "$Type Completion Time"
    $ReportLine.Value = $Entry.CompletionTime
    $ReportLines.Add($ReportLine)
    Return ,$ReportLines
}

# Define ProcessFolder Function
function ProcessFolder {
    param([System.Collections.Generic.List[psobject]]$ReportLines,[String]$PathPrefix,[String]$Type,[String]$Item)

    $ReportLine = NewReportLine
    $ReportLine.Type = "$Type File Count"
    $ReportLine.Item = $Item

    if (Split-Path -Path $ReportLine.Item -IsAbsolute){
        $Path = $ReportLine.Item
    } else {
        $Path = "$PathPrefix\$($ReportLine.Item)"
    }
    try {
        if (Test-Path $Path) {
 
            # Count files in folder location and time taken to count them
            $i = 0
            $ReportLine.TimeTaken = measure-command {
                Get-ChildItem -Path $Path -File | ForEach-Object {
                    $i++
                }
            }
            $ReportLine.Value = $i
            $ReportLines.Add($ReportLine)

            $topFiles = [System.Collections.Generic.List[System.IO.FileInfo]]::new(5)
            $DateCutoff = (Get-Date).AddHours(-24)
            
            # Get top recent log files by size
            $i = 0
            Get-ChildItem -File $Path | ForEach-Object {
                $file = $_
                $i++
                if ($file.LastWriteTime -gt $DateCutoff){
                    if ($topFiles.Count -lt 5) {
                        $topFiles.Add($file)
                    } else {
                        # Find the smallest file in the current top list
                        $smallest = $topFiles | Sort-Object Length | Select-Object -First 1
                
                        # Replace it if the current file is larger
                        if ($file.Length -gt $smallest.Length) {
                            $index = $topFiles.IndexOf($smallest)
                            $topFiles[$index] = $file
                        }
                    }
                }
            }

            foreach ($TopFile in $TopFiles | Sort-Object Length -Descending ){
                $ReportLine = NewReportLine
                $ReportLine.Type = "$Type File Recent Top 5 Bytes"
                $ReportLine.Item = $TopFile.FullName
                $ReportLine.Value = $TopFile.Length
                $ReportLine.EventTimeUTC = $TopFile.LastWriteTimeUtc
                $ReportLines.Add($ReportLine)
            }

        } else {
            $ReportLines.Add($ReportLine)
            Write-Host "    $Path was not found and skipped"
        }
        
    } Catch {
        ProcessCaughtException $_
    }

    Return ,$ReportLines
}


#### INITIALISATION

Write-Information "Checking   Start Logging Levels"
try {
    $ReportLine = NewReportLine
    $ReportLine.Type = "Scheduler"
    $ReportLine.Item = "RequestPerformance Start Logging Level"
    $ReportLine.Value = (Get-JMTraceSource -service Scheduler | where-object {$_.name -eq "RequestPerformance"}).Level
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "Executor"
    $ReportLine.Item = "RequestPerformance Start Logging Level"
    $ReportLine.Value = (Get-JMTraceSource -service Executor | where-object {$_.name -eq "RequestPerformance"}).Level
    $ReportLines.Add($ReportLine)
    $ReportLine.Type = "Scheduler"
    $ReportLine.Item = "SchedulerEntrySenderWCF Start Logging Level"
    $ReportLine.Value = (Get-JMTraceSource -service Scheduler | where-object {$_.name -eq "SchedulerEntrySenderWCF"}).Level
    $ReportLines.Add($ReportLine)
} Catch {
    ProcessCaughtException $_
}

Write-Information "Enabling   Verbose Logging"
try {
    set-JMRecentEventLimit -Service Scheduler -EventLimit 5000  
    set-JMRecentEventLimit -Service Executor -EventLimit 5000
    set-JMTraceSource -sourcename RequestPerformance verbose -service Scheduler
    set-JMTraceSource -sourcename RequestPerformance verbose -service Executor
    set-JMTracesource -sourceName SchedulerEntrySenderWCF verbose -service Scheduler 
} Catch {
    ProcessCaughtException $_
}


#### MAINLINE

Write-Information "Getting    ComputerInfo"
Try {
    $ComputerInfo = Get-ComputerInfo
    $ReportLine = NewReportLine
    $ReportLine.Type = "ComputerInfo"
    $ReportLine.Item = "CsName"
    $ReportLine.Value = $ComputerInfo.CsName
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "ComputerInfo"
    $ReportLine.Item = "OsTotalVisibleMemorySize GB"
    $ReportLine.Value = [Math]::Round($ComputerInfo.OsTotalVisibleMemorySize / 1MB, 2)
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "ComputerInfo"
    $ReportLine.Item = "OsFreePhysicalMemory GB"
    $ReportLine.Value = [Math]::Round($ComputerInfo.OsFreePhysicalMemory / 1MB, 2)
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "ComputerInfo"
    $ReportLine.Item = "CsNumberOfLogicalProcessors"
    $ReportLine.Value = $ComputerInfo.CsNumberOfLogicalProcessors
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "ComputerInfo"
    $ReportLine.Item = "CsNumberOfProcessors"
    $ReportLine.Value = $ComputerInfo.CsNumberOfProcessors
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "ComputerInfo"
    $ReportLine.Item = "OsName"
    $ReportLine.Value = $ComputerInfo.OsName
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "ComputerInfo"
    $ReportLine.Item = "OSArchitecture"
    $ReportLine.Value = $ComputerInfo.OSArchitecture
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "ComputerInfo"
    $ReportLine.Item = "HyperVisorPresent"
    $ReportLine.Value = $ComputerInfo.HyperVisorPresent
    $ReportLines.Add($ReportLine)
} Catch {
    ProcessCaughtException $_
}

# Check whether script is being run from a terminal with run as administrator privileges
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
$RunningAsAdmin = $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

Write-Information "Getting    JAMS Version"
Try {
    $ReportLine = NewReportLine
    $ReportLine.Type = "Scheduler"
    $ReportLine.Item = "Version"
    $ReportLine.Value = (get-jmversion)
    $ReportLines.Add($ReportLine)
} Catch {
    ProcessCaughtException $_
}

Write-Information "Getting    JAMS Licence Info"
Try {
    $ReportLine = NewReportLine
    $ReportLine.Type = "Scheduler"
    $ReportLine.Item = "Licence"
    $ReportLine.Value = ((get-jmlicense).trim()).Replace("`r`n", ' | ')
    $ReportLines.Add($ReportLine)
} Catch {
    ProcessCaughtException $_
}

Write-Information "Getting    CPU Usage"
Try {
    $CounterSamplesAveragedByProcess = @()
    $CounterSamples = (Get-Counter '\Process(*)\% Processor Time' -MaxSamples 5 -erroraction SilentlyContinue).CounterSamples
    $InstanceNames = $CounterSamples.InstanceName | sort-object | Get-Unique
    ForEach ($InstanceName in $InstanceNames){
        $CookedValues = ($CounterSamples | Where-Object{$_.InstanceName -eq $InstanceName}).CookedValue
        $CounterSampleAveragedByProcess = New-Object psobject
        $CounterSampleAveragedByProcess | Add-Member noteproperty InstanceName ($InstanceName)
        $AverageCookedValue = ($CookedValues|Measure-Object -Average | select-object -ExpandProperty Average)
        $CounterSampleAveragedByProcess | Add-Member noteproperty CookedValue ([math]::round($AverageCookedValue,2))
        $CounterSamplesAveragedByProcess += $CounterSampleAveragedByProcess
    }
    $CPU = $CounterSamplesAveragedByProcess | Where-Object{($_.InstanceName -eq "idle")}
    $ReportLine = NewReportLine
    $ReportLine.Type = "CPU"
    $ReportLine.Item = "idle % / CsNumberOfLogicalProcessors"
    $ReportLine.Value = $CPU.CookedValue / $ComputerInfo.CsNumberOfLogicalProcessors
    $ReportLines.Add($ReportLine)
    $TopCPU = $CounterSamplesAveragedByProcess | Where-Object{($_.InstanceName -ne "idle") -and ($_.InstanceName -ne "_total")} | Sort-Object -Descending CookedValue | Select-Object -first 10
    ForEach ($TopCPU in $TopCPU){
        $ReportLine = NewReportLine
        $ReportLine.Type = "CPU Top 10"
        $ReportLine.Item = "$($TopCPU.InstanceName) %"
        $ReportLine.Value = $TopCPU.CookedValue
        $ReportLines.Add($ReportLine)
    }
} Catch {
    ProcessCaughtException $_
}

Write-Information "Getting    JAMSScheduler Process Details"
Try {
    $Process = get-process JAMSScheduler
    $ReportLine = NewReportLine
    $ReportLine.Type = "Scheduler Process"
    $ReportLine.Item = "Working Set GB"
    $ReportLine.Value = [math]::round($Process.Workingset/1GB,2)
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "Scheduler Process"
    $ReportLine.Item = "Handle Count"
    $ReportLine.Value = $Process.HandleCount
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "Scheduler Process"
    $ReportLine.Item = "Install Path"
    $ReportLine.Value = $InstallPath = ((Get-WmiObject win32_service | Where-Object{$_.Name -eq 'JAMSScheduler'}).Pathname).replace('"','')|Split-Path -Parent
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "Scheduler Process"
    $ReportLine.Item = "CPU %"
    $ReportLine.Value = ($CounterSamplesAveragedByProcess | Where-Object{$_.InstanceName -eq "jamsscheduler"}).CookedValue
    $ReportLines.Add($ReportLine)
} Catch {
    ProcessCaughtException $_
}

Write-Information "Getting    JAMSExecutor Process Details"
Try {
    $Process = get-process JAMSExecutor
    $ReportLine = NewReportLine
    $ReportLine.Type = "Executor Process"
    $ReportLine.Item = "Working Set GB"
    $ReportLine.Value = [math]::round($Process.Workingset/1GB,2)
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "Executor Process"
    $ReportLine.Item = "Handle Count"
    $ReportLine.Value = $Process.HandleCount
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "Executor Process"
    $ReportLine.Item = "CPU %"
    $ReportLine.Value = ($CounterSamplesAveragedByProcess | Where-Object{$_.InstanceName -eq "jamsexecutor"}).CookedValue
    $ReportLines.Add($ReportLine)
} Catch {
    ProcessCaughtException $_
}

Write-Information "Getting    JAMSServer Process Details"
Try {
    $Process = get-process JAMSServer
    $ReportLine = NewReportLine
    $ReportLine.Type = "Server Process"
    $ReportLine.Item = "Working Set GB"
    $ReportLine.Value = [math]::round($Process.Workingset/1GB,2)
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "Server Process"
    $ReportLine.Item = "Handle Count"
    $ReportLine.Value = $Process.HandleCount
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "Server Process"
    $ReportLine.Item = "CPU %"
    $ReportLine.Value = ($CounterSamplesAveragedByProcess | Where-Object{$_.InstanceName -eq "jamsserver"}).CookedValue
    $ReportLines.Add($ReportLine)
} Catch {
    ProcessCaughtException $_
}

Write-Information "Getting    Local Drive Space"
Try {
    $Drives = Get-WmiObject -Class win32_logicaldisk
    ForEach ($Drive in $Drives){
        $ReportLine = NewReportLine
        $ReportLine.Type = "Drive Free Space GB"
        $ReportLine.Item = $Drive.DeviceID
        $ReportLine.Value = [math]::Round($Drive.FreeSpace/1GB,2)
        $ReportLines.Add($ReportLine)
    }
} Catch {
    ProcessCaughtException $_
}

Write-Information "Getting    JAMS Failover Configuration"
Try {
    $FailoverStatus = Get-JAMSFailoverStatus
    $Props = Get-Member -InputObject $FailoverStatus -MemberType NoteProperty
    foreach($prop in $props) {
        $ReportLine = NewReportLine
        $ReportLine.Type = "Failover"
        $ReportLine.Item = $Prop.Name
        $PropValue =  $FailoverStatus | Select-Object -ExpandProperty $Prop.Name
        $ReportLine.Value = $PropValue
        $ReportLines.Add($ReportLine)
    }
} Catch {
    ProcessCaughtException $_
}

Write-Information "Getting    JAMS Configuration"
Try {
    $Configuration = get-item JAMS::localhost\Configuration\Configuration

    foreach ($ConfigurationProperty in $Configuration.Properties.Propertyname | Where-Object{$_ -notin "ScheduleExamples"}){
        $ReportLine = NewReportLine
        $ReportLine.Type = "Configuration"
        $ReportLine.Item = $ConfigurationProperty
        $ReportLine.Value = $Configuration.Properties.GetValue($ConfigurationProperty)
        $ReportLines.Add($ReportLine)
    }
} Catch {
    ProcessCaughtException $_
}

Write-Information "Getting    jamsrequests MSMQ Queue Count"
Try {
    $JAMSQueue = Get-WmiObject Win32_PerfFormattedData_msmq_MSMQQueue | Where-Object{$_.Name -match "\\jamsrequests" }
    $ReportLine = NewReportLine
    $ReportLine.Type = "MSMQ Queue Count"
    $ReportLine.Item = "jamsrequests"
    $ReportLine.Value = $JAMSQueue.MessagesInQueue
    $ReportLines.Add($ReportLine)
} Catch {
    ProcessCaughtException $_
}

if ($RunningAsAdmin){
    Try {
        $ReportLine = NewReportLine
        $ReportLine.Type = "MSMQ Queue Count"
        $ReportLine.Item = "Get-JMMsmq Count"
        $ReportLine.Value = (get-JMMsmq).count
        $ReportLines.Add($ReportLine)
    } Catch {
        ProcessCaughtException $_
    }

    Write-Information "Getting    JAMSDBA Config"
    Try {
        Set-Location $InstallPath
        $JAMSDBAResult = & '.\JAMSDBA.exe'  `
        get config
        $JAMSDBAConfigs = $JAMSDBAResult | Select-Object -skip 3 | Select-Object -SkipLast 1
        foreach ($JAMSDBAConfig in $JAMSDBAConfigs){
            $Name,$Value,$null=$JAMSDBAConfig -split "\s\s+"
            $ReportLine = NewReportLine
            $ReportLine.Type = "JAMSDBA"
            $ReportLine.Item = $Name
            $ReportLine.Value = $Value
            $ReportLines.Add($ReportLine)
        }
    } Catch {
        ProcessCaughtException $_
    }
} else {
    Write-Information "Skipping   JAMSDBA Config (terminal not started with Run As Administrator)"
}

Write-Information "Getting    System Time Information"
$TimestampLocal = Get-Date
$TimestampUTC = $TimeStampLocal.ToUniversalTime()
$ReportLine = NewReportLine
$ReportLine.Type = "Time"
$ReportLine.Item = "Timezone"
$ReportLine.Value = [System.TimeZoneInfo]::local
$ReportLines.Add($ReportLine)
$ReportLine = NewReportLine
$ReportLine.Type = "Time"
$ReportLine.Item = "Snapshot Local"
$ReportLine.Value = $TimestampLocal.ToString("yyyyMMdd HH:mm:ss")
$ReportLines.Add($ReportLine)
$ReportLine = NewReportLine
$ReportLine.Type = "Time"
$ReportLine.Item = "Snapshot UTC"
$ReportLine.Value = $TimestampUTC.ToString("yyyyMMdd HH:mm:ss")
$ReportLines.Add($ReportLine)

Try {
    $TempLocation = $Configuration.Properties.GetValue("TempLocation")
    Write-Information "Processing Temp Location $TempLocation"
    $ReportLines = ProcessFolder $ReportLines $TempLocation "Temp Location" $TempLocation
} Catch {
    ProcessCaughtException $_
}

# List of override log locations will derived from both Folder and Job properties
$OverrideLogLocations = @()

try {
    Write-Information "Processing Folders"
    $Folders = Get-ChildItem JAMS::localhost\ -ObjectType Folder -IgnorePredefined -recurse
    
    ForEach ($Folder in $Folders){
        $FullFolder = Get-Item $folder.PSPath
        $OverrideLogLocation = $FullFolder.properties.GetValue("LogLocation")
        if ( $OverrideLogLocation -and ($OverrideLogLocations -notcontains $OverrideLogLocation)){
            $OverrideLogLocations += $OverrideLogLocation
        }
    }
} catch {
    ProcessCaughtException $_  
}

Write-Information "Processing Job Definitions"
Try {
    $i = 0
    ForEach($Folder in $Folders){
        Get-ChildItem $Folder.PSPath -ObjectType Job |
        ForEach-Object {
            $i++
            $Job = $_
            $OverrideLogLocation = $Job.properties.GetValue("LogLocation")
            if ( $OverrideLogLocation -and ($OverrideLogLocations -notcontains $OverrideLogLocation)){
                $OverrideLogLocations += $OverrideLogLocation
            }
        }
    }
    $ReportLine = NewReportLine
    $ReportLine.Type = "Job Definitions"
    $ReportLine.Item = "Count"
    $ReportLine.Value = $i
    $ReportLines.Add($ReportLine)
} Catch {
    ProcessCaughtException $_
}

Write-Information "Checking   Override Log Locations:"
if ($OverrideLogLocations){
    foreach ($OverrideLogLocation in $OverrideLogLocations){
        Write-Information "             $OverrideLogLocation"
    }
} else {
    Write-Information "             None"
}


Try {
    $DefaultLogLocation = $Configuration.Properties.GetValue("DefaultLogLocation")
    Write-Information "Processing Default Log Location $DefaultLogLocation"
    $ReportLines = ProcessFolder $ReportLines $DefaultLogLocation "Default Log Location" $DefaultLogLocation
    ForEach ($OverrideLogLocation in $OverrideLogLocations){
        Write-Information "Processing Default Log Location Override $OverrideLogLocation"
        $ReportLines = ProcessFolder $ReportLines $DefaultLogLocation "Default Log Location Override" $OverrideLogLocation
    }

} Catch {
    ProcessCaughtException $_
}

$CommonLogLocation = $Configuration.Properties.GetValue("CommonLogLocation")
if ($CommonLogLocation){
    Try {
        $CommonLogLocation = $Configuration.Properties.GetValue("CommonLogLocation")
        Write-Information "Processing Common Log Location $CommonLogLocation"
        $ReportLines = ProcessFolder $ReportLines $CommonLogLocation "Common Log Location" $CommonLogLocation
        ForEach ($OverrideLogLocation in $OverrideLogLocations){
            Write-Information "Processing Common Log Location Override $OverrideLogLocation"
            $ReportLines = ProcessFolder $ReportLines $CommonLogLocation "Common Log Location Override" $OverrideLogLocation
        }
    } Catch {
        ProcessCaughtException $_
    }
}

Write-Information "Getting    JAMSPurgeHistory Details"
Try {
    $Job = get-item JAMS::localhost\JAMS\JAMSPurgeHistory
    $ReportLine = NewReportLine
    $ReportLine.Type = "JAMSPurgeHistory"
    $ReportLine.Item = "LastSuccessUTC"
    $ReportLine.Value = $Job.LastSuccessUTC
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "JAMSPurgeHistory"
    $ReportLine.Item = "LastErrorUTC"
    $ReportLine.Value = $Job.LastErrorUTC
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "JAMSPurgeHistory"
    $ReportLine.Item = "LastFatalUTC"
    $ReportLine.Value = $Job.LastFatalUTC
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "JAMSPurgeHistory"
    $ReportLine.Item = "MINROWS"
    $ReportLine.Value = ($Job.Parameters | where-object {$_.ParamName -eq "MINROWS"}).DefaultValue
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "JAMSPurgeHistory"
    $ReportLine.Item = "MAXROWS"
    $ReportLine.Value = ($Job.Parameters | where-object {$_.ParamName -eq "MAXROWS"}).DefaultValue
    $ReportLines.Add($ReportLine)
    $ReportLine = NewReportLine
    $ReportLine.Type = "JAMSPurgeHistory"
    $ReportLine.Item = "DAYS"
    $ReportLine.Value = ($Job.Parameters | where-object {$_.ParamName -eq "DAYS"}).DefaultValue
    $ReportLines.Add($ReportLine)
} catch {
    ProcessCaughtException $_    
}

Write-Information "Getting    JAMS Entries"
Try {
    $ReportLine = NewReportLine
    $ReportLine.Type = "Entries"
    $ReportLine.Item = "Entry Count"
    $ReportLine.TimeTaken = measure-command {$Count = ($Entries = Get-JAMSEntry).Count}
    $ReportLine.Value = $Count
    $ReportLines.Add($ReportLine)
    # Get list of unique Entry Current States and count each
    $EntryStates = $Entries.CurrentState | Sort-Object | Get-Unique
    foreach ($EntryState in $EntryStates){
        $ReportLine = NewReportLine
        $ReportLine.Type = "Entries"
        $ReportLine.Item = "$EntryState"
        $ReportLine.Value = ($Entries | Where-Object{$_.CurrentState -eq $EntryState}).Count
        $ReportLines.Add($ReportLine)
    }
    # Get list of unique Execution Methods within Entries and count each
    $EntryMethods = $Entries.MethodName | Sort-Object | Get-Unique
    foreach ($EntryMethod in $EntryMethods){
        $EntriesByMethod = $Entries | Where-Object{$_.MethodName -eq $EntryMethod}
        $ReportLine = NewReportLine
        $ReportLine.Type = "Entries"
        $ReportLine.Item = "$EntryMethod"
        $ReportLine.Value = $EntriesByMethod.Count
        $ReportLines.Add($ReportLine)
        # Get list of unique Current States within each Execution Method and count each
        $EntryStatesByMethod = $EntriesByMethod.CurrentState | Sort-Object | Get-Unique
        foreach ($EntryStateByMethod in $EntryStatesByMethod){
            $ReportLine = NewReportLine
            $ReportLine.Type = "Entries"
            $ReportLine.Item = "$EntryMethod $EntryStateByMethod"
            $ReportLine.Value = ($EntriesByMethod | Where-Object{$_.CurrentState -eq $EntryStateByMethod}).Count
            $ReportLines.Add($ReportLine)
        }
    }

    Try {
        $LastStartedEntry = $Entries | Where-Object{($_.CurrentState -eq "Executing") } | Sort-Object StartTime | select-object -last 1
        $ReportLines = ProcessEntry $LastStartedEntry "Last Started Executing" $ReportLines
    } Catch {
        ProcessCaughtException $_
    }
    
    Try {
        $LastCompletedEntry = $Entries | Where-Object{($_.CurrentState -eq "Complete") -or ($_.CurrentState -eq "CompletedKept") } | Sort-Object CompletionTime | select-object -last 1
        $ReportLines = ProcessEntry $LastCompletedEntry "Last Completed" $ReportLines
    } Catch {
        ProcessCaughtException $_
    }

} Catch {
    ProcessCaughtException $_
}

Write-Information "Getting    JAMS Agent Definitions"
Try {
    $Agents = Get-JAMSAgent | Where-Object {$_.IsExecutionAgent -eq $true}
    $ReportLine = NewReportLine
    $ReportLine.Type = "Agent Definitions"
    $ReportLine.Item = "Count"
    $ReportLine.Value = $Agents.Count
    $ReportLines.Add($ReportLine)

    $AgentStates =  $Agents.AgentState | Sort-Object | Get-Unique
    # Get list of unique Agent States and count each
    ForEach ($AgentState in $AgentStates){
        $ReportLine = NewReportLine
        $ReportLine.Type = "Agent Definitions"
        $ReportLine.Item = "$AgentState"
        $ReportLine.Value = ($Agents | Where-Object{$_.AgentState -eq $AgentState}).Count
        $ReportLines.Add($ReportLine)
    }
    # Get list of unique Agent Type/Platform combinations and count each
    $AgentTypePlatforms = $Agents | Group-Object "AgentType","AgentPlatform" | ForEach-Object{ $_.Group | Select-Object "AgentType","AgentPlatform" -First 1} | Sort-Object "AgentType","AgentPlatform"
    foreach ($AgentTypePlatform in $AgentTypePlatforms){
        $AgentsByAgentTypePlatform = $Agents | Where-Object{($_.AgentType -eq $AgentTypePlatform.AgentType) -and ($_.AgentPlatform -eq $AgentTypePlatform.AgentPlatform)}
        $ReportLine = NewReportLine
        $ReportLine.Type = "Agent Definitions"
        $ReportLine.Item = "$($AgentTypePlatform.AgentType) $($AgentTypePlatform.AgentPlatform)"
        $ReportLine.Value = $AgentsByAgentTypePlatform.Count
        $ReportLines.Add($ReportLine)
        # Get list of unique Agent States within each Agent Type/Platform combination and count each
        $AgentStatesByAgentTypePlatform = $AgentsByAgentTypePlatform.AgentState | Sort-Object | Get-Unique
        foreach ($AgentStateByAgentTypePlatform in $AgentStatesByAgentTypePlatform){
            $ReportLine = NewReportLine
            $ReportLine.Type = "Agent Definitions"
            $ReportLine.Item = "$($AgentTypePlatform.AgentType) $($AgentTypePlatform.AgentPlatform) $AgentStateByAgentTypePlatform"
            $ReportLine.Value = ($AgentsByAgentTypePlatform | Where-Object{$_.AgentState -eq $AgentStateByAgentTypePlatform}).Count
            $ReportLines.Add($ReportLine)
        }
    }
} Catch {
    ProcessCaughtException $_
}

Write-Information "Getting    SchedulerEntrySenderWCF Queue Length"
Try {

    $TraceEvents = $null
    $StartTimeUTC = [DateTime]::UtcNow
    $waitcount = 0
    While (($null -eq $TraceEvents) -and ($waitcount -lt 24)) {
        start-sleep 5
        $waitcount++
        $TraceEvents = Get-JMTraceEvents -Service Scheduler | Where-Object {$_.EventTimeUTC -gt $StartTimeUTC -and $_.Source -eq "SchedulerEntrySenderWCF" -and $_.Message -match "current queue:" }
    }
  
    $ReportLine = NewReportLine
    $ReportLine.Type = "SchedulerEntrySenderWCF"
    $ReportLine.Item = "QueueLength"
    $ReportLine.TimeTaken = $TraceEvent.EventTimeUTC
    if ($TraceEvents){
        $TraceEvent = $TraceEvents | Select-Object -Last 1
        $null = $TraceEvent.Message -match 'current queue: (\d+)'
        $ReportLine.Value = $($Matches[1])
    } else {
        $ReportLine.Value = "No SchedulerEntrySenderWCF Events Found"
    }
    $ReportLines.Add($ReportLine)
 
} Catch {
    ProcessCaughtException $_
}


#### FINALISATION

Write-Information "Waiting    $SleepSeconds seconds"
Start-Sleep $SleepSeconds
$ServiceLogLines = @()
try {
    Get-JMTraceEvents -Service Executor | Where-Object {$_.Source -eq "RequestPerformance"} | ForEach-Object {
        $ServiceLogLines += [PSCustomObject]@{
            Service = "Executor"
            Source = $_.Source
            Message = $_.Message
            EventTimeUTC = $_.EventTimeUTC
        }
    }
    Get-JMTraceEvents -Service Scheduler | Where-Object {$_.Source -eq "RequestPerformance"} | ForEach-Object {
        $ServiceLogLines += [PSCustomObject]@{
        Service = "Scheduler"
        Source = $_.Source
        Message = $_.Message
        EventTimeUTC = $_.EventTimeUTC
        }
    }
        
    foreach ($ServiceLogLine in ($ServiceLogLines | sort-object EventTimeUTC)){
        $ReportLine = NewReportLine
        $ReportLine.Type = $ServiceLogLine.Service
        $ReportLine.Item = $ServiceLogLine.Source
        $ReportLine.Value = $ServiceLogLine.Message
        $ReportLine.EventTimeUTC = $ServiceLogLine.EventTimeUTC.ToString('dd/MM/yyyy HH:mm:ss.fffffff')
        $ReportLines.Add($ReportLine)
    }
} Catch {
    ProcessCaughtException $_
}

Write-Information "Disabling  Verbose Logging"
try {
    set-JMTraceSource -sourcename RequestPerformance Error -service Scheduler
    set-JMTraceSource -sourcename RequestPerformance Error -service Executor
    Set-JMTracesource -sourceName SchedulerEntrySenderWCF Error -service Scheduler
} Catch {
    ProcessCaughtException $_
}

Write-Information "Checking End Logging Levels (Error Expected)"
try {
    $ReportLine = NewReportLine
    $ReportLine.Type = "Scheduler"
    $ReportLine.Item = "RequestPerformance End Logging Level"
    $RequestPerformanceLoggingLevel = (Get-JMTraceSource -service Scheduler | where-object {$_.name -eq "RequestPerformance"}).Level
    $ReportLine.Value = $RequestPerformanceLoggingLevel
    $ReportLines.Add($ReportLine)
    Write-Information "    Scheduler RequestPerformance:       $RequestPerformanceLoggingLevel"
    $ReportLine = NewReportLine
    $ReportLine.Type = "Executor"
    $ReportLine.Item = "RequestPerformance End Logging Level"
    $RequestPerformanceLoggingLevel = (Get-JMTraceSource -service Executor | where-object {$_.name -eq "RequestPerformance"}).Level
    $ReportLine.Value = $RequestPerformanceLoggingLevel
    $ReportLines.Add($ReportLine)
    Write-Information "    Executor  RequestPerformance:       $RequestPerformanceLoggingLevel"
    $ReportLine = NewReportLine
    $ReportLine.Type = "Scheduler"
    $ReportLine.Item = "SchedulerEntrySenderWCF End Logging Level"
    $SchedulerEntrySenderWCFLoggingLevel = (Get-JMTraceSource -service Scheduler | where-object {$_.name -eq "SchedulerEntrySenderWCF"}).Level
    $ReportLine.Value = $SchedulerEntrySenderWCFLoggingLevel
    $ReportLines.Add($ReportLine)
    Write-Information "    Scheduler SchedulerEntrySenderWCF:  $SchedulerEntrySenderWCFLoggingLevel"
} Catch {
    ProcessCaughtException $_
}

$ReportLines|Export-Csv -Path $OutputFile -NoTypeInformation
Write-Information "*** COMPLETE ***"
Write-Information "Please send $Outputfile to JAMSSupport"

if ($DisplayOutput){
    Import-CSV -Path $OutputFile | Out-GridView
}