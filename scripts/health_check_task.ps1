# 서버 멈춤 점검(health_check.mjs)을 돌리고, 문제가 있을 때만 창으로 알린다.
# Windows 작업 스케줄러가 하루 한 번 부른다 — 정상이면 아무것도 뜨지 않는다.
#
# 작업 등록 (PowerShell, 한 번만 — 이 PC에만 적용되고 저장소에는 남지 않는다):
#   $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument `
#     '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "<저장소>\scripts\health_check_task.ps1"'
#   $trigger = New-ScheduledTaskTrigger -Daily -At '10:30'   # 팔로워 기록(KST 09:05) 확인이 10시부터 가능
#   $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -RunOnlyIfNetworkAvailable `
#     -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
#   Register-ScheduledTask -TaskName 'ProjectI FanApp Health Check' -Action $action -Trigger $trigger -Settings $settings
#
# 해제: Unregister-ScheduledTask -TaskName 'ProjectI FanApp Health Check'
#
# 이 파일은 UTF-8 BOM으로 저장한다 — Windows PowerShell 5.1은 BOM이 없으면 한글을 깨뜨린다.

# node 출력(UTF-8)을 그대로 읽는다. 기본 콘솔 인코딩(cp949)이면 한글이 깨진다.
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$output = & node "$PSScriptRoot\health_check.mjs" 2>&1 | Out-String
if ($LASTEXITCODE -ne 0) {
    Add-Type -AssemblyName System.Windows.Forms
    $message = ($output -replace '::error::', '').Trim()
    [System.Windows.Forms.MessageBox]::Show(
        $message, '프로젝트아이 팬앱 — 서버 점검', 'OK', 'Warning') | Out-Null
}
