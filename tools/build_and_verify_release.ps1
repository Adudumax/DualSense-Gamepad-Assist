$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

Add-Type -AssemblyName System.IO.Compression.FileSystem

$repoRoot = Split-Path -Parent $PSScriptRoot
$releaseDir = Join-Path $repoRoot 'releases'
$version = '1.0.1'
$baseVersion = '1.0.0'
$stagingRoot = Join-Path $repoRoot '.release-staging'

function Get-ZipEntryHash {
    param([Parameter(Mandatory = $true)][IO.Compression.ZipArchiveEntry]$Entry)

    $stream = $Entry.Open()
    try {
        $sha = [Security.Cryptography.SHA256]::Create()
        try {
            return ([BitConverter]::ToString($sha.ComputeHash($stream))).Replace('-', '')
        }
        finally {
            $sha.Dispose()
        }
    }
    finally {
        $stream.Dispose()
    }
}

function Get-ZipEntryText {
    param([Parameter(Mandatory = $true)][IO.Compression.ZipArchiveEntry]$Entry)

    $stream = $Entry.Open()
    try {
        $reader = [IO.StreamReader]::new($stream, [Text.UTF8Encoding]::new($false), $true)
        try {
            return $reader.ReadToEnd()
        }
        finally {
            $reader.Dispose()
        }
    }
    finally {
        $stream.Dispose()
    }
}

function Assert-SafeStagingPath {
    param([Parameter(Mandatory = $true)][string]$Path)

    $resolvedRepo = [IO.Path]::GetFullPath($repoRoot).TrimEnd('\') + '\'
    $resolvedPath = [IO.Path]::GetFullPath($Path)
    if (-not $resolvedPath.StartsWith($resolvedRepo, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to use staging path outside repository: $resolvedPath"
    }
}

$userNamePattern = [regex]::Escape([Environment]::UserName)
$sensitivePattern = "(?i)(C:\\Users\\|C:/Users/|$userNamePattern|api[_-]?key|client[_-]?secret|access[_-]?token|authorization\s*[:=]|bearer\s+|gh[pousr]_[A-Za-z0-9_]+|github_pat_[A-Za-z0-9_]+|-----BEGIN [A-Z ]*PRIVATE KEY-----|AKIA[0-9A-Z]{16})"
$textExtensions = @('.lua', '.ini', '.md', '.txt')
$results = @()

Assert-SafeStagingPath $stagingRoot
if (Test-Path -LiteralPath $stagingRoot) {
    Remove-Item -LiteralPath $stagingRoot -Recurse -Force
}
New-Item -ItemType Directory -Path $stagingRoot | Out-Null

try {
    foreach ($locale in @('EN', 'CN')) {
        $readmeName = if ($locale -eq 'EN') { 'README.md' } else { 'README_CN.md' }
        $baseZipPath = Join-Path $releaseDir "DualSense-Gamepad-Assist-v$baseVersion-Windows-x64-$locale.zip"
        $outputZipPath = Join-Path $releaseDir "DualSense-Gamepad-Assist-v$version-Windows-x64-$locale.zip"
        $sourceRoot = Join-Path $repoRoot "source\$locale"
        $stagePath = Join-Path $stagingRoot $locale

        $replacementMap = [ordered]@{
            'INSTALL.txt' = Join-Path $sourceRoot 'INSTALL.txt'
            $readmeName = Join-Path $sourceRoot $readmeName
            'DualSense Gamepad Assist\apps\lua\DualSense Gamepad Assist Config\manifest.ini' = Join-Path $sourceRoot 'DualSense Gamepad Assist\apps\lua\DualSense Gamepad Assist Config\manifest.ini'
            'DualSense Gamepad Assist\apps\lua\DualSense Gamepad Assist Config\stable_ui.lua' = Join-Path $sourceRoot 'DualSense Gamepad Assist\apps\lua\DualSense Gamepad Assist Config\stable_ui.lua'
            'DualSense Gamepad Assist\extension\lua\joypad-assist\DualSense Gamepad Assist\assist.lua' = Join-Path $sourceRoot 'DualSense Gamepad Assist\extension\lua\joypad-assist\DualSense Gamepad Assist\assist.lua'
            'DualSense Gamepad Assist\extension\lua\joypad-assist\DualSense Gamepad Assist\manifest.ini' = Join-Path $sourceRoot 'DualSense Gamepad Assist\extension\lua\joypad-assist\DualSense Gamepad Assist\manifest.ini'
        }

        if (-not (Test-Path -LiteralPath $baseZipPath)) {
            throw "Missing corrected v$baseVersion baseline package: $baseZipPath"
        }

        Expand-Archive -LiteralPath $baseZipPath -DestinationPath $stagePath
        foreach ($entryName in $replacementMap.Keys) {
            Copy-Item -LiteralPath $replacementMap[$entryName] -Destination (Join-Path $stagePath $entryName) -Force
        }

        if (Test-Path -LiteralPath $outputZipPath) {
            Remove-Item -LiteralPath $outputZipPath -Force
        }
        [IO.Compression.ZipFile]::CreateFromDirectory(
            $stagePath,
            $outputZipPath,
            [IO.Compression.CompressionLevel]::Optimal,
            $false
        )

        $baseZip = [IO.Compression.ZipFile]::OpenRead($baseZipPath)
        $outputZip = [IO.Compression.ZipFile]::OpenRead($outputZipPath)
        try {
            $baseEntries = @{}
            foreach ($entry in $baseZip.Entries) {
                $baseEntries[$entry.FullName.Replace('/', '\')] = $entry
            }

            $outputEntries = @{}
            foreach ($entry in $outputZip.Entries) {
                $normalizedName = $entry.FullName.Replace('/', '\')
                if ($normalizedName -match '(^[A-Za-z]:\\|^\\|^\.\.\\|\\\.\.\\)' -or $normalizedName -match $sensitivePattern) {
                    throw "Unsafe package entry name in $locale archive: $normalizedName"
                }
                $outputEntries[$normalizedName] = $entry
            }

            $baseNames = @($baseEntries.Keys | Sort-Object)
            $outputNames = @($outputEntries.Keys | Sort-Object)
            if (($baseNames -join "`n") -cne ($outputNames -join "`n")) {
                throw "$locale package entry list changed from the corrected v$baseVersion baseline"
            }

            $changedEntries = @()
            foreach ($entryName in $outputNames) {
                $baseHash = Get-ZipEntryHash $baseEntries[$entryName]
                $outputHash = Get-ZipEntryHash $outputEntries[$entryName]
                if ($baseHash -cne $outputHash) {
                    $changedEntries += $entryName
                }

                if ($textExtensions -contains [IO.Path]::GetExtension($entryName).ToLowerInvariant()) {
                    $text = Get-ZipEntryText $outputEntries[$entryName]
                    if ($text -match $sensitivePattern) {
                        throw "Sensitive-looking content found in $locale archive entry: $entryName"
                    }
                }
            }

            $expectedChangedEntries = @($replacementMap.Keys | Sort-Object)
            $actualChangedEntries = @($changedEntries | Sort-Object)
            if (($expectedChangedEntries -join "`n") -cne ($actualChangedEntries -join "`n")) {
                throw "$locale changed entries differ from expectation. Actual: $($actualChangedEntries -join ', ')"
            }

            foreach ($entryName in $replacementMap.Keys) {
                $sourceHash = (Get-FileHash -LiteralPath $replacementMap[$entryName] -Algorithm SHA256).Hash
                $packageHash = Get-ZipEntryHash $outputEntries[$entryName]
                if ($sourceHash -cne $packageHash) {
                    throw "$locale package entry does not match source: $entryName"
                }
            }

            $jsonEntry = 'DualSense Gamepad Assist\apps\lua\DualSense Gamepad Assist Config\json.lua'
            if (-not $outputEntries.ContainsKey($jsonEntry)) {
                throw "$locale package is missing json.lua"
            }

            $feedbackEntry = 'DualSense Gamepad Assist\extension\lua\joypad-assist\DualSense Gamepad Assist\dualsense_feedback.lua'
            if ((Get-ZipEntryHash $outputEntries[$feedbackEntry]) -cne (Get-ZipEntryHash $baseEntries[$feedbackEntry])) {
                throw "$locale feedback core differs from v$baseVersion"
            }

            $results += [pscustomobject]@{
                Locale = $locale
                Archive = Split-Path -Leaf $outputZipPath
                Entries = $outputEntries.Count
                ChangedEntries = $actualChangedEntries.Count
                SHA256 = (Get-FileHash -LiteralPath $outputZipPath -Algorithm SHA256).Hash
                Size = (Get-Item -LiteralPath $outputZipPath).Length
            }
        }
        finally {
            $baseZip.Dispose()
            $outputZip.Dispose()
        }
    }
}
finally {
    if (Test-Path -LiteralPath $stagingRoot) {
        Assert-SafeStagingPath $stagingRoot
        Remove-Item -LiteralPath $stagingRoot -Recurse -Force
    }
}

$results | Format-Table -AutoSize
Write-Host 'Release package build, baseline comparison, and sensitive-content scan passed.'
