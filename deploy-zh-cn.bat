@echo off
cd /d "%~dp0"

powershell -NoProfile -ExecutionPolicy Bypass -Command "$d='%~dp0'; $d=$d.TrimEnd('\'); Start-Process powershell -Verb RunAs -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File',(\"$d\deploy-zh-cn.ps1\") -WorkingDirectory \"$d\""

if %errorlevel% neq 0 (
    echo.
    echo [X] UAC failed or declined. Right-click this .bat and choose "Run as administrator".
    echo     Or run in an admin PowerShell:
    echo     powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0deploy-zh-cn.ps1"
    echo.
    pause
    exit /b 1
)

echo.
echo Started admin PowerShell window. Check the new window.
echo If no new window appeared, UAC was declined - right-click and Run as administrator.
echo.
timeout /t 3 >nul
