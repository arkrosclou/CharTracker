@echo off
rem Builds release\CharTracker-Setup-<version>.exe and the addon zip.
rem Needs: Inno Setup 6 or 7 and internet access (downloads Python from python.org).
setlocal
cd /d "%~dp0.."
if not defined APP_VERSION set APP_VERSION=1.0.0
set "PY_VERSION=3.14.11"
set "PY_URL=https://www.python.org/ftp/python/%PY_VERSION%/python-%PY_VERSION%-embed-amd64.zip"
set "APP=build\dist\CharTracker"

for %%F in (src\main.py src\server.py src\collector.py src\config.py dashboard\CharTracker_template.html addon\CharTracker\CharTracker.lua addon\CharTracker\CharTracker.toc) do (
  if not exist "%%F" (echo Missing file: %%F & goto :fail)
)

set "ISCC="
for %%V in (7 6) do for %%D in ("%ProgramFiles%" "%ProgramFiles(x86)%" "%LOCALAPPDATA%\Programs") do if not defined ISCC if exist "%%~D\Inno Setup %%V\ISCC.exe" set "ISCC=%%~D\Inno Setup %%V\ISCC.exe"
if not defined ISCC (echo Inno Setup 6 or 7 not found: https://jrsoftware.org/isdl.php & goto :fail)

if exist build rmdir /s /q build
mkdir "%APP%\python" "%APP%\src" "%APP%\dashboard" || goto :fail

powershell -NoProfile -Command "$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol='Tls12'; Invoke-WebRequest -UseBasicParsing '%PY_URL%' -OutFile build\python.zip; Expand-Archive build\python.zip '%APP%\python'" || goto :fail
rem stop if the interpreter is not the one signed by the Python Software Foundation
powershell -NoProfile -Command "foreach ($f in 'python.exe','pythonw.exe') { $s = Get-AuthenticodeSignature ('%APP%\python\' + $f); if ($s.Status -ne 'Valid' -or $s.SignerCertificate.Subject -notmatch 'Python Software Foundation') { Write-Host ('Bad signature: ' + $f); exit 1 } }" || goto :fail
rem the embeddable package takes sys.path only from this file
powershell -NoProfile -Command "$p = Get-Item '%APP%\python\python*._pth'; Set-Content $p.FullName -Encoding ASCII -Value ($p.BaseName + '.zip'), '.', '..\src'" || goto :fail

copy src\*.py "%APP%\src" >nul || goto :fail
copy dashboard\CharTracker_template.html "%APP%\dashboard" >nul || goto :fail
rem check the imports before packing
"%APP%\python\python.exe" -B -c "import main" || goto :fail

"%ISCC%" /DAppVersion=%APP_VERSION% installer\CharTracker.iss || goto :fail

if not exist release mkdir release
rem copy only the source files, never a local Data.lua with personal data
mkdir build\addon\CharTracker || goto :fail
copy addon\CharTracker\CharTracker.toc build\addon\CharTracker >nul || goto :fail
copy addon\CharTracker\CharTracker.lua build\addon\CharTracker >nul || goto :fail
powershell -NoProfile -Command "Compress-Archive -Force -Path build\addon\CharTracker -DestinationPath release\CharTracker-Addon.zip" || goto :fail
echo.
echo Done: release\CharTracker-Setup-%APP_VERSION%.exe
if not defined CI pause
exit /b 0

:fail
echo BUILD FAILED
if not defined CI pause
exit /b 1
