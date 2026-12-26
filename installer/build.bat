@echo off
rem Builds release\CharTracker-Setup-<version>.exe and the addon zip.
rem Needs: Python 3 (py launcher) and Inno Setup 6 or 7.
setlocal
cd /d "%~dp0.."
if not defined APP_VERSION set APP_VERSION=1.0.0

for %%F in (src\main.py src\server.py src\collector.py src\config.py dashboard\CharTracker_template.html addon\CharTracker\CharTracker.lua addon\CharTracker\CharTracker.toc) do (
  if not exist "%%F" (echo Missing file: %%F & goto :fail)
)

set "ISCC="
for %%V in (7 6) do for %%D in ("%ProgramFiles%" "%ProgramFiles(x86)%" "%LOCALAPPDATA%\Programs") do if not defined ISCC if exist "%%~D\Inno Setup %%V\ISCC.exe" set "ISCC=%%~D\Inno Setup %%V\ISCC.exe"
if not defined ISCC (echo Inno Setup 6 or 7 not found: https://jrsoftware.org/isdl.php & goto :fail)

py -m pip install --upgrade pyinstaller || goto :fail
if exist build rmdir /s /q build
rem a new library folder in every build: an update never has to overwrite a file that is still locked
py -m PyInstaller --noconfirm --onedir --noconsole --name CharTracker --contents-directory "_internal-%APP_VERSION%-%RANDOM%" ^
  --paths src --add-data "%CD%\dashboard\CharTracker_template.html;dashboard" ^
  --distpath build\dist --workpath build\work --specpath build src\main.py || goto :fail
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
