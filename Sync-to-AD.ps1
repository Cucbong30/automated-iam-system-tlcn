[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Import-Module ActiveDirectory
# 1. CẤU HÌNH HỆ THỐNG
$CsvPath   = "C:\PUBLIC-HCMC\public-hcmc\HRS\HRS-PRIVATE\HR_Master_Data_Export.csv"
$Domain    = "cucbong.id.vn"
$RootOU    = "OU=CUCBONG_Users,OU=CUCBONG_HCM,DC=cucbong,DC=id,DC=vn"
$DisableOU = "OU=DISABLE_Users,OU=CUCBONG_HCM,DC=cucbong,DC=id,DC=vn"
$LogFile   = "C:\IT-ADMIN\IAM-Project\Logs\Sync_Report_$(Get-Date -Format 'yyyyMMdd').csv"

$Company   = "CUCBONG VIETNAM"
$Office    = "CUCBONG VIETNAM"

$ParentMap = @{ "Software"="IT"; "Cloud"="IT"; "MNS"="IT"; "ITO"="IT"; "TA"="HRS"; "LD"="HRS" }
$SyncReport = New-Object System.Collections.Generic.List[PSObject]
# 2. KHAI BÁO
Function Clear-VN ($Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return "" }
    $Text = $Text.ToLower().Trim()
    $VN_Chars = "áàảãạăắằẳẵặâấầẩẫậéèẻẽẹêếềểễệíìỉĩịóòỏõọôốồổỗộơớờởỡợúùủũụưứừửữựýỳỷỹỵđ"
    $EN_Chars = "aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiioooooooooooooooooouuuuuuuuuuuyyyyyd"
    for ($i = 0; $i -lt $VN_Chars.Length; $i++) { $Text = $Text -replace $VN_Chars[$i], $EN_Chars[$i] }
    return $Text -replace '[^a-z0-9.]', ''
}

Function Get-UniqueSam ($FirstName, $LastName, $EmpID) {
    $FName = Clear-VN $FirstName
    $LName = Clear-VN $LastName
    $Target = if ($LName -and $FName) { "$LName.$FName" } else { "user.$EmpID" }
    if (!(Get-ADUser -Filter "SamAccountName -eq '$Target'" -ErrorAction SilentlyContinue)) { return $Target }
    $i = 1; while ($true) {
        $Target = "$LName.$FName$i"; if (!(Get-ADUser -Filter "SamAccountName -eq '$Target'" -ErrorAction SilentlyContinue)) { return $Target }; $i++
    }
}
# 3. QUÉT FILE CSV 
if (!(Test-Path $CsvPath)) { Write-Host ">>> LỖI: Không tìm thấy file CSV!" -ForegroundColor Red; return }
$DeltaData = Import-Csv $CsvPath

Write-Host "`n>>> ĐANG ĐỒNG BỘ DỮ LIỆU TỪ HRM SANG AD..." -ForegroundColor Cyan

$Today = (Get-Date).Date

foreach ($Row in $DeltaData) {
    $EmpID = if ($Row.employee_id) { $Row.employee_id.Trim() } else { "" }
    if ([string]::IsNullOrEmpty($EmpID)) { continue } 

    $FirstName  = if ($Row.emp_firstname) { $Row.emp_firstname.Trim() } else { "" }
    $LastName   = if ($Row.emp_lastname) { $Row.emp_lastname.Trim() } else { "" }
    $JobTitle   = if ($Row.job_title) { $Row.job_title.Trim() } else { "" }
    $RealDept   = if ($Row.department) { $Row.department.Trim() } else { "" }
    $Location   = if ($Row.location) { $Row.location.Trim() } else { "" }
    $IAMStatus  = if ($Row.iam_status) { $Row.iam_status.Trim() } else { "" }
    $ResignDate = if ($Row.resign_date) { $Row.resign_date.Trim() } else { "" }
    $EndDateStr = if ($Row.end_date) { $Row.end_date.Trim() } else { "" }
    $SyncStatusInDB = if ($Row.iam_sync_status) { [int]$Row.iam_sync_status } else { 0 }
    $PersonalEmail = if ($Row.personal_email) { $Row.personal_email.Trim() } else { "" }

    if ($ResignDate -match "0000" -or $ResignDate -eq "NULL") { $ResignDate = "" }
    
    $IsExpired = $false
    if ($EndDateStr -and $EndDateStr -ne "0000-00-00") {
        try { if ([DateTime]$EndDateStr -le $Today) { $IsExpired = $true } } catch {}
    }

    $FullName = ("$LastName $FirstName").Trim()
    if ([string]::IsNullOrEmpty($FullName)) { $FullName = "User $EmpID" } 

    $ADUser = Get-ADUser -Filter "EmployeeID -eq '$EmpID'" -Properties * -ErrorAction SilentlyContinue
    $ReportEntry = [PSCustomObject]@{ID=$EmpID; Name=$FullName; SamName=""; Action="None"; Attributes=""; Groups=""; Status="Thành công"; SQLUpdate=""; PersonalEmail=$PersonalEmail}

    # =====================================================================
    # A. LOGIC OFFBOARDING 
    # =====================================================================
    if ($IAMStatus -match "Disabled" -or ![string]::IsNullOrEmpty($ResignDate) -or $IsExpired) {
        if ($ADUser) {
            $ReportEntry.Action = "OFFBOARD"
            try {
                # 1. Xóa toàn bộ Group (Trừ Domain Users mặc định)
                $UserGroups = Get-ADPrincipalGroupMembership -Identity $ADUser.SamAccountName | Where-Object { $_.Name -ne "Domain Users" }
                foreach ($Grp in $UserGroups) { 
                    Remove-ADGroupMember -Identity $Grp -Members $ADUser.SamAccountName -Confirm:$false -ErrorAction SilentlyContinue
                    $ReportEntry.Groups += "-$($Grp.Name) "
                }
                
                # 2. Xóa thông tin Manager và Note vào Description
                Set-ADUser -Identity $ADUser -Clear Manager -Description "IAM-System: Offboarded on $(Get-Date -Format 'dd/MM/yyyy')"
                
                # 3. Disable Account
                Disable-ADAccount -Identity $ADUser
                
                # 4. Move sang OU Disable 
                if ($ADUser.DistinguishedName -notmatch "OU=DISABLE_Users") { 
                    Move-ADObject -Identity $ADUser.DistinguishedName -TargetPath $DisableOU -ErrorAction SilentlyContinue
                }
                
                $ReportEntry.Attributes = "OFFBOARDED"
                
                # 5. [FIX LỖI] Tạo lệnh SQL Write-back để đánh dấu hoàn tất bên HRM DB
                $ReportEntry.SQLUpdate = "UPDATE hs_hr_employee SET iam_sync_status = 2 WHERE employee_id = '$EmpID';"
                
            } catch { 
                $ReportEntry.Status = "Lỗi"; $ReportEntry.Attributes = $_.Exception.Message 
            }
        }
        $SyncReport.Add($ReportEntry)
        continue
    }

    # =====================================================================
    # B. LOGIC ONBOARDING & UPDATE
    # =====================================================================
    $OnboardDateStr = if ($Row.joined_date) { $Row.joined_date.Trim() } else { "" }
    $IsOnboardDay = $false
    if ($OnboardDateStr -and $OnboardDateStr -ne "0000-00-00" -and $OnboardDateStr -ne "NULL") {
        try { 
            $OnDate = [DateTime]$OnboardDateStr
            if ($Today -ge $OnDate.Date) { $IsOnboardDay = $true } 
        } catch { $IsOnboardDay = $false }
    }

    $TargetOU = switch ($RealDept) {
        "Software" { "OU=Software,OU=IT,$RootOU" }
        "Cloud"    { "OU=Cloud,OU=IT,$RootOU" }
        "MNS"      { "OU=MNS,OU=IT,$RootOU" }
        "ITO"      { "OU=ITO,OU=IT,$RootOU" }
        "TA"       { "OU=TA,OU=HRS,$RootOU" }
        "LD"       { "OU=LD,OU=HRS,$RootOU" }
        Default    { 
            if (![string]::IsNullOrWhiteSpace($RealDept)) {
                $CheckOU = Get-ADOrganizationalUnit -Filter "Name -eq '$RealDept'" -SearchBase $RootOU -ErrorAction SilentlyContinue
                if ($CheckOU) { $CheckOU.DistinguishedName } else { $RootOU }
            } else { $RootOU }
        }
    }

    try {
        # B1. XỬ LÝ AD
        if ($SyncStatusInDB -lt 2) {
            
            $RawPassword = if ($Row.password) { $Row.password.Trim() } else { "Cucbong@2026!" }
            $SecurePassword = ConvertTo-SecureString $RawPassword -AsPlainText -Force

            if (!$ADUser) {
                # TẠO MỚI AD
                $ReportEntry.Action = "CREATE"
                $SamName = Get-UniqueSam $FirstName $LastName $EmpID
                $CurrentSam = $SamName
                $GeneratedEmail = "$SamName@$Domain"

                $NewParams = @{
                    SamAccountName = $SamName
                    UserPrincipalName = "$SamName@$Domain"
                    EmailAddress = $GeneratedEmail
                    Name = $FullName
                    DisplayName = $(if ($JobTitle) { "$FullName - $JobTitle" } else { $FullName })
                    EmployeeID = $EmpID
                    Company = $Company
                    Office = $Office
                    Path = $TargetOU
                    Enabled = $true
                    AccountPassword = $SecurePassword
                    ChangePasswordAtLogon = $false
                }
                if ($JobTitle) { $NewParams.Add("Title", $JobTitle) }
                if ($RealDept) { $NewParams.Add("Department", $RealDept) }
                if ($Location) { $NewParams.Add("Description", $Location) }
                
                New-ADUser @NewParams
                $ReportEntry.Attributes += "CREATED_AD | "
            } else {
                # UPDATE AD (Bao gồm REHIRE)
                $ReportEntry.Action = "UPDATE"
                $CurrentSam = $ADUser.SamAccountName
                $GeneratedEmail = "$CurrentSam@$Domain"

                if ($ADUser.Enabled -eq $false) {
                    Enable-ADAccount -Identity $ADUser -ErrorAction SilentlyContinue
                    $ReportEntry.Attributes += "[REHIRE] | "
                }
                
                Set-ADUser -Identity $ADUser `
                           -EmailAddress $GeneratedEmail `
                           -DisplayName $(if ($JobTitle) { "$FullName - $JobTitle" } else { $FullName }) `
                           -Title $JobTitle `
                           -Department $RealDept `
                           -Company $Company `
                           -Office $Office `
                           -ChangePasswordAtLogon $false
                
                Set-ADAccountPassword -Identity $ADUser -NewPassword $SecurePassword -Reset -ErrorAction SilentlyContinue
                $ReportEntry.Attributes += "PASSWORD_UPDATED | "

                if ($ADUser.DistinguishedName -notmatch [regex]::Escape($TargetOU)) { 
                    Move-ADObject -Identity $ADUser -TargetPath $TargetOU -ErrorAction SilentlyContinue
                }
            }

            # B2. ĐỒNG BỘ GROUP
            $Parent = if ($ParentMap.ContainsKey($RealDept)) { $ParentMap[$RealDept] } else { $RealDept }
            $ExpectedGroups = @("All_Staff_CUCBONG", "GG-VPN-Remote")
            
            if ($ReportEntry.Action -eq "CREATE" -or $ReportEntry.Attributes -match "REHIRE") {
                $ExpectedGroups += "GG-License-E5-Auto"
            }

            if (![string]::IsNullOrEmpty($Parent)) { 
                $ExpectedGroups += "GG-$Parent-Staff"
                $ExpectedGroups += "DL-FS-$Parent-RW" 
            }
            
            foreach ($NewGrp in $ExpectedGroups) {
                if (Get-ADGroup -Filter "Name -eq '$NewGrp'" -ErrorAction SilentlyContinue) {
                    Add-ADGroupMember -Identity $NewGrp -Members $CurrentSam -ErrorAction SilentlyContinue
                }
            }
        } else {
            $CurrentSam = $ADUser.SamAccountName
            $GeneratedEmail = "$CurrentSam@$Domain"
        }

        # B3. QUẢN LÝ TRẠNG THÁI & SQL UPDATE (Luồng Onboard/Update)
        $NextStatus = $SyncStatusInDB
        $ReportEntry.SamName = $CurrentSam

        if ($SyncStatusInDB -eq 0) {
            $ReportEntry.Attributes += "PREPARED_AD_WAITING_M365"
            $NextStatus = 1
            $ReportEntry.Action = "CREATE"
        } 
        elseif ($SyncStatusInDB -eq 1 -and $IsOnboardDay) {
            $ReportEntry.Attributes += "SEND_ONBOARD_MAIL_SIGNAL"
            $NextStatus = 2
            $ReportEntry.Action = "ONBOARD_ANNOUNCE"
        }
        elseif ($SyncStatusInDB -eq 1 -and !$IsOnboardDay) {
            $ReportEntry.Attributes += "WAITING_FOR_EMAIL_DATE"
        }

        $ReportEntry.SQLUpdate = "UPDATE hs_hr_employee SET iam_sync_status = $NextStatus, emp_work_email = '$GeneratedEmail' WHERE employee_id = '$EmpID';"

    } catch { 
        $ReportEntry.Status = "Lỗi"; $ReportEntry.Attributes += "ERROR: " + $_.Exception.Message 
    }
    
    $SyncReport.Add($ReportEntry)
}

# 4. CẬP NHẬT ORG CHART
foreach ($Row in $DeltaData) {
    $MgrID = if ($Row.manager_id) { $Row.manager_id.Trim() } else { "" }
    $EmpID = if ($Row.employee_id) { $Row.employee_id.Trim() } else { "" }
    if ($MgrID -and $EmpID) {
        $U = Get-ADUser -Filter "EmployeeID -eq '$EmpID'" -Properties Manager -ErrorAction SilentlyContinue
        $M = Get-ADUser -Filter "EmployeeID -eq '$MgrID'" -ErrorAction SilentlyContinue
        if ($U -and $M -and $U.Manager -ne $M.DistinguishedName) { Set-ADUser -Identity $U -Manager $M.DistinguishedName }
    }
}

# 5. XUẤT BÁO CÁO DASHBOARD
$SyncReport | Format-Table -AutoSize -Property ID, Name, Action, Attributes, Status

# 6. WRITE-BACK VỀ MYSQL
try {
    [void][System.Reflection.Assembly]::LoadWithPartialName("MySql.Data")
    $ConnString = "Server=10.222.222.20;Database=orangehrm;Uid=thaibao;Pwd=pass;SslMode=Disabled;"
    $MySqlConn = New-Object MySql.Data.MySqlClient.MySqlConnection($ConnString)
    $MySqlConn.Open()
    foreach ($Item in $SyncReport) {
        if ($Item.Status -eq "Thành công" -and $Item.Action -ne "None" -and $Item.SQLUpdate) {
            $UpdateCmd = New-Object MySql.Data.MySqlClient.MySqlCommand($Item.SQLUpdate, $MySqlConn)
            $UpdateCmd.ExecuteNonQuery() | Out-Null
        }
    }
} catch { Write-Host "LỖI SQL: $($_.Exception.Message)" -ForegroundColor Red }
finally { if ($null -ne $MySqlConn -and $MySqlConn.State -eq 'Open') { $MySqlConn.Close() } }

# 7. OUTPUT JSON CHO n8n

$ChangedUsers = $SyncReport | Where-Object { $_.Attributes -match "SIGNAL|WAITING_M365" }
$DetailedResults = foreach ($User in $ChangedUsers) {
    $RowData = $DeltaData | Where-Object { $_.employee_id -eq $User.ID } | Select-Object -First 1
    @{
        ID            = $User.ID
        FullName      = $User.Name
        FirstNameOnly = $User.Name.Split(' ')[-1]
        Attributes    = $User.Attributes.Trim(' |')
        CompanyEmail  = "$($User.SamName)@$Domain"
        PersonalEmail = $User.PersonalEmail
        OnboardDate   = $RowData.joined_date
        Department    = $RowData.department
        JobTitle      = $RowData.job_title
    }
}
$FinalOutput = @{ sync_results = $DetailedResults; stdout = "Hoàn tất $(Get-Date)." }
Write-Output ($FinalOutput | ConvertTo-Json -Depth 5 -Compress)