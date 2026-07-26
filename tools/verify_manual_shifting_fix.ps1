$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$repoRoot = Split-Path -Parent $PSScriptRoot
$uiRelativePaths = @{
    EN = 'source\EN\DualSense Gamepad Assist\apps\lua\DualSense Gamepad Assist Config\stable_ui.lua'
    CN = 'source\CN\DualSense Gamepad Assist\apps\lua\DualSense Gamepad Assist Config\stable_ui.lua'
}

function Assert-Match {
    param(
        [Parameter(Mandatory = $true)][string]$Text,
        [Parameter(Mandatory = $true)][string]$Pattern,
        [Parameter(Mandatory = $true)][string]$Description
    )

    if ($Text -notmatch $Pattern) {
        throw "FAILED: $Description"
    }

    Write-Host "PASS: $Description"
}

function Assert-Contains {
    param(
        [Parameter(Mandatory = $true)][string]$Text,
        [Parameter(Mandatory = $true)][string]$Expected,
        [Parameter(Mandatory = $true)][string]$Description
    )

    if (-not $Text.Contains($Expected)) {
        throw "FAILED: $Description"
    }

    Write-Host "PASS: $Description"
}

function ConvertFrom-Utf8Base64 {
    param([Parameter(Mandatory = $true)][string]$Value)
    return [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Value))
}

$ui = @{}
foreach ($locale in $uiRelativePaths.Keys) {
    $path = Join-Path $repoRoot $uiRelativePaths[$locale]
    if (-not (Test-Path -LiteralPath $path)) {
        throw "FAILED: Missing $locale stable UI: $path"
    }
    $ui[$locale] = Get-Content -LiteralPath $path -Raw -Encoding UTF8
}

Assert-Match $ui.EN 'local function dropdown\(key, label, values, disabled\)' 'EN UI has a reusable shared-data dropdown'
Assert-Match $ui.CN 'local function dropdown\(key, label, values, disabled\)' 'CN UI has a reusable shared-data dropdown'
Assert-Match $ui.EN 'dropdown\("autoShiftingMode",\s*"Shifting mode",\s*\{"AC Default",\s*"Manual",\s*"Automatic"\}\)' 'EN UI exposes all three shifting modes'
Assert-Contains $ui.CN (ConvertFrom-Utf8Base64 'ZHJvcGRvd24oImF1dG9TaGlmdGluZ01vZGUiLCAi5o2i5oyh5qih5byPIiwgeyJBQyDpu5jorqQiLCAi5omL5YqoIiwgIuiHquWKqCJ9KQ==') 'CN UI exposes all three shifting modes'
Assert-Match $ui.EN 'checkbox\("autoShiftingCruise",\s*"Automatic cruise mode switching",\s*uiData\.autoShiftingMode < 2\)' 'EN UI restores automatic cruise control'
Assert-Contains $ui.CN (ConvertFrom-Utf8Base64 'Y2hlY2tib3goImF1dG9TaGlmdGluZ0NydWlzZSIsICLoh6rliqjliIfmjaLlt6HoiKrmqKHlvI8iLCB1aURhdGEuYXV0b1NoaWZ0aW5nTW9kZSA8IDIp') 'CN UI restores automatic cruise control'
Assert-Match $ui.EN 'slider\("autoShiftingDownBias",\s*"Downshift bias".*uiData\.autoShiftingMode < 2\)' 'EN UI restores automatic downshift bias'
Assert-Contains $ui.CN (ConvertFrom-Utf8Base64 'c2xpZGVyKCJhdXRvU2hpZnRpbmdEb3duQmlhcyIsICLpmY3mjKHlgL7lkJEi') 'CN UI restores automatic downshift bias'
Assert-Match $ui.CN 'slider\("autoShiftingDownBias".*uiData\.autoShiftingMode < 2\)' 'CN automatic downshift bias is mode-gated'
Assert-Match $ui.EN 'Auto clutch handles launches and stall prevention only\.' 'EN UI distinguishes launch auto clutch from shift rev-matching'
Assert-Contains $ui.CN (ConvertFrom-Utf8Base64 '6Ieq5Yqo56a75ZCI5Y+q6LSf6LSj6LW35q2l5ZKM6Ziy54aE54Gr44CC') 'CN UI distinguishes launch auto clutch from shift rev-matching'
Assert-Match $ui.EN 'A clutch button or axis can override scripted clutch control\.' 'EN UI explains clutch-binding conflicts'
Assert-Contains $ui.CN (ConvertFrom-Utf8Base64 '57uR5a6a55qE56a75ZCI5oyJ6ZKu5oiW6L205Y+v6IO96KaG55uW6ISa5pys6L6T5YWl44CC') 'CN UI explains clutch-binding conflicts'

$enAssist = Get-Content -LiteralPath (Join-Path $repoRoot 'source\EN\DualSense Gamepad Assist\extension\lua\joypad-assist\DualSense Gamepad Assist\assist.lua') -Raw -Encoding UTF8
$enExtras = Get-Content -LiteralPath (Join-Path $repoRoot 'source\EN\DualSense Gamepad Assist\extension\lua\joypad-assist\DualSense Gamepad Assist\extras.lua') -Raw -Encoding UTF8

Assert-Match $enAssist 'autoShiftingMode\s*=\s*ac\.StructItem\.int32\(\),\s*-- 0 = default, 1 = manual, 2 = automatic' 'Backend keeps the three-mode shared-data contract'
Assert-Match $enAssist 'autoShiftingMode\s*=\s*0,' 'Backend default remains AC Default'
Assert-Match $enAssist 'savedCfg\.autoShiftingMode\s*=\s*uiData\.autoShiftingMode' 'Selected shifting mode remains persisted'
Assert-Match $enExtras 'if uiData\.autoShiftingMode == 0 or vData\.vehicle\.gearCount < 2 then' 'AC Default still bypasses custom shifting'
Assert-Match $enExtras 'vData\.inputData\.gas\s*=\s*getRevMatchedGasInput\(\)' 'Manual custom shifting still invokes rev-matching'
Assert-Match $enExtras 'vData\.inputData\.clutch\s*=\s*0\.0' 'Manual custom shifting still disengages the clutch'

$feedbackExpectedHash = 'A3F60391885EED761BF4B1DCDCCF36AAF43B58F5A69E97304C4C1DB718447838'
foreach ($locale in @('EN', 'CN')) {
    $feedbackPath = Join-Path $repoRoot "source\$locale\DualSense Gamepad Assist\extension\lua\joypad-assist\DualSense Gamepad Assist\dualsense_feedback.lua"
    $actualHash = (Get-FileHash -LiteralPath $feedbackPath -Algorithm SHA256).Hash
    if ($actualHash -ne $feedbackExpectedHash) {
        throw "FAILED: $locale DualSense feedback core changed ($actualHash)"
    }
    Write-Host "PASS: $locale DualSense feedback core is byte-identical to v1.0.0"
}

$versionedPaths = @(
    'README.md',
    'README_CN.md',
    'source/EN/INSTALL.txt',
    'source/CN/INSTALL.txt',
    'source/EN/README.md',
    'source/CN/README_CN.md',
    'source/EN/DualSense Gamepad Assist/apps/lua/DualSense Gamepad Assist Config/manifest.ini',
    'source/CN/DualSense Gamepad Assist/apps/lua/DualSense Gamepad Assist Config/manifest.ini',
    'source/EN/DualSense Gamepad Assist/extension/lua/joypad-assist/DualSense Gamepad Assist/manifest.ini',
    'source/CN/DualSense Gamepad Assist/extension/lua/joypad-assist/DualSense Gamepad Assist/manifest.ini',
    'source/EN/DualSense Gamepad Assist/extension/lua/joypad-assist/DualSense Gamepad Assist/assist.lua',
    'source/CN/DualSense Gamepad Assist/extension/lua/joypad-assist/DualSense Gamepad Assist/assist.lua'
)

foreach ($locale in @('EN', 'CN')) {
    $jsonPath = Join-Path $repoRoot "source\$locale\DualSense Gamepad Assist\apps\lua\DualSense Gamepad Assist Config\json.lua"
    if (-not (Test-Path -LiteralPath $jsonPath)) {
        throw "FAILED: $locale package source is missing json.lua"
    }
    Write-Host "PASS: $locale package source retains the v1.0.0 json.lua dependency fix"

    $appManifest = Get-Content -LiteralPath (Join-Path $repoRoot "source\$locale\DualSense Gamepad Assist\apps\lua\DualSense Gamepad Assist Config\manifest.ini") -Raw -Encoding UTF8
    $extensionManifest = Get-Content -LiteralPath (Join-Path $repoRoot "source\$locale\DualSense Gamepad Assist\extension\lua\joypad-assist\DualSense Gamepad Assist\manifest.ini") -Raw -Encoding UTF8
    Assert-Match $appManifest '(?m)^VERSION = 1\.0\.1$' "$locale app manifest reports v1.0.1"
    Assert-Match $extensionManifest '(?m)^VERSION = 1\.0\.1$' "$locale extension manifest reports v1.0.1"

    $assistRelativePath = "source/$locale/DualSense Gamepad Assist/extension/lua/joypad-assist/DualSense Gamepad Assist/assist.lua"
    $baseAssist = (& git -C $repoRoot show "origin/main:$assistRelativePath") -join "`n"
    if ($LASTEXITCODE -ne 0) {
        throw "FAILED: Could not read origin/main baseline for $assistRelativePath"
    }
    $currentAssist = (Get-Content -LiteralPath (Join-Path $repoRoot $assistRelativePath.Replace('/', '\')) -Raw -Encoding UTF8).Replace("`r`n", "`n").TrimEnd("`n")
    $expectedAssist = $baseAssist.Replace('DualSense Gamepad Assist 1.0.0', 'DualSense Gamepad Assist 1.0.1').TrimEnd("`n")
    if ($currentAssist -cne $expectedAssist) {
        throw "FAILED: $locale assist.lua changed beyond the v1.0.1 message text"
    }
    Write-Host "PASS: $locale assist.lua differs from main only by the displayed version"
}

$allowedChanges = @(
    $uiRelativePaths.EN.Replace('\', '/'),
    $uiRelativePaths.CN.Replace('\', '/'),
    'tools/verify_manual_shifting_fix.ps1',
    'tools/build_and_verify_release.ps1',
    'releases/DualSense-Gamepad-Assist-v1.0.1-Windows-x64-EN.zip',
    'releases/DualSense-Gamepad-Assist-v1.0.1-Windows-x64-CN.zip'
) + $versionedPaths
$changedPaths = @(
    git -C $repoRoot -c core.quotePath=false diff origin/main --name-only
    git -C $repoRoot -c core.quotePath=false ls-files --others --exclude-standard
)
$changedPaths = $changedPaths | ForEach-Object { $_.Replace('\', '/') } | Where-Object { $_ }
$unexpectedChanges = @($changedPaths | Where-Object { $_ -notin $allowedChanges })
if ($unexpectedChanges.Count -gt 0) {
    throw "FAILED: Unexpected changed paths: $($unexpectedChanges -join ', ')"
}
Write-Host 'PASS: Changes are limited to the tested stable UIs, version metadata, package notes, and this verifier'

Write-Host 'Manual shifting fix verification passed.'
