[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
# 1. THƯ VIỆN
[void][System.Reflection.Assembly]::LoadWithPartialName("MySql.Data")

# 2. CẤU HÌNH 
$CsvPath  = "C:\PUBLIC-HCMC\public-hcmc\HRS\HRS-PRIVATE\HR_Master_Data_Export.csv"
$DbServer = "10.222.222.20"
$DbUser   = "thaibao"; $DbPass = "key"; $DbName = "orangehrm"

# 3. SQL  ---
$SqlQuery = @"
SELECT 
    e.employee_id, 
    MAX(u.user_name) as username, 
    e.emp_firstname, 
    e.emp_lastname, 
    e.emp_work_email,
    e.emp_oth_email as personal_email,
    MAX(j.job_title) as job_title, 
    MAX(s.name) as department, 
    'CUCBONG HCM Office' as location,
    e.joined_date,
    MAX(t.termination_date) as resign_date, 
    TRIM(e.custom1) as end_date,     
    TRIM(e.custom2) as iam_status,   
    MAX(m.employee_id) as manager_id
FROM hs_hr_employee e
LEFT JOIN ohrm_user u ON e.emp_number = u.emp_number
LEFT JOIN ohrm_subunit s ON e.work_station = s.id
LEFT JOIN ohrm_emp_termination t ON e.termination_id = t.id 
LEFT JOIN ohrm_job_title j ON e.job_title_code = j.id
LEFT JOIN hs_hr_emp_reportto r ON e.emp_number = r.erep_sub_emp_number AND r.erep_reporting_mode = 1
LEFT JOIN hs_hr_employee m ON r.erep_sup_emp_number = m.emp_number
WHERE e.iam_sync_status = 0
GROUP BY e.employee_id;
"@

try {
    $Conn = New-Object MySql.Data.MySqlClient.MySqlConnection("Server=$DbServer;Database=$DbName;Uid=$DbUser;Pwd=$DbPass;SslMode=Disabled")
    $Conn.Open()

    $Adapter = New-Object MySql.Data.MySqlClient.MySqlDataAdapter((New-Object MySql.Data.MySqlClient.MySqlCommand($SqlQuery, $Conn)))
    $DT = New-Object System.Data.DataTable
    $Adapter.Fill($DT) | Out-Null

    if ($DT.Rows.Count -gt 0) {
        $DT | Export-Csv -Path $CsvPath -NoTypeInformation -Encoding UTF8 -Force
        
        Write-Host "[$(Get-Date)] THÀNH CÔNG: $($DT.Rows.Count) nhân sự mới/thay đổi (Kèm Email cá nhân)." -ForegroundColor Green
        Write-Host ">>> File sẵn sàng tại: $CsvPath" -ForegroundColor Gray
    } else {
        Write-Host "[$(Get-Date)] THÔNG BÁO: Không có thay đổi nào mới (iam_sync_status=0)." -ForegroundColor Yellow
        if (Test-Path $CsvPath) { Remove-Item $CsvPath -Force }
    }
    $Conn.Close()
} catch {
    Write-Host "[$(Get-Date)] LỖI: $($_.Exception.Message)" -ForegroundColor Red
}