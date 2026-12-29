@echo off
REM build-flashers.bat - Build the HomeOS Flasher tool
REM Requires .NET Framework 4.8 SDK or Visual Studio

setlocal

echo ====================================
echo Building HomeOS Flasher Tool
echo ====================================
echo.

REM Check for MSBuild
where msbuild >nul 2>&1
if %errorlevel% equ 0 (
    echo Using MSBuild...
    msbuild HomeOSFlasher.csproj /p:Configuration=Release /v:minimal
    if %errorlevel% equ 0 (
        echo.
        echo Build successful!
        echo Output: bin\Release\HomeOSFlasher.exe
    ) else (
        echo.
        echo Build failed with MSBuild. Trying csc.exe...
        goto :use_csc
    )
) else (
    echo MSBuild not found. Trying csc.exe...
    :use_csc
    
    REM Try to find csc.exe
    set CSC_PATH=C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe
    if not exist "%CSC_PATH%" (
        set CSC_PATH=C:\Windows\Microsoft.NET\Framework\v4.0.30319\csc.exe
    )
    
    if not exist "%CSC_PATH%" (
        echo ERROR: C# compiler not found.
        echo Please install .NET Framework 4.8 SDK or Visual Studio.
        exit /b 1
    )
    
    echo Using: %CSC_PATH%
    echo.
    
    REM Create output directory
    if not exist bin\Release mkdir bin\Release
    
    REM Compile
    "%CSC_PATH%" ^
        /target:winexe ^
        /out:bin\Release\HomeOSFlasher.exe ^
        /reference:System.dll,System.Core.dll,System.Management.dll,System.Windows.Forms.dll,System.Drawing.dll ^
        /win32manifest:app.manifest ^
        Program.cs MainForm.cs MainForm.Designer.cs
    
    if %errorlevel% equ 0 (
        echo.
        echo Build successful!
        echo Output: bin\Release\HomeOSFlasher.exe
    ) else (
        echo.
        echo Build failed!
        exit /b 1
    )
)

echo.
echo ====================================
echo Build complete
echo ====================================
pause