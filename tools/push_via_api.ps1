# 通过 GitHub REST API 上传仓库内容（当这台机器连不上 github.com:443 时用）
#
# 背景：本机 api.github.com 可访问，但 github.com:443 连不上（`git push` 会失败）。
# 这个脚本用 Git Data API 一次性创建 blob / tree / commit，并更新分支。
# 凭据从 Windows 凭据管理器（git credential fill）读取，不写入任何文件。
#
# 用法：
#   powershell -ExecutionPolicy Bypass -File tools\push_via_api.ps1
#   powershell -ExecutionPolicy Bypass -File tools\push_via_api.ps1 -Repo homework-reminder -Branch main -Message "update"

param(
    [string]$Owner = "Fang-creater",
    [string]$Repo = "homework-reminder",
    [string]$Branch = "main",
    [string]$Message = "init: homework reminder v2 (iOS app + prototype + docs + bridge)"
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

# 1. 拿 token（不打印）
$req = "protocol=https`nhost=github.com`nusername=$Owner`n`n"
$credOut = $req | & "D:\GIT\Git\cmd\git.exe" credential fill 2>&1
$token = ($credOut | Where-Object { "$_" -match '^password=(.+)$' } | ForEach-Object { "$_".Substring(9) } | Select-Object -First 1)
if (-not $token) { throw "没有从 git credential 拿到 GitHub token，请先在 Git 里登录过 GitHub" }

$headers = @{ Authorization = "token $token"; "User-Agent" = "hw-reminder-uploader"; Accept = "application/vnd.github+json" }
$api = "https://api.github.com/repos/$Owner/$Repo"

function Invoke-Api {
    param([string]$Uri, [string]$Method = "Get", $Body = $null)
    if ($Method -eq "Patch" -and $PSVersionTable.PSVersion.Major -lt 6) {
        # Windows PowerShell 5.1 的 Invoke-RestMethod 不支持 PATCH，用 HttpWebRequest 兜底
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $json = $Body | ConvertTo-Json -Depth 10 -Compress
        $request = [System.Net.HttpWebRequest]::Create($Uri)
        $request.Method = "PATCH"
        $request.Headers.Add("Authorization", "token $token")
        $request.UserAgent = "hw-reminder-uploader"
        $request.ContentType = "application/json; charset=utf-8"
        $payload = [Text.Encoding]::UTF8.GetBytes($json)
        $request.ContentLength = $payload.Length
        $stream = $request.GetRequestStream()
        $stream.Write($payload, 0, $payload.Length)
        $stream.Close()
        try {
            $response = $request.GetResponse()
        } catch [System.Net.WebException] {
            $errorStream = $_.Exception.Response.GetResponseStream()
            $reader = New-Object System.IO.StreamReader($errorStream, [Text.Encoding]::UTF8)
            $errorText = $reader.ReadToEnd()
            $reader.Close()
            throw "PATCH $Uri 失败：$errorText"
        }
        $responseReader = New-Object System.IO.StreamReader($response.GetResponseStream(), [Text.Encoding]::UTF8)
        $responseText = $responseReader.ReadToEnd()
        $responseReader.Close()
        return $responseText | ConvertFrom-Json
    }
    $params = @{ Uri = $Uri; Method = $Method; Headers = $headers; UseBasicParsing = $true; TimeoutSec = 120 }
    if ($null -ne $Body) {
        $params.Body = [Text.Encoding]::UTF8.GetBytes(($Body | ConvertTo-Json -Depth 10 -Compress))
        $params.ContentType = "application/json; charset=utf-8"
    }
    return Invoke-RestMethod @params
}

# 2. 逐个文件建 blob
$files = & "D:\GIT\Git\cmd\git.exe" ls-files
if (-not $files) { throw "没有可上传的文件（先 git add）" }

Write-Host "仓库：$api"
Write-Host "文件：$($files.Count) 个"

# 空仓库不能用 Git Data API（会返回 409），先用 Contents API 建一个初始提交
$needBootstrap = $false
try { Invoke-Api -Uri "$api/git/ref/heads/$Branch" | Out-Null } catch { $needBootstrap = $true }
if ($needBootstrap) {
    Write-Host "空仓库，先创建初始提交…"
    Invoke-Api -Uri "$api/contents/.bootstrap" -Method Put -Body @{
        message = "chore: bootstrap"
        content = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("bootstrap`n"))
    } | Out-Null
}

$treeEntries = @()
$index = 0
foreach ($relative in $files) {
    $index++
    $full = Join-Path $root $relative
    if (-not (Test-Path -LiteralPath $full)) { Write-Host "跳过不存在的文件：$relative"; continue }
    $bytes = [IO.File]::ReadAllBytes($full)
    $blob = Invoke-Api -Uri "$api/git/blobs" -Method Post -Body @{
        content  = [Convert]::ToBase64String($bytes)
        encoding = "base64"
    }
    $treeEntries += @{ path = $relative; mode = "100644"; type = "blob"; sha = $blob.sha }
    if ($index % 15 -eq 0 -or $index -eq $files.Count) { Write-Host "  已上传 $index / $($files.Count)" }
}

# 3. 建 tree + commit + 分支
$tree = Invoke-Api -Uri "$api/git/trees" -Method Post -Body @{ tree = $treeEntries }

$parents = @()
try {
    $existing = Invoke-Api -Uri "$api/git/ref/heads/$Branch"
    $parents = @($existing.object.sha)
    Write-Host "已有分支 $Branch，将追加一次提交"
} catch {
    Write-Host "新建分支 $Branch"
}

$commitBody = @{ message = $Message; tree = $tree.sha; parents = $parents }
$commit = Invoke-Api -Uri "$api/git/commits" -Method Post -Body $commitBody

if ($parents.Count -eq 0) {
    Invoke-Api -Uri "$api/git/refs" -Method Post -Body @{ ref = "refs/heads/$Branch"; sha = $commit.sha } | Out-Null
} else {
    Invoke-Api -Uri "$api/git/refs/heads/$Branch" -Method Patch -Body @{ sha = $commit.sha; force = $true } | Out-Null
}

Write-Host ""
Write-Host "上传完成："
Write-Host "  分支：$Branch"
Write-Host "  提交：$($commit.sha)"
Write-Host "  地址：https://github.com/$Owner/$Repo"
