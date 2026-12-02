@echo off
setlocal EnableExtensions DisableDelayedExpansion

REM ==================================================
REM Odin + Godot project build
REM ==================================================

set "PROJECT=%~dp0"
if "%PROJECT:~-1%"=="\" set "PROJECT=%PROJECT:~0,-1%"

if not defined ODIN_GODOT_ROOT goto :missing_sdk_root
for %%I in ("%ODIN_GODOT_ROOT%") do set "SDK=%%~fI"

if not exist "%SDK%\build\build_scripts.ps1" goto :invalid_sdk
if not exist "%PROJECT%\project.godot" goto :missing_project
if not exist "%PROJECT%\scripts\" goto :missing_scripts

dir /b "%PROJECT%\scripts\*.odin" >nul 2>&1
if errorlevel 1 goto :missing_scripts

where.exe odin.exe >nul 2>&1
if errorlevel 1 goto :missing_odin

where.exe pwsh.exe >nul 2>&1
if errorlevel 1 goto :missing_pwsh

echo.
echo ==========================================
echo         Building Odin Godot Project
echo ==========================================
echo.
echo SDK:     "%SDK%"
echo Project: "%PROJECT%"
echo.

REM Run the SDK builder from the project directory. Its Odin paths are project-relative,
REM which avoids Odin argument parsing problems when the project parent contains spaces.
pushd "%PROJECT%"
if errorlevel 1 goto :project_directory_failed
pwsh.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%SDK%\build\build_scripts.ps1" -Root "%SDK%" -Project "."
set "BUILD_EXIT=%ERRORLEVEL%"
popd
if not "%BUILD_EXIT%"=="0" goto :odin_build_failed

if not exist "%SDK%\bin\windows\libodin_godot.dll" goto :missing_core_dll
if not exist "%PROJECT%\bin\libodinscripts.dll" goto :missing_scripts_dll

if exist "%PROJECT%\bin\" goto :bin_ready
mkdir "%PROJECT%\bin"
if errorlevel 1 goto :bin_creation_failed

:bin_ready
copy /Y "%SDK%\bin\windows\libodin_godot.dll" "%PROJECT%\bin\libodin_godot.dll" >nul
if errorlevel 1 goto :core_copy_failed

REM Keep the matching core debug symbols beside the copied DLL when available.
if not exist "%SDK%\bin\windows\libodin_godot.pdb" goto :pdb_done
copy /Y "%SDK%\bin\windows\libodin_godot.pdb" "%PROJECT%\bin\libodin_godot.pdb" >nul
if errorlevel 1 goto :pdb_copy_failed

:pdb_done
echo.
echo ==========================================
echo             BUILD SUCCESSFUL
echo ==========================================
echo.
dir "%PROJECT%\bin\libodin_godot.dll"
dir "%PROJECT%\bin\libodinscripts.dll"
exit /b 0

:missing_sdk_root
echo ERROR: ODIN_GODOT_ROOT is not set.
goto :failed

:invalid_sdk
echo ERROR: Odin Godot SDK not found: "%SDK%"
goto :failed

:missing_project
echo ERROR: Godot project.godot not found: "%PROJECT%"
goto :failed

:missing_scripts
echo ERROR: No top-level Odin source files were found in "%PROJECT%\scripts".
goto :failed

:missing_odin
echo ERROR: Odin compiler was not found in PATH.
goto :failed

:missing_pwsh
echo ERROR: PowerShell 7 pwsh.exe was not found in PATH.
goto :failed

:project_directory_failed
echo ERROR: Could not enter the Godot project directory: "%PROJECT%"
goto :failed

:odin_build_failed
echo ERROR: The SDK PowerShell build failed. See the build output above.
goto :failed

:missing_core_dll
echo ERROR: The SDK core DLL was not produced: "%SDK%\bin\windows\libodin_godot.dll"
goto :failed

:missing_scripts_dll
echo ERROR: The project's scripts DLL was not produced: "%PROJECT%\bin\libodinscripts.dll"
goto :failed

:bin_creation_failed
echo ERROR: Could not create the project bin directory.
goto :failed

:core_copy_failed
echo ERROR: Could not copy the SDK core DLL into the project.
goto :failed

:pdb_copy_failed
echo ERROR: Could not copy the SDK core PDB into the project.
goto :failed

:failed
echo.
echo ==========================================
echo               BUILD FAILED
echo ==========================================
exit /b 1
