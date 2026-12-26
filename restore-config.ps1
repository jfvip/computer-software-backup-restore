param(
    [Alias('Apply')][switch]$执行,
    [Alias('ImportRegistry')][switch]$导入注册表,
    [Alias('Filter')][string]$筛选 = '',
    [Alias('BackupDir')][string]$备份目录 = $PSScriptRoot
)
$ErrorActionPreference = 'Stop'

# 清洗空参数与首尾引号，避免 LiteralPath 绑定空字符串或 cmd 传入引号
$q = [char]34, [char]39
if (-not $备份目录 -or -not $备份目录.Trim()) { $备份目录 = $PSScriptRoot }
$备份目录 = $备份目录.Trim().Trim($q)
$筛选 = if ($筛选) { $筛选.Trim().Trim($q) } else { '' }

$csv = Get-ChildItem -LiteralPath $备份目录 -File -Filter '*.csv' |
    Where-Object { $_.Name -notmatch 'log' } | Select-Object -First 1
if (-not $csv) {
    Write-Host '尚未建立备份清单，没有可恢复的配置。请先运行备份工具创建备份。'
    exit 0
}

$rows = Import-Csv -LiteralPath $csv.FullName -Encoding UTF8
$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$logPath = Join-Path $备份目录 "restore-log_$stamp.log"
$lines = New-Object System.Collections.Generic.List[string]
function Say($s) { $lines.Add($s); Write-Host $s }

Say "清单     : $($csv.FullName)"
Say "模式     : $(if ($执行) { '执行恢复' } else { '仅预览（加 -执行 才会真正还原）' })"
if ($筛选) { Say "筛选     : $筛选" }
Say ''

$ok = 0; $skip = 0; $fail = 0
foreach ($r in $rows) {
    $props = @($r.PSObject.Properties)
    $rel = $props[0].Value
    $target = $props[3].Value
    $type = $props[4].Value
    if ($筛选 -and -not $rel.StartsWith($筛选)) { continue }

    $src = Join-Path $备份目录 $rel
    if ($type -eq 'registry') {
        Say "[注册表] $rel -> 导入注册表"
        if ($执行 -and $导入注册表 -and (Test-Path -LiteralPath $src)) {
            try {
                Start-Process -FilePath 'regedit.exe' -ArgumentList '/s', "`"$src`"" -Wait -NoNewWindow
                Say '         已导入'
                $ok++
            } catch {
                Say "         导入失败: $_"
                $fail++
            }
        } else {
            $skip++
        }
        continue
    }

    if (-not $target -or $target -eq '(registry import)') {
        Say "[跳过]   $rel -> 无目标路径"
        $skip++
        continue
    }
    if (-not (Test-Path -LiteralPath $src)) {
        Say "[缺失]   $rel -> 备份源文件不存在"
        $fail++
        continue
    }

    $exists = Test-Path -LiteralPath $target
    if ($执行) {
        try {
            if ($target.StartsWith($备份目录, [System.StringComparison]::OrdinalIgnoreCase)) {
                throw '目标路径位于备份目录内部，已阻止以避免自覆盖'
            }
            $tgtDir = [System.IO.Path]::GetDirectoryName($target)
            if (-not (Test-Path -LiteralPath $tgtDir)) {
                New-Item -ItemType Directory -Path $tgtDir -Force | Out-Null
            }
            $note = ''
            if ($exists) {
                $safe = Join-Path $备份目录 "_pre_restore\$stamp\$rel"
                New-Item -ItemType Directory -Path ([System.IO.Path]::GetDirectoryName($safe)) -Force | Out-Null
                Copy-Item -LiteralPath $target -Destination $safe -Force
                $note = '（已先备份现有文件）'
            }
            Copy-Item -LiteralPath $src -Destination $target -Force
            $sizeSrc = (Get-Item -LiteralPath $src).Length
            $sizeDst = (Get-Item -LiteralPath $target).Length
            if ($sizeSrc -ne $sizeDst) { throw "大小不一致: $sizeSrc vs $sizeDst" }
            Say "[成功]   $rel -> $target$note"
            $ok++
        } catch {
            Say "[失败]   $rel -> $_"
            $fail++
        }
    } else {
        $note = if ($exists) { '（已存在，恢复前会先备份）' } else { '（新建）' }
        Say "[预览]   $rel -> $target $note"
        $ok++
    }
}

Say ''
Say "汇总: 成功=$ok 跳过=$skip 失败=$fail"
$lines | Set-Content -LiteralPath $logPath -Encoding UTF8
Say "日志: $logPath"
