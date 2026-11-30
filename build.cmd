@echo off
rem Builds RingLight.exe with the C# compiler that is part of Windows. Nothing needs installing.
rem Double-click this file, or run "build.cmd nopause" from a script.
setlocal
rem Every file is named by its full path, so the build also works from a network folder, which a
rem command prompt cannot make its current folder.
set "HERE=%~dp0"

if not exist "%HERE%RingLight.cs" (
  echo RingLight.cs is not next to this file. If this came in a ZIP, extract the whole ZIP first.
  goto :failed
)

set "CSC=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if not exist "%CSC%" set "CSC=%WINDIR%\Microsoft.NET\Framework\v4.0.30319\csc.exe"
if not exist "%CSC%" (
  echo The .NET Framework 4 compiler was not found on this PC.
  goto :failed
)

"%CSC%" /nologo /target:winexe /optimize+ /platform:anycpu /out:"%HERE%RingLight.exe" /win32manifest:"%HERE%app.manifest" /win32icon:"%HERE%RingLight.ico" /reference:System.Windows.Forms.dll /reference:System.Drawing.dll /reference:System.Management.dll "%HERE%RingLight.cs" "%HERE%Program.cs"
if errorlevel 1 goto :failed

echo.
echo Built "%HERE%RingLight.exe"
if /i not "%~1"=="nopause" pause
exit /b 0

:failed
echo.
echo The build did not succeed.
if exist "%HERE%RingLight.exe" echo If RingLight is running, quit it first: open its controls and choose Quit. Then run this again.
if /i not "%~1"=="nopause" pause
exit /b 1
