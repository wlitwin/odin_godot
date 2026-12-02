[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ProjectPath,

    [Parameter(Mandatory = $true)]
    [string]$SdkRoot
)

$ErrorActionPreference = 'Stop'

function Test-SameFile {
    param(
        [Parameter(Mandatory = $true)][string]$First,
        [Parameter(Mandatory = $true)][string]$Second
    )

    if (-not (Test-Path -LiteralPath $First -PathType Leaf) -or
        -not (Test-Path -LiteralPath $Second -PathType Leaf)) {
        return $false
    }

    $firstHash = (Get-FileHash -LiteralPath $First -Algorithm SHA256).Hash
    $secondHash = (Get-FileHash -LiteralPath $Second -Algorithm SHA256).Hash
    return $firstHash -eq $secondHash
}

function Get-TextFileEncodingInfo {
    param([Parameter(Mandatory = $true)][string]$Path)

    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $hasUtf8Bom = $bytes.Length -ge 3 -and
        $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF

    $text = [System.IO.File]::ReadAllText($Path)
    [pscustomobject]@{
        Text    = $text
        Utf8Bom = $hasUtf8Bom
    }
}

function Add-OdinExtensionSetting {
    param([Parameter(Mandatory = $true)][string]$Text)

    $newline = if ($Text.Contains("`r`n")) { "`r`n" } elseif ($Text.Contains("`n")) { "`n" } else { "`r`n" }
    $lines = [System.Collections.Generic.List[string]]::new()
    foreach ($line in [regex]::Split($Text, "\r\n|\n|\r")) {
        [void]$lines.Add($line)
    }

    $editorSections = [System.Collections.Generic.List[int]]::new()
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^\s*\[editor\]\s*(?:;.*)?$') {
            [void]$editorSections.Add($i)
        }
    }

    if ($editorSections.Count -gt 1) {
        throw 'project.godot contains multiple [editor] sections; refusing to guess which one to modify.'
    }

    if ($editorSections.Count -eq 0) {
        $result = $Text
        if ($result.Length -gt 0 -and -not $result.EndsWith("`n") -and -not $result.EndsWith("`r")) {
            $result += $newline
        }
        if ($result.Length -gt 0 -and -not $result.EndsWith($newline + $newline)) {
            $result += $newline
        }
        return $result + '[editor]' + $newline + 'script/search_in_file_extensions=PackedStringArray("gd", "gdshader", "odin")' + $newline
    }

    $editorStart = $editorSections[0]
    $editorEnd = $lines.Count
    for ($i = $editorStart + 1; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^\s*\[[^\]]+\]\s*(?:;.*)?$') {
            $editorEnd = $i
            break
        }
    }

    $settingLine = -1
    for ($i = $editorStart + 1; $i -lt $editorEnd; $i++) {
        if ($lines[$i] -match '^\s*script/search_in_file_extensions\s*=') {
            if ($settingLine -ge 0) {
                throw 'project.godot contains duplicate script/search_in_file_extensions settings in [editor].'
            }
            $settingLine = $i
        }
    }

    if ($settingLine -lt 0) {
        $lines.Insert($editorStart + 1, 'script/search_in_file_extensions=PackedStringArray("gd", "gdshader", "odin")')
        return [string]::Join($newline, $lines)
    }

    $line = $lines[$settingLine]
    $openParen = $line.IndexOf('(')
    $closeParen = $line.LastIndexOf(')')
    if ($openParen -lt 0 -or $closeParen -le $openParen -or
        $line.Substring(0, $openParen) -notmatch '^\s*script/search_in_file_extensions\s*=\s*PackedStringArray\s*$') {
        throw 'script/search_in_file_extensions is not a PackedStringArray; refusing to overwrite its value.'
    }

    $trailing = $line.Substring($closeParen + 1).Trim()
    if ($trailing.Length -gt 0 -and -not $trailing.StartsWith(';')) {
        throw 'Unexpected text after script/search_in_file_extensions PackedStringArray.'
    }

    $body = $line.Substring($openParen + 1, $closeParen - $openParen - 1)
    $quotedStrings = [regex]::Matches($body, '"((?:\\.|[^"\\])*)"')
    $remainder = [regex]::Replace($body, '"(?:\\.|[^"\\])*"', '')
    if ($remainder -notmatch '^[\s,]*$') {
        throw 'Could not safely parse script/search_in_file_extensions; refusing to alter the project setting.'
    }

    $hasOdin = $false
    foreach ($match in $quotedStrings) {
        # The literal name we are looking for has no escape sequences.
        $value = $match.Groups[1].Value
        if ($value -ceq 'odin') {
            $hasOdin = $true
            break
        }
    }

    if (-not $hasOdin) {
        $newBody = if ($body.Trim().Length -eq 0) { '"odin"' } else { $body.TrimEnd() + ', "odin"' }
        $lines[$settingLine] = $line.Substring(0, $openParen + 1) + $newBody + $line.Substring($closeParen)
    }

    return [string]::Join($newline, $lines)
}

function Add-OdinGitIgnoreRules {
    param([string]$ExistingText)

    $requiredRules = @(
        '/.godot/',
        '**/*.gen.odin',
        '/.export_build/',
        '/bin/libodin_godot.dll',
        '/bin/libodin_godot.pdb',
        '/bin/libodin_godot.so',
        '/bin/libodin_godot.dylib',
        '/bin/libodin_godot.wasm',
        '/bin/libodinscripts.dll',
        '/bin/libodinscripts.pdb',
        '/bin/libodinscripts.dll.r*.p*.dll'
    )

    $newline = if ($ExistingText.Contains("`r`n")) { "`r`n" } elseif ($ExistingText.Contains("`n")) { "`n" } else { "`r`n" }
    $existingLines = @([regex]::Split($ExistingText, "\r\n|\n|\r"))
    $existingSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($line in $existingLines) {
        [void]$existingSet.Add($line.Trim())
    }

    $missing = @($requiredRules | Where-Object { -not $existingSet.Contains($_) })
    if ($missing.Count -eq 0) {
        return $ExistingText
    }

    $result = $ExistingText
    if ($result.Length -gt 0 -and -not $result.EndsWith("`n") -and -not $result.EndsWith("`r")) {
        $result += $newline
    }
    if ($result.Length -gt 0 -and -not $result.EndsWith($newline + $newline)) {
        $result += $newline
    }

    $result += '# Odin-Godot generated files' + $newline
    $result += [string]::Join($newline, $missing) + $newline
    return $result
}

try {
    $projectResolved = (Resolve-Path -LiteralPath $ProjectPath).Path
    $sdkResolved = (Resolve-Path -LiteralPath $SdkRoot).Path

    if (-not (Test-Path -LiteralPath (Join-Path $projectResolved 'project.godot') -PathType Leaf)) {
        throw "No project.godot found in '$projectResolved'."
    }

    $templateRoot = Join-Path $sdkResolved 'template'
    $templateBuild = Join-Path $templateRoot 'build.bat'
    $templateExtension = Join-Path $templateRoot 'odin_godot.gdextension'
    $templateStarter = Join-Path $templateRoot 'scripts\main.odin'

    foreach ($requiredFile in @($templateBuild, $templateExtension, $templateStarter)) {
        if (-not (Test-Path -LiteralPath $requiredFile -PathType Leaf)) {
            throw "Required SDK template file is missing: $requiredFile"
        }
    }

    $projectFile = Join-Path $projectResolved 'project.godot'
    $extensionTarget = Join-Path $projectResolved 'odin_godot.gdextension'
    $buildTarget = Join-Path $projectResolved 'build.bat'
    $fallbackBuildTarget = Join-Path $projectResolved 'build_odin.bat'
    $scriptsDirectory = Join-Path $projectResolved 'scripts'
    $starterTarget = Join-Path $scriptsDirectory 'main.odin'
    $gitIgnoreTarget = Join-Path $projectResolved '.gitignore'

    # Preflight conflicts before changing any project files.
    if ((Test-Path -LiteralPath $extensionTarget) -and
        -not (Test-Path -LiteralPath $extensionTarget -PathType Leaf)) {
        throw "'$extensionTarget' exists but is not a file. It was not modified."
    }
    if ((Test-Path -LiteralPath $extensionTarget -PathType Leaf) -and
        -not (Test-SameFile -First $extensionTarget -Second $templateExtension)) {
        throw "'$extensionTarget' already exists and differs from the SDK template. It was not overwritten. Review or rename it before retrying."
    }

    if ((Test-Path -LiteralPath $buildTarget) -and
        -not (Test-Path -LiteralPath $buildTarget -PathType Leaf)) {
        throw "'$buildTarget' exists but is not a file. It was not modified."
    }
    if ((Test-Path -LiteralPath $fallbackBuildTarget) -and
        -not (Test-Path -LiteralPath $fallbackBuildTarget -PathType Leaf)) {
        throw "'$fallbackBuildTarget' exists but is not a file. It was not modified."
    }
    if (Test-Path -LiteralPath $buildTarget -PathType Leaf) {
        if (Test-SameFile -First $buildTarget -Second $templateBuild) {
            $selectedBuildTarget = $buildTarget
        }
        else {
            if ((Test-Path -LiteralPath $fallbackBuildTarget -PathType Leaf) -and
                -not (Test-SameFile -First $fallbackBuildTarget -Second $templateBuild)) {
                throw "Both 'build.bat' and 'build_odin.bat' already exist with different contents. Neither was overwritten."
            }
            $selectedBuildTarget = $fallbackBuildTarget
        }
    }
    else {
        $selectedBuildTarget = $buildTarget
    }

    if ((Test-Path -LiteralPath $gitIgnoreTarget) -and
        -not (Test-Path -LiteralPath $gitIgnoreTarget -PathType Leaf)) {
        throw "'$gitIgnoreTarget' exists but is not a file. It was not modified."
    }
    if ((Test-Path -LiteralPath $starterTarget) -and
        -not (Test-Path -LiteralPath $starterTarget -PathType Leaf)) {
        throw "'$starterTarget' exists but is not a file. It was not modified."
    }

    $projectInfo = Get-TextFileEncodingInfo -Path $projectFile
    $updatedProjectText = Add-OdinExtensionSetting -Text $projectInfo.Text
    $projectNeedsUpdate = $updatedProjectText -cne $projectInfo.Text

    $existingGitIgnoreText = ''
    $gitIgnoreHadBom = $false
    if (Test-Path -LiteralPath $gitIgnoreTarget -PathType Leaf) {
        $gitIgnoreInfo = Get-TextFileEncodingInfo -Path $gitIgnoreTarget
        $existingGitIgnoreText = $gitIgnoreInfo.Text
        $gitIgnoreHadBom = $gitIgnoreInfo.Utf8Bom
    }
    $updatedGitIgnoreText = Add-OdinGitIgnoreRules -ExistingText $existingGitIgnoreText
    $gitIgnoreNeedsUpdate = $updatedGitIgnoreText -cne $existingGitIgnoreText

    $hasTopLevelOdin = $false
    if (Test-Path -LiteralPath $scriptsDirectory -PathType Container) {
        $authoredScripts = @(Get-ChildItem -LiteralPath $scriptsDirectory -File -Filter '*.odin' |
            Where-Object { $_.Name -notlike '*.gen.odin' })
        $hasTopLevelOdin = $authoredScripts.Count -gt 0
    }
    $createStarter = -not $hasTopLevelOdin

    Write-Host "Project: $projectResolved"
    Write-Host "SDK:     $sdkResolved"
    Write-Host ''

    if (-not (Test-Path -LiteralPath $extensionTarget -PathType Leaf)) {
        Copy-Item -LiteralPath $templateExtension -Destination $extensionTarget
        Write-Host 'Installed: odin_godot.gdextension'
    }
    else {
        Write-Host 'Unchanged: odin_godot.gdextension (already matches the SDK template)'
    }

    if (-not (Test-Path -LiteralPath $selectedBuildTarget -PathType Leaf)) {
        Copy-Item -LiteralPath $templateBuild -Destination $selectedBuildTarget
        Write-Host "Installed: $([System.IO.Path]::GetFileName($selectedBuildTarget))"
    }
    else {
        Write-Host "Unchanged: $([System.IO.Path]::GetFileName($selectedBuildTarget)) (already matches the SDK template)"
    }

    if ($selectedBuildTarget -eq $fallbackBuildTarget -and (Test-Path -LiteralPath $buildTarget -PathType Leaf)) {
        Write-Warning "Your existing build.bat was preserved. Use build_odin.bat for the Odin-Godot build."
    }

    if ($createStarter) {
        if (-not (Test-Path -LiteralPath $scriptsDirectory -PathType Container)) {
            New-Item -ItemType Directory -Path $scriptsDirectory -Force | Out-Null
        }
        Copy-Item -LiteralPath $templateStarter -Destination $starterTarget
        Write-Host 'Installed starter: scripts/main.odin'
    }
    else {
        Write-Host 'Preserved existing top-level Odin scripts.'
    }

    if ($projectNeedsUpdate) {
        [System.IO.File]::WriteAllText(
            $projectFile,
            $updatedProjectText,
            [System.Text.UTF8Encoding]::new($projectInfo.Utf8Bom)
        )
        Write-Host 'Updated: project.godot ([editor] script extension search includes odin)'
    }
    else {
        Write-Host 'Unchanged: project.godot (Odin script search extension already configured)'
    }

    if ($gitIgnoreNeedsUpdate) {
        [System.IO.File]::WriteAllText(
            $gitIgnoreTarget,
            $updatedGitIgnoreText,
            [System.Text.UTF8Encoding]::new($gitIgnoreHadBom)
        )
        Write-Host 'Updated: .gitignore (merged Odin-Godot generated-file rules)'
    }
    else {
        Write-Host 'Unchanged: .gitignore (required rules already present)'
    }

    # The project build script expects this environment variable. Set it only
    # for this process and its build child; the user's persistent environment
    # is not modified.
    $env:ODIN_GODOT_ROOT = $sdkResolved

    if (-not (Get-Command odin.exe -ErrorAction SilentlyContinue) -and
        -not (Get-Command odin -ErrorAction SilentlyContinue)) {
        throw 'Odin compiler was not found in PATH. Integration files were installed, but the initial build was not run.'
    }
    if (-not (Get-Command pwsh.exe -ErrorAction SilentlyContinue)) {
        throw 'PowerShell 7 (pwsh.exe) was not found in PATH. Integration files were installed, but the initial build was not run.'
    }

    Write-Host ''
    Write-Host "Running initial Odin-Godot build: $([System.IO.Path]::GetFileName($selectedBuildTarget))"
    $commandProcessor = if ($env:ComSpec) {
        $env:ComSpec
    }
    else {
        Join-Path $env:SystemRoot 'System32\cmd.exe'
    }
    $commandArguments = '/d /c call "{0}"' -f $selectedBuildTarget
    $buildProcess = Start-Process `
        -FilePath $commandProcessor `
        -ArgumentList $commandArguments `
        -WorkingDirectory $projectResolved `
        -NoNewWindow `
        -Wait `
        -PassThru
    $buildExitCode = $buildProcess.ExitCode

    if ($buildExitCode -ne 0) {
        throw "Initial Odin-Godot build failed with exit code $buildExitCode. Integration files were left in place for inspection."
    }

    Write-Host ''
    Write-Host 'Odin-Godot integration completed successfully.' -ForegroundColor Green
    Write-Host 'The existing project name, main scene, scenes, assets, and scripts were preserved.'
    exit 0
}
catch {
    [Console]::Error.WriteLine("ERROR: $($_.Exception.Message)")
    exit 1
}
