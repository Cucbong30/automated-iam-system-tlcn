Start-Transcript -Path "C:\IT-ADMIN\IAM-Project\Scripts\debug.log" -Append

try {
    Import-Module FileServerResourceManager -ErrorAction Stop

    $promFile = "C:\exporter\folder_public_size.prom"
    $path = "C:\PUBLIC-HCMC"
    
    $quota = Get-FsrmQuota -Path $path -ErrorAction Stop

    if ($quota) {
        $data = @"
# HELP fsrm_folder_usage_bytes Used space on folder in bytes
# TYPE fsrm_folder_usage_bytes gauge
fsrm_folder_usage_bytes{path="C_PUBLIC_HCMC"} $($quota.Usage)
# HELP fsrm_folder_limit_bytes Total quota limit on folder in bytes
# TYPE fsrm_folder_limit_bytes gauge
fsrm_folder_limit_bytes{path="C_PUBLIC_HCMC"} $($quota.Size)
"@
        $data | Set-Content -Path $promFile -Encoding utf8
        Write-Host "Success: Both metrics updated."
    }
} catch {
    Write-Error "ERROR: $_"
} finally {
    Stop-Transcript
}