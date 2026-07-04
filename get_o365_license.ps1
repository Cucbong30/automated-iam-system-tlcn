
$LogFile = "C:\IT-ADMIN\IAM-Project\Scripts\debug_o365.log"
Start-Transcript -Path $LogFile -Append


function Write-Log {
    param([string]$Message)
    $Time = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    Write-Host "[$Time] $Message"
}


$currentStep = "Khởi tạo biến số"

try {
    Write-Log "=== RUN ==="
    
    Write-Log "Step 1: Lấy thông tin xác thực..."
    $TenantId     = "da34bbdd-326d-4d19-9bb8-841673490f46"
    $ClientId     = "ae3302c6-291f-4e5a-a8a4-e8746afdfd9c"
    $ClientSecret = "key" 
    
    $promFile     = "C:\exporter\o365_licenses.prom"
    $tempFile     = "C:\exporter\o365_licenses.tmp"

    $currentStep = "Lấy Access Token"
    Write-Log "Step 2: Gửi request lấy Access Token từ Microsoft Entra ID..."
    $body = @{
        grant_type    = "client_credentials"
        client_id     = $ClientId
        client_secret = $ClientSecret
        scope         = "https://graph.microsoft.com/.default"
    }
    $tokenResponse = Invoke-RestMethod -Method Post -Uri "https://login.microsoftonline.com/$TenantId/oauth2/v2.0/token" -Body $body
    $accessToken = $tokenResponse.access_token
    Write-Log "--> Lấy Token thành công."

    $currentStep = "Gọi Graph API"
    Write-Log "Step 3: Gọi Microsoft Graph API để lấy danh sách License..."
    $headers = @{ "Authorization" = "Bearer $accessToken" }
    $skus = Invoke-RestMethod -Method Get -Uri "https://graph.microsoft.com/v1.0/subscribedSkus" -Headers $headers
    Write-Log "--> Lấy dữ liệu API thành công. Tìm thấy $($skus.value.Count) loại license."

    $currentStep = "Convert dữ liệu sang Prometheus"
    Write-Log "Step 4: Chuyển đổi dữ liệu sang định dạng Prometheus..."
    $metricData = @()
    
    # Khai báo TYPE 
    $metricData += "# TYPE o365_license_consumed_units gauge"
    $metricData += "# TYPE o365_license_total_units gauge"

    foreach ($sku in $skus.value) {
        $skuName  = $sku.skuPartNumber             
        $consumed = $sku.consumedUnits             
        $total    = $sku.prepaidUnits.enabled       

        $metricData += "o365_license_consumed_units{sku=""$skuName""} $consumed"
        $metricData += "o365_license_total_units{sku=""$skuName""} $total"
    }
    Write-Log "--> Convert dữ liệu hoàn tất."

    $currentStep = "Ghi file 
    Write-Log "Step 5: Ghi dữ liệu "
    
    # Ghi ra file tạm
    $metricData | Set-Content -Path $tempFile -Encoding utf8
 
    Copy-Item -Path $tempFile -Destination $promFile -Force
    
    if (Test-Path $tempFile) {
        Remove-Item -Path $tempFile -Force
    }
    Write-Log "--> Ghi file thành công vào: $promFile"
    
    Write-Log "=== KẾT THÚC: Cập nhật metric O365 thành công! ==="

} catch {
    # Nếu script hỏng ở bất kỳ đâu, khối này sẽ tóm lại và in ra vị trí
    Write-Log "!!! LỖI TẠI BƯỚC: $currentStep !!!"
    Write-Log "CHI TIẾT LỖI: $_"
} finally {
    Stop-Transcript
}