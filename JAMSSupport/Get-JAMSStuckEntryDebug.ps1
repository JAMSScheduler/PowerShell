<#
.SYNOPSIS
    Get-JAMSStuckEntryDebug.ps1
.DESCRIPTION
    Retrieves detailed debugging information for a list of JAMS entries that are stuck,
    including their details from both the Scheduler and Executor services,
    as well as associated agent states and steps.
.NOTES
    Version:	03
    Author:		Ian Jones
    Date:       28/10/2026
#>

# Specify output file path
$OutputPath = "c:\Temp"

# Specify Entry number(s) to check
$EntryNumbers = @(239,236)  # Example entry numbers; replace with actual stuck entry IDs

ForEach ($EntryNumber in $EntryNumbers){

    $OutputFile = "$OutputPath\JAMSSupportEntryDetails-Entry$EntryNumber.txt"
    if (Test-Path -Path $OutputFile){
        Clear-Content -Path $OutputFile
    }

    Write-Output "Getting Entry Details for $EntryNumber"
    Add-Content -Path $OutputFile "**** ENTRY $EntryNumber ****"

    #### ENTRY
    $Entry = $null
    Try {
        $Entry = Get-JAMSEntry $EntryNumber -server localhost -ErrorAction Stop
    } catch {
        Write-Output "Error retrieving entry $EntryNumber $_"
        Add-Content -Path $OutputFile "`nError retrieving entry $EntryNumber $_"
    }
    if ($Entry){
        Add-Content -Path $OutputFile "`n**** Entry $EntryNumber ENTRY Details ****"
        $Entry | Select-Object * | Out-String | Add-Content -Path $OutputFile
        Add-Content -Path $OutputFile "`n**** Entry $EntryNumber ENTRY Audit Details ****"
        $Entry | Select-Object -ExpandProperty AuditTrail | Out-String | Add-Content -Path $OutputFile
        Add-Content -Path $OutputFile "`n**** Entry $EntryNumber ENTRY Element Details ****"
        $Entry | Select-Object -ExpandProperty Elements | Out-String | Add-Content -Path $OutputFile
    }

    #### SCHEDULER
    ## Scheduler service's view of the Entry (TenantID 1 = default tenant)
    $SchedulerEntry = $null
    Write-Output "Getting SCHEDULER Entry Details for $EntryNumber"
    Add-Content -Path $OutputFile "`n**** Entry $EntryNumber SCHEDULER Entry Details ****"
    try {
        $SchedulerEntry = get-jmentry -entryid $EntryNumber -service Scheduler -TenantID 1
        $SchedulerEntry | Select-Object * | Out-String   | Add-Content -Path $OutputFile
    } catch {
        Write-Output "Error retrieving JMEntry $EntryNumber $_"
        Add-Content -Path $OutputFile "`nError retrieving JMEntry $EntryNumber $_"
    }
    Write-Output "Getting SCHEDULER KNOWNJOB Details for $EntryNumber"
    Add-Content -Path $OutputFile "`n**** Entry $EntryNumber SCHEDULER KNOWNJOB Details ****"
    try {
        get-jmknownjob -TenantID 1 | Where-Object {$_.JAMSEntry -eq $EntryNumber} | Select-Object * | Out-String | Add-Content -Path $OutputFile
    } catch {
        Write-Output "Error retrieving KNOWNJOB $EntryNumber $_"
        Add-Content -Path $OutputFile "`nError retrieving KNOWNJOB $EntryNumber $_"
    }

    if ($SchedulerEntry) {
        ## Scheduler's View of the Agent state
        $SchedulerAgent = $null
        Write-Output "Getting SCHEDULER Agent Details for $EntryNumber"
        Add-Content -Path $OutputFile "`n**** Entry $EntryNumber SCHEDULER Agent State ****"
        try {
            $SchedulerAgent = Get-JMAgent -Service Scheduler -agentname $SchedulerEntry.ExecutingAgentName  -TenantID 1
            $SchedulerAgent | Select-Object *  | Out-String   | Add-Content -Path $OutputFile
            $SchedulerAgent.Properties | Select-Object *  | Out-String | Add-Content -Path $OutputFile
        } catch {
            Write-Output "Error retrieving Scheduler JMAgent $($SchedulerEntry.ExecutingAgentName) $_"
            Add-Content -Path $OutputFile "`nError retrieving Scheduler JMAgent $($SchedulerEntry.ExecutingAgentName) $_"
        }
    }

    #### EXECUTOR
    ## Executor's view of the Entry
    $ExecutorEntry = $null
    Write-Output "Getting EXECUTOR Entry Details for $EntryNumber"
    Add-Content -Path $OutputFile "`n**** Entry $EntryNumber EXECUTOR Entry Details ****"
    try {
        $ExecutorEntry = get-jmentry -entryid $EntryNumber -service Executor -TenantID 1
        $ExecutorEntry | Select-Object * | Out-String | Add-Content -Path $OutputFile

        Add-Content -Path $OutputFile "`n**** Entry $EntryNumber EXECUTOR Entry Steps ****`n"
        $ExecutorEntry.steps | Format-Table | Out-String | Add-Content -Path $OutputFile
    } catch {
        Write-Output "Error retrieving Executor JMEntry $EntryNumber $_"
        Add-Content -Path $OutputFile "`nError retrieving Executor JMEntry $EntryNumber $_"
    }

    if ($ExecutorEntry) {
        ## Executor's View of the Agent state
        $ExecutorAgent = $null
        Write-Output "Getting EXECUTOR Agent Details for $EntryNumber"
        Add-Content -Path $OutputFile "`n**** Entry $EntryNumber EXECUTOR Agent $($ExecutorEntry.AgentName) State ****"
        try {
            $ExecutorAgent = get-jmagent -service Executor -agentname $ExecutorEntry.AgentName
            $ExecutorAgent | Select-Object * | Out-String   | Add-Content -Path $OutputFile
            Add-Content -Path $OutputFile "`n**** Entry $EntryNumber EXECUTOR Agent $($ExecutorEntry.AgentName) Steps ****`n"
            $ExecutorAgent.steps | Format-Table | Out-String   | Add-Content -Path $OutputFile
        } catch {
            Write-Output "Error retrieving Executor JMAgent $($ExecutorEntry.AgentName) $_"
            Add-Content -Path $OutputFile "`nError retrieving Executor JMAgent $($ExecutorEntry.AgentName) $_"
        }  
    }
}