@echo off
setlocal enabledelayedexpansion

:: Run everything relative to this script's folder (running as admin starts in System32)
pushd "%~dp0"

:: =====================================================================
::  Check arguments
:: =====================================================================
if "%~1"=="" (
    echo [ERROR] Missing parameter. Use: %~nx0 -l "C:\InstallRoot"
    goto :fail
)

if /i "%~1" neq "-l" (
    echo [ERROR] Unknown parameter "%~1". Use -l to specify installation root.
    goto :fail
)

if "%~2"=="" (
    echo [ERROR] No installation root folder provided.
    goto :fail
)

set "INSTALL_ROOT=%~2"

:: =====================================================================
::  Step 1: Install packages with winget
:: =====================================================================
echo.
echo ===== Step 1/3: Installing packages =====

if not exist "Windows\installedPackages.json" (
    echo [ERROR] Windows\installedPackages.json not found.
    goto :fail
)

:: Start a fresh error log for this run
set "ERROR_LOG=%CD%\Errors.txt"
> "%ERROR_LOG%" echo Setup run started %DATE% %TIME%
set "PKG_TOTAL=0"
set "PKG_FAILED=0"

where winget >nul 2>&1
if errorlevel 1 (
    echo [ERROR] winget was not found. Skipping package installs.
    >> "%ERROR_LOG%" echo [winget] winget.exe not found on PATH - no packages were installed.
    goto :afterInstall
)

for /f "usebackq tokens=* delims=" %%A in (`powershell -NoProfile -Command ^
    "Get-Content Windows\installedPackages.json | ConvertFrom-Json | ForEach-Object { Write-Output ($_.Name + '|' + $_.Id) }"`) do (
    for /f "tokens=1,2 delims=|" %%B in ("%%A") do (
        set /a PKG_TOTAL+=1
        call :installPackage "%%B" "%%C"
    )
)

if !PKG_TOTAL! equ 0 (
    echo [ERROR] No packages read from installedPackages.json.
    >> "%ERROR_LOG%" echo [winget] No packages could be read from installedPackages.json ^(empty or invalid JSON^).
)

:afterInstall
echo [DONE] All packages processed: !PKG_TOTAL! total, !PKG_FAILED! failed.
if !PKG_FAILED! gtr 0 echo        See "%ERROR_LOG%" for details.

:: =====================================================================
::  Step 2: Import scheduled tasks from the TaskScheduler folder
:: =====================================================================
echo.
echo ===== Step 2/3: Importing scheduled tasks =====

if not exist "Windows\TaskScheduler\" (
    echo [WARN] Windows\TaskScheduler folder not found. Skipping task import.
) else (
    set "TASK_COUNT=0"
    for %%F in ("Windows\TaskScheduler\*.xml") do (
        set /a TASK_COUNT+=1
        call :importTask "%%~fF"
    )
    if !TASK_COUNT! equ 0 echo [WARN] No .xml files found in TaskScheduler folder.
)

echo [DONE] Task import finished.

:: =====================================================================
::  Step 3: Copy config files
:: =====================================================================
echo.
echo ===== Step 3/3: Copying config files =====

copy "Windows\terminal-settings.json" "%LOCALAPPDATA%\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json"
echo [DONE] Copied Windows Terminal settings.
copy "Common\vscode-keybindings.json" "%APPDATA%\Code - Insiders\User\keybindings.json"
echo [DONE] Copied VSCode keybindings.
copy "Common\vscode-settings.json" "%APPDATA%\Code - Insiders\User\settings.json"
echo [DONE] Copied VSCode settings.
copy "Common\custom.css" "%APPDATA%\BeeperTexts\custom.css"
echo [DONE] Copied Beeper custom.css.

echo.
echo [DONE] Setup complete.
popd
endlocal
pause
exit /b 0

:fail
popd
endlocal
exit /b 1

:: =====================================================================
::  Subroutine: install one package. Never aborts the script; any
::  failure is logged to Errors.txt and the next package is tried.
::    %1 = package name, %2 = package id
:: =====================================================================
:installPackage
set "PKG_NAME=%~1"
set "PKG_ID=%~2"

if "%PKG_ID%"=="" (
    echo [ERROR] Package "%PKG_NAME%" has no Id. Skipping.
    >> "%ERROR_LOG%" echo [winget] "%PKG_NAME%": missing Id in installedPackages.json - skipped.
    set /a PKG_FAILED+=1
    exit /b 0
)

echo.
echo Installing %PKG_NAME% [%PKG_ID%] into "%INSTALL_ROOT%\%PKG_NAME%" ...

winget install --id "%PKG_ID%" --exact ^
    --location "%INSTALL_ROOT%\%PKG_NAME%" ^
    --include-dependencies ^
    --accept-package-agreements ^
    --accept-source-agreements ^
    -i
set "RC=%errorlevel%"

if "%RC%"=="0" exit /b 0

:: Convert the exit code to hex (winget error codes are documented in hex)
cmd /c exit /b %RC%
set "RC_HEX=0x%=ExitCode%"

:: 0x8A15002B = already installed / no applicable upgrade - not a real failure
if /i "%RC_HEX%"=="0x8A15002B" (
    echo %PKG_NAME% is already installed. Skipping.
    exit /b 0
)

echo [ERROR] Failed to install %PKG_NAME% [%PKG_ID%] - exit code %RC_HEX%. Continuing...
>> "%ERROR_LOG%" echo [winget] "%PKG_NAME%" [%PKG_ID%]: install failed with exit code %RC_HEX% ^(%RC%^).
set /a PKG_FAILED+=1
exit /b 0

:: =====================================================================
::  Subroutine: import one task XML. Task name/path comes from <URI>.
::  Uses PowerShell to read the XML since schtasks exports are UTF-16.
:: =====================================================================
:importTask
set "XML_FILE=%~1"
set "taskName="
for /f "usebackq delims=" %%U in (`powershell -NoProfile -Command ^
    "([xml](Get-Content -LiteralPath $env:XML_FILE)).Task.RegistrationInfo.URI"`) do (
    set "taskName=%%U"
)

if not defined taskName (
    echo [ERROR] Could not find ^<URI^> in "%~nx1". Skipping.
    exit /b 1
)

echo Importing task "!taskName!" from "%~nx1"...
schtasks /create /tn "!taskName!" /xml "%~1" /f

if !errorlevel! equ 0 (
    echo Task "!taskName!" imported successfully.
) else (
    echo [ERROR] Failed to import task "!taskName!".
)
exit /b 0
