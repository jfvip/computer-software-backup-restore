param([Alias('AutoMode')][switch]$自动模式)

$ErrorActionPreference = 'Continue'
$root = $PSScriptRoot
$tool = Join-Path $root 'config-tool.ps1'
$restore = Join-Path $root 'restore-config.ps1'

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
            Write-Host '提示：请先用第 2 项「按软件名自动备份」建立备份清单，再执行此操作。'
        }
    }
}

function Invoke-AutoBackup {
    $app = Read-Answer '软件名或配置文件名（如 PotPlayer、winscp.rnd）'
    if ([string]::IsNullOrWhiteSpace($app)) { return }
    $dst = Read-Answer '备份目标位置（直接回车默认本目录）'
    if ([string]::IsNullOrWhiteSpace($dst)) {
        Invoke-Safe { & $tool -动作 自动备份 -名称 $app }
    } else {
        Invoke-Safe { & $tool -动作 自动备份 -名称 $app -目标位置 $dst }
    }
}

if ($自动模式) {
    Invoke-AutoBackup
    Write-Host ''
    Read-Answer '按回车退出' | Out-Null
    exit 0
}

while ($true) {
    Write-Host ''
    Write-Host '=== 任意软件配置备份工具 ==='
    Write-Host ' 1. 只读扫描已安装软件与配置候选'
    Write-Host ' 2. 按软件名自动备份（免填路径）'
    Write-Host ' 3. 按清单刷新已登记的配置'
    Write-Host ' 4. 查看已备份的软件'
    Write-Host ' 5. 预览恢复'
    Write-Host ' 6. 按软件名批量删除清单记录'
    Write-Host ' 0. 退出'
    $c = Read-Answer '请选择 [0-6]'
    if ([string]::IsNullOrWhiteSpace($c)) { continue }

    switch ($c.Trim()) {
        '0' { exit 0 }
        '1' {
            $kw = Read-Answer '软件名关键字（留空列出全部）'
            Invoke-Safe { & $tool -动作 扫描 -名称 $kw }
        }
        '2' { Invoke-AutoBackup }
        '3' {
            $app = Read-Answer '软件名（留空则刷新全部）'
            Invoke-Safe { & $tool -动作 刷新 -名称 $app }
        }
        '4' { Invoke-Safe { & $tool -动作 列表 } }
        '5' { Invoke-Safe { & $restore } }
        '6' {
            Invoke-Safe { & $tool -动作 列表 }
            $app = Read-Answer '请输入要删除的软件名（直接回车取消）'
            if ([string]::IsNullOrWhiteSpace($app)) { continue }
            $ans = Read-Answer '是否同时删除磁盘上的备份文件？(y/N)'
            if ($ans -eq 'y' -or $ans -eq 'Y') {
                Write-Host '警告：确认后将永久删除对应的备份文件，且不可恢复。'
                Invoke-Safe { & $tool -动作 删除 -名称 $app -同时删文件 }
            } else {
                Invoke-Safe { & $tool -动作 删除 -名称 $app }
            }
        }
        default { Write-Host '输入无效，请重新选择。' }
    }
    Write-Host ''
    Read-Answer '按回车返回菜单' | Out-Null
}
