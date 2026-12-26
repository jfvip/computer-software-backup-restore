$ErrorActionPreference = 'Continue'
$root = $PSScriptRoot
$tool = Join-Path $root 'restore-config.ps1'

function Read-Answer([string]$prompt) {
    try { return Read-Host $prompt }
    catch { Write-Host '当前为非交互环境，菜单已退出。'; exit 1 }
}

function Invoke-Safe([scriptblock]$Code) {
    try { & $Code }
    catch {
        Write-Host ''
        Write-Host "操作未完成：$($_.Exception.Message)"
        if ($_.Exception.Message -match '清单 CSV') {
            Write-Host '提示：请先用备份工具建立备份清单，再执行恢复。'
        }
    }
}

while ($true) {
    Write-Host ''
    Write-Host '=== 恢复软件配置 ==='
    Write-Host ' 1. 预览恢复（不改动任何文件）'
    Write-Host ' 2. 一键恢复全部配置（覆盖前自动备份现有文件）'
    Write-Host ' 3. 按软件名前缀恢复单个软件'
    Write-Host ' 4. 恢复全部并导入 .reg 注册表文件（可能需要管理员权限）'
    Write-Host ' 5. 打开备份目录'
    Write-Host ' 0. 退出'
    $c = Read-Answer '请选择 [0-5]'
    if ([string]::IsNullOrWhiteSpace($c)) { continue }

    switch ($c.Trim()) {
        '0' { exit 0 }
        '1' { Invoke-Safe { & $tool } }
        '2' {
            $ok = Read-Answer '现有目标文件将先备份到 _pre_restore，输入 YES 确认继续'
            if ($ok -eq 'YES') { Invoke-Safe { & $tool -执行 } }
        }
        '3' {
            $app = Read-Answer '软件名前缀（如 WinSCP、RustDesk、向日葵）'
            if ([string]::IsNullOrWhiteSpace($app)) { continue }
            $ok = Read-Answer '现有目标文件将先备份到 _pre_restore，输入 YES 确认继续'
            if ($ok -eq 'YES') { Invoke-Safe { & $tool -执行 -筛选 $app } }
        }
        '4' {
            Write-Host '将通过 regedit /s 导入 .reg 注册表文件（可能需要管理员权限）。'
            $ok = Read-Answer '现有目标文件将先备份到 _pre_restore，输入 YES 确认继续'
            if ($ok -eq 'YES') { Invoke-Safe { & $tool -执行 -导入注册表 } }
        }
        '5' { Invoke-Safe { Invoke-Item -LiteralPath $root } }
        default { Write-Host '输入无效，请重新选择。' }
    }
    Write-Host ''
    Read-Answer '按回车返回菜单' | Out-Null
}
