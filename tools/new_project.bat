@echo off
setlocal EnableExtensions DisableDelayedExpansion

REM ==================================================
REM Create a new Godot + Odin project, or integrate Odin
REM into an existing Godot project.
REM Usage:
REM   new_project.bat <destination> [--reveal]
REM   new_project.bat <existing-project> --existing [--reveal]
REM ==================================================

if "%~1"=="" goto :usage
if not "%~4"=="" goto :usage

set "REVEAL="
set "EXISTING="

if not "%~2"=="" (
    call :parse_flag "%~2"
    if errorlevel 1 goto :usage
)
if not "%~3"=="" (
    call :parse_flag "%~3"
    if errorlevel 1 goto :usage
)

if not defined ODIN_GODOT_ROOT goto :missing_sdk_root
for %%I in ("%ODIN_GODOT_ROOT%") do set "SDK=%%~fI"

if not exist "%SDK%\build\build_scripts.ps1" goto :invalid_sdk
if not exist "%SDK%\template\project.godot" goto :missing_template
if not exist "%SDK%\template\build.bat" goto :missing_template_build
if not exist "%SDK%\template\odin_godot.gdextension" goto :missing_template_extension
if not exist "%SDK%\template\scripts\main.odin" goto :missing_template_script

where.exe odin.exe >nul 2>&1
if errorlevel 1 goto :missing_odin

where.exe pwsh.exe >nul 2>&1
if errorlevel 1 goto :missing_pwsh

for %%I in ("%~1") do set "DEST=%%~fI"

if defined EXISTING goto :existing_project
if exist "%DEST%" goto :destination_exists

for %%I in ("%DEST%") do set "DEST_PARENT=%%~dpI"
if exist "%DEST_PARENT%" goto :parent_ready
mkdir "%DEST_PARENT%"
if errorlevel 1 goto :parent_creation_failed

:parent_ready
echo.
echo Creating project: "%DEST%"
echo.

robocopy "%SDK%\template" "%DEST%" /E /R:2 /W:1
if errorlevel 8 goto :template_copy_failed

REM Set the Godot project name to the destination folder name.
set "ODIN_GODOT_NEW_PROJECT=%DEST%"
pwsh.exe -NoLogo -NoProfile -Command "$projectPath = $env:ODIN_GODOT_NEW_PROJECT; $projectFile = Join-Path $projectPath 'project.godot'; $projectName = [IO.DirectoryInfo]::new($projectPath).Name; $text = [IO.File]::ReadAllText($projectFile); if (-not $text.Contains('__PROJECT_NAME__')) { throw 'The project name placeholder is missing.' }; $text = $text.Replace('__PROJECT_NAME__', $projectName); [IO.File]::WriteAllText($projectFile, $text, [Text.UTF8Encoding]::new($false))"
if errorlevel 1 goto :project_name_failed
set "ODIN_GODOT_NEW_PROJECT="

REM Build immediately so the generated project is ready to open in Godot.
call "%DEST%\build.bat"
if errorlevel 1 goto :initial_build_failed

if defined REVEAL start "" "%SystemRoot%\explorer.exe" "%DEST%"

echo.
echo Project created successfully: "%DEST%"
exit /b 0

:existing_project
if not exist "%DEST%\" goto :existing_project_missing
if not exist "%DEST%\project.godot" goto :not_godot_project
if not exist "%SDK%\tools\setup_existing_project.ps1" goto :missing_existing_setup

echo.
echo Integrating Odin-Godot into existing project: "%DEST%"
echo.

REM Pass paths through environment variables. This avoids Windows command-line
REM quote parsing problems when a path ends in a backslash or contains spaces.
set "ODIN_GODOT_EXISTING_PROJECT=%DEST%"
set "ODIN_GODOT_EXISTING_SDK=%SDK%"
pwsh.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "& { & (Join-Path $env:ODIN_GODOT_EXISTING_SDK 'tools\setup_existing_project.ps1') -ProjectPath $env:ODIN_GODOT_EXISTING_PROJECT -SdkRoot $env:ODIN_GODOT_EXISTING_SDK }"
set "EXISTING_SETUP_EXIT=%ERRORLEVEL%"
set "ODIN_GODOT_EXISTING_PROJECT="
set "ODIN_GODOT_EXISTING_SDK="
if not "%EXISTING_SETUP_EXIT%"=="0" goto :existing_setup_failed

if defined REVEAL start "" "%SystemRoot%\explorer.exe" "%DEST%"

echo.
echo Odin-Godot integration completed: "%DEST%"
exit /b 0

:usage
echo Usage:
echo   %~nx0 "D:\Path\To\NewGame" [--reveal]
echo   %~nx0 "D:\Path\To\ExistingGodotProject" --existing [--reveal]
echo.
echo Without --existing, the destination must not already exist.
echo With --existing, the destination must contain project.godot.
echo --reveal opens the project directory in Windows Explorer after success.
exit /b 2

:missing_sdk_root
echo ERROR: ODIN_GODOT_ROOT is not set.
goto :failed

:invalid_sdk
echo ERROR: Odin Godot SDK not found: "%SDK%"
goto :failed

:missing_template
echo ERROR: SDK project template is missing project.godot.
goto :failed

:missing_template_build
echo ERROR: Template build.bat is missing.
goto :failed

:missing_template_extension
echo ERROR: Template odin_godot.gdextension is missing.
goto :failed

:missing_template_script
echo ERROR: Template scripts\main.odin is missing.
goto :failed

:missing_odin
echo ERROR: Odin compiler was not found in PATH.
goto :failed

:missing_pwsh
echo ERROR: PowerShell 7 pwsh.exe was not found in PATH.
goto :failed

:destination_exists
echo ERROR: Destination already exists: "%DEST%"
echo Use --existing to integrate Odin into an existing Godot project.
goto :failed

:parent_creation_failed
echo ERROR: Could not create destination parent directory: "%DEST_PARENT%"
goto :failed

:template_copy_failed
echo ERROR: Could not copy the project template.
echo The destination may contain a partial copy: "%DEST%"
goto :failed

:project_name_failed
echo ERROR: Could not set the Godot project name.
goto :failed

:initial_build_failed
echo ERROR: Project was created, but its initial build failed.
echo The project was left in place so you can inspect and rebuild it.
goto :failed

:existing_project_missing
echo ERROR: Existing project directory does not exist: "%DEST%"
goto :failed

:not_godot_project
echo ERROR: No project.godot was found in: "%DEST%"
goto :failed

:missing_existing_setup
echo ERROR: tools\setup_existing_project.ps1 is missing from the SDK.
goto :failed

:existing_setup_failed
echo ERROR: Odin-Godot integration failed. See the PowerShell output above.
goto :failed

:failed
echo.
echo Operation failed.
exit /b 1

:parse_flag
if /I "%~1"=="--existing" (
    if defined EXISTING exit /b 1
    set "EXISTING=1"
    exit /b 0
)
if /I "%~1"=="--reveal" (
    if defined REVEAL exit /b 1
    set "REVEAL=1"
    exit /b 0
)
exit /b 1
