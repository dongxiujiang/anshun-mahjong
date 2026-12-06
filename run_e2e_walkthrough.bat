@echo off
chcp 65001 >nul
setlocal enabledelayedexpansion

cd /d "%~dp0"

echo ========================================================
echo   安顺捉鸡麻将 - Android 真机全流程真人模拟测试工具
echo ========================================================
echo.
echo   [1] 全新卸载重装 APK + 跑完全部 7 个阶段（模拟首次安装）
echo   [2] 不重装 APK，清空应用数据模拟首次启动 + 跑完全部 7 个阶段
echo   [3] 保留现有数据，只跑指定阶段（默认 settings,tutorial,solo）
echo   [0] 退出
echo.
set /p CHOICE=请输入选项 (1/2/3/0) 并回车: 

if "%CHOICE%"=="0" goto :eof
if not "%CHOICE%"=="1" if not "%CHOICE%"=="2" if not "%CHOICE%"=="3" (
    echo [错误] 无效选项：%CHOICE%
    pause
    exit /b 1
)

for /f %%i in ('python -c "import datetime; print(datetime.datetime.now().strftime('%%Y%%m%%d-%%H%%M%%S'))"') do set TS=%%i
if "%TS%"=="" set TS=run
set "OUT_DIR=%~dp0build\e2e-walkthrough-%TS%"

echo.
set /p CUSTOM_OUT=截图输出目录（直接回车使用默认 %OUT_DIR%）: 
if not "%CUSTOM_OUT%"=="" set "OUT_DIR=%CUSTOM_OUT%"

if "%CHOICE%"=="1" goto :MODE_1
if "%CHOICE%"=="2" goto :MODE_2
if "%CHOICE%"=="3" goto :MODE_3

:MODE_1
set "DEFAULT_APK="
for /f "delims=" %%f in ('dir /b /s /o-d "%~dp0build\*.apk" 2^>nul') do (
    if not defined DEFAULT_APK set "DEFAULT_APK=%%f"
)
echo.
if defined DEFAULT_APK (
    echo 已自动找到最新 APK：%DEFAULT_APK%
    set /p APK_PATH=直接回车使用该 APK，或拖入其他 APK 路径后回车: 
    if "!APK_PATH!"=="" set "APK_PATH=%DEFAULT_APK%"
) else (
    set /p APK_PATH=请拖入 APK 文件路径后回车: 
)
set "APK_PATH=%APK_PATH:"=%"
if not exist "%APK_PATH%" (
    echo [错误] 找不到 APK 文件：%APK_PATH%
    pause
    exit /b 1
)
echo.
echo [开始] 模式 1：全新安装并执行全流程...
python "%~dp0remake\tools\e2e_player_walkthrough.py" --apk "%APK_PATH%" --out "%OUT_DIR%"
goto :DONE

:MODE_2
echo.
echo [开始] 模式 2：清空数据模拟首次启动并执行全流程...
python "%~dp0remake\tools\e2e_player_walkthrough.py" --clean-data --out "%OUT_DIR%"
goto :DONE

:MODE_3
echo.
echo 可选阶段：install,profile,lobby,settings,tutorial,solo,online
set /p STAGES=输入要跑的阶段（逗号分隔，直接回车默认 settings,tutorial,solo）: 
if "%STAGES%"=="" set "STAGES=settings,tutorial,solo"
echo.
echo [开始] 模式 3：保留数据执行阶段 [%STAGES%]...
python "%~dp0remake\tools\e2e_player_walkthrough.py" --keep-data --stages "%STAGES%" --out "%OUT_DIR%"
goto :DONE

:DONE
set "EXIT_CODE=%ERRORLEVEL%"
echo.
if "%EXIT_CODE%"=="0" (
    echo [完成] 所有截图与报告已保存到：%OUT_DIR%
    if exist "%OUT_DIR%\index.html" (
        echo 正在自动打开截图总览网页...
        start "" "%OUT_DIR%\index.html"
    )
) else (
    echo [失败] 执行退出码：%EXIT_CODE%，请查看上方输出信息。
)
echo.
pause
exit /b %EXIT_CODE%
