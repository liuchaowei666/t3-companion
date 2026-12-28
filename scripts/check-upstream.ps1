[CmdletBinding()]
param(
  [string]$Repo = 'pingdotgg/t3code',
  [string]$Base = 'c7403f2170781dcc705e479ee77d05597cdfb6c9',
  [string]$Head = 'main',
  [string[]]$WatchPatterns = @(
    'contracts',
    'orchestration',
    'relay',
    'dpop',
    'clerk',
    'auth',
    'push',
    'sqlite',
    'thread',
    'runtime-request',
    'delegated'
  )
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$headers = @{
  'Accept' = 'application/vnd.github+json'
  'User-Agent' = 't3-companion-upstream-check'
}
if ($env:GITHUB_TOKEN) {
  $headers['Authorization'] = "Bearer $($env:GITHUB_TOKEN)"
}

$url = "https://api.github.com/repos/$Repo/compare/$Base...$Head"
Write-Host "Comparing $Repo ($Base...$Head)..."

$response = Invoke-RestMethod -Uri $url -Headers $headers -Method Get
Write-Host ("Status: {0} | Ahead by: {1} commit(s) | Behind by: {2} commit(s)" -f $response.status, $response.ahead_by, $response.behind_by)

$files = @($response.files)
if ($files.Count -eq 0) {
  Write-Host 'No changed files reported.'
  exit 0
}

$regex = ($WatchPatterns | ForEach-Object { [regex]::Escape($_) }) -join '|'
$relevant = @($files | Where-Object { $_.filename -match $regex })

Write-Host ("Total changed files: {0} | Relevant to native client: {1}" -f $files.Count, $relevant.Count)
if ($relevant.Count -gt 0) {
  Write-Host ''
  Write-Host 'Relevant changed files:'
  foreach ($f in ($relevant | Select-Object -First 80)) {
    Write-Host ("  [{0}] {1} (+{2}/-{3})" -f $f.status, $f.filename, $f.additions, $f.deletions)
  }
  if ($relevant.Count -gt 80) {
    Write-Host ("  ... and {0} more." -f ($relevant.Count - 80))
  }
}

Write-Host ''
Write-Host ("Compare URL: {0}" -f $response.html_url)
