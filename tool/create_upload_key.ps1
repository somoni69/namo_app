# Создаёт ключ загрузки для Google Play и android/key.properties.
# Запуск из папки namo_app:  powershell -ExecutionPolicy Bypass -File tool\create_upload_key.ps1
# Пароль вводите сами: он попадёт только в android/key.properties (файл в .gitignore).
# ОБЯЗАТЕЛЬНО сохраните android/namo-upload.jks и пароль в надёжном месте (менеджер паролей):
# без них нельзя выпускать обновления (восстановление — только через поддержку Google Play).

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$jks = Join-Path $root 'android\namo-upload.jks'
$props = Join-Path $root 'android\key.properties'
$alias = 'upload'

$keytool = @(
  "$env:JAVA_HOME\bin\keytool.exe",
  'C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe'
) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if (-not $keytool) { throw 'keytool не найден: установите Android Studio или задайте JAVA_HOME' }

if (Test-Path $jks) { throw "Ключ уже есть: $jks. Не перезаписываю: старый ключ нужен для обновлений." }

$secure = Read-Host 'Придумайте пароль ключа (не короче 8 символов)' -AsSecureString
$secure2 = Read-Host 'Повторите пароль' -AsSecureString
$p1 = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure))
$p2 = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure2))
if ($p1 -ne $p2) { throw 'Пароли не совпадают' }
if ($p1.Length -lt 8) { throw 'Пароль короче 8 символов' }

& $keytool -genkeypair -v -keystore $jks -storetype PKCS12 -alias $alias `
  -keyalg RSA -keysize 4096 -validity 10000 `
  -storepass $p1 -keypass $p1 `
  -dname 'CN=NAMO, OU=Mobile, O=Webrand, L=Dushanbe, C=TJ'
if ($LASTEXITCODE -ne 0) { throw 'keytool завершился с ошибкой' }

@"
storePassword=$p1
keyPassword=$p1
keyAlias=$alias
storeFile=namo-upload.jks
"@ | Set-Content -Path $props -Encoding ascii

Write-Host ''
Write-Host 'Готово. Отпечаток SHA-256 ключа загрузки (для ANDROID_SHA256 на сайте):' -ForegroundColor Green
& $keytool -list -v -keystore $jks -alias $alias -storepass $p1 | Select-String 'SHA256:'
Write-Host ''
Write-Host 'Не забудьте: после первой загрузки в Play Console добавьте в ANDROID_SHA256 и отпечаток'
Write-Host 'ключа подписи Google Play (Play Console -> Тестирование и выпуск -> Целостность приложения).'
