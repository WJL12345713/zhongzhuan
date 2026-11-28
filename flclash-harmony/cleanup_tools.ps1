$ErrorActionPreference = 'Continue'

$targets = @(
    "d:\antigravity work\tools\ohos-cli",
    "d:\antigravity work\scratch\flclash-ohos-eval",
    (Join-Path $env:USERPROFILE ".ohpm"),
    (Join-Path $env:USERPROFILE ".hvigor")
)

foreach ($path in $targets) {
    if (Test-Path -LiteralPath $path) {
        Write-Host "Removing: $path"
        Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction SilentlyContinue
    } else {
        Write-Host "Not present (skipped): $path"
    }
}

Write-Host "Cleanup complete. Deliverable preserved at d:\antigravity work\flclash-harmony\dist\FlClash-HarmonyOS-v1.1.0-unsigned.hap"
