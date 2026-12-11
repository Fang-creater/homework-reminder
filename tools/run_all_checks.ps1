# 一键跑完所有本地测试（不需要 Mac、不需要手机）
# 用法：powershell -ExecutionPolicy Bypass -File tools\run_all_checks.ps1

$ErrorActionPreference = "Continue"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
$env:PYTHONIOENCODING = "utf-8"

$results = @()

function Invoke-Step {
    param([string]$Name, [scriptblock]$Action)
    Write-Host ""
    Write-Host "=== $Name ===" -ForegroundColor Cyan
    & $Action
    $code = $LASTEXITCODE
    $script:results += [pscustomobject]@{ Step = $Name; Ok = ($code -eq 0) }
}

Invoke-Step "1/5 作业消息解析（15 条样例）" { node tools\parser_check.mjs }
Invoke-Step "2/5 网页提取 → 解析（DOM 卡片 / 表格 / SPA 接口 JSON）" { python tools\extractor_check.py }
Invoke-Step "3/5 网页文本 → 桥接 JSON" {
    $raw = Join-Path $env:TEMP "hw-raw-items.json"
    $out = Join-Path $env:TEMP "hw-assignments.json"
    node --input-type=module -e "import { writeFileSync } from 'node:fs'; writeFileSync(process.env.TEMP + '/hw-raw-items.json', JSON.stringify({ sources: [{ platform: '微助教', items: [{ text: '第 3 章习题\n截止时间：2026-12-12 23:59\n提交状态：未提交' }] }] }), 'utf-8');"
    node tools\parse_items.mjs $raw $out
}
Invoke-Step "4/5 桥接协议" { python tools\bridge_check.py }
Invoke-Step "5/5 工程结构 / plist / Swift / CI" { python tools\check_project.py }

Write-Host ""
Write-Host "================ 汇总 ================" -ForegroundColor Cyan
foreach ($item in $results) {
    $mark = if ($item.Ok) { "PASS" } else { "FAIL" }
    $color = if ($item.Ok) { "Green" } else { "Red" }
    Write-Host ("{0}  {1}" -f $mark, $item.Step) -ForegroundColor $color
}
$failed = @($results | Where-Object { -not $_.Ok }).Count
Write-Host ""
if ($failed -gt 0) {
    Write-Host "有 $failed 项失败，看上面标 FAIL 的那一段输出。" -ForegroundColor Red
    exit 1
}
Write-Host "全部通过。接下来：真机清单见 docs\TESTING.md" -ForegroundColor Green
