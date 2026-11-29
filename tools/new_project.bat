@echo off
setlocal EnableExtensions DisableDelayedExpansion

REM ==================================================
REM Create a new Godot + Odin project from the SDK template.
REM Usage: new_project.bat <destination> [--reveal]
REM ==================================================

if "%~1"=="" goto :usage
if not "%~3"=="" goto :usage

set "REVEAL="
if /I "%~2"=="--reveal" set "REVEAL=1"
if not "%~2"=="" if not defined REVEAL goto :usage

if not defined ODIN_GODOT_ROOT goto :missing_sdk_root
for %%I in ("%ODIN_GODOT_ROOT%") do set "SDK=%%~fI"

if not exist "%SDK%\build\build_scripts.ps1" goto :invalid_sdk
if not exist "%SDK%\template\project.godot" goto :missing_template
if not exist "%SDK%\template\build.bat" goto :missing_template_build

where.exe odin.exe >nul 2>&1
if errorlevel 1 goto :missing_odin

where.exe pwsh.exe >nul 2>&1
if errorlevel 1 goto :missing_pwsh

set "DEST=%~f1"
if "%DEST:~-1%"=="\" set "DEST=%DEST:~0,-1%"
for %%I in ("%DEST%") do set "DEST_PARENT=%%~dpI"

if exist "%DEST%" goto :destination_exists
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

:usage
echo Usage:
echo   %~nx0 "D:\Path\To\NewGame" [--reveal]
echo.
echo The destination must not already exist. --reveal opens the new project
echo in Windows Explorer after a successful initial build.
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

:missing_odin
echo ERROR: Odin compiler was not found in PATH.
goto :failed

:missing_pwsh
echo ERROR: PowerShell 7 pwsh.exe was not found in PATH.
goto :failed

:destination_exists
echo ERROR: Destination already exists: "%DEST%"
echo Choose a new destination. Existing folders are never overwritten.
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

:failed
echo.
echo Project creation failed.
exit /b 1
