@echo off
:: Sadece proje icindeki nodejs klasorunu kullan
set "PATH=%~dp0nodejs;%PATH%"

echo Node Versiyonu:
"%~dp0nodejs\node.exe" -v

echo.
if exist "%~dp0node_modules" (
    echo Eski moduller temizleniyor...
    rd /s /q "%~dp0node_modules"
)

echo Yeni kutuphaneler kuruluyor (PM2 Dahil)...
call "%~dp0nodejs\npm.cmd" install

echo.
echo Kurulum tamamlandi! Servis kurulum adimlarina gecebilirsiniz.
pause