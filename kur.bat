@echo off
set PATH=%CD%\nodejs;%PATH%
echo Node Versiyonu: 
node -v
echo Eski moduller temizleniyor...
rd /s /q node_modules
echo Yeni kütüphaneler kuruluyor...
call .\nodejs\npm install
pause