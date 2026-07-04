Invoke-Command -ComputerName "CUCBONG-DC01" -ScriptBlock {
    Start-ADSyncSyncCycle -PolicyType Delta
}