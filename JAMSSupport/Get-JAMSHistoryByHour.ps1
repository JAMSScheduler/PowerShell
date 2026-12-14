<#
.SYNOPSIS
  Retrieves a set of History records for issue analysis and writes them to a CSV file
  Queries the specified period hour-by-hour to avoid hitting the History Query Limit and minimising memory usage in busy environments
.NOTES
  Version:		05
  Author:		Ian Jones
  Date:			08/12/2026
#>
 
Import-Module JAMS
$JAMSServerName = "localhost"
$OutputFile = "C:\Temp\JAMSSupport_History.csv"
$PeriodEnd = [datetime]'2026-12-08 12:00'  # yyyy-MM-dd HH:mm, local time
$LookBackHours = -12
$OutDateFormat = "dd/MM/yyyy HH:mm:ss"

$FolderName = "\"
$JobName = "*"
$IncludeSuccess = $true
$IncludeInfo = $true
$IncludeWarning = $true
$IncludeError = $true
$IncludeFatal = $true
$CheckSched = $false
$CheckHold = $false
$CheckStart = $false
$CheckCompletion = $true
$InformationPreference = "Continue"

if(Test-Path -Path $OutputFile){
    Clear-Content $OutputFile
}

Try {
    $HistoryQueryLimit = (Get-Childitem JAMS::$JAMSServerName\Configuration\Configuration\HistoryQueryLimit -ErrorAction Stop).Value
    Write-Information "History Query Limit $HistoryQueryLimit"
} catch {
    Write-Information "Unable to retrieve History Query Limit - results may be incomplete!"
    $HistoryQueryLimit = 999999
}

$Selector = New-Object System.Collections.Generic.List[MVPSI.JAMS.HistorySelection]
$Selector.Add((New-Object MVPSI.JAMS.HistorySelection([MVPSI.JAMS.HistorySelectionField]::FolderName, [MVPSI.JAMS.ComparisonOperator]::MatchFolderRecursively, $FolderName))) 
$Selector.Add((New-Object MVPSI.JAMS.HistorySelection([MVPSI.JAMS.HistorySelectionField]::JobName, [MVPSI.JAMS.ComparisonOperator]::Like, $JobName)))
$JAMSServer = [MVPSI.JAMS.Server]::getserver($JAMSServerName)

function GetJAMSHistory {
    param([system.datetime]$pStartDate,[system.datetime]$pEndDate,[int]$pHistoryQueryLimit)

    $Hists = [MVPSI.JAMS.History]::Find($Selector, $pStartDate, $pEndDate, $IncludeSuccess, $IncludeInfo, $IncludeWarning, $IncludeError, $IncludeFatal, $CheckSched, $CheckHold, $CheckStart, $CheckCompletion, [MVPSI.JAMS.HistorySearchOptions]::None, $JAMSServer) `
       |Select-Object `
            Entry,
            Name,
            JobName,
            @{Name="QualfiedName";Expression={$_.Job.QualifiedName}},
            @{Name="MethodName";Expression={$_.Job.MethodName}},
            HistoryID,
            RestartCount,
            JAMSEntry,
            @{Name="Queue";Expression={$_.Properties.GetValue("BatchQueue")}},
            @{Name="ScheduledTimeUTC";Expression={$_.ScheduledTimeUTC.ToString($OutDateFormat)}},
            @{Name="HoldTimeUTC";Expression={$_.HoldTimeUTC.ToString($OutDateFormat)}},
            @{Name="StartTimeUTC";Expression={$_.StartTimeUTC.ToString($OutDateFormat)}},
            @{Name="CompletionTimeUTC";Expression={$_.CompletionTimeUTC.ToString($OutDateFormat)}},
            @{Name="ScheduledTime";Expression={$_.ScheduledTime.ToString($OutDateFormat)}},
            @{Name="HoldTime";Expression={$_.HoldTime.ToString($OutDateFormat)}},
            @{Name="StartTime";Expression={$_.StartTime.ToString($OutDateFormat)}},
            @{Name="CompletionTime";Expression={$_.CompletionTime.ToString($OutDateFormat)}},
            ElapsedTime,
            RON,
            ParentRRON,
            RRON,
            JobID,
            JAMSID,
            InitiatorType,
            InitiatorID,
            InitiatorRestartCount,
            InitiatorUid,
            FinalStatusCode,
            FinalStatus,
            FinalSeverity,
            SubmittedBy,
            EntryType,
            ParentFolderName,
            ExecutingAgentName,
            Tags,
            LogFileName
        $Hists|Export-Csv -Path $OutputFile -NoTypeInformation -Append
        $HistsCount = $Hists.Count
        if ($HistsCount -ge $pHistoryQueryLimit){
            Write-Error "History Query Limit of $pHistoryQueryLimit exceeded! Please increase History Query Limit in JAMS Configuration and rerun."
            $Row = [ordered]@{}
            foreach ($Property in $Hists[0].PSObject.Properties.Name) {
                $Row[$Property] = $null
            }
            $Row["Name"] = "==== History Query Limit of $pHistoryQueryLimit Exceeded ===="
            [PSCustomObject]$Row | Export-Csv -Path $OutputFile -NoTypeInformation -Append
        }
        Write-Information "Got History from $($pStartDate) to $($pEndDate) $HistsCount"

}

foreach ($LookBackStart in $LookBackHours..-1){
    $LookBackEnd = $LookBackStart+1
    $StartDate = $PeriodEnd.AddHours($LookBackStart)
    $EndDate = $PeriodEnd.AddHours($LookBackEnd)
    GetJAMSHistory -pStartDate $StartDate -pEndDate $EndDate -pHistoryQueryLimit $HistoryQueryLimit
}