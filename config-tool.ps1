param(
    [Alias('Action')][Parameter(Mandatory = $true)]
    [ValidateSet('扫描', '备份', '自动备份', '刷新', '列表', '帮助', '删除', 'scan', 'backup', 'auto', 'update', 'list', 'help', 'delete')]
    [string]$动作,
    [Alias('Name')][string]$名称 = '',
    [Alias('Path')][string[]]$路径 = @(),
    [Alias('BackupDir', '目标位置', 'TargetDir')][string]$备份目录 = $PSScriptRoot,
    [Alias('Index')][string]$序号 = '',
    [Alias('RelativePath')][string]$相对路径 = '',
    [Alias('Preview')][switch]$预览,
    [Alias('RemoveFile')][switch]$同时删文件,
    [Alias('Yes')][switch]$确认删除
)
$ErrorActionPreference = 'Stop'

# 清洗空参数与首尾引号，避免 LiteralPath 绑定空字符串或 cmd 传入引号
$q = [char]34, [char]39
if (-not $备份目录 -or -not $备份目录.Trim()) { $备份目录 = $PSScriptRoot }
$备份目录 = $备份目录.Trim().Trim($q)
$名称 = if ($名称) { $名称.Trim().Trim($q) } else { '' }
$相对路径 = if ($相对路径) { $相对路径.Trim().Trim($q) } else { '' }
$序号 = if ($序号) { $序号.Trim().Trim($q) } else { '' }
$路径 = @($路径 | Where-Object { $_ -and $_.Trim() } | ForEach-Object { $_.Trim().Trim($q) })

# 兼容旧英文动作值
$动作映射 = @{ scan = '扫描'; backup = '备份'; auto = '自动备份'; update = '刷新'; list = '列表'; help = '帮助'; delete = '删除' }
if ($动作映射.ContainsKey($动作)) { $动作 = $动作映射[$动作] }

if ($动作 -eq '帮助') {
    Write-Host '可用动作：'
    Write-Host '  扫描 [-名称 <关键字>]                       只读列出已安装软件与配置候选'
    Write-Host '  自动备份 -名称 <软件名或文件名> [-目标位置 <目录>] [-预览]  免填路径，自动发现并复制配置'
    Write-Host '  备份 -名称 <软件名> -路径 <文件或目录> [...]  复制配置并登记到清单'
    Write-Host '  刷新 [-名称 <软件名>]                       按清单从原始位置刷新备份'
    Write-Host '  列表                                       按软件查看已备份项'
    Write-Host '  删除 -序号 <N> / -相对路径 <路径> / -名称 <软件名>  从清单移除单条或多条记录'
    exit 0
}

$manifest = Get-ChildItem -LiteralPath $备份目录 -File -Filter '*.csv' -EA SilentlyContinue |
    Where-Object { $_.Name -notmatch 'log' } | Select-Object -First 1
if (-not $manifest) {
    if ($动作 -eq '自动备份' -or $动作 -eq '备份') {
        New-Item -ItemType Directory -Path $备份目录 -Force | Out-Null
        $newCsv = Join-Path $备份目录 '配置备份清单.csv'
        '相对路径,大小B,LastWriteTime,目标路径,类型' | Set-Content -LiteralPath $newCsv -Encoding UTF8
        $manifest = Get-Item -LiteralPath $newCsv
    } else {
        Write-Host '尚未建立备份清单。请先使用「2. 按软件名自动备份」或 -动作 自动备份 创建备份。'
        exit 0
    }
}

$rows = @(Import-Csv -LiteralPath $manifest.FullName -Encoding UTF8)
$headers = @(($rows | Select-Object -First 1).PSObject.Properties | ForEach-Object { $_.Name })
if ($headers.Count -eq 0) { $headers = @('相对路径', '大小B', 'LastWriteTime', '目标路径', '类型') }

function New-ManifestRow {
    $obj = [ordered]@{}
    foreach ($h in $headers) { $obj[$h] = '' }
    return [pscustomobject]$obj
}

function Get-RowValues($r) {
    $p = @($r.PSObject.Properties)
    return @($p[0].Value, $p[1].Value, $p[2].Value, $p[3].Value, $p[4].Value)
}

function Set-RowValues($r, $vals) {
    $p = @($r.PSObject.Properties)
    for ($i = 0; $i -lt $p.Count; $i++) { $p[$i].Value = $vals[$i] }
}

function Save-Manifest {
    param([object[]]$Items)
    $Items | Export-Csv -LiteralPath $manifest.FullName -NoTypeInformation -Encoding UTF8
}

function Get-StoreRelative([string]$original, [string]$app) {
    $safeApp = $app -replace '[\\/:*?"<>|]', '_'
    $ci = [System.StringComparison]::OrdinalIgnoreCase
    $roaming = [Environment]::GetFolderPath('ApplicationData')
    $local = [Environment]::GetFolderPath('LocalApplicationData')
    $prog = [Environment]::GetEnvironmentVariable('ProgramData')
    $user = $env:USERPROFILE
    if ($original.StartsWith($roaming + '\', $ci)) {
        return Join-Path $safeApp ('Roaming\' + $original.Substring($roaming.Length + 1))
    }
    if ($original.StartsWith($local + '\', $ci)) {
        return Join-Path $safeApp ('Local\' + $original.Substring($local.Length + 1))
    }
    if ($original.StartsWith($prog + '\', $ci)) {
        return Join-Path $safeApp ('ProgramData\' + $original.Substring($prog.Length + 1))
    }
    if ($original.StartsWith($user + '\', $ci)) {
        return Join-Path $safeApp ('UserProfile\' + $original.Substring($user.Length + 1))
    }
    if ($original.StartsWith('C:\Program Files\', $ci)) {
        return Join-Path $safeApp ('ProgramFiles\' + $original.Substring(17))
    }
    if ($original.StartsWith('C:\Program Files (x86)\', $ci)) {
        return Join-Path $safeApp ('ProgramFilesx86\' + $original.Substring(22))
    }
    $drive = $original.Substring(0, 1)
    $rest = $original.Substring(3)
    return Join-Path $safeApp ('Other\' + $drive + '\' + $rest)
}

function Get-InstalledApps {
    $keys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    $apps = @()
    foreach ($k in $keys) {
        $apps += @(Get-ItemProperty $k -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName } |
            Select-Object DisplayName, DisplayVersion, InstallLocation, DisplayIcon)
    }
    return @($apps | Sort-Object DisplayName -Unique)
}

$excludeDir = @('log', 'logs', 'cache', 'temp', 'tmp', 'crash', 'sentry-db', 'EBWebView', 'IndexedDB', 'Code Cache', 'GPUCache', 'Crashpad', 'Crash Reports', 'Start Menu', 'Desktop', 'Documents', 'Downloads', 'Pictures', 'Videos', 'Music', 'xwechat_files', 'WeChat Files', 'Recent', 'Favorites')
$excludeExt = @('.exe', '.dll', '.sys', '.msi', '.zip', '.7z', '.rar', '.iso', '.log', '.tmp', '.pak', '.dat', '.lnk')

function Is-ConfigCandidate([System.IO.FileInfo]$f) {
    if ($f.Name -ieq 'desktop.ini') { return $false }
    $ext = $f.Extension.ToLower()
    if ($excludeExt -contains $ext) { return $false }
    if ($f.Length -gt 20MB) { return $false }
    foreach ($seg in $f.FullName.Split('\')) {
        if ($excludeDir -contains $seg) { return $false }
    }
    return $true
}

if ($动作 -eq '扫描') {
    Write-Host '=== 已安装软件 ==='
    $apps = @(Get-InstalledApps)
    if ($名称) { $apps = @($apps | Where-Object { $_.DisplayName -match [regex]::Escape($名称) }) }
    Write-Host "匹配到 $($apps.Count) 个已安装软件："
    foreach ($a in $apps) {
        Write-Host ("  {0} {1} | {2}" -f $a.DisplayName, $a.DisplayVersion, $a.InstallLocation)
    }
    if ($名称) {
        Write-Host ''
        Write-Host '=== 同名配置目录（只读） ==='
        $roots = @(
            [Environment]::GetFolderPath('ApplicationData'),
            [Environment]::GetFolderPath('LocalApplicationData'),
            [Environment]::GetEnvironmentVariable('ProgramData')
        )
        foreach ($root in $roots) {
            if (-not (Test-Path -LiteralPath $root)) { continue }
            $dirs = @(Get-ChildItem -LiteralPath $root -Directory -Force -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -match [regex]::Escape($名称) })
            foreach ($d in $dirs) { Write-Host ("  目录 | {0}" -f $d.FullName) }
        }
        Write-Host ''
        Write-Host '=== 候选配置文件（只读） ==='
        $roots = @(
            [Environment]::GetFolderPath('ApplicationData'),
            [Environment]::GetFolderPath('LocalApplicationData'),
            [Environment]::GetEnvironmentVariable('ProgramData')
        )
        $hits = @()
        foreach ($root in $roots) {
            if (-not (Test-Path -LiteralPath $root)) { continue }
            $hits += @(Get-ChildItem -LiteralPath $root -Recurse -File -Force -ErrorAction SilentlyContinue |
                Where-Object { $_.FullName -match [regex]::Escape($名称) -and (Is-ConfigCandidate $_) } |
                Select-Object -First 60)
        }
        Write-Host "找到 $($hits.Count) 个候选文件："
        foreach ($h in $hits) {
            Write-Host ("  {0,8:N1} KB | {1:yyyy-MM-dd} | {2}" -f ($h.Length / 1KB), $h.LastWriteTime, $h.FullName)
        }
        Write-Host ''
        Write-Host '下一步：备份 -名称 <软件名> -路径 "<候选文件或目录>"'
    }
    exit 0
}

if ($动作 -eq '列表') {
    Write-Host "清单     : $($manifest.FullName)"
    Write-Host "条目总数 : $($rows.Count)"
    for ($i = 0; $i -lt $rows.Count; $i++) {
        $v = Get-RowValues $rows[$i]
        Write-Host ("  {0,2}. [{1}] {2}" -f ($i + 1), $v[4], $v[0])
    }
    $groups = $rows | Group-Object { (Get-RowValues $_)[0].Split('\')[0] }
    Write-Host ''
    foreach ($g in $groups) {
        $sum = ($g.Group | ForEach-Object { [int64](Get-RowValues $_)[1] } | Measure-Object -Sum).Sum
        Write-Host ("  {0,-20} {1,3} 个文件 | {2,10:N1} KB" -f $g.Name, $g.Count, ($sum / 1KB))
    }
    exit 0
}

if ($动作 -eq '自动备份') {
    if (-not $名称) { throw '用法：-动作 自动备份 -名称 <软件名或配置文件名> [-目标位置 <目录>] [-预览]' }
    $ci = [System.StringComparison]::OrdinalIgnoreCase
    $kw = $名称.Trim()
    $likeFile = $kw -match '\.[A-Za-z0-9_]+$'
    $appName = if ($likeFile) { [System.IO.Path]::GetFileNameWithoutExtension($kw) } else { $kw }
    $roots = @(
        [Environment]::GetFolderPath('ApplicationData'),
        [Environment]::GetFolderPath('LocalApplicationData'),
        [Environment]::GetEnvironmentVariable('ProgramData')
    ) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }

    $cands = @()
    foreach ($root in $roots) {
        if ($likeFile) {
            $cands += @(Get-ChildItem -LiteralPath $root -Recurse -File -Force -Depth 5 -EA SilentlyContinue |
                Where-Object { $_.Name -ieq $kw -and (Is-ConfigCandidate $_) })
        } else {
            $pat = [regex]::Escape($kw)
            $cands += @(Get-ChildItem -LiteralPath $root -File -Force -EA SilentlyContinue |
                Where-Object { $_.Name -match $pat -and (Is-ConfigCandidate $_) })
            $dirs = @(Get-ChildItem -LiteralPath $root -Directory -Force -EA SilentlyContinue |
                Where-Object { $_.Name -match $pat })
            $subDirs = @(Get-ChildItem -LiteralPath $root -Directory -Force -EA SilentlyContinue | ForEach-Object {
                Get-ChildItem -LiteralPath $_.FullName -Directory -Force -EA SilentlyContinue
            } | Where-Object { $_.Name -match $pat })
            foreach ($d in (@($dirs) + @($subDirs) | Sort-Object FullName -Unique)) {
                $cands += @(Get-ChildItem -LiteralPath $d.FullName -Recurse -File -Force -Depth 4 -EA SilentlyContinue |
                    Where-Object { Is-ConfigCandidate $_ })
            }
        }
    }
    if (-not $likeFile) {
        $userRoot = $env:USERPROFILE
        if ($userRoot -and (Test-Path -LiteralPath $userRoot)) {
            $pat = [regex]::Escape($kw)
            $udirs = @(Get-ChildItem -LiteralPath $userRoot -Directory -Force -EA SilentlyContinue |
                Where-Object { $_.Name -match $pat -and ($excludeDir -notcontains $_.Name) })
            foreach ($d in $udirs) {
                $cands += @(Get-ChildItem -LiteralPath $d.FullName -Recurse -File -Force -Depth 4 -EA SilentlyContinue |
                    Where-Object { Is-ConfigCandidate $_ })
            }
        }
    }

    if (-not $likeFile) {
        $pat = [regex]::Escape($kw)
        $cfgExt = @('.ini', '.cfg', '.conf', '.config', '.rnd', '.xml', '.json', '.reg')
        $installRoots = @(Get-InstalledApps |
            Where-Object { $_.DisplayName -match $pat } |
            ForEach-Object { $_.InstallLocation } |
            Where-Object { $_ -and (Test-Path -LiteralPath $_) } |
            Sort-Object -Unique)
        foreach ($d in $installRoots) {
            $cands += @(Get-ChildItem -LiteralPath $d -Recurse -File -Force -Depth 2 -EA SilentlyContinue |
                Where-Object { (Is-ConfigCandidate $_) -and ($cfgExt -contains $_.Extension.ToLower()) -and $_.Length -lt 1MB })
        }
    }

    $cands = @($cands | Sort-Object FullName -Unique)
    $maxCount = 200; $maxBytes = 50MB; $sum = 0; $selected = @()
    foreach ($f in $cands) {
        if ($selected.Count -ge $maxCount -or ($sum + $f.Length) -gt $maxBytes) { break }
        $selected += $f; $sum += $f.Length
    }
    if ($selected.Count -eq 0) {
        Write-Host "未发现「$名称」的候选配置文件（已排除日志、缓存、快捷方式等）。"
        Write-Host '若配置在特殊位置，请改用：-动作 备份 -名称 <软件名> -路径 "<实际路径>"'
        exit 0
    }
    if ($cands.Count -gt $selected.Count) {
        Write-Host "候选共 $($cands.Count) 个，按上限选取 $($selected.Count) 个（最多 200 个 / 50 MB）。"
    }

    Write-Host "=== 自动备份：$名称 -> $备份目录 ==="
    if ($预览) {
        foreach ($f in $selected) {
            Write-Host ("  [预览] {0} -> {1}" -f $f.FullName, (Get-StoreRelative $f.FullName $appName))
        }
        Write-Host "共 $($selected.Count) 个候选文件，未复制、未改动清单。"
        exit 0
    }

    $changed = $false; $ok = 0; $fail = 0
    foreach ($f in $selected) {
        $src = $f.FullName
        $rel = Get-StoreRelative $src $appName
        $dst = Join-Path $备份目录 $rel
        try {
            $dstDir = [System.IO.Path]::GetDirectoryName($dst)
            if (-not (Test-Path -LiteralPath $dstDir)) { New-Item -ItemType Directory -Path $dstDir -Force | Out-Null }
            Copy-Item -LiteralPath $src -Destination $dst -Force
            $existing = @($rows | Where-Object { ((Get-RowValues $_)[3]) -eq $src })
            $vals = @($rel, "$($f.Length)", "$($f.LastWriteTime)", $src, 'file')
            if ($existing.Count -gt 0) { Set-RowValues $existing[0] $vals }
            else { $rows += New-ManifestRow; Set-RowValues $rows[-1] $vals }
            $changed = $true; $ok++
            Write-Host "  [成功] $src -> $rel"
        } catch {
            Write-Host "  [失败] $src -> $_"
            $fail++
        }
    }
    if ($changed) { Save-Manifest $rows }
    Write-Host ''
    Write-Host "自动备份汇总: 成功=$ok 失败=$fail"
    Write-Host "清单         : $($manifest.FullName)"
    exit 0
}

if ($动作 -eq '备份') {
    if (-not $名称 -or $路径.Count -eq 0) { throw '用法：-动作 备份 -名称 <软件名> -路径 <文件或目录> [...]' }
    $ci = [System.StringComparison]::OrdinalIgnoreCase
    $changed = $false
    $ok = 0; $skip = 0; $fail = 0

    foreach ($item in $路径) {
        if (-not (Test-Path -LiteralPath $item)) { Write-Host "[缺失] $item"; $fail++; continue }
        $attr = Get-Item -LiteralPath $item
        $files = @()
        if ($attr.PSIsContainer) {
            $files = @(Get-ChildItem -LiteralPath $item -Recurse -File -Force -ErrorAction SilentlyContinue |
                Where-Object { Is-ConfigCandidate $_ })
            $allCount = @(Get-ChildItem -LiteralPath $item -Recurse -File -Force -ErrorAction SilentlyContinue).Count
            Write-Host "[目录]  $item -> 选中 $($files.Count)/$allCount 个配置文件"
        } else {
            $files = @($attr)
        }
        foreach ($f in $files) {
            $src = $f.FullName
            $rel = Get-StoreRelative $src $名称
            $dst = Join-Path $备份目录 $rel
            try {
                $dstDir = [System.IO.Path]::GetDirectoryName($dst)
                if (-not (Test-Path -LiteralPath $dstDir)) {
                    New-Item -ItemType Directory -Path $dstDir -Force | Out-Null
                }
                Copy-Item -LiteralPath $src -Destination $dst -Force
                $existing = @($rows | Where-Object { ((Get-RowValues $_)[3]) -eq $src })
                $vals = @($rel, "$($f.Length)", "$($f.LastWriteTime)", $src, 'file')
                if ($existing.Count -gt 0) {
                    Set-RowValues $existing[0] $vals
                } else {
                    $rows += New-ManifestRow
                    Set-RowValues $rows[-1] $vals
                }
                $changed = $true
                Write-Host "[成功]  $src -> $rel"
                $ok++
            } catch {
                Write-Host "[失败]  $src -> $_"
                $fail++
            }
        }
    }
    if ($changed) { Save-Manifest $rows }
    Write-Host ''
    Write-Host "备份汇总: 成功=$ok 跳过=$skip 失败=$fail"
    Write-Host "清单     : $($manifest.FullName)"
    exit 0
}

if ($动作 -eq '刷新') {
    $ci = [System.StringComparison]::OrdinalIgnoreCase
    $ok = 0; $fail = 0; $checked = 0
    foreach ($r in $rows) {
        $v = Get-RowValues $r
        if ($v[4] -ne 'file') { continue }
        if ($名称 -and -not $v[0].StartsWith($名称 + '\', $ci)) { continue }
        $checked++
        $src = $v[3]; $dst = Join-Path $备份目录 $v[0]
        if (-not (Test-Path -LiteralPath $src)) { Write-Host "[缺失] $src"; $fail++; continue }
        $f = Get-Item -LiteralPath $src
        try {
            $dstDir = [System.IO.Path]::GetDirectoryName($dst)
            if (-not (Test-Path -LiteralPath $dstDir)) { New-Item -ItemType Directory -Path $dstDir -Force | Out-Null }
            Copy-Item -LiteralPath $src -Destination $dst -Force
            Set-RowValues $r @($v[0], "$($f.Length)", "$($f.LastWriteTime)", $src, 'file')
            $ok++
        } catch {
            Write-Host "[失败]  $src -> $_"
            $fail++
        }
    }
    Save-Manifest $rows
    Write-Host "刷新汇总: 检查=$checked 成功=$ok 失败=$fail"
    exit 0
}

if ($动作 -eq '删除') {
    if (-not $序号 -and -not $相对路径 -and -not $名称) {
        Write-Host '用法：-动作 删除 -序号 <N> 或 -相对路径 <清单相对路径> 或 -名称 <软件名> [-同时删文件]'
        Write-Host ''
        Write-Host '当前清单（序号从 1 开始）：'
        for ($i = 0; $i -lt $rows.Count; $i++) {
            $v = Get-RowValues $rows[$i]
            Write-Host ("  {0,2}. [{1}] {2}" -f ($i + 1), $v[4], $v[0])
        }
        exit 0
    }

    $ci = [System.StringComparison]::OrdinalIgnoreCase
    $targetIdx = @()
    if ($序号) {
        if ($序号 -notmatch '^\d+$' -or [int]$序号 -lt 1) {
            throw "序号必须是正整数（例如 26），收到：$序号 。若要按软件名删除多条记录，请用 -动作 删除 -名称 $序号"
        }
        $n = [int]$序号
        if ($n -gt $rows.Count) { throw "序号超出范围：1..$($rows.Count)" }
        $targetIdx = @($n - 1)
    } elseif ($相对路径) {
        for ($i = 0; $i -lt $rows.Count; $i++) {
            if ([string]::Equals((Get-RowValues $rows[$i])[0], $相对路径, $ci)) { $targetIdx = @($i); break }
        }
        if ($targetIdx.Count -eq 0) { throw "清单中未找到相对路径：$相对路径" }
    } else {
        $prefix = $名称.TrimEnd('\') + '\'
        for ($i = 0; $i -lt $rows.Count; $i++) {
            if ((Get-RowValues $rows[$i])[0].StartsWith($prefix, $ci)) { $targetIdx += $i }
        }
        if ($targetIdx.Count -eq 0) { throw "清单中未找到属于「$名称」的记录" }
    }

    Write-Host "将移除 $($targetIdx.Count) 条记录："
    $show = [Math]::Min($targetIdx.Count, 10)
    for ($j = 0; $j -lt $show; $j++) {
        $i = $targetIdx[$j]
        $v = Get-RowValues $rows[$i]
        Write-Host ("  第 {0} 条 | [{1}] {2}" -f ($i + 1), $v[4], $v[0])
    }
    if ($targetIdx.Count -gt $show) { Write-Host "  ... 其余 $($targetIdx.Count - $show) 条" }

    if ($同时删文件) {
        $base = [System.IO.Path]::GetFullPath($备份目录).TrimEnd('\') + '\'
        $rootFull = [System.IO.Path]::GetFullPath($备份目录).TrimEnd('\')
        $toDelete = @()
        $checkedDirs = @()
        foreach ($i in $targetIdx) {
            $v = Get-RowValues $rows[$i]
            if ($v[4] -eq 'registry') {
                Write-Host "  跳过 .reg 文件（不自动删除）：$($v[0])"
                continue
            }
            $full = [System.IO.Path]::GetFullPath((Join-Path $备份目录 $v[0]))
            if (-not $full.StartsWith($base, $ci)) { throw "备份文件路径不在备份目录内，已阻止删除：$full" }
            if ($full -eq $manifest.FullName -or $full -like '*.ps1' -or $full -like '*.cmd') {
                throw "不允许删除清单或脚本文件：$full"
            }
            if (Test-Path -LiteralPath $full) { $toDelete += $full }
            $d = [System.IO.Path]::GetDirectoryName($full)
            while ($d -and $d.StartsWith($base, $ci) -and $d.TrimEnd('\') -ne $rootFull) {
                if ($checkedDirs -notcontains $d) { $checkedDirs += $d }
                $d = [System.IO.Path]::GetDirectoryName($d)
            }
        }
        if ($toDelete.Count -gt 0) {
            if (-not $确认删除) {
                $ans = Read-Host "警告：将永久删除 $($toDelete.Count) 个备份文件，请输入 YES 确认"
                if ($ans -ne 'YES') { Write-Host '已取消，未删除任何内容。'; exit 0 }
            }
            foreach ($full in $toDelete) {
                Remove-Item -LiteralPath $full -Force -EA Stop
                Write-Host "已删除备份文件 : $full"
            }
        }
        foreach ($d in ($checkedDirs | Sort-Object Length -Descending)) {
            if (-not (Test-Path -LiteralPath $d)) { continue }
            if (@(Get-ChildItem -LiteralPath $d -Force -EA SilentlyContinue).Count -eq 0) {
                try {
                    Remove-Item -LiteralPath $d -Force -EA Stop
                } catch {
                    # 部分环境的回收站钩子会报错但实际已完成删除，以目录是否仍存在为准
                    if (Test-Path -LiteralPath $d) {
                        Write-Host "空目录清理失败（可手动删除）：$d"
                        continue
                    }
                }
                Write-Host "已清理空目录 : $d"
            }
        }
    } else {
        Write-Host '未加 -同时删文件，磁盘上的备份文件将保留。'
    }

    $newRows = @()
    for ($i = 0; $i -lt $rows.Count; $i++) { if ($targetIdx -notcontains $i) { $newRows += $rows[$i] } }
    if ($newRows.Count -eq 0) {
        ($headers -join ',') | Set-Content -LiteralPath $manifest.FullName -Encoding UTF8
    } else {
        Save-Manifest $newRows
    }
    Write-Host "已从清单移除 $($targetIdx.Count) 条记录；剩余 $($newRows.Count) 条。"
    exit 0
}
