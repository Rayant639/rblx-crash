# publish-api.ps1 — one-shot GitHub publish for rblx-crash over the REST API (no git, no gh)
# Auth: GITHUB_TOKEN in process env, or user env (HKCU:\Environment) set via setx.
# Needs a classic PAT with `repo` scope. Token is used in-process only, never written to disk.
$ErrorActionPreference = "Stop"
Set-Location -Path $PSScriptRoot

$token = $env:GITHUB_TOKEN
if (-not $token) {
    $token = (Get-ItemProperty -Path 'HKCU:\Environment' -Name GITHUB_TOKEN -ErrorAction SilentlyContinue).GITHUB_TOKEN
}
if (-not $token) { Write-Host "no GITHUB_TOKEN in env or HKCU:\Environment"; exit 1 }

$repo = Read-Host "repo name [rblx-crash]"
if (-not $repo) { $repo = "rblx-crash" }

$H = @{
    Authorization          = "token $token"
    "User-Agent"           = "rblx-crash-publish"
    Accept                 = "application/vnd.github+json"
    "X-GitHub-Api-Version" = "2022-11-28"
}

function StatusInt($err) {
    try { return [int]$err.Exception.Response.StatusCode } catch { return 0 }
}

$me = Invoke-RestMethod -Uri "https://api.github.com/user" -Headers $H
$user = $me.login
Write-Host "account: $user"

# create public repo; 422 = already exists, fine
try {
    Invoke-RestMethod -Uri "https://api.github.com/user/repos" -Method Post -Headers $H -Body (@{
        name      = $repo
        private   = $false
        auto_init = $false
    } | ConvertTo-Json) | Out-Null
    Write-Host "created repo $user/$repo"
} catch {
    if ((StatusInt $_) -eq 422) { Write-Host "repo $user/$repo exists, reusing" }
    else { throw }
}

function Put-Bytes($path, [byte[]]$bytes, [string]$message) {
    $uri  = "https://api.github.com/repos/$user/$repo/contents/$path"
    $body = @{ message = $message; content = [Convert]::ToBase64String($bytes) }
    try {
        $cur = Invoke-RestMethod -Uri $uri -Headers $H
        $body.sha = $cur.sha
    } catch { }
    Invoke-RestMethod -Uri $uri -Method Put -Headers $H -Body ($body | ConvertTo-Json) | Out-Null
}

foreach ($f in @("crash.lua", "README.md")) {
    $p = Join-Path $PSScriptRoot $f
    Put-Bytes $f ([IO.File]::ReadAllBytes($p)) "add $f"
    Write-Host "uploaded $f"
}

$raw = "https://raw.githubusercontent.com/$user/$repo/main/crash.lua"
$loader = "loadstring(game:HttpGet(`"$raw`"))()`n"
Put-Bytes "loader.lua" ([Text.Encoding]::UTF8.GetBytes($loader)) "loader: real raw url"
Write-Host "uploaded loader.lua"

# verify the raw URL actually serves the payload
$bytes = 0
for ($i = 0; $i -lt 10; $i++) {
    Start-Sleep -Seconds 2
    try {
        $r = Invoke-WebRequest -Uri $raw -UseBasicParsing -TimeoutSec 10
        if ($r.Content.Length -gt 0) { $bytes = $r.Content.Length; break }
    } catch { }
}
if ($bytes -eq 0) { Write-Host "raw not serving yet — retry the check in a minute"; exit 2 }

Write-Host ""
Write-Host "raw: $raw ($bytes bytes)"
Write-Host "loader:"
Write-Host $loader.Trim()
