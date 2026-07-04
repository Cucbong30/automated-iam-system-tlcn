# Xây Dựng Hệ Thống Automated IAM Tích Hợp ITSM Cho Hạ Tầng Doanh Nghiệp Hybrid

##  Tổng Quan Đề Tài
Kho lưu trữ này chứa các kịch bản tự động hóa bằng PowerShell được sử dụng trong mô hình Quản lý định danh và Truy cập (IAM). Hệ thống thực hiện kết nối nguồn dữ liệu nhân sự (HRM DB) với Active Directory (On-Premises) và Microsoft Entra ID (Cloud) thông qua các luồng vận hành tự động.

---

## 🛠 Các Thành Phần & Kịch Bản Cốt Lõi

| Tên Kịch Bản | Máy Chủ Thực Thi | Mô Tả Tính Năng | Luồng Tự Động Hóa |
| :--- | :--- | :--- | :--- |
| **`Export-from-HRM.ps1`** | Ubuntu (HRM DB) | Trích xuất dữ liệu nhân viên mới và các bản ghi thay đổi từ database. | Kích hoạt bởi n8n |
| **`Sync-to-AD.ps1`** | ADDC | Tự động khởi tạo và cấu hình các đối tượng trong Active Directory (OU, Groups). | Core IAM Engine |
| **`syncazure.ps1`** | File Server / ADDC | Kích hoạt chu kỳ đồng bộ từ xa (Delta Sync) lên Microsoft Entra Connect. | Cloud Identity Sync |
| **`get_fsrm_size.ps1`** | File Server | Giám sát hạn mức dung lượng (quota) và dữ liệu lưu trữ của hạ tầng. | Giám Sát Hệ Thống |
| **`get_o365_license.ps1`** | Cloud | Truy vấn và kiểm toán số lượng license Microsoft 365 đang cấp phát. | Quản Trị License |

---

##  Kiến Trúc Triển Khai
* **Nền tảng tự động hóa:** n8n Workflow Engine.
* **Thư mục định danh On-Premises:** Windows Server Active Directory Domain Services (AD DS).
* **Thư mục định danh Cloud:** Microsoft Entra ID (Azure AD).
* **Phương thức thực thi:** PowerShell Remoting bảo mật (`Invoke-Command`) thông qua các tài khoản dịch vụ (Service Account) được ủy quyền Domain Admin.
* **Lưu ý về Bảo mật:** Toàn bộ thông tin định danh nhạy cảm (Credentials) và cấu hình mạng được quản lý tập trung qua biến môi trường (Environment Variables) và kho lưu trữ secure credentials của n8n, đảm bảo không lưu cứng (hardcode) mật khẩu trong mã nguồn.
