<# :
@echo off
setlocal
set "PC_SELF=%~f0"
net session >nul 2>&1
if errorlevel 1 (
  powershell -NoProfile -Command "try { Start-Process -FilePath $env:PC_SELF -Verb RunAs -ErrorAction Stop } catch { Add-Type -AssemblyName PresentationFramework; [Windows.MessageBox]::Show('PocketCleaner needs administrator rights. Run it again and click YES in the Windows prompt.' + [Environment]::NewLine + [Environment]::NewLine + $_.Exception.Message, 'PocketCleaner') }"
  exit /b
)
start "" powershell -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -Command "try { iex ([IO.File]::ReadAllText($env:PC_SELF,[Text.Encoding]::UTF8)) } catch { $m = $_.Exception.Message + [Environment]::NewLine + $_.InvocationInfo.PositionMessage + [Environment]::NewLine + 'PowerShell ' + $PSVersionTable.PSVersion + ' / ' + [Environment]::OSVersion.VersionString; Set-Content -Path ($env:TEMP + '\PocketCleaner_error.txt') -Value $m; Add-Type -AssemblyName PresentationFramework; [Windows.MessageBox]::Show($m, 'PocketCleaner - startup error') }"
exit /b
#>

# =====================================================================
#  PocketCleaner 2.0 — портативный набор для обслуживания Windows 10/11
#  Один файл, без установки. Запуск: двойной клик (попросит права админа).
# =====================================================================

# ===BACKEND-START===
$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'

$Self = $env:PC_SELF
$BaseDir = Split-Path -Parent $Self
$QRoot = Join-Path $BaseDir 'PocketCleaner_Data'
try {
    if (-not (Test-Path -LiteralPath $QRoot)) { New-Item -ItemType Directory -Path $QRoot -Force -ErrorAction Stop | Out-Null }
    $probe = Join-Path $QRoot '.w'; [IO.File]::WriteAllText($probe, '1'); Remove-Item -LiteralPath $probe -Force
} catch {
    $QRoot = Join-Path $env:ProgramData 'PocketCleaner_Data'
    New-Item -ItemType Directory -Path $QRoot -Force | Out-Null
}
$LogFile = Join-Path $QRoot ('log_' + (Get-Date -Format 'yyyy-MM-dd') + '.txt')

$script:QDir = $null
$script:Manifest = $null
$SigCache = @{}
$MasterCfg = @{ Token = ''; Chat = '' }  # PC-MASTER-CFG
$AppVersion = '2.9.0'
$UpdateBase = 'https://raw.githubusercontent.com/ibek1177/pocketcleaner/main'

# ---------------------------------------------------------------- утилиты
function Log([string]$m) { try { Add-Content -LiteralPath $LogFile -Value ('[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $m) -Encoding UTF8 } catch {} }
function Say([string]$m, [string]$c = 'Gray') {
    $m = T $m
    if ($Sync -and $Sync.Queue) { $Sync.Queue.Enqueue("$c|$m") } else { Write-Host $m -ForegroundColor $c }
    Log $m
}
function Head([string]$t) { Say '' ; Say ('━━━  ' + $t + '  ━━━') 'Cyan' }
function Fmt([double]$b) {
    if ($b -ge 1GB) { return ('{0:N2} ГБ' -f ($b / 1GB)) }
    if ($b -ge 1MB) { return ('{0:N1} МБ' -f ($b / 1MB)) }
    return ('{0:N0} КБ' -f ($b / 1KB))
}
function Short([string]$s, [int]$n = 150) { if (-not $s) { return '' }; if ($s.Length -le $n) { return $s }; return $s.Substring(0, $n) + '...' }
function RegShow([string]$p) { return ($p -replace '^Registry::', '' -replace '^HKEY_LOCAL_MACHINE', 'HKLM' -replace '^HKEY_USERS', 'HKU' -replace '^HKEY_CURRENT_USER', 'HKCU') }
function Test-Latin([string]$s) { return ($s -match '^[\x20-\x7E]*$') }
$I18nJson = @'
[["Драйвер обратился к запретной области памяти","Drayver taqiqlangan xotira sohasiga murojaat qildi","A driver accessed a forbidden memory area"],["Какой-то драйвер (реже — сама Windows) попытался прочитать память, к которой в этот момент обращаться нельзя. Windows остановилась, чтобы не испортить данные.","Qaysidir drayver (kamdan-kam hollarda Windowsning o‘zi) ayni paytda murojaat qilib bo‘lmaydigan xotirani o‘qishga urindi. Ma’lumotlar buzilmasligi uchun Windows to‘xtadi.","Some driver (rarely Windows itself) tried to read memory that must not be accessed at that moment. Windows stopped to avoid corrupting data."],["устаревший или кривой драйвер (сеть, Wi-Fi, видео, антивирус, VPN), недавно установленная программа, неисправная или разогнанная оперативная память.","eskirgan yoki nosoz drayver (tarmoq, Wi-Fi, video, antivirus, VPN), yaqinda o‘rnatilgan dastur, nosoz yoki tezlashtirilgan operativ xotira.","an outdated or buggy driver (network, Wi-Fi, video, antivirus, VPN), a recently installed program, faulty or overclocked RAM."],["Вспомните, что устанавливали перед появлением ошибки — удалите это или откатите систему на точку восстановления.","Xato paydo bo‘lishidan oldin nima o‘rnatganingizni eslang — uni o‘chiring yoki tizimni tiklash nuqtasiga qaytaring.","Remember what you installed before the error appeared — remove it or roll the system back to a restore point."],["Узнайте драйвер-виновник кнопкой «Найти драйвер-виновник» и обновите именно его с сайта производителя ноутбука или платы.","«Aybdor drayverni topish» tugmasi bilan aybdor drayverni aniqlang va aynan uni noutbuk yoki plata ishlab chiqaruvchisi saytidan yangilang.","Find the culprit driver with the «Find the culprit driver» button and update exactly that driver from the laptop or motherboard maker’s website."],["Если стоит сторонний антивирус или VPN — временно удалите и проверьте, повторяется ли ошибка.","Agar boshqa antivirus yoki VPN o‘rnatilgan bo‘lsa — vaqtincha o‘chirib, xato takrorlanishini tekshiring.","If a third-party antivirus or VPN is installed, remove it temporarily and check whether the error repeats."],["Проверьте оперативную память. Если найдены ошибки — меняйте планку.","Operativ xotirani tekshiring. Xatolar topilsa — planka (modul)ni almashtiring.","Test the RAM. If errors are found, replace the memory stick."],["Если в BIOS включён разгон или XMP — сбросьте настройки BIOS по умолчанию.","Agar BIOSda tezlashtirish yoki XMP yoqilgan bo‘lsa — BIOS sozlamalarini standart holatga qaytaring.","If overclocking or XMP is enabled in BIOS, reset BIOS settings to defaults."],["Сбой управления оперативной памятью","Operativ xotirani boshqarishda nosozlik","Memory management failure"],["Windows обнаружила, что данные в оперативной памяти повреждены.","Windows operativ xotiradagi ma’lumotlar buzilganini aniqladi.","Windows detected that data in RAM is corrupted."],["чаще всего — неисправная или несовместимая оперативная память, разгон памяти (XMP), реже — драйвер или повреждённые системные файлы.","ko‘pincha — nosoz yoki mos kelmaydigan operativ xotira, xotirani tezlashtirish (XMP), kamroq — drayver yoki shikastlangan tizim fayllari.","most often faulty or incompatible RAM, memory overclocking (XMP), less often a driver or damaged system files."],["Проверьте оперативную память кнопкой ниже (компьютер перезагрузится, проверка ~15 минут).","Quyidagi tugma bilan operativ xotirani tekshiring (kompyuter qayta yuklanadi, tekshiruv ~15 daqiqa).","Test the RAM with the button below (the computer will restart, the test takes ~15 minutes)."],["Если планок несколько — оставьте одну, поработайте, потом другую: так найдёте неисправную.","Agar modullar bir nechta bo‘lsa — bittasini qoldirib ishlating, keyin boshqasini: shunday qilib nosozini topasiz.","If you have several sticks, leave one, work for a while, then try the other: this way you will find the faulty one."],["Отключите XMP/разгон памяти в BIOS.","BIOSda XMP/xotira tezlashtirishni o‘chiring.","Disable XMP/memory overclocking in BIOS."],["Почините системные файлы (DISM + SFC).","Tizim fayllarini tuzating (DISM + SFC).","Repair system files (DISM + SFC)."],["Обновите BIOS с сайта производителя платы или ноутбука.","BIOSni plata yoki noutbuk ishlab chiqaruvchisi saytidan yangilang.","Update the BIOS from the motherboard or laptop maker’s website."],["Драйвер выполнил недопустимую операцию","Drayver ruxsat etilmagan amalni bajardi","A driver performed an invalid operation"],["Программа, работающая в ядре Windows (обычно драйвер), выполнила ошибочную операцию, и система не смогла её обработать.","Windows yadrosida ishlaydigan dastur (odatda drayver) xato amal bajardi va tizim uni qayta ishlay olmadi.","A program running in the Windows kernel (usually a driver) performed a faulty operation that the system could not handle."],["драйвер устройства, антивирус, повреждённые системные файлы, реже — оперативная память.","qurilma drayveri, antivirus, shikastlangan tizim fayllari, kamroq — operativ xotira.","a device driver, antivirus, damaged system files, less often RAM."],["Найдите драйвер-виновник и обновите или удалите его.","Aybdor drayverni toping va uni yangilang yoki o‘chiring.","Find the culprit driver and update or remove it."],["Удалите программы и драйверы, установленные незадолго до ошибки, или откатите систему.","Xatodan sal oldin o‘rnatilgan dastur va drayverlarni o‘chiring yoki tizimni orqaga qaytaring.","Remove programs and drivers installed shortly before the error, or roll the system back."],["Проверьте оперативную память.","Operativ xotirani tekshiring.","Test the RAM."],["Повреждена служебная память ядра","Yadroning xizmat xotirasi shikastlangan","Kernel pool memory is corrupted"],["Драйвер испортил служебную область памяти Windows.","Drayver Windowsning xizmat xotira sohasini buzdi.","A driver corrupted a Windows service memory area."],["драйвер (часто антивирус, VPN, сеть), неисправная оперативная память.","drayver (ko‘pincha antivirus, VPN, tarmoq), nosoz operativ xotira.","a driver (often antivirus, VPN, network), faulty RAM."],["Найдите драйвер-виновник и обновите его.","Aybdor drayverni toping va uni yangilang.","Find the culprit driver and update it."],["Временно удалите сторонний антивирус/VPN.","Boshqa antivirus/VPNni vaqtincha o‘chiring.","Temporarily remove the third-party antivirus/VPN."],["Почините системные файлы.","Tizim fayllarini tuzating.","Repair system files."],["Ошибка файловой системы диска","Disk fayl tizimi xatosi","Disk file system error"],["Windows не смогла корректно прочитать или записать данные на диск (файловая система NTFS).","Windows diskka ma’lumotlarni to‘g‘ri o‘qiy yoki yoza olmadi (NTFS fayl tizimi).","Windows could not correctly read or write data on the disk (NTFS file system)."],["ошибки файловой системы, умирающий диск или SSD, плохой кабель SATA, антивирус.","fayl tizimi xatolari, ishdan chiqayotgan disk yoki SSD, yomon SATA kabeli, antivirus.","file system errors, a dying disk or SSD, a bad SATA cable, antivirus."],["Проверьте здоровье диска в «Отчёте о компьютере». Если диск в статусе «предупреждение» — СРОЧНО сохраните данные.","«Kompyuter hisoboti»da disk holatini tekshiring. Agar disk «ogohlantirish» holatida bo‘lsa — ma’lumotlarni SHOSHILINCH saqlang.","Check disk health in the «Computer report». If the disk shows «warning», back up your data URGENTLY."],["Проверьте диск на ошибки.","Diskni xatolarga tekshiring.","Check the disk for errors."],["Для ПК — переподключите или замените кабель SATA.","Kompyuter uchun — SATA kabelini qayta ulang yoki almashtiring.","For a desktop PC, reconnect or replace the SATA cable."],["Сбой при обращении программы к системе","Dastur tizimga murojaat qilganda nosozlik","Failure while a program called the system"],["При переходе из обычной программы в системный режим произошла ошибка внутри драйвера или системного компонента.","Oddiy dasturdan tizim rejimiga o‘tishda drayver yoki tizim komponenti ichida xato yuz berdi.","An error occurred inside a driver or system component while switching from a regular program to system mode."],["видеодрайвер, антивирус, драйверы виртуальных устройств (VPN, эмуляторы Android, виртуальные диски), повреждённые системные файлы.","videodrayver, antivirus, virtual qurilmalar drayverlari (VPN, Android emulyatorlari, virtual disklar), shikastlangan tizim fayllari.","the video driver, antivirus, virtual device drivers (VPNs, Android emulators, virtual drives), damaged system files."],["Переустановите драйвер видеокарты (с сайта NVIDIA/AMD/Intel).","Videokarta drayverini qayta o‘rnating (NVIDIA/AMD/Intel saytidan).","Reinstall the graphics driver (from the NVIDIA/AMD/Intel website)."],["Удалите недавно установленные VPN, эмуляторы, программы виртуальных дисков.","Yaqinda o‘rnatilgan VPN, emulyatorlar, virtual disk dasturlarini o‘chiring.","Remove recently installed VPNs, emulators and virtual drive programs."],["Найдите драйвер-виновник.","Aybdor drayverni toping.","Find the culprit driver."],["Почините системные файлы и установите обновления Windows.","Tizim fayllarini tuzating va Windows yangilanishlarini o‘rnating.","Repair system files and install Windows updates."],["Повреждён список страниц памяти","Xotira sahifalari ro‘yxati shikastlangan","The memory page list is corrupted"],["Испорчена таблица, через которую Windows учитывает оперативную память.","Windows operativ xotirani hisobga oladigan jadval buzilgan.","The table Windows uses to track RAM is corrupted."],["неисправная оперативная память, реже — драйвер.","nosoz operativ xotira, kamroq — drayver.","faulty RAM, less often a driver."],["Отключите разгон/XMP.","Tezlashtirish/XMPni o‘chiring.","Disable overclocking/XMP."],["Обращение к несуществующей памяти","Mavjud bo‘lmagan xotiraga murojaat","Access to non-existent memory"],["Система или драйвер обратились к адресу памяти, которого нет.","Tizim yoki drayver mavjud bo‘lmagan xotira manziliga murojaat qildi.","The system or a driver accessed a memory address that does not exist."],["неисправная ОЗУ, драйвер, антивирус, повреждённый файл подкачки или диск.","nosoz operativ xotira, drayver, antivirus, shikastlangan sahifalash fayli yoki disk.","faulty RAM, a driver, antivirus, a damaged page file or disk."],["Верните автоматический файл подкачки.","Sahifalash faylini avtomatik rejimga qaytaring.","Restore the automatic page file."],["Проверьте диск на ошибки и почините системные файлы.","Diskni xatolarga tekshiring va tizim fayllarini tuzating.","Check the disk for errors and repair system files."],["Не удалось прочитать системные данные с диска","Tizim ma’lumotlarini diskdan o‘qib bo‘lmadi","System data could not be read from the disk"],["Windows не смогла загрузить с диска нужную ей часть данных (из файла подкачки).","Windows diskdan o‘ziga kerakli ma’lumot qismini (sahifalash faylidan) yuklay olmadi.","Windows could not load a part of the data it needed from the disk (from the page file)."],["повреждённые сектора на диске, плохой кабель SATA, проблемы питания диска, файл подкачки.","diskdagi shikastlangan sektorlar, yomon SATA kabeli, disk ta’minotidagi muammolar, sahifalash fayli.","bad sectors on the disk, a bad SATA cable, disk power problems, the page file."],["Проверьте здоровье диска в отчёте. При предупреждениях — сделайте копию данных.","Hisobotda disk holatini tekshiring. Ogohlantirishlar bo‘lsa — ma’lumotlardan nusxa oling.","Check disk health in the report. If there are warnings, back up your data."],["Для ПК — замените кабель SATA и попробуйте другой разъём.","Kompyuter uchun — SATA kabelini almashtiring va boshqa ulagichni sinab ko‘ring.","For a desktop PC, replace the SATA cable and try another port."],["Не удалось прочитать данные с диска в память","Ma’lumotlarni diskdan xotiraga o‘qib bo‘lmadi","Data could not be read from disk into memory"],["Нужные системе данные не смогли подгрузиться с диска в оперативную память.","Tizimga kerakli ma’lumotlar diskdan operativ xotiraga yuklanmadi.","Data the system needed could not be loaded from disk into RAM."],["умирающий диск или SSD, плохой кабель, ошибки файловой системы, файл подкачки, реже — ОЗУ.","ishdan chiqayotgan disk yoki SSD, yomon kabel, fayl tizimi xatolari, sahifalash fayli, kamroq — operativ xotira.","a dying disk or SSD, a bad cable, file system errors, the page file, less often RAM."],["Проверьте здоровье диска в отчёте. При предупреждениях — СРОЧНО сохраните данные.","Hisobotda disk holatini tekshiring. Ogohlantirishlar bo‘lsa — ma’lumotlarni SHOSHILINCH saqlang.","Check disk health in the report. If there are warnings, back up your data URGENTLY."],["Системный процесс вызвал ошибку","Tizim jarayoni xatoga sabab bo‘ldi","A system thread caused an error"],["Системный поток (обычно внутри драйвера) вызвал ошибку, которую никто не обработал.","Tizim oqimi (odatda drayver ichida) hech kim qayta ishlamagan xatoga sabab bo‘ldi.","A system thread (usually inside a driver) caused an error that nobody handled."],["драйвер — особенно видео и сети — после обновления Windows или драйвера","drayver — ayniqsa video va tarmoq — Windows yoki drayver yangilangandan keyin","a driver — especially video and network — after a Windows or driver update"],["несовместимый старый драйвер.","mos kelmaydigan eski drayver.","an incompatible old driver."],["Найдите драйвер-виновник и переустановите его с сайта производителя.","Aybdor drayverni toping va uni ishlab chiqaruvchi saytidan qayta o‘rnating.","Find the culprit driver and reinstall it from the manufacturer’s website."],["Переустановите драйвер видеокарты.","Videokarta drayverini qayta o‘rnating.","Reinstall the graphics driver."],["Если ошибка появилась после обновления — откатите систему.","Agar xato yangilanishdan keyin paydo bo‘lgan bo‘lsa — tizimni orqaga qaytaring.","If the error appeared after an update, roll the system back."],["Установите все обновления Windows.","Barcha Windows yangilanishlarini o‘rnating.","Install all Windows updates."],["Аппаратная ловушка процессора","Protsessorning apparat tuzog‘i","Processor hardware trap"],["Процессор столкнулся с ситуацией, которую ядро Windows не смогло обработать.","Protsessor Windows yadrosi qayta ishlay olmagan holatga duch keldi.","The processor ran into a situation the Windows kernel could not handle."],["разгон, перегрев, неисправная оперативная память, проблемы с железом.","tezlashtirish, qizib ketish, nosoz operativ xotira, apparat muammolari.","overclocking, overheating, faulty RAM, hardware problems."],["Сбросьте разгон и настройки BIOS по умолчанию.","Tezlashtirishni va BIOS sozlamalarini standart holatga qaytaring.","Reset overclocking and BIOS settings to defaults."],["Проверьте температуру процессора (HWMonitor, AIDA64)","Protsessor haroratini tekshiring (HWMonitor, AIDA64)","Check the CPU temperature (HWMonitor, AIDA64)"],["почистите кулер, замените термопасту.","kulerni tozalang, termopastani almashtiring.","clean the cooler, replace the thermal paste."],["Обновите BIOS.","BIOSni yangilang.","Update the BIOS."],["Процессор сообщил об аппаратной ошибке","Protsessor apparat xatosi haqida xabar berdi","The processor reported a hardware error"],["Сам процессор обнаружил неисправимую аппаратную ошибку.","Protsessorning o‘zi tuzatib bo‘lmaydigan apparat xatosini aniqladi.","The processor itself detected an uncorrectable hardware error."],["перегрев, разгон, нестабильное питание, неисправный процессор или плата.","qizib ketish, tezlashtirish, beqaror quvvat, nosoz protsessor yoki plata.","overheating, overclocking, unstable power, a faulty processor or motherboard."],["Сбросьте разгон в BIOS.","BIOSda tezlashtirishni bekor qiling.","Reset overclocking in BIOS."],["Проверьте температуры и охлаждение.","Harorat va sovutishni tekshiring.","Check temperatures and cooling."],["Проверьте блок питания (особенно если он дешёвый или старый).","Quvvat blokini tekshiring (ayniqsa arzon yoki eski bo‘lsa).","Check the power supply (especially if it is cheap or old)."],["Драйвер не справился со сном или выходом из сна","Drayver uyqu rejimiga o‘tish yoki undan chiqishni uddalay olmadi","A driver failed to handle sleep or wake-up"],["При переходе в сон, гибернацию или выходе из них какой-то драйвер не ответил вовремя.","Uyqu, gibernatsiyaga o‘tishda yoki ulardan chiqishda qaysidir drayver o‘z vaqtida javob bermadi.","While entering or leaving sleep or hibernation, some driver did not respond in time."],["драйвер видео, сети, Wi-Fi или USB","video, tarmoq, Wi-Fi yoki USB drayveri","a video, network, Wi-Fi or USB driver"],["функция «Быстрый запуск»","«Tez ishga tushirish» funksiyasi","the «Fast startup» feature"],["энергосбережение PCI Express и USB.","PCI Express va USB energiya tejash rejimi.","PCI Express and USB power saving."],["Отключите «Быстрый запуск» (кнопка ниже).","«Tez ishga tushirish»ni o‘chiring (quyidagi tugma).","Turn off «Fast startup» (button below)."],["Отключите энергосбережение PCIe и USB (кнопка ниже).","PCIe va USB energiya tejashni o‘chiring (quyidagi tugma).","Turn off PCIe and USB power saving (button below)."],["Обновите драйверы видео, Wi-Fi, сети и чипсета с сайта производителя ноутбука.","Video, Wi-Fi, tarmoq va chipset drayverlarini noutbuk ishlab chiqaruvchisi saytidan yangilang.","Update video, Wi-Fi, network and chipset drivers from the laptop maker’s website."],["Драйвер неправильно работает с памятью","Drayver xotira bilan noto‘g‘ri ishlayapti","A driver handles memory incorrectly"],["Драйвер выполнил неверную операцию с памятью ядра.","Drayver yadro xotirasi bilan noto‘g‘ri amal bajardi.","A driver performed an invalid operation on kernel memory."],["драйвер (антивирус, VPN, сеть), недавно установленная программа.","drayver (antivirus, VPN, tarmoq), yaqinda o‘rnatilgan dastur.","a driver (antivirus, VPN, network), a recently installed program."],["Удалите недавно установленные программы или откатите систему.","Yaqinda o‘rnatilgan dasturlarni o‘chiring yoki tizimni orqaga qaytaring.","Remove recently installed programs or roll the system back."],["Сработала проверка драйверов (Driver Verifier)","Drayverlarni tekshirish (Driver Verifier) ishga tushdi","Driver Verifier was triggered"],["Включён режим проверки драйверов, и он поймал драйвер на ошибке. Обычно этот режим включают специально для диагностики.","Drayverlarni tekshirish rejimi yoqilgan va u drayverni xatoda ushladi. Odatda bu rejim maxsus diagnostika uchun yoqiladi.","Driver verification mode is enabled and it caught a driver misbehaving. This mode is usually turned on on purpose for diagnostics."],["кто-то включил Driver Verifier","kimdir Driver Verifierni yoqqan","someone enabled Driver Verifier"],["проверяемый драйвер действительно с ошибкой.","tekshirilayotgan drayverda haqiqatan xato bor.","the driver being checked really has a bug."],["Если вы не занимаетесь диагностикой — отключите проверку драйверов (кнопка ниже) и перезагрузите компьютер.","Agar diagnostika bilan shug‘ullanmayotgan bo‘lsangiz — drayverlarni tekshirishni o‘chiring (quyidagi tugma) va kompyuterni qayta yuklang.","If you are not doing diagnostics, turn off driver verification (button below) and restart the computer."],["Найдите драйвер, на котором сработала проверка, и обновите его.","Tekshiruv ishga tushgan drayverni toping va uni yangilang.","Find the driver that triggered the check and update it."],["Драйвер испортил системную память","Drayver tizim xotirasini buzdi","A driver corrupted system memory"],["Драйвер повредил область памяти ядра.","Drayver yadro xotirasi sohasini shikastladi.","A driver damaged a kernel memory area."],["драйвер устройства, часто сетевой или старый.","qurilma drayveri, ko‘pincha tarmoq yoki eski drayver.","a device driver, often a network or old one."],["Откатите систему, если ошибка появилась недавно.","Agar xato yaqinda paydo bo‘lgan bo‘lsa, tizimni orqaga qaytaring.","Roll the system back if the error appeared recently."],["Драйвер обратился к памяти в неподходящий момент","Drayver xotiraga noqulay paytda murojaat qildi","A driver accessed memory at the wrong moment"],["Драйвер попытался прочитать память в момент, когда это запрещено.","Drayver taqiqlangan paytda xotirani o‘qishga urindi.","A driver tried to read memory at a moment when it is not allowed."],["чаще всего драйвер сетевой карты или Wi-Fi, также USB, видео, антивирус и VPN.","ko‘pincha tarmoq kartasi yoki Wi-Fi drayveri, shuningdek USB, video, antivirus va VPN.","most often the network card or Wi-Fi driver, also USB, video, antivirus and VPN."],["Обновите драйвер сетевой карты и Wi-Fi с сайта производителя ноутбука или платы.","Tarmoq kartasi va Wi-Fi drayverini noutbuk yoki plata ishlab chiqaruvchisi saytidan yangilang.","Update the network card and Wi-Fi driver from the laptop or motherboard maker’s website."],["Найдите драйвер-виновник (часто это файл вида rt640x64.sys, Netwtw*.sys, tcpip.sys).","Aybdor drayverni toping (ko‘pincha bu rt640x64.sys, Netwtw*.sys, tcpip.sys kabi fayl).","Find the culprit driver (often a file like rt640x64.sys, Netwtw*.sys, tcpip.sys)."],["Удалите сторонний антивирус/VPN для проверки.","Tekshirish uchun boshqa antivirus/VPNni o‘chiring.","Remove the third-party antivirus/VPN to test."],["Установите обновления Windows.","Windows yangilanishlarini o‘rnating.","Install Windows updates."],["Видеодрайвер завис","Videodrayver qotib qoldi","The video driver hung"],["Драйвер видеокарты завис в бесконечном ожидании.","Videokarta drayveri cheksiz kutishda qotib qoldi.","The graphics driver got stuck in an endless wait."],["видеодрайвер, перегрев или неисправность видеокарты, нехватка питания.","videodrayver, videokartaning qizib ketishi yoki nosozligi, quvvat yetishmasligi.","the video driver, an overheating or faulty graphics card, insufficient power."],["Переустановите драйвер видеокарты с официального сайта.","Videokarta drayverini rasmiy saytdan qayta o‘rnating.","Reinstall the graphics driver from the official website."],["Проверьте температуру видеокарты под нагрузкой.","Yuklama ostida videokarta haroratini tekshiring.","Check the graphics card temperature under load."],["Увеличьте таймаут видеодрайвера (кнопка ниже).","Videodrayver kutish vaqtini oshiring (quyidagi tugma).","Increase the video driver timeout (button below)."],["Аварийно завершился важный процесс Windows","Windowsning muhim jarayoni favqulodda yakunlandi","A critical Windows process terminated"],["Процесс, без которого Windows работать не может, неожиданно завершился.","Windows usiz ishlay olmaydigan jarayon kutilmaganda yakunlandi.","A process Windows cannot work without terminated unexpectedly."],["повреждённые системные файлы, ошибки диска, вирус, неудачное обновление.","shikastlangan tizim fayllari, disk xatolari, virus, muvaffaqiyatsiz yangilanish.","damaged system files, disk errors, a virus, a failed update."],["Проверьте диск на ошибки и его здоровье.","Diskni xatolarga va uning holatini tekshiring.","Check the disk for errors and check its health."],["Проверьте компьютер на вирусы.","Kompyuterni viruslarga tekshiring.","Scan the computer for viruses."],["Если не помогло — откатите систему на точку восстановления.","Yordam bermasa — tizimni tiklash nuqtasiga qaytaring.","If that doesn’t help, roll the system back to a restore point."],["Аварийно завершился критичный компонент","Muhim komponent favqulodda yakunlandi","A critical component terminated"],["Важный системный процесс завершился — чаще всего потому, что не смог прочитать данные с диска.","Muhim tizim jarayoni yakunlandi — ko‘pincha diskdan ma’lumot o‘qiy olmagani sababli.","An important system process terminated — most often because it could not read data from the disk."],["неисправный диск или кабель, ошибки файловой системы, повреждённые системные файлы.","nosoz disk yoki kabel, fayl tizimi xatolari, shikastlangan tizim fayllari.","a faulty disk or cable, file system errors, damaged system files."],["Проверьте здоровье диска в отчёте и сделайте копию данных.","Hisobotda disk holatini tekshiring va ma’lumotlardan nusxa oling.","Check disk health in the report and back up your data."],["Попытка выполнить код из запрещённой памяти","Taqiqlangan xotiradan kodni bajarishga urinish","Attempt to execute code from forbidden memory"],["Драйвер попытался выполнить код из области, предназначенной только для данных.","Drayver faqat ma’lumotlar uchun mo‘ljallangan sohadan kodni bajarishga urindi.","A driver tried to execute code from an area meant only for data."],["драйвер, неисправная оперативная память.","drayver, nosoz operativ xotira.","a driver, faulty RAM."],["Одно из ядер процессора перестало отвечать","Protsessor yadrolaridan biri javob bermay qoldi","One of the CPU cores stopped responding"],["Ядро процессора не ответило системе в течение отведённого времени.","Protsessor yadrosi belgilangan vaqt ichida tizimga javob bermadi.","A CPU core did not respond to the system within the allotted time."],["разгон процессора, перегрев, устаревший BIOS, неисправный процессор.","protsessorni tezlashtirish, qizib ketish, eskirgan BIOS, nosoz protsessor.","CPU overclocking, overheating, an outdated BIOS, a faulty processor."],["Обновите BIOS и драйвер чипсета.","BIOS va chipset drayverini yangilang.","Update the BIOS and chipset driver."],["Изменены защищённые структуры ядра","Yadroning himoyalangan tuzilmalari o‘zgartirilgan","Protected kernel structures were modified"],["Windows обнаружила, что кто-то изменил защищённые данные ядра.","Windows kimdir yadroning himoyalangan ma’lumotlarini o‘zgartirganini aniqladi.","Windows detected that someone modified protected kernel data."],["старый драйвер или программа (античиты, защиты, «оптимизаторы»), руткит, неисправная ОЗУ.","eski drayver yoki dastur (antichitlar, himoyalar, «optimizatorlar»), rutkit, nosoz operativ xotira.","an old driver or program (anti-cheats, protectors, «optimizers»), a rootkit, faulty RAM."],["Проверьте компьютер на вирусы (лучше автономной проверкой Защитника).","Kompyuterni viruslarga tekshiring (yaxshisi Himoyachining avtonom tekshiruvi bilan).","Scan the computer for viruses (preferably with Defender’s offline scan)."],["Удалите программы-«оптимизаторы», старые античиты и эмуляторы.","«Optimizator» dasturlarni, eski antichit va emulyatorlarni o‘chiring.","Remove «optimizer» programs, old anti-cheats and emulators."],["Видеокарта перестала отвечать","Videokarta javob bermay qoldi","The graphics card stopped responding"],["Видеокарта зависла, Windows попыталась перезапустить её драйвер, но не смогла.","Videokarta qotib qoldi, Windows uning drayverini qayta ishga tushirishga urindi, lekin uddalay olmadi.","The graphics card hung; Windows tried to restart its driver but failed."],["видеодрайвер, перегрев или разгон видеокарты, нехватка питания, неисправная видеокарта.","videodrayver, videokartaning qizib ketishi yoki tezlashtirilishi, quvvat yetishmasligi, nosoz videokarta.","the video driver, an overheating or overclocked graphics card, insufficient power, a faulty graphics card."],["Чисто переустановите драйвер видеокарты: удалите старый (лучше утилитой DDU) и поставьте свежий с сайта NVIDIA/AMD/Intel.","Videokarta drayverini toza qayta o‘rnating: eskisini o‘chiring (yaxshisi DDU yordamida) va yangisini NVIDIA/AMD/Intel saytidan o‘rnating.","Do a clean reinstall of the graphics driver: remove the old one (preferably with DDU) and install a fresh one from the NVIDIA/AMD/Intel website."],["Сбросьте разгон видеокарты (MSI Afterburner и т.п.).","Videokarta tezlashtirishini bekor qiling (MSI Afterburner va h.k.).","Reset graphics card overclocking (MSI Afterburner etc.)."],["Проверьте температуру видеокарты и почистите её от пыли.","Videokarta haroratini tekshiring va uni changdan tozalang.","Check the graphics card temperature and clean it from dust."],["Для ПК — проверьте кабели питания видеокарты и мощность блока питания.","Kompyuter uchun — videokarta quvvat kabellarini va quvvat bloki quvvatini tekshiring.","For a desktop PC, check the graphics card power cables and the power supply wattage."],["Видеодрайвер не ответил вовремя","Videodrayver o‘z vaqtida javob bermadi","The video driver did not respond in time"],["Видеокарта не ответила в течение отведённого времени.","Videokarta belgilangan vaqt ichida javob bermadi.","The graphics card did not respond within the allotted time."],["видеодрайвер, перегрев, разгон видеокарты.","videodrayver, qizib ketish, videokartani tezlashtirish.","the video driver, overheating, graphics card overclocking."],["Сбросьте разгон и проверьте температуру.","Tezlashtirishni bekor qiling va haroratni tekshiring.","Reset overclocking and check the temperature."],["Неисправимая аппаратная ошибка","Tuzatib bo‘lmaydigan apparat xatosi","Uncorrectable hardware error"],["Железо (процессор, память, шина) сообщило о сбое, который нельзя исправить программно.","Apparat (protsessor, xotira, shina) dasturiy tuzatib bo‘lmaydigan nosozlik haqida xabar berdi.","The hardware (processor, memory, bus) reported a failure that cannot be fixed by software."],["перегрев, разгон процессора или памяти (XMP), слабый или неисправный блок питания, устаревший BIOS, неисправный процессор.","qizib ketish, protsessor yoki xotirani tezlashtirish (XMP), kuchsiz yoki nosoz quvvat bloki, eskirgan BIOS, nosoz protsessor.","overheating, CPU or memory overclocking (XMP), a weak or faulty power supply, an outdated BIOS, a faulty processor."],["Сбросьте все настройки BIOS по умолчанию (отключите разгон и XMP).","Barcha BIOS sozlamalarini standart holatga qaytaring (tezlashtirish va XMPni o‘chiring).","Reset all BIOS settings to defaults (disable overclocking and XMP)."],["Проверьте температуры процессора и видеокарты под нагрузкой.","Yuklama ostida protsessor va videokarta haroratini tekshiring.","Check CPU and GPU temperatures under load."],["Если не помогло — проверьте или замените блок питания.","Yordam bermasa — quvvat blokini tekshiring yoki almashtiring.","If that doesn’t help, check or replace the power supply."],["Неисправная оперативная память","Nosoz operativ xotira","Faulty RAM"],["Windows обнаружила повреждение данных, вызванное неисправным железом.","Windows nosoz apparat sababli ma’lumotlar shikastlanganini aniqladi.","Windows detected data corruption caused by faulty hardware."],["неисправная оперативная память.","nosoz operativ xotira.","faulty RAM."],["Отключите XMP/разгон.","XMP/tezlashtirishni o‘chiring.","Disable XMP/overclocking."],["Найдите и замените неисправную планку.","Nosoz modulni toping va almashtiring.","Find and replace the faulty memory stick."],["Драйвер слишком долго занимал процессор","Drayver protsessorni juda uzoq band qildi","A driver held the CPU for too long"],["Драйвер выполнялся дольше допустимого и «подвесил» систему.","Drayver ruxsat etilganidan uzoqroq ishladi va tizimni «qotirib» qo‘ydi.","A driver ran longer than allowed and «froze» the system."],["драйвер контроллера дисков (SATA/AHCI, NVMe), старая прошивка SSD, драйвер чипсета, внешние USB-устройства.","disk kontrolleri drayveri (SATA/AHCI, NVMe), eski SSD proshivkasi, chipset drayveri, tashqi USB qurilmalar.","the disk controller driver (SATA/AHCI, NVMe), old SSD firmware, the chipset driver, external USB devices."],["Обновите прошивку SSD утилитой производителя (Samsung Magician, Crucial Storage Executive и т.п.).","SSD proshivkasini ishlab chiqaruvchi utilitasi bilan yangilang (Samsung Magician, Crucial Storage Executive va h.k.).","Update the SSD firmware with the maker’s utility (Samsung Magician, Crucial Storage Executive etc.)."],["Обновите драйверы чипсета и контроллера дисков с сайта производителя.","Chipset va disk kontrolleri drayverlarini ishlab chiqaruvchi saytidan yangilang.","Update chipset and disk controller drivers from the manufacturer’s website."],["Отключите внешние USB-устройства и проверьте, повторяется ли ошибка.","Tashqi USB qurilmalarni uzib, xato takrorlanishini tekshiring.","Disconnect external USB devices and check whether the error repeats."],["Нарушена целостность данных ядра","Yadro ma’lumotlarining yaxlitligi buzilgan","Kernel data integrity is broken"],["Windows обнаружила повреждение важной структуры данных.","Windows muhim ma’lumotlar tuzilmasi shikastlanganini aniqladi.","Windows detected that an important data structure is corrupted."],["несовместимый драйвер, неисправная оперативная память, повреждённые системные файлы.","mos kelmaydigan drayver, nosoz operativ xotira, shikastlangan tizim fayllari.","an incompatible driver, faulty RAM, damaged system files."],["Повреждена память драйверов","Drayverlar xotirasi shikastlangan","Driver memory is corrupted"],["Драйвер повредил общую память ядра.","Drayver yadroning umumiy xotirasini shikastladi.","A driver damaged shared kernel memory."],["видеодрайвер, другой драйвер, системные файлы.","videodrayver, boshqa drayver, tizim fayllari.","the video driver, another driver, system files."],["Ошибка хранилища памяти","Xotira omborida xato","Memory store error"],["Сбой в механизме сжатия и хранения памяти Windows — обычно из-за проблем с диском.","Windows xotirasini siqish va saqlash mexanizmida nosozlik — odatda disk muammolari tufayli.","A failure in the Windows memory compression and store mechanism — usually due to disk problems."],["диск или SSD, антивирус, функция «Быстрый запуск».","disk yoki SSD, antivirus, «Tez ishga tushirish» funksiyasi.","the disk or SSD, antivirus, the «Fast startup» feature."],["Проверьте здоровье диска и диск на ошибки.","Disk holatini va diskni xatolarga tekshiring.","Check disk health and check the disk for errors."],["Отключите «Быстрый запуск».","«Tez ishga tushirish»ni o‘chiring.","Turn off «Fast startup»."],["Временно удалите сторонний антивирус.","Boshqa antivirusni vaqtincha o‘chiring.","Temporarily remove the third-party antivirus."],["Аварийно завершился процесс входа в систему","Tizimga kirish jarayoni favqulodda yakunlandi","The sign-in process terminated"],["Упал важный процесс, отвечающий за вход в Windows.","Windowsga kirish uchun javob beradigan muhim jarayon ishdan chiqdi.","An important process responsible for signing in to Windows crashed."],["повреждённые системные файлы, неудачное обновление, вирус.","shikastlangan tizim fayllari, muvaffaqiyatsiz yangilanish, virus.","damaged system files, a failed update, a virus."],["Откатите систему на точку восстановления.","Tizimni tiklash nuqtasiga qaytaring.","Roll the system back to a restore point."],["Редкий код ошибки","Kam uchraydigan xato kodi","Rare error code"],["Для этого кода нет готового рецепта. Ниже — общий порядок действий, который решает большинство синих экранов. Точное описание кода — на сайте Microsoft.","Bu kod uchun tayyor yechim yo‘q. Quyida — ko‘pchilik ko‘k ekranlarni hal qiladigan umumiy harakatlar tartibi. Kodning aniq tavsifi — Microsoft saytida.","There is no ready-made fix for this code. Below is the general procedure that solves most blue screens. The exact description of the code is on the Microsoft website."],["обычно драйвер, повреждённые системные файлы или неисправное железо (память, диск, перегрев).","odatda drayver, shikastlangan tizim fayllari yoki nosoz apparat (xotira, disk, qizib ketish).","usually a driver, damaged system files or faulty hardware (memory, disk, overheating)."],["Найдите драйвер-виновник и обновите его с сайта производителя.","Aybdor drayverni toping va uni ishlab chiqaruvchi saytidan yangilang.","Find the culprit driver and update it from the manufacturer’s website."],["Вспомните, что устанавливали перед ошибкой, — удалите или откатите систему.","Xatodan oldin nima o‘rnatganingizni eslang — o‘chiring yoki tizimni orqaga qaytaring.","Remember what you installed before the error — remove it or roll the system back."],["Проверьте оперативную память и здоровье диска.","Operativ xotira va disk holatini tekshiring.","Test the RAM and check disk health."],["Установите все обновления Windows и BIOS.","Barcha Windows va BIOS yangilanishlarini o‘rnating.","Install all Windows and BIOS updates."],["ЗАЩИТА И ЧИСТКА","HIMOYA VA TOZALASH","PROTECTION & CLEANUP"],["• Очистка мусора — временные файлы, кэш браузеров и видеодрайверов, скачанные обновления, дампы. Пароли, история, закладки и документы не удаляются.","• Axlatni tozalash — vaqtinchalik fayllar, brauzer va videodrayver keshi, yuklab olingan yangilanishlar, damplar. Parollar, tarix, xatcho‘plar va hujjatlar o‘chirilmaydi.","• Junk cleanup — temporary files, browser and video driver cache, downloaded updates, dumps. Passwords, history, bookmarks and documents are not deleted."],["• Поиск угроз — проверяет автозапуск в реестре, папки автозагрузки, планировщик, службы, скрытые WMI-подписки, подмену explorer.exe, перехват запуска программ, исключения и отключение Защитника, навязанные расширения и стартовые страницы, прокси, hosts, подменённые ярлыки браузеров. Красное — угроза, оранжевое — проверьте сами. Удалённое уходит в карантин.","• Tahdidlarni qidirish — reestrdagi avtoyuklash, avtoyuklash papkalari, rejalashtiruvchi, xizmatlar, yashirin WMI-obunalar, explorer.exe almashtirilishi, dasturlar ishga tushishini ushlab qolish, Himoyachi istisnolari va o‘chirilishi, majburiy kengaytmalar va bosh sahifalar, proksi, hosts, almashtirilgan brauzer yorliqlarini tekshiradi. Qizil — tahdid, to‘q sariq — o‘zingiz tekshiring. O‘chirilganlar karantinga tushadi.","• Threat scan — checks registry autoruns, startup folders, Task Scheduler, services, hidden WMI subscriptions, explorer.exe hijacks, program launch hijacks, Defender exclusions and disabling, forced extensions and start pages, proxy, hosts, hijacked browser shortcuts. Red is a threat, orange — check yourself. Removed items go to quarantine."],["• Процессы и майнеры — что грузит ЦП и память, майнеры, процессы с системными именами не из папки Windows. Можно завершить и отправить файл в карантин.","• Jarayonlar va maynerlar — protsessor va xotirani nima band qilayotgani, maynerlar, Windows papkasidan bo‘lmagan tizim nomli jarayonlar. Jarayonni tugatib, faylni karantinga yuborish mumkin.","• Processes & miners — what loads the CPU and memory, miners, processes with system names outside the Windows folder. You can end them and send the file to quarantine."],["• Проверка Защитником — быстрая, полная или автономная (до загрузки Windows) проверка встроенным антивирусом.","• Himoyachi bilan tekshirish — o‘rnatilgan antivirus bilan tezkor, to‘liq yoki avtonom (Windows yuklanishidan oldin) tekshiruv.","• Defender scan — quick, full or offline (before Windows starts) scan with the built-in antivirus."],["• Лечение флешки — удаляет ярлыки-вирусы, скрипты и autorun.inf, показывает спрятанные файлы, переименовывает «папку без имени».","• Fleshkani davolash — virus-yorliqlar, skriptlar va autorun.inf ni o‘chiradi, yashirilgan fayllarni ko‘rsatadi, «nomsiz papka»ni qayta nomlaydi.","• USB drive cure — removes virus shortcuts, scripts and autorun.inf, shows hidden files, renames the «nameless folder»."],["• Расширения браузеров — все расширения Chrome, Edge, Яндекс, Opera, Brave, Vivaldi, Firefox с пометками подозрительных.","• Brauzer kengaytmalari — Chrome, Edge, Yandex, Opera, Brave, Vivaldi, Firefox’dagi barcha kengaytmalar, shubhalilari belgilangan.","• Browser extensions — all extensions in Chrome, Edge, Yandex, Opera, Brave, Vivaldi, Firefox with suspicious ones marked."],["РЕМОНТ","TA’MIRLASH","REPAIR"],["• Восстановление Windows — DISM + SFC (починка системных файлов) и проверка диска.","• Windowsni tiklash — DISM + SFC (tizim fayllarini tuzatish) va diskni tekshirish.","• Windows repair — DISM + SFC (system file repair) and disk check."],["• Разблокировка — диспетчер задач, реестр, командная строка, показ скрытых файлов, запуск .exe, Защитник.","• Blokdan chiqarish — vazifalar dispetcheri, reestr, buyruqlar qatori, yashirin fayllarni ko‘rsatish, .exe ishga tushirish, Himoyachi.","• Unblock — Task Manager, registry, command prompt, showing hidden files, running .exe, Defender."],["• Сброс сети — прокси, DNS, Winsock.","• Tarmoqni tiklash — proksi, DNS, Winsock.","• Network reset — proxy, DNS, Winsock."],["• Точки восстановления — создать снимок системы или откатиться к нему.","• Tiklash nuqtalari — tizim nusxasini yaratish yoki unga qaytish.","• Restore points — create a system snapshot or roll back to it."],["СКОРОСТЬ","TEZLIK","SPEED"],["• Автозагрузка — включение/выключение программ при старте Windows (не удаляя их).","• Avtoyuklash — Windows ishga tushganda dasturlarni yoqish/o‘chirish (ularni o‘chirib tashlamasdan).","• Startup — turn programs on/off at Windows startup (without uninstalling them)."],["• Ускорение Windows — телеметрия, реклама, фоновые приложения, Cortana, игровая панель, анимации, режим максимальной производительности.","• Windowsni tezlashtirish — telemetriya, reklama, fon ilovalari, Cortana, o‘yin paneli, animatsiyalar, maksimal unumdorlik rejimi.","• Speed up Windows — telemetry, ads, background apps, Cortana, Game Bar, animations, Ultimate Performance mode."],["ДИАГНОСТИКА","DIAGNOSTIKA","DIAGNOSTICS"],["• Отчёт о компьютере — железо, ключ Windows, здоровье дисков, износ батареи, сбои, список программ.","• Kompyuter hisoboti — apparat, Windows kaliti, disklar holati, batareya eskirishi, nosozliklar, dasturlar ro‘yxati.","• Computer report — hardware, Windows key, disk health, battery wear, crashes, list of programs."],["• Большие файлы — что занимает место на диске","• Katta fayllar — diskda joyni nima egallagan","• Large files — what takes up disk space"],["удаление в корзину, отключение гибернации.","savatga o‘chirish, gibernatsiyani o‘chirish.","delete to Recycle Bin, turn off hibernation."],["• Синие экраны — расшифровка кодов, аппаратные ошибки и ошибки диска.","• Ko‘k ekranlar — kodlarni izohlash, apparat va disk xatolari.","• Blue screens — code explanations, hardware and disk errors."],["ОБСЛУЖИВАНИЕ","XIZMAT KO‘RSATISH","MAINTENANCE"],["• Драйверы — сохранить все драйверы в папку и поставить их обратно после переустановки.","• Drayverlar — barcha drayverlarni papkaga saqlash va qayta o‘rnatishdan keyin qaytarib qo‘yish.","• Drivers — save all drivers to a folder and put them back after reinstalling Windows."],["• Пароли Wi-Fi — пароли всех сохранённых сетей.","• Wi-Fi parollari — barcha saqlangan tarmoqlar parollari.","• Wi-Fi passwords — passwords of all saved networks."],["• Переименование ПК — латинское имя компьютера, пользователя и папки профиля (через временный вход под Администратором, две перезагрузки).","• Kompyuterni qayta nomlash — kompyuter, foydalanuvchi va profil papkasi uchun lotin nomi (Administrator orqali vaqtincha kirish, ikki marta qayta yuklash).","• Rename PC — Latin name for the computer, user and profile folder (via a temporary Administrator sign-in, two restarts)."],["• Карантин и откат — отмена любого действия утилиты.","• Karantin va qaytarish — utilitaning istalgan amalini bekor qilish.","• Quarantine & undo — undo any action of the utility."],["Логи, отчёты и карантин хранятся в папке PocketCleaner_Data рядом с утилитой.","Loglar, hisobotlar va karantin utilita yonidagi PocketCleaner_Data papkasida saqlanadi.","Logs, reports and quarantine are stored in the PocketCleaner_Data folder next to the utility."],["Если нужна тяжёлая артиллерия (тоже без установки): Kaspersky Virus Removal Tool, Dr.Web CureIt!, Emsisoft Emergency Kit, Malwarebytes AdwCleaner, Sysinternals Autoruns.","Og‘ir artilleriya kerak bo‘lsa (ular ham o‘rnatishsiz): Kaspersky Virus Removal Tool, Dr.Web CureIt!, Emsisoft Emergency Kit, Malwarebytes AdwCleaner, Sysinternals Autoruns.","If you need heavy artillery (also no install): Kaspersky Virus Removal Tool, Dr.Web CureIt!, Emsisoft Emergency Kit, Malwarebytes AdwCleaner, Sysinternals Autoruns."],["лечение и обслуживание ПК","kompyuter xizmati","PC repair & care"],["Добро пожаловать в PocketCleaner","PocketCleaner’ga xush kelibsiz","Welcome to PocketCleaner"],["Диск C:","C: disk","Drive C:"],["Память","Xotira","Memory"],["Защита","Himoya","Protection"],["Частые задачи","Tez-tez bajariladigan vazifalar","Common tasks"],["• Временные файлы Windows и всех пользователей","• Windows va barcha foydalanuvchilarning vaqtinchalik fayllari","• Temporary files of Windows and all users"],["• Кэш браузеров: Chrome, Edge, Яндекс, Opera, Firefox, Brave, Vivaldi","• Brauzerlar keshi: Chrome, Edge, Yandex, Opera, Firefox, Brave, Vivaldi","• Browser cache: Chrome, Edge, Yandex, Opera, Firefox, Brave, Vivaldi"],["• Кэш видеодрайверов, Discord, Teams, Slack, VS Code","• Videodrayverlar, Discord, Teams, Slack, VS Code keshi","• Cache of video drivers, Discord, Teams, Slack, VS Code"],["• Скачанные обновления Windows, дампы памяти, отчёты об ошибках","• Yuklab olingan Windows yangilanishlari, xotira damplari, xato hisobotlari","• Downloaded Windows updates, memory dumps, error reports"],["Пароли, куки, история, закладки и ваши файлы НЕ удаляются.","Parollar, cookie fayllar, tarix, xatcho‘plar va fayllaringiz O‘CHIRILMAYDI.","Passwords, cookies, history, bookmarks and your files are NOT deleted."],["Закрыть браузеры, чтобы очистить их кэш полностью (вкладки восстановятся)","Keshni to‘liq tozalash uchun brauzerlarni yopish (varaqlar tiklanadi)","Close browsers to fully clear their cache (tabs will be restored)"],["Также очистить корзину","Savatni ham tozalash","Also empty the Recycle Bin"],["Красные — угрозы (отмечены сразу). Оранжевые — подозрительные, проверьте сами: это может быть ваша программа.","Qizil — tahdidlar (darhol belgilangan). To‘q sariq — shubhali, o‘zingiz tekshiring: bu sizning dasturingiz bo‘lishi mumkin.","Red — threats (checked right away). Orange — suspicious, check yourself: it may be your own program."],["Сверху — подозрительные, ниже — самые прожорливые.","Yuqorida — shubhalilar, pastda — eng ko‘p resurs yeydiganlar.","Suspicious ones on top, the most resource-hungry below."],["Сначала обновятся базы, потом начнётся проверка. Ход проверки — в журнале внизу.","Avval bazalar yangilanadi, keyin tekshiruv boshlanadi. Jarayon — pastdagi jurnalda.","First the definitions are updated, then the scan starts. Progress is in the log below."],["• Быстрая — 5–15 минут, проверяет места, где обычно живут вирусы.","• Tezkor — 5–15 daqiqa, viruslar odatda yashaydigan joylarni tekshiradi.","• Quick — 5–15 minutes, checks the places where viruses usually live."],["• Полная — весь компьютер, может идти час и больше.","• To‘liq — butun kompyuter, bir soat va undan ko‘p davom etishi mumkin.","• Full — the whole computer, may take an hour or more."],["• Автономная — перезагрузка и проверка до запуска Windows. Против руткитов, которые прячутся от обычной проверки.","• Avtonom — qayta yuklash va Windows ishga tushishidan oldin tekshirish. Oddiy tekshiruvdan yashirinadigan rutkitlarga qarshi.","• Offline — restart and scan before Windows starts. Against rootkits that hide from a normal scan."],["Утилита удалит ярлыки-вирусы, скрипты и autorun.inf, вернёт видимость спрятанным файлам и папкам и переименует «папку без имени», в которую вирус прячет ваши файлы. Ваши документы не удаляются.","Utilita virus-yorliqlar, skriptlar va autorun.inf ni o‘chiradi, yashirilgan fayl va papkalarni ko‘rinadigan qiladi va virus fayllaringizni yashiradigan «nomsiz papka»ni qayta nomlaydi. Hujjatlaringiz o‘chirilmaydi.","The utility removes virus shortcuts, scripts and autorun.inf, makes hidden files and folders visible and renames the «nameless folder» where the virus hides your files. Your documents are not deleted."],["Отключить автозапуск с флешек на этом компьютере (рекомендуется)","Bu kompyuterda fleshkalardan avtoishga tushirishni o‘chirish (tavsiya etiladi)","Disable autorun from USB drives on this computer (recommended)"],["Красные — не из магазина и/или меняют поиск. Удаляйте то, что не ставили сами.","Qizil — do‘kondan emas va/yoki qidiruvni o‘zgartiradi. O‘zingiz o‘rnatmaganlarini o‘chiring.","Red — not from the store and/or changes search. Remove what you did not install yourself."],["Вернуть поиск и стартовую: Chrome / Edge / Brave — Настройки → Сброс настроек. Яндекс — Настройки → Системные → «Сбросить все настройки». Firefox — Справка → Информация для решения проблем → «Очистить Firefox».","Qidiruv va bosh sahifani qaytarish: Chrome / Edge / Brave — Sozlamalar → Sozlamalarni tiklash. Yandex — Sozlamalar → Tizim → «Barcha sozlamalarni tiklash». Firefox — Yordam → Muammolarni hal qilish ma’lumotlari → «Firefox’ni tozalash».","Restore search and start page: Chrome / Edge / Brave — Settings → Reset settings. Yandex — Settings → System → «Reset all settings». Firefox — Help → Troubleshooting Information → «Refresh Firefox»."],["Когда помогает: Windows глючит после вирусов или неудачных обновлений, не открывается «Пуск», синие экраны CRITICAL_PROCESS_DIED. Откроется отдельное окно, 15–40 минут, нужен интернет. Не закрывайте окно до надписи ГОТОВО.","Qachon yordam beradi: viruslar yoki muvaffaqiyatsiz yangilanishlardan keyin Windows nosoz ishlasa, «Pusk» ochilmasa, CRITICAL_PROCESS_DIED ko‘k ekranlari. Alohida oyna ochiladi, 15–40 daqiqa, internet kerak. TAYYOR yozuvi chiqmaguncha oynani yopmang.","When it helps: Windows misbehaves after viruses or failed updates, Start won’t open, CRITICAL_PROCESS_DIED blue screens. A separate window opens, 15–40 minutes, internet required. Do not close the window until it says DONE."],["Проверка файловой системы без перезагрузки (chkdsk /scan). Если найдутся ошибки — подскажет, как исправить.","Qayta yuklamasdan fayl tizimini tekshirish (chkdsk /scan). Xatolar topilsa — qanday tuzatishni aytadi.","File system check without a restart (chkdsk /scan). If errors are found, it tells you how to fix them."],["• Диспетчер задач, редактор реестра, командная строка, панель управления, окно «Выполнить»","• Vazifalar dispetcheri, reestr muharriri, buyruqlar qatori, boshqaruv paneli, «Bajarish» oynasi","• Task Manager, Registry Editor, command prompt, Control Panel, the «Run» window"],["• Показ скрытых файлов и расширений (видно, что «фото.jpg.exe» — программа)","• Yashirin fayllar va kengaytmalarni ko‘rsatish («foto.jpg.exe» — dastur ekanini ko‘rish uchun)","• Showing hidden files and extensions (so you can see «photo.jpg.exe» is a program)"],["• Запуск .exe / .bat / .cmd, если вирус их перехватил","• Agar virus ushlab olgan bo‘lsa, .exe / .bat / .cmd ni ishga tushirish","• Running .exe / .bat / .cmd if a virus hijacked them"],["• Защитник Windows, если его отключили через реестр","• Reestr orqali o‘chirilgan bo‘lsa, Windows Himoyachisi","• Windows Defender if it was disabled via the registry"],["• Проверка, не сломан ли безопасный режим","• Xavfsiz rejim buzilmaganligini tekshirish","• Checking whether Safe Mode is broken"],["Также сбросить локальные групповые политики (не на рабочих ПК организации)","Mahalliy guruh siyosatlarini ham tiklash (tashkilotning ish kompyuterlarida emas)","Also reset local group policies (not on organization work PCs)"],["Отключит прокси (вирусы и реклама часто прописывают свой) и сбросит DNS-кэш. Если у вас VPN-прокси — его потом нужно будет включить заново.","Proksini o‘chiradi (viruslar va reklama ko‘pincha o‘zinikini yozib qo‘yadi) va DNS keshini tozalaydi. Agar sizda VPN-proksi bo‘lsa — keyin uni qayta yoqish kerak bo‘ladi.","Turns off the proxy (viruses and adware often set their own) and flushes the DNS cache. If you use a VPN proxy, you will need to turn it on again."],["Также сбросить Winsock и TCP/IP (глубокий сброс, нужна перезагрузка)","Winsock va TCP/IP ni ham tiklash (chuqur tiklash, qayta yuklash kerak)","Also reset Winsock and TCP/IP (deep reset, restart required)"],["Точка восстановления — «снимок» системы. Если после установки программы или драйвера что-то сломалось, Windows можно откатить к нему. Ваши файлы не меняются.","Tiklash nuqtasi — tizimning «surati». Dastur yoki drayver o‘rnatilgandan keyin biror narsa buzilsa, Windowsni unga qaytarish mumkin. Fayllaringiz o‘zgarmaydi.","A restore point is a system «snapshot». If something breaks after installing a program or driver, Windows can be rolled back to it. Your files are not changed."],["Перед изменениями","O‘zgarishlardan oldin","Before changes"],["Выключите переключатель — программа перестанет запускаться вместе с Windows. Применяется сразу, программа не удаляется, можно включить обратно.","Kalitni o‘chiring — dastur Windows bilan birga ishga tushmaydi. Darhol qo‘llanadi, dastur o‘chirilmaydi, qayta yoqish mumkin.","Turn the switch off and the program will stop starting with Windows. Applies immediately, the program is not removed, you can turn it back on."],["Телеметрию и сбор данных Microsoft (службы DiagTrack и др.)","Microsoft telemetriyasi va ma’lumot yig‘ishi (DiagTrack xizmatlari va b.)","Microsoft telemetry and data collection (DiagTrack services etc.)"],["Рекламу и «рекомендации» в Пуске, автоустановку Candy Crush и подобного","«Pusk»dagi reklama va «tavsiyalar», Candy Crush kabi ilovalarni avtomatik o‘rnatish","Ads and «recommendations» in Start, automatic installation of Candy Crush and the like"],["Фоновые приложения из Microsoft Store","Microsoft Store’dan fon ilovalari","Background apps from Microsoft Store"],["Cortana и интернет-поиск Bing в «Пуске»","Cortana va «Pusk»dagi Bing internet-qidiruvi","Cortana and Bing web search in Start"],["Игровую панель Xbox и фоновую запись видео","Xbox o‘yin paneli va fonda video yozish","Xbox Game Bar and background video recording"],["Анимации и прозрачность Windows (для слабых компьютеров)","Windows animatsiyalari va shaffofligi (kuchsiz kompyuterlar uchun)","Windows animations and transparency (for weak computers)"],["Электропитание «Максимальная производительность» (ноутбук сядет быстрее)","«Maksimal unumdorlik» quvvat rejimi (noutbuk tezroq zaryadsizlanadi)","«Ultimate Performance» power plan (a laptop drains faster)"],["Всё можно вернуть: «Карантин и откат» → «Ускорение Windows».","Hammasini qaytarish mumkin: «Karantin va qaytarish» → «Windowsni tezlashtirish».","Everything can be undone: «Quarantine & undo» → «Speed up Windows»."],["Windows и активация, ключ из BIOS, модель, процессор, планки памяти и свободные слоты, видеокарта, здоровье и износ дисков (SMART), батарея ноутбука, сеть, антивирус, сбои и синие экраны, список установленных программ. Отчёт откроется в Блокноте и сохранится в папке с отчётами — удобно отправить клиенту.","Windows va faollashtirish, BIOSdagi kalit, model, protsessor, xotira modullari va bo‘sh slotlar, videokarta, disklar holati va eskirishi (SMART), noutbuk batareyasi, tarmoq, antivirus, nosozliklar va ko‘k ekranlar, o‘rnatilgan dasturlar ro‘yxati. Hisobot Bloknotda ochiladi va hisobotlar papkasiga saqlanadi — mijozga yuborish qulay.","Windows and activation, BIOS key, model, processor, memory sticks and free slots, graphics card, disk health and wear (SMART), laptop battery, network, antivirus, crashes and blue screens, list of installed programs. The report opens in Notepad and is saved to the reports folder — handy to send to a client."],["Найдёт синие экраны, внезапные выключения, аппаратные ошибки и ошибки диска, объяснит причину простыми словами и предложит лечение.","Ko‘k ekranlar, kutilmagan o‘chishlar, apparat va disk xatolarini topadi, sababini oddiy so‘zlar bilan tushuntiradi va davolashni taklif qiladi.","Finds blue screens, unexpected shutdowns, hardware and disk errors, explains the cause in plain words and suggests a fix."],["Скопирует все установленные сторонние драйверы (видео, звук, сеть, чипсет...) в выбранную папку. Сохраните её на флешку.","O‘rnatilgan barcha uchinchi tomon drayverlarini (video, ovoz, tarmoq, chipset...) tanlangan papkaga nusxalaydi. Uni fleshkaga saqlang.","Copies all installed third-party drivers (video, audio, network, chipset...) to the selected folder. Save it to a USB drive."],["После переустановки Windows выберите папку с сохранёнными драйверами — всё установится автоматически.","Windowsni qayta o‘rnatgandan keyin saqlangan drayverlar papkasini tanlang — hammasi avtomatik o‘rnatiladi.","After reinstalling Windows, select the folder with saved drivers — everything installs automatically."],["Сети, к которым этот компьютер когда-либо подключался. Выделите строку и нажмите Ctrl+C, чтобы скопировать.","Bu kompyuter qachondir ulangan tarmoqlar. Nusxa olish uchun qatorni belgilab, Ctrl+C bosing.","Networks this computer has ever connected to. Select a row and press Ctrl+C to copy."],["Новое имя компьютера:","Kompyuterning yangi nomi:","New computer name:"],["Например HOME-PC. Пусто — не менять","Masalan HOME-PC. Bo‘sh — o‘zgartirmaslik","For example HOME-PC. Empty — don’t change"],["Какого пользователя:","Qaysi foydalanuvchi:","Which user:"],["Новое имя пользователя:","Foydalanuvchining yangi nomi:","New user name:"],["Например Ivan","Masalan Ivan","For example Ivan"],["1. Включается встроенный Администратор со случайным паролем и одноразовым автовходом.","1. O‘rnatilgan Administrator tasodifiy parol va bir martalik avtokirish bilan yoqiladi.","1. The built-in Administrator is enabled with a random password and a one-time auto sign-in."],["2. Перезагрузка — Windows сама входит под Администратором, переименовывает пользователя и папку профиля, исправляет пути в реестре (2–5 минут, окно не закрывать).","2. Qayta yuklash — Windows o‘zi Administrator sifatida kiradi, foydalanuvchi va profil papkasini qayta nomlaydi, reestrdagi yo‘llarni tuzatadi (2–5 daqiqa, oynani yopmang).","2. Restart — Windows signs in as Administrator by itself, renames the user and profile folder, fixes paths in the registry (2–5 minutes, don’t close the window)."],["3. Автовход и Администратор выключаются, ещё одна перезагрузка.","3. Avtokirish va Administrator o‘chiriladi, yana bir qayta yuklash.","3. Auto sign-in and Administrator are turned off, one more restart."],["4. Входите под своей учёткой как обычно — пароль и PIN прежние. Откроется блокнот с отчётом.","4. Odatdagidek o‘z hisobingiz bilan kiring — parol va PIN o‘sha-o‘sha. Hisobot bilan bloknot ochiladi.","4. Sign in with your account as usual — password and PIN are the same. Notepad opens with a report."],["Со старой папки остаётся скрытая ссылка, поэтому старые ярлыки продолжат работать.","Eski papkadan yashirin havola qoladi, shuning uchun eski yorliqlar ishlashda davom etadi.","A hidden link remains at the old folder, so old shortcuts keep working."],["Каждая строка — одно действие утилиты. Откат вернёт удалённые файлы, записи реестра, задачи и настройки как было.","Har bir qator — utilitaning bitta amali. Qaytarish o‘chirilgan fayllar, reestr yozuvlari, vazifalar va sozlamalarni avvalgidek qaytaradi.","Each row is one action of the utility. Undo restores deleted files, registry entries, tasks and settings as they were."],["Журнал","Jurnal","Log"],["Готово","Tayyor","Ready"],["Что случилось:","Nima bo‘ldi:","What happened:"],["Частые причины:","Ko‘p uchraydigan sabablar:","Common causes:"],["Как вылечить","Qanday davolash","How to fix"],["Инструменты для разбора","Tahlil vositalari","Analysis tools"],["Главная","Bosh sahifa","Home"],["Очистка мусора","Keraksiz fayllarni tozalash","Junk cleanup"],["Поиск угроз","Tahdidlarni qidirish","Threat scan"],["Процессы и майнеры","Jarayonlar va maynerlar","Processes & miners"],["Проверка Защитником","Himoyachi bilan tekshirish","Defender scan"],["Лечение флешки","Fleshkani davolash","USB drive repair"],["Расширения браузеров","Brauzer kengaytmalari","Browser extensions"],["Восстановление Windows","Windows’ni tiklash","Windows repair"],["Разблокировка","Blokdan chiqarish","Unblock"],["Сброс сети","Tarmoqni tiklash","Network reset"],["Точки восстановления","Tiklash nuqtalari","Restore points"],["Автозагрузка","Avtoyuklash","Startup"],["Ускорение Windows","Windows’ni tezlashtirish","Speed up Windows"],["Отчёт о компьютере","Kompyuter hisoboti","PC report"],["Большие файлы","Katta fayllar","Large files"],["Синие экраны","Ko‘k ekranlar","Blue screens"],["Драйверы","Drayverlar","Drivers"],["Пароли Wi-Fi","Wi-Fi parollari","Wi-Fi passwords"],["Переименование ПК","Kompyuter nomini o‘zgartirish","Rename PC"],["Карантин и откат","Karantin va qaytarish","Quarantine & undo"],["Справка","Yordam","Help"],["Быстрая проверка","Tezkor tekshiruv","Quick check"],["Кэш, временные файлы, обновления","Kesh, vaqtinchalik fayllar, yangilanishlar","Cache, temp files, updates"],["Вирусы в автозапуске, реклама","Avtoyuklashdagi viruslar, reklama","Viruses in autorun, adware"],["Что тормозит при включении","Yoqilganda nima sekinlashtiradi","What slows down boot"],["Файлы стали ярлыками? Сюда","Fayllar yorliqqa aylandimi? Bu yerga","Files turned into shortcuts? Here"],["Отчёт о ПК","Kompyuter hisoboti","PC report"],["Железо, диски, батарея","Qurilmalar, disklar, batareya","Hardware, disks, battery"],["Что съело место на диске","Diskdagi joyni nima egallagan","What ate your disk space"],["Что будет удалено","Nima o‘chiriladi","What will be deleted"],["Начать очистку","Tozalashni boshlash","Start cleanup"],["Начать поиск","Qidirishni boshlash","Start scan"],["Обезвредить отмеченное","Belgilanganlarni zararsizlantirish","Neutralize selected"],["Отметить всё","Hammasini belgilash","Select all"],["Снять отметки","Belgilarni olib tashlash","Clear selection"],["Проанализировать","Tahlil qilish","Analyze"],["Завершить отмеченные","Belgilanganlarni tugatish","End selected"],["Завершить и файл в карантин","Tugatish va faylni karantinga","End and quarantine file"],["Встроенный антивирус Windows","Windows’ning o‘rnatilgan antivirusi","Built-in Windows antivirus"],["Полная проверка","To‘liq tekshiruv","Full scan"],["Файлы на флешке стали ярлыками или пропали?","Fleshkadagi fayllar yorliqqa aylandimi yoki yo‘qoldimi?","Files on the USB drive turned into shortcuts or disappeared?"],["Обновить","Yangilash","Refresh"],["Вылечить накопитель","Diskni davolash","Cure the drive"],["Показать расширения","Kengaytmalarni ko‘rsatish","Show extensions"],["Удалить отмеченные","Belgilanganlarni o‘chirish","Remove selected"],["Запустить восстановление","Tiklashni boshlash","Start repair"],["Проверить диск на ошибки","Diskni xatolarga tekshirish","Check the disk for errors"],["Проверить диск","Diskni tekshirish","Check disk"],["Вернуть то, что заблокировал вирус","Virus bloklagan narsalarni qaytarish","Restore what the virus blocked"],["Разблокировать","Blokdan chiqarish","Unblock"],["Интернет есть, а сайты не открываются?","Internet bor, lekin saytlar ochilmayaptimi?","Internet works but sites won’t open?"],["Сбросить сеть","Tarmoqni tiklash","Reset network"],["Создать точку","Nuqta yaratish","Create point"],["Откатить систему...","Tizimni qaytarish...","Roll back system..."],["Обновить список","Ro‘yxatni yangilash","Refresh list"],["Что отключить","Nimani o‘chirish","What to turn off"],["Применить","Qo‘llash","Apply"],["Всё о компьютере в одном файле","Kompyuter haqida hammasi bitta faylda","Everything about the computer in one file"],["Сформировать отчёт","Hisobot tuzish","Create report"],["Найти, что занимает место","Joyni nima egallaganini topish","Find what takes up space"],["Показать в проводнике","Explorer’da ko‘rsatish","Show in Explorer"],["Удалить отмеченное в корзину","Belgilanganlarni savatga o‘chirish","Delete selected to Recycle Bin"],["Отключить гибернацию","Gibernatsiyani o‘chirish","Turn off hibernation"],["Сохранить драйверы перед переустановкой Windows","Windowsni qayta o‘rnatishdan oldin drayverlarni saqlash","Save drivers before reinstalling Windows"],["Сохранить драйверы...","Drayverlarni saqlash...","Save drivers..."],["Установить драйверы из папки","Papkadan drayverlarni o‘rnatish","Install drivers from a folder"],["Установить из папки...","Papkadan o‘rnatish...","Install from folder..."],["Показать пароли","Parollarni ko‘rsatish","Show passwords"],["Сохранить в файл","Faylga saqlash","Save to file"],["Переименовать","Qayta nomlash","Rename"],["Отменить незавершённое","Tugallanmaganini bekor qilish","Cancel unfinished"],["Как это проходит","Bu qanday o‘tadi","How it works"],["Откатить отмеченное","Belgilanganlarni qaytarish","Undo selected"],["Папка с отчётами","Hisobotlar papkasi","Reports folder"],["Очистить","Tozalash","Clear"],["внезапных выключений за 30 дней","30 kunda kutilmagan o‘chishlar","unexpected shutdowns in 30 days"],["аппаратных ошибок за 30 дней","30 kunda apparat xatolari","hardware errors in 30 days"],["ошибок диска за 30 дней","30 kunda disk xatolari","disk errors in 30 days"],["Найти драйвер-виновник","Aybdor drayverni topish","Find the culprit driver"],["Диспетчер устройств","Qurilmalar dispetcheri","Device Manager"],["Проверить память (ОЗУ)","Xotirani (RAM) tekshirish","Test memory (RAM)"],["Откатить систему","Tizimni qaytarish","Roll back system"],["Обновления Windows","Windows yangilanishlari","Windows Update"],["Починить системные файлы","Tizim fayllarini tuzatish","Repair system files"],["Здоровье диска (отчёт)","Disk holati (hisobot)","Disk health (report)"],["Драйвер видеокарты","Videokarta drayveri","Graphics driver"],["Файл подкачки — авто","Sahifalash fayli — avto","Page file — auto"],["Отключить быстрый запуск","Tez ishga tushirishni o‘chirish","Turn off fast startup"],["Отключить энергосбережение PCIe/USB","PCIe/USB energiya tejashni o‘chirish","Turn off PCIe/USB power saving"],["Отключить проверку драйверов","Drayverlarni tekshirishni o‘chirish","Turn off driver verification"],["Увеличить таймаут видео","Video kutish vaqtini oshirish","Increase video timeout"],["Проверить на вирусы","Viruslarga tekshirish","Scan for viruses"],["Найти код в интернете","Kodni internetda qidirish","Search the code online"],["Справка Microsoft","Microsoft ma’lumotnomasi","Microsoft reference"],["Папка с дампами","Damplar papkasi","Dumps folder"],["Журнал событий","Hodisalar jurnali","Event Viewer"],["{0} ГБ","{0} GB","{0} GB"],["{0} МБ","{0} MB","{0} MB"],["{0} КБ","{0} KB","{0} KB"],["Изменения","O‘zgarishlar","Changes"],["служба {0} — отключена","{0} xizmati — o‘chirildi","service {0} — disabled"],["остановлен процесс {0} (PID {1})","{0} jarayoni to‘xtatildi (PID {1})","stopped process {0} (PID {1})"],["в карантин: {0}","karantinga: {0}","quarantined: {0}"],["не удалось переместить {0} — {1}","{0} ko‘chirib bo‘lmadi — {1}","could not move {0} — {1}"],["не удалось убрать папку {0} — {1}","{0} papkasini olib tashlab bo‘lmadi — {1}","could not remove folder {0} — {1}"],["закодированная PowerShell-команда","kodlangan PowerShell buyrug‘i","encoded PowerShell command"],["запуск в скрытом окне","yashirin oynada ishga tushirish","runs in a hidden window"],["скачивание/выполнение кода","kodni yuklab olish/bajarish","downloads/executes code"],["PowerShell в автозапуске","avtoyuklashda PowerShell","PowerShell in autorun"],["обход политики выполнения","bajarish siyosatini chetlab o‘tish","execution policy bypass"],["mshta (HTA-скрипты)","mshta (HTA-skriptlar)","mshta (HTA scripts)"],["скриптовый файл","skript fayli","script file"],["regsvr32 со скриптом","skriptli regsvr32","regsvr32 with a script"],["rundll32 с библиотекой из пользовательской папки","foydalanuvchi papkasidagi kutubxonali rundll32","rundll32 with a library from a user folder"],["скачивание файла системной утилитой","tizim utilitasi bilan fayl yuklab olish","file download via a system utility"],["признаки МАЙНЕРА","MAYNER belgilari","signs of a MINER"],["запуск из Temp/Public","Temp/Public’dan ishga tushirish","runs from Temp/Public"],["файл заставки .scr (частая маскировка)",".scr ekran saqlovchi fayli (ko‘p uchraydigan niqob)",".scr screensaver file (common disguise)"],["интернет-адрес в команде","buyruqda internet manzili","internet address in the command"],["файл не найден (мусорная запись)","fayl topilmadi (axlat yozuv)","file not found (junk entry)"],["неподписанная программа в пользовательской папке","foydalanuvchi papkasida imzosiz dastur","unsigned program in a user folder"],["системная утилита запускает неподписанный файл из пользовательской папки","tizim utilitasi foydalanuvchi papkasidan imzosiz faylni ishga tushiradi","a system utility launches an unsigned file from a user folder"],["Автозапуск (реестр)","Avtoyuklash (reestr)","Autorun (registry)"],["Подмена оболочки Windows","Windows qobig‘ini almashtirish","Windows shell hijack"],["вместо explorer.exe запускается другое","explorer.exe o‘rniga boshqa narsa ishga tushadi","something else runs instead of explorer.exe"],["Подмена входа в систему","Tizimga kirishni almashtirish","Sign-in hijack"],["к userinit.exe дописана посторонняя программа","userinit.exe ga begona dastur qo‘shilgan","a foreign program was appended to userinit.exe"],["Подмена оболочки (пользователь)","Qobiqni almashtirish (foydalanuvchi)","Shell hijack (user)"],["пользовательская подмена оболочки","foydalanuvchi qobig‘ini almashtirish","per-user shell hijack"],["Перехват запуска программы (IFEO)","Dastur ishga tushishini ushlab qolish (IFEO)","Program launch hijack (IFEO)"],["при запуске {0} стартует другое","{0} ishga tushganda boshqa narsa ishga tushadi","launching {0} starts something else"],["скрипт прямо в папке автозагрузки","skript to‘g‘ridan-to‘g‘ri avtoyuklash papkasida","script directly in the startup folder"],["в коде: {0}","kodda: {0}","in code: {0}"],["обфусцированный код","chalkashtirilgan (obfuscated) kod","obfuscated code"],["программа прямо в папке автозагрузки","dastur to‘g‘ridan-to‘g‘ri avtoyuklash papkasida","program directly in the startup folder"],["Папка автозагрузки","Avtoyuklash papkasi","Startup folder"],["скрытая задача","yashirin vazifa","hidden task"],["Планировщик заданий","Vazifalar rejalashtiruvchisi","Task Scheduler"],["Планировщик","Rejalashtiruvchi","Scheduler"],["Служба Windows","Windows xizmati","Windows service"],["запуск: {0}, состояние: {1}","ishga tushish: {0}, holati: {1}","start: {0}, state: {1}"],["Скрытый WMI-автозапуск","Yashirin WMI-avtoyuklash","Hidden WMI autorun"],["WMI-подписка — приём бесфайловых вирусов","WMI-obuna — faylsiz viruslar usuli","WMI subscription — a fileless malware trick"],["исключение в Защитнике (проверьте, ставили ли его сами)","Himoyachidagi istisno (o‘zingiz qo‘shganmisiz, tekshiring)","Defender exclusion (check whether you added it yourself)"],["слишком широкое исключение — так вирусы прячутся","juda keng istisno — viruslar shunday yashirinadi","too broad an exclusion — this is how viruses hide"],["Исключения Защитника","Himoyachi istisnolari","Defender exclusions"],["Папка/файл","Papka/fayl","Folder/file"],["Процесс","Jarayon","Process"],["процесс исключён из проверки","jarayon tekshiruvdan chiqarilgan","process excluded from scanning"],["Расширение","Kengaytma","Extension"],["тип файлов исключён из проверки","fayl turi tekshiruvdan chiqarilgan","file type excluded from scanning"],["Защитник отключён политикой","Himoyachi siyosat orqali o‘chirilgan","Defender disabled by policy"],["Защитник отключён через реестр","Himoyachi reestr orqali o‘chirilgan","Defender disabled via the registry"],["навязанная домашняя страница","majburiy bosh sahifa","forced home page"],["навязанная новая вкладка","majburiy yangi varaq","forced new tab page"],["навязанный поисковик","majburiy qidiruv tizimi","forced search engine"],["прокси через политику","siyosat orqali proksi","proxy via policy"],["Политика браузера ({0})","Brauzer siyosati ({0})","Browser policy ({0})"],["навязанная стартовая страница","majburiy boshlang‘ich sahifa","forced start page"],["принудительное расширение (не удаляется из браузера)","majburiy kengaytma (brauzerdan o‘chirib bo‘lmaydi)","forced extension (cannot be removed from the browser)"],["Прокси Windows","Windows proksi","Windows proxy"],["прокси: {0}","proksi: {0}","proxy: {0}"],["весь трафик идёт через прокси (если это не ваш VPN — подозрительно)","barcha trafik proksi orqali o‘tadi (agar bu sizning VPN bo‘lmasa — shubhali)","all traffic goes through a proxy (suspicious if it is not your VPN)"],["скрипт автонастройки прокси (так подменяют сайты)","proksini avtosozlash skripti (saytlar shunday almashtiriladi)","proxy auto-config script (used to spoof sites)"],["заблокирован сайт антивируса","antivirus sayti bloklangan","antivirus site blocked"],["заблокированы сайты Microsoft (может ломать обновления)","Microsoft saytlari bloklangan (yangilanishlarni buzishi mumkin)","Microsoft sites blocked (may break updates)"],["популярный сайт перенаправлен на чужой адрес — возможен фишинг!","mashhur sayt begona manzilga yo‘naltirilgan — fishing bo‘lishi mumkin!","a popular site is redirected to a foreign address — possible phishing!"],["сайт перенаправлен на другой IP","sayt boshqa IP ga yo‘naltirilgan","site redirected to another IP"],["Файл hosts","hosts fayli","hosts file"],["ярлык браузера открывает навязанный сайт","brauzer yorlig‘i majburiy saytni ochadi","browser shortcut opens a forced site"],["ярлык подгружает стороннее расширение","yorliq begona kengaytmani yuklaydi","shortcut loads a third-party extension"],["Ярлык браузера","Brauzer yorlig‘i","Browser shortcut"],["Поддельный ярлык браузера","Soxta brauzer yorlig‘i","Fake browser shortcut"],["ярлык выглядит как браузер, но запускает скрипт","yorliq brauzerga o‘xshaydi, lekin skriptni ishga tushiradi","the shortcut looks like a browser but runs a script"],["ПОИСК УГРОЗ И РЕКЛАМНОГО МУСОРА","TAHDIDLAR VA REKLAMA AXLATINI QIDIRISH","SCANNING FOR THREATS AND ADWARE"],["Автозапуск в реестре","Reestrdagi avtoyuklash","Registry autorun"],["Перехват запуска программ","Dasturlar ishga tushishini ushlab qolish","Program launch hijacks"],["Папки автозагрузки","Avtoyuklash papkalari","Startup folders"],["Службы","Xizmatlar","Services"],["Скрытые WMI-подписки","Yashirin WMI-obunalar","Hidden WMI subscriptions"],["Защитник Windows","Windows Himoyachisi","Windows Defender"],["Политики браузеров","Brauzer siyosatlari","Browser policies"],["Прокси","Proksi","Proxy"],["Ярлыки браузеров","Brauzer yorliqlari","Browser shortcuts"],["{0} — найдено: {1}","{0} — topildi: {1}","{0} — found: {1}"],["{0} — чисто","{0} — toza","{0} — clean"],["Ничего подозрительного не найдено.","Shubhali hech narsa topilmadi.","Nothing suspicious found."],["Найдено: {0} (угроз: {1}, подозрительных: {2}). Отметьте, что обезвредить.","Topildi: {0} (tahdid: {1}, shubhali: {2}). Zararsizlantiriladiganlarni belgilang.","Found: {0} (threats: {1}, suspicious: {2}). Select what to neutralize."],["✔ hosts: отключено строк — {0}","✔ hosts: o‘chirilgan qatorlar — {0}","✔ hosts: lines disabled — {0}"],["Ничего не отмечено.","Hech narsa belgilanmagan.","Nothing selected."],["ОБЕЗВРЕЖИВАНИЕ","ZARARSIZLANTIRISH","NEUTRALIZING"],["Создаю точку восстановления системы...","Tizimni tiklash nuqtasi yaratilmoqda...","Creating a system restore point..."],["точка создана","nuqta yaratildi","point created"],["точка не создана (выключена защита системы или уже была сегодня) — есть свой карантин","nuqta yaratilmadi (tizim himoyasi o‘chirilgan yoki bugun allaqachon bo‘lgan) — o‘z karantinimiz bor","point not created (system protection is off or one was made today) — we have our own quarantine"],["Готово. Если что-то перестало работать — раздел «Карантин и откат».","Tayyor. Agar biror narsa ishlamay qolsa — «Karantin va qaytarish» bo‘limi.","Done. If something stops working — see «Quarantine & undo»."],["Рекомендуется перезагрузить компьютер.","Kompyuterni qayta yuklash tavsiya etiladi.","Restarting the computer is recommended."],["ОЧИСТКА","TOZALASH","CLEANUP"],["Браузеры закрыты.","Brauzerlar yopildi.","Browsers closed."],["[{0}] Кэш IE/Windows","[{0}] IE/Windows keshi","[{0}] IE/Windows cache"],["[{0}] Отчёты об ошибках","[{0}] Xato hisobotlari","[{0}] Error reports"],["[{0}] Дампы падений","[{0}] Ishdan chiqish damplari","[{0}] Crash dumps"],["[{0}] Кэш шейдеров DirectX","[{0}] DirectX sheyder keshi","[{0}] DirectX shader cache"],["[{0}] Кэш NVIDIA","[{0}] NVIDIA keshi","[{0}] NVIDIA cache"],["[{0}] Кэш NVIDIA GL","[{0}] NVIDIA GL keshi","[{0}] NVIDIA GL cache"],["[{0}] Кэш AMD","[{0}] AMD keshi","[{0}] AMD cache"],["Яндекс","Yandex","Yandex"],["[{0}] {1} кэш","[{0}] {1} keshi","[{0}] {1} cache"],["[{0}] Firefox кэш","[{0}] Firefox keshi","[{0}] Firefox cache"],["Отчёты об ошибках (система)","Xato hisobotlari (tizim)","Error reports (system)"],["Очередь отчётов (система)","Hisobotlar navbati (tizim)","Report queue (system)"],["Дампы памяти","Xotira damplari","Memory dumps"],["Отчёты ядра","Yadro hisobotlari","Kernel reports"],["Кэш Windows Update...","Windows Update keshi...","Windows Update cache..."],["Загрузки Windows Update — {0}","Windows Update yuklamalari — {0}","Windows Update downloads — {0}"],["Кэш оптимизации доставки — очищен","Yetkazib berishni optimallashtirish keshi — tozalandi","Delivery Optimization cache — cleared"],["DNS-кэш — сброшен","DNS keshi — tozalandi","DNS cache — flushed"],["Корзина — очищена","Savat — tozalandi","Recycle Bin — emptied"],["Удалено файлов на {0}.","{0} hajmdagi fayllar o‘chirildi.","Deleted files totaling {0}."],["Свободно на {0} стало больше на {1} (сейчас {2}).","{0} da bo‘sh joy {1} ga ko‘paydi (hozir {2}).","Free space on {0} increased by {1} (now {2})."],["Занятые программами файлы пропущены — это нормально.","Dasturlar band qilgan fayllar o‘tkazib yuborildi — bu normal.","Files in use by programs were skipped — this is normal."],["АНАЛИЗ ПРОЦЕССОВ","JARAYONLAR TAHLILI","PROCESS ANALYSIS"],["Замеряю нагрузку (3 секунды)...","Yuklama o‘lchanmoqda (3 soniya)...","Measuring load (3 seconds)..."],["сильно грузит процессор, без подписи, из пользовательской папки","protsessorni kuchli yuklaydi, imzosiz, foydalanuvchi papkasidan","heavy CPU load, unsigned, from a user folder"],["системное имя, но запущен НЕ из папки Windows — маскировка","tizim nomi, lekin Windows papkasidan EMAS ishga tushgan — niqoblanish","system name but NOT running from the Windows folder — disguise"],["ПОДОЗРИТЕЛЬНО: {0} — {1}","SHUBHALI: {0} — {1}","SUSPICIOUS: {0} — {1}"],["ОЗУ занято: {0} из {1} ГБ","Band operativ xotira: {0} / {1} GB","RAM used: {0} of {1} GB"],["Подозрительные процессы отмечены красным. После завершения запустите «Поиск угроз» — найти, откуда они стартуют.","Shubhali jarayonlar qizil bilan belgilangan. Tugatgandan keyin «Tahdidlarni qidirish»ni ishga tushiring — ular qayerdan ishga tushishini topish uchun.","Suspicious processes are marked red. After ending them, run «Threat scan» to find where they start from."],["Подозрительных процессов не найдено.","Shubhali jarayonlar topilmadi.","No suspicious processes found."],["Процессы","Jarayonlar","Processes"],["{0} — системный процесс, не трогаю","{0} — tizim jarayoni, tegmayman","{0} — system process, leaving it alone"],["завершён: {0} (PID {1})","tugatildi: {0} (PID {1})","ended: {0} (PID {1})"],["{0} — не в пользовательской папке, в карантин не отправляю","{0} — foydalanuvchi papkasida emas, karantinga yubormayman","{0} — not in a user folder, not quarantining"],["ПРОВЕРКА ЗАЩИТНИКОМ WINDOWS","WINDOWS HIMOYACHISI BILAN TEKSHIRISH","WINDOWS DEFENDER SCAN"],["Защитник Windows не найден.","Windows Himoyachisi topilmadi.","Windows Defender not found."],["Защитник выключен (стоит другой антивирус или его отключили) — проверка может не запуститься.","Himoyachi o‘chirilgan (boshqa antivirus o‘rnatilgan yoki uni o‘chirib qo‘yishgan) — tekshiruv boshlanmasligi mumkin.","Defender is off (another antivirus is installed or it was disabled) — the scan may not start."],["Обновляю антивирусные базы...","Antivirus bazalari yangilanmoqda...","Updating antivirus definitions..."],["Быстрая проверка (5–15 минут)...","Tezkor tekshiruv (5–15 daqiqa)...","Quick scan (5–15 minutes)..."],["Полная проверка (может занять час и больше)...","To‘liq tekshiruv (bir soat va undan ko‘p davom etishi mumkin)...","Full scan (may take an hour or more)..."],["Обнаружения Защитника:","Himoyachi topganlari:","Defender detections:"],["Активные угрозы отправлены на удаление.","Faol tahdidlar o‘chirishga yuborildi.","Active threats were sent for removal."],["Защитник ничего не нашёл.","Himoyachi hech narsa topmadi.","Defender found nothing."],["СБРОС СЕТИ","TARMOQNI TIKLASH","NETWORK RESET"],["прокси — отключены","proksi — o‘chirildi","proxy — disabled"],["Winsock и TCP/IP сброшены. ПЕРЕЗАГРУЗИТЕ компьютер.","Winsock va TCP/IP tiklandi. Kompyuterni QAYTA YUKLANG.","Winsock and TCP/IP reset. RESTART the computer."],["ОТКАТ ИЗМЕНЕНИЙ","O‘ZGARISHLARNI QAYTARISH","UNDOING CHANGES"],["файл возвращён: {0}","fayl qaytarildi: {0}","file restored: {0}"],["папка возвращена: {0}","papka qaytarildi: {0}","folder restored: {0}"],["восстановлен: {0}","tiklandi: {0}","restored: {0}"],["папка восстановлена: {0}","papka tiklandi: {0}","folder restored: {0}"],["реестр: {0} \\ {1}","reestr: {0} \\ {1}","registry: {0} \\ {1}"],["реестр: убран параметр {0} \\ {1}","reestr: parametr olib tashlandi {0} \\ {1}","registry: removed value {0} \\ {1}"],["раздел реестра возвращён: {0}","reestr bo‘limi qaytarildi: {0}","registry key restored: {0}"],["задача: {0}{1}","vazifa: {0}{1}","task: {0}{1}"],["служба: {0} → {1}","xizmat: {0} → {1}","service: {0} → {1}"],["исключение Защитника: {0}","Himoyachi istisnosi: {0}","Defender exclusion: {0}"],["схема электропитания возвращена","quvvat sxemasi qaytarildi","power plan restored"],["WMI-подписка {0} автоматически не возвращается (описание: {1})","{0} WMI-obunasi avtomatik qaytarilmaydi (tavsif: {1})","WMI subscription {0} is not restored automatically (description: {1})"],["ошибка: {0}","xato: {0}","error: {0}"],["Откат завершён. Перезагрузите компьютер.","Qaytarish yakunlandi. Kompyuterni qayta yuklang.","Undo finished. Restart the computer."],["Подготовка переименования отменена: автовход выключен, Администратор отключён.","Qayta nomlash tayyorgarligi bekor qilindi: avtokirish o‘chirildi, Administrator o‘chirildi.","Rename preparation cancelled: auto sign-in turned off, Administrator disabled."],["Новое имя компьютера ({0}) всё равно применится после перезагрузки.","Kompyuterning yangi nomi ({0}) baribir qayta yuklangandan keyin qo‘llanadi.","The new computer name ({0}) will still apply after a restart."],["Имя компьютера: только латинские буквы, цифры и дефис, до 15 символов, не одни цифры.","Kompyuter nomi: faqat lotin harflari, raqamlar va chiziqcha, 15 belgigacha, faqat raqamlardan iborat bo‘lmasin.","Computer name: only Latin letters, digits and hyphen, up to 15 characters, not digits only."],["Имя пользователя: латиница, цифры, точка, дефис, подчёркивание","Foydalanuvchi nomi: lotin harflari, raqamlar, nuqta, chiziqcha, pastki chiziq","User name: Latin letters, digits, dot, hyphen, underscore"],["начинается с буквы","harf bilan boshlanadi","starts with a letter"],["до 20 символов.","20 belgigacha.","up to 20 characters."],["Пользователь {0} уже существует.","{0} foydalanuvchisi allaqachon mavjud.","User {0} already exists."],["Папка {0} уже существует — выберите другое имя.","{0} papkasi allaqachon mavjud — boshqa nom tanlang.","Folder {0} already exists — choose another name."],["Ничего не задано: укажите новое имя компьютера и/или выберите пользователя.","Hech narsa ko‘rsatilmagan: kompyuterning yangi nomini kiriting va/yoki foydalanuvchini tanlang.","Nothing specified: enter a new computer name and/or select a user."],["Имя компьютера станет {0} после перезагрузки.","Kompyuter nomi qayta yuklangandan keyin {0} bo‘ladi.","The computer name will become {0} after a restart."],["Встроенный Администратор не найден.","O‘rnatilgan Administrator topilmadi.","Built-in Administrator not found."],["Администратор '{0}' временно включён","Administrator '{0}' vaqtincha yoqildi","Administrator '{0}' temporarily enabled"],["Ошибка подготовки: {0}","Tayyorgarlik xatosi: {0}","Preparation error: {0}"],["Подготовка готова. Перезагрузка через 15 секунд...","Tayyorgarlik tugadi. 15 soniyadan keyin qayta yuklanadi...","Preparation done. Restarting in 15 seconds..."],["PocketCleaner: переименование, этап 2","PocketCleaner: qayta nomlash, 2-bosqich","PocketCleaner: rename, stage 2"],["Открываю окно восстановления (DISM + SFC). Не закрывайте его до надписи ГОТОВО.","Tiklash oynasi ochilmoqda (DISM + SFC). TAYYOR yozuvi chiqmaguncha uni yopmang.","Opening the repair window (DISM + SFC). Don’t close it until it says DONE."],["Открываю окно проверки диска (chkdsk /scan — без перезагрузки).","Diskni tekshirish oynasi ochilmoqda (chkdsk /scan — qayta yuklashsiz).","Opening the disk check window (chkdsk /scan — no restart)."],["РАЗБЛОКИРОВКА ТОГО, ЧТО ЛОМАЮТ ВИРУСЫ","VIRUSLAR BUZADIGAN NARSALARNI BLOKDAN CHIQARISH","UNBLOCKING WHAT VIRUSES BREAK"],["Диспетчер задач","Vazifalar dispetcheri","Task Manager"],["Редактор реестра","Reestr muharriri","Registry Editor"],["Смена пароля","Parolni o‘zgartirish","Password change"],["Блокировка экрана","Ekranni qulflash","Screen lock"],["Параметры папок","Papka parametrlari","Folder options"],["Панель управления","Boshqaruv paneli","Control Panel"],["Окно «Выполнить»","«Bajarish» oynasi","«Run» window"],["Контекстное меню","Kontekst menyusi","Context menu"],["Скрытые диски","Yashirin disklar","Hidden drives"],["Запрет доступа к дискам","Disklarga kirish taqiqi","Drive access ban"],["Меню панели задач","Vazifalar paneli menyusi","Taskbar menu"],["Поиск","Qidiruv","Search"],["Запрет запуска программ","Dasturlarni ishga tushirish taqiqi","Program launch ban"],["Разрешены только избранные программы","Faqat tanlangan dasturlarga ruxsat","Only selected programs allowed"],["Командная строка","Buyruqlar qatori","Command prompt"],["Оснастки MMC","MMC qo‘shimchalari","MMC snap-ins"],["✔ разблокировано: {0} ({1})","✔ blokdan chiqarildi: {0} ({1})","✔ unblocked: {0} ({1})"],["✔ включён показ скрытых файлов","✔ yashirin fayllarni ko‘rsatish yoqildi","✔ showing hidden files enabled"],["✔ включён показ расширений файлов (видно, что «фото.jpg.exe» — программа)","✔ fayl kengaytmalarini ko‘rsatish yoqildi («foto.jpg.exe» — dastur ekani ko‘rinadi)","✔ showing file extensions enabled (you can see «photo.jpg.exe» is a program)"],["✔ починен переключатель «показывать скрытые»","✔ «yashirinlarni ko‘rsatish» kaliti tuzatildi","✔ the «show hidden» switch was fixed"],["✔ восстановлен запуск файлов ({0})","✔ fayllarni ishga tushirish tiklandi ({0})","✔ file launching restored ({0})"],["✔ восстановлена связь {0} → {1}","✔ bog‘lanish tiklandi {0} → {1}","✔ association restored {0} → {1}"],["✔ удалён пользовательский перехват {0}","✔ foydalanuvchi ushlab qolishi o‘chirildi {0}","✔ per-user hijack removed {0}"],["✔ снят запрет Защитника: {0}","✔ Himoyachi taqiqi olib tashlandi: {0}","✔ Defender block removed: {0}"],["⚠ Безопасный режим повреждён (удалены ключи SafeBoot). Нужен .reg-файл SafeBoot с исправного ПК той же версии Windows.","⚠ Xavfsiz rejim shikastlangan (SafeBoot kalitlari o‘chirilgan). Windowsning shu versiyasidagi soz kompyuterdan SafeBoot .reg fayli kerak.","⚠ Safe Mode is damaged (SafeBoot keys deleted). You need a SafeBoot .reg file from a healthy PC with the same Windows version."],["✔ сброшены локальные групповые политики: {0}","✔ mahalliy guruh siyosatlari tiklandi: {0}","✔ local group policies reset: {0}"],["Блокировок не найдено — всё в порядке.","Bloklar topilmadi — hammasi joyida.","No blocks found — all good."],["Готово, исправлено: {0}. Изменения вступят в силу после перезахода или перезагрузки.","Tayyor, tuzatildi: {0}. O‘zgarishlar qayta kirgandan yoki qayta yuklagandan keyin kuchga kiradi.","Done, fixed: {0}. Changes take effect after signing in again or restarting."],["ТОЧКА ВОССТАНОВЛЕНИЯ","TIKLASH NUQTASI","RESTORE POINT"],["PocketCleaner — вручную","PocketCleaner — qo‘lda","PocketCleaner — manual"],["Точка «{0}» создана.","«{0}» nuqtasi yaratildi.","Point «{0}» created."],["Не удалось создать точку:","Nuqta yaratib bo‘lmadi:","Could not create the point:"],["Диск","Disk","Disk"],["Флешка","Fleshka","USB drive"],["ЧИСТКА НАКОПИТЕЛЯ {0}","{0} DISKINI TOZALASH","CLEANING DRIVE {0}"],["Диск не найден.","Disk topilmadi.","Drive not found."],["Флешка {0}","Fleshka {0}","USB drive {0}"],["остановлен процесс вируса: {0}","virus jarayoni to‘xtatildi: {0}","virus process stopped: {0}"],["ярлык-вирус","virus-yorliq","virus shortcut"],["скрипт-вирус","virus-skript","virus script"],["скрытый системный исполняемый файл","yashirin tizim bajariladigan fayli","hidden system executable"],["[вирус в фальшивой корзине] {0}","[soxta savatdagi virus] {0}","[virus in a fake Recycle Bin] {0}"],["✔ показано скрытых файлов и папок: {0}","✔ yashirin fayl va papkalar ko‘rsatildi: {0}","✔ hidden files and folders made visible: {0}"],["✔ папка без имени переименована в {0} (ваши файлы там)","✔ nomsiz papka {0} deb qayta nomlandi (fayllaringiz o‘sha yerda)","✔ nameless folder renamed to {0} (your files are there)"],["✔ автозапуск со всех флешек и дисков отключён","✔ barcha fleshka va disklardan avtoishga tushirish o‘chirildi","✔ autorun from all USB drives and disks disabled"],["Вирусов на накопителе не найдено.","Diskda viruslar topilmadi.","No viruses found on the drive."],["Обезврежено объектов: {0}.","Zararsizlantirilgan obyektlar: {0}.","Objects neutralized: {0}."],["Совет: запустите «Поиск угроз» на этом компьютере — флешки обычно заражает вирус, сидящий в автозапуске ПК.","Maslahat: shu kompyuterda «Tahdidlarni qidirish»ni ishga tushiring — fleshkalarni odatda kompyuter avtoyuklashida o‘tirgan virus yuqtiradi.","Tip: run «Threat scan» on this computer — USB drives are usually infected by a virus sitting in the PC’s autorun."],["РАСШИРЕНИЯ БРАУЗЕРОВ","BRAUZER KENGAYTMALARI","BROWSER EXTENSIONS"],["не из магазина","do‘kondan emas","not from the store"],["доступ ко всем сайтам","barcha saytlarga kirish","access to all sites"],["управляет прокси","proksini boshqaradi","controls the proxy"],["управляет другими расширениями","boshqa kengaytmalarni boshqaradi","manages other extensions"],["меняет поиск/стартовую","qidiruv/bosh sahifani o‘zgartiradi","changes search/start page"],["Найдено расширений: {0}, с подозрительными признаками: {1}.","Kengaytmalar topildi: {0}, shubhali belgilari bor: {1}.","Extensions found: {0}, with suspicious signs: {1}."],["УДАЛЕНИЕ РАСШИРЕНИЙ","KENGAYTMALARNI O‘CHIRISH","REMOVING EXTENSIONS"],["✔ удалено: {0} ({1})","✔ o‘chirildi: {0} ({1})","✔ removed: {0} ({1})"],["Если в браузере включена синхронизация — удалите расширения и там, иначе они вернутся.","Agar brauzerda sinxronizatsiya yoqilgan bo‘lsa — kengaytmalarni u yerda ham o‘chiring, aks holda ular qaytadi.","If browser sync is on, remove the extensions there too, otherwise they will come back."],["Все пользователи","Barcha foydalanuvchilar","All users"],["Все пользователи (32-бит)","Barcha foydalanuvchilar (32-bit)","All users (32-bit)"],["Текущий пользователь","Joriy foydalanuvchi","Current user"],["Папка автозагрузки (пользователь)","Avtoyuklash papkasi (foydalanuvchi)","Startup folder (user)"],["Папка автозагрузки (все)","Avtoyuklash papkasi (hammasi)","Startup folder (all)"],["Планировщик (при входе/старте)","Rejalashtiruvchi (kirishda/ishga tushishda)","Scheduler (at logon/startup)"],["выключено","o‘chirildi","disabled"],["включено","yoqildi","enabled"],["УСКОРЕНИЕ WINDOWS","WINDOWSNI TEZLASHTIRISH","SPEEDING UP WINDOWS"],["Телеметрия и сбор данных...","Telemetriya va ma’lumot yig‘ish...","Telemetry and data collection..."],["✔ готово","✔ tayyor","✔ done"],["Реклама, «рекомендации», автоустановка приложений...","Reklama, «tavsiyalar», ilovalarni avtomatik o‘rnatish...","Ads, «recommendations», automatic app installs..."],["Фоновые приложения...","Fon ilovalari...","Background apps..."],["Cortana и интернет-поиск в «Пуске»...","Cortana va «Pusk»dagi internet-qidiruv...","Cortana and web search in Start..."],["Игровая панель и фоновая запись...","O‘yin paneli va fonda yozish...","Game Bar and background recording..."],["Визуальные эффекты — на быстродействие...","Vizual effektlar — unumdorlik uchun...","Visual effects — for performance..."],["✔ готово (полностью применится после перезахода)","✔ tayyor (qayta kirgandan keyin to‘liq qo‘llanadi)","✔ done (fully applies after signing in again)"],["Электропитание «Максимальная производительность»...","«Maksimal unumdorlik» quvvat rejimi...","«Ultimate Performance» power plan..."],["✔ схема включена","✔ sxema yoqildi","✔ plan enabled"],["✔ включена «Высокая производительность»","✔ «Yuqori unumdorlik» yoqildi","✔ «High performance» enabled"],["Это ноутбук: от батареи он теперь разряжается быстрее.","Bu noutbuk: endi batareyadan tezroq zaryadsizlanadi.","This is a laptop: it will now drain the battery faster."],["Готово. Часть изменений применится после перезагрузки. Отменить — раздел «Карантин и откат» → «Ускорение Windows».","Tayyor. Ba’zi o‘zgarishlar qayta yuklagandan keyin qo‘llanadi. Bekor qilish — «Karantin va qaytarish» → «Windowsni tezlashtirish».","Done. Some changes apply after a restart. To undo — «Quarantine & undo» → «Speed up Windows»."],["IRQL_NOT_LESS_OR_EQUAL — драйвер обратился к неверной памяти (драйверы, ОЗУ)","IRQL_NOT_LESS_OR_EQUAL — drayver noto‘g‘ri xotiraga murojaat qildi (drayverlar, RAM)","IRQL_NOT_LESS_OR_EQUAL — a driver accessed invalid memory (drivers, RAM)"],["MEMORY_MANAGEMENT — скорее всего ОЗУ (проверьте память)","MEMORY_MANAGEMENT — katta ehtimol bilan RAM (xotirani tekshiring)","MEMORY_MANAGEMENT — most likely RAM (test memory)"],["KMODE_EXCEPTION_NOT_HANDLED — сбой драйвера","KMODE_EXCEPTION_NOT_HANDLED — drayver nosozligi","KMODE_EXCEPTION_NOT_HANDLED — driver failure"],["BAD_POOL_HEADER — драйвер или ОЗУ","BAD_POOL_HEADER — drayver yoki RAM","BAD_POOL_HEADER — driver or RAM"],["SYSTEM_SERVICE_EXCEPTION — драйвер, видеодрайвер или антивирус","SYSTEM_SERVICE_EXCEPTION — drayver, videodrayver yoki antivirus","SYSTEM_SERVICE_EXCEPTION — driver, video driver or antivirus"],["PFN_LIST_CORRUPT — ОЗУ или драйвер","PFN_LIST_CORRUPT — RAM yoki drayver","PFN_LIST_CORRUPT — RAM or driver"],["PAGE_FAULT_IN_NONPAGED_AREA — ОЗУ, драйвер или антивирус","PAGE_FAULT_IN_NONPAGED_AREA — RAM, drayver yoki antivirus","PAGE_FAULT_IN_NONPAGED_AREA — RAM, driver or antivirus"],["KERNEL_STACK_INPAGE_ERROR — диск или кабель","KERNEL_STACK_INPAGE_ERROR — disk yoki kabel","KERNEL_STACK_INPAGE_ERROR — disk or cable"],["KERNEL_DATA_INPAGE_ERROR — диск, кабель SATA или файл подкачки","KERNEL_DATA_INPAGE_ERROR — disk, SATA kabeli yoki sahifalash fayli","KERNEL_DATA_INPAGE_ERROR — disk, SATA cable or page file"],["SYSTEM_THREAD_EXCEPTION_NOT_HANDLED — драйвер","SYSTEM_THREAD_EXCEPTION_NOT_HANDLED — drayver","SYSTEM_THREAD_EXCEPTION_NOT_HANDLED — driver"],["UNEXPECTED_KERNEL_MODE_TRAP — железо или разгон","UNEXPECTED_KERNEL_MODE_TRAP — apparat yoki tezlashtirish","UNEXPECTED_KERNEL_MODE_TRAP — hardware or overclocking"],["MACHINE_CHECK_EXCEPTION — аппаратная ошибка","MACHINE_CHECK_EXCEPTION — apparat xatosi","MACHINE_CHECK_EXCEPTION — hardware error"],["DRIVER_POWER_STATE_FAILURE — драйвер при сне/выходе из сна","DRIVER_POWER_STATE_FAILURE — uyqu/uyg‘onishdagi drayver","DRIVER_POWER_STATE_FAILURE — driver during sleep/wake"],["BAD_POOL_CALLER — драйвер","BAD_POOL_CALLER — drayver","BAD_POOL_CALLER — driver"],["DRIVER_CORRUPTED_EXPOOL — драйвер","DRIVER_CORRUPTED_EXPOOL — drayver","DRIVER_CORRUPTED_EXPOOL — driver"],["DRIVER_IRQL_NOT_LESS_OR_EQUAL — сетевой, USB или видеодрайвер","DRIVER_IRQL_NOT_LESS_OR_EQUAL — tarmoq, USB yoki videodrayver","DRIVER_IRQL_NOT_LESS_OR_EQUAL — network, USB or video driver"],["CRITICAL_PROCESS_DIED — системные файлы или диск (раздел «Восстановление Windows»)","CRITICAL_PROCESS_DIED — tizim fayllari yoki disk («Windowsni tiklash» bo‘limi)","CRITICAL_PROCESS_DIED — system files or disk («Windows repair» section)"],["CRITICAL_OBJECT_TERMINATION — диск или системные файлы","CRITICAL_OBJECT_TERMINATION — disk yoki tizim fayllari","CRITICAL_OBJECT_TERMINATION — disk or system files"],["CLOCK_WATCHDOG_TIMEOUT — процессор, разгон, BIOS","CLOCK_WATCHDOG_TIMEOUT — protsessor, tezlashtirish, BIOS","CLOCK_WATCHDOG_TIMEOUT — CPU, overclocking, BIOS"],["VIDEO_TDR_FAILURE — видеокарта или видеодрайвер","VIDEO_TDR_FAILURE — videokarta yoki videodrayver","VIDEO_TDR_FAILURE — graphics card or video driver"],["VIDEO_TDR_TIMEOUT_DETECTED — видеодрайвер","VIDEO_TDR_TIMEOUT_DETECTED — videodrayver","VIDEO_TDR_TIMEOUT_DETECTED — video driver"],["WHEA_UNCORRECTABLE_ERROR — АППАРАТНАЯ ошибка: перегрев, разгон, питание, процессор","WHEA_UNCORRECTABLE_ERROR — APPARAT xatosi: qizib ketish, tezlashtirish, quvvat, protsessor","WHEA_UNCORRECTABLE_ERROR — HARDWARE error: overheating, overclocking, power, CPU"],["DPC_WATCHDOG_VIOLATION — драйвер SSD/SATA или прошивка SSD","DPC_WATCHDOG_VIOLATION — SSD/SATA drayveri yoki SSD proshivkasi","DPC_WATCHDOG_VIOLATION — SSD/SATA driver or SSD firmware"],["KERNEL_SECURITY_CHECK_FAILURE — драйвер или ОЗУ","KERNEL_SECURITY_CHECK_FAILURE — drayver yoki RAM","KERNEL_SECURITY_CHECK_FAILURE — driver or RAM"],["WIN32K_CALLOUT_WATCHDOG — драйвер/обновление Windows","WIN32K_CALLOUT_WATCHDOG — drayver/Windows yangilanishi","WIN32K_CALLOUT_WATCHDOG — driver/Windows update"],["Синих экранов в журнале: {0} (последние):","Jurnaldagi ko‘k ekranlar: {0} (oxirgilari):","Blue screens in the log: {0} (latest):"],["код не из списка частых — поищите его в интернете","kod tez-tez uchraydiganlar ro‘yxatida yo‘q — uni internetda qidiring","code not in the common list — search for it online"],["Синих экранов в журнале не найдено.","Jurnalda ko‘k ekranlar topilmadi.","No blue screens found in the log."],["За 30 дней: внезапных выключений/зависаний — {0}","30 kunda: kutilmagan o‘chish/qotishlar — {0}","In 30 days: unexpected shutdowns/freezes — {0}"],["аппаратных ошибок (WHEA) — {0}","apparat xatolari (WHEA) — {0}","hardware errors (WHEA) — {0}"],["ошибок диска — {0}","disk xatolari — {0}","disk errors — {0}"],["ошибок файловой системы — {0}","fayl tizimi xatolari — {0}","file system errors — {0}"],["⚠ Есть аппаратные ошибки: проверьте перегрев, разгон, блок питания.","⚠ Apparat xatolari bor: qizib ketish, tezlashtirish, quvvat blokini tekshiring.","⚠ Hardware errors present: check overheating, overclocking, power supply."],["⚠ Есть ошибки диска: проверьте здоровье диска в отчёте и сделайте бэкап.","⚠ Disk xatolari bor: hisobotda disk holatini tekshiring va zaxira nusxa oling.","⚠ Disk errors present: check disk health in the report and make a backup."],["⚠ Частые внезапные выключения: питание, перегрев или зависания.","⚠ Tez-tez kutilmagan o‘chishlar: quvvat, qizib ketish yoki qotishlar.","⚠ Frequent unexpected shutdowns: power, overheating or freezes."],["Файлов дампов: {0} в {1}\\Minidump (точный виновник — программой BlueScreenView или WinDbg)","Damp fayllari: {0}, {1}\\Minidump ichida (aniq aybdor — BlueScreenView yoki WinDbg dasturi bilan)","Dump files: {0} in {1}\\Minidump (exact culprit — with BlueScreenView or WinDbg)"],["СИНИЕ ЭКРАНЫ И СБОИ","KO‘K EKRANLAR VA NOSOZLIKLAR","BLUE SCREENS AND CRASHES"],["{0} (записано в журнал Kernel-Power, дамп не сохранился)","{0} (Kernel-Power jurnaliga yozilgan, damp saqlanmagan)","{0} (recorded in the Kernel-Power log, no dump saved)"],["Синих экранов в журнале: {0}","Jurnaldagi ko‘k ekranlar: {0}","Blue screens in the log: {0}"],["за 30 дней — внезапных выключений: {0}, аппаратных ошибок: {1}, ошибок диска: {2}","30 kunda — kutilmagan o‘chishlar: {0}, apparat xatolari: {1}, disk xatolari: {2}","in 30 days — unexpected shutdowns: {0}, hardware errors: {1}, disk errors: {2}"],["ОТЧЁТ О КОМПЬЮТЕРЕ","KOMPYUTER HISOBOTI","COMPUTER REPORT"],["Собираю информацию (до минуты)...","Ma’lumot yig‘ilmoqda (bir daqiqagacha)...","Collecting information (up to a minute)..."],["ОТЧЁТ О КОМПЬЮТЕРЕ {0} — {1}","{0} KOMPYUTER HISOBOTI — {1}","COMPUTER REPORT {0} — {1}"],["[СИСТЕМА]","[TIZIM]","[SYSTEM]"],["Windows:        {0} ({1}, сборка {2})","Windows:        {0} ({1}, yig‘ma {2})","Windows:        {0} ({1}, build {2})"],["Версия:         {0}","Versiya:        {0}","Version:        {0}"],["Установлена:    {0}","O‘rnatilgan:    {0}","Installed:      {0}"],["Включён с:      {0}","Yoqilgan:       {0}","Up since:       {0}"],["Не активирована","Faollashtirilmagan","Not activated"],["Активирована","Faollashtirilgan","Activated"],["Пробный период","Sinov davri","Trial period"],["Неподлинная","Haqiqiy emas","Non-genuine"],["Требуется активация","Faollashtirish talab qilinadi","Activation required"],["Активация:      {0} (канал {1})","Faollashtirish:  {0} (kanal {1})","Activation:     {0} (channel {1})"],["Ключ из BIOS:   {0}","BIOSdagi kalit: {0}","BIOS key:       {0}"],["Ключ в системе: {0} (при цифровой лицензии бывает общим)","Tizimdagi kalit: {0} (raqamli litsenziyada umumiy bo‘lishi mumkin)","System key:     {0} (may be generic with a digital license)"],["[КОМПЬЮТЕР]","[KOMPYUTER]","[COMPUTER]"],["Модель:         {0} {1}","Model:          {0} {1}","Model:          {0} {1}"],["Плата:          {0} {1}","Plata:          {0} {1}","Motherboard:    {0} {1}"],["BIOS:           {0} от {1}","BIOS:           {0}, sana {1}","BIOS:           {0} from {1}"],["Серийный номер: {0}","Seriya raqami:  {0}","Serial number:  {0}"],["Процессор:      {0} ({1} ядер / {2} потоков, до {3} МГц)","Protsessor:     {0} ({1} yadro / {2} oqim, {3} MGs gacha)","Processor:      {0} ({1} cores / {2} threads, up to {3} MHz)"],["ОЗУ:            {0} ГБ, планок {1} из {2} слотов","RAM:            {0} GB, {2} slotdan {1} ta modul","RAM:            {0} GB, {1} sticks of {2} slots"],["{0} ГБ {1} МГц {2} {3}","{0} GB {1} MGs {2} {3}","{0} GB {1} MHz {2} {3}"],["Видеокарта:     {0}, {1}, драйвер {2}","Videokarta:     {0}, {1}, drayver {2}","Graphics:       {0}, {1}, driver {2}"],["[ДИСКИ]","[DISKLAR]","[DISKS]"],["исправен","soz","healthy"],["ПРЕДУПРЕЖДЕНИЕ","OGOHLANTIRISH","WARNING"],["НЕИСПРАВЕН","NOSOZ","FAILING"],["{0} | {1} {2} | {3} | здоровье: {4}","{0} | {1} {2} | {3} | holati: {4}","{0} | {1} {2} | {3} | health: {4}"],["| износ {0}%","| eskirish {0}%","| wear {0}%"],["| наработка {0} ч","| ishlagan vaqti {0} soat","| power-on {0} h"],["| ошибки чтения: {0}","| o‘qish xatolari: {0}","| read errors: {0}"],["⚠ SMART предсказывает ОТКАЗ ДИСКА — срочно сделайте копию данных!","⚠ SMART DISK ISHDAN CHIQISHINI bashorat qilmoqda — darhol ma’lumotlardan nusxa oling!","⚠ SMART predicts DISK FAILURE — back up your data immediately!"],["{0}:  {1}  свободно {2} из {3} ({4}%)","{0}:  {1}  {3} dan {2} bo‘sh ({4}%)","{0}:  {1}  {2} free of {3} ({4}%)"],["[БАТАРЕЯ]","[BATAREYA]","[BATTERY]"],["Ёмкость: {0} из {1} мВт·ч по паспорту — износ {2}%","Sig‘im: pasport bo‘yicha {1} mVt·soatdan {0} — eskirish {2}%","Capacity: {0} of {1} mWh by design — wear {2}%"],["Циклов заряда: {0}","Zaryadlash sikllari: {0}","Charge cycles: {0}"],["[СЕТЬ]","[TARMOQ]","[NETWORK]"],["[ЗАЩИТА]","[HIMOYA]","[PROTECTION]"],["Антивирус: {0}","Antivirus: {0}","Antivirus: {0}"],["Защитник: защита {0}, базы от {1}","Himoyachi: himoya {0}, bazalar sanasi {1}","Defender: protection {0}, definitions from {1}"],["включена","yoqilgan","on"],["ВЫКЛЮЧЕНА","O‘CHIRILGAN","OFF"],["[СБОИ]","[NOSOZLIKLAR]","[CRASHES]"],["[УСТАНОВЛЕННЫЕ ПРОГРАММЫ]","[O‘RNATILGAN DASTURLAR]","[INSTALLED PROGRAMS]"],["Полный отчёт (со списком программ) сохранён: {0}","To‘liq hisobot (dasturlar ro‘yxati bilan) saqlandi: {0}","Full report (with the list of programs) saved: {0}"],["БОЛЬШИЕ ФАЙЛЫ И ПАПКИ: {0}","KATTA FAYLLAR VA PAPKALAR: {0}","LARGE FILES AND FOLDERS: {0}"],["Папка не найдена.","Papka topilmadi.","Folder not found."],["просмотрено файлов: {0}...","ko‘rib chiqilgan fayllar: {0}...","files scanned: {0}..."],["Просмотрено файлов: {0}, общий объём: {1}","Ko‘rib chiqilgan fayllar: {0}, umumiy hajm: {1}","Files scanned: {0}, total size: {1}"],["Файл гибернации hiberfil.sys занимает {0} — его можно убрать кнопкой «Отключить гибернацию».","hiberfil.sys gibernatsiya fayli {0} egallaydi — uni «Gibernatsiyani o‘chirish» tugmasi bilan olib tashlash mumkin.","The hiberfil.sys hibernation file takes {0} — you can remove it with the «Turn off hibernation» button."],["{0} — системный путь, удалять не буду","{0} — tizim yo‘li, o‘chirmayman","{0} — system path, will not delete"],["✔ в корзине: {0}","✔ savatda: {0}","✔ in Recycle Bin: {0}"],["не удалось удалить {0} — {1}","{0} ni o‘chirib bo‘lmadi — {1}","could not delete {0} — {1}"],["Гибернация отключена, hiberfil.sys удалён. (Вернуть: powercfg -h on)","Gibernatsiya o‘chirildi, hiberfil.sys o‘chirildi. (Qaytarish: powercfg -h on)","Hibernation turned off, hiberfil.sys deleted. (To restore: powercfg -h on)"],["БЭКАП ДРАЙВЕРОВ","DRAYVERLAR ZAXIRASI","DRIVER BACKUP"],["Сохраняю сторонние драйверы в {0} ...","Uchinchi tomon drayverlari {0} ga saqlanmoqda ...","Saving third-party drivers to {0} ..."],["Готово: драйверов {0}, объём {1}.","Tayyor: drayverlar {0}, hajmi {1}.","Done: {0} drivers, size {1}."],["После переустановки Windows: этот раздел → «Установить драйверы из папки».","Windowsni qayta o‘rnatgandan keyin: shu bo‘lim → «Papkadan drayverlarni o‘rnatish».","After reinstalling Windows: this section → «Install drivers from a folder»."],["УСТАНОВКА ДРАЙВЕРОВ","DRAYVERLARNI O‘RNATISH","INSTALLING DRIVERS"],["Устанавливаю драйверы из {0} ...","Drayverlar {0} dan o‘rnatilmoqda ...","Installing drivers from {0} ..."],["Готово. Некоторым устройствам может понадобиться перезагрузка.","Tayyor. Ba’zi qurilmalar qayta yuklashni talab qilishi mumkin.","Done. Some devices may need a restart."],["ПАРОЛИ WI-FI","WI-FI PAROLLARI","WI-FI PASSWORDS"],["(без пароля)","(parolsiz)","(no password)"],["(корпоративная сеть / нет сохранённого пароля)","(korporativ tarmoq / saqlangan parol yo‘q)","(corporate network / no saved password)"],["Сохранённых сетей: {0}.","Saqlangan tarmoqlar: {0}.","Saved networks: {0}."],["Сохранённых Wi-Fi сетей нет (или на компьютере нет Wi-Fi).","Saqlangan Wi-Fi tarmoqlari yo‘q (yoki kompyuterda Wi-Fi yo‘q).","No saved Wi-Fi networks (or this computer has no Wi-Fi)."],["Подождите — ещё выполняется предыдущая операция (см. внизу окна).","Kuting — oldingi amal hali bajarilmoqda (oyna pastiga qarang).","Please wait — the previous operation is still running (see the bottom of the window)."],["Выберите задачу слева или нажмите «Быстрая проверка». Всё, что утилита удаляет или меняет, сохраняется — вернуть можно в разделе «Карантин и откат».","Chapdan vazifani tanlang yoki «Tezkor tekshiruv»ni bosing. Utilita o‘chirgan yoki o‘zgartirgan hamma narsa saqlanadi — «Karantin va qaytarish» bo‘limida qaytarish mumkin.","Pick a task on the left or press «Quick check». Everything the utility deletes or changes is saved — you can undo it in «Quarantine & undo»."],["Удаляет временные файлы и кэш, которые копятся годами и занимают гигабайты. Безопасно: личные данные не трогаются.","Yillar davomida to‘planib gigabaytlarni egallaydigan vaqtinchalik fayllar va keshni o‘chiradi. Xavfsiz: shaxsiy ma’lumotlarga tegilmaydi.","Deletes temporary files and cache that pile up for years and take gigabytes. Safe: personal data is not touched."],["Проверяет все места, откуда запускаются вирусы и рекламный мусор: автозапуск, задачи, службы, скрытые WMI-подписки, hosts, прокси, политики браузеров, ярлыки.","Viruslar va reklama axlati ishga tushadigan barcha joylarni tekshiradi: avtoyuklash, vazifalar, xizmatlar, yashirin WMI-obunalar, hosts, proksi, brauzer siyosatlari, yorliqlar.","Checks every place viruses and adware start from: autorun, tasks, services, hidden WMI subscriptions, hosts, proxy, browser policies, shortcuts."],["Показывает, что сейчас грузит процессор и память, и находит майнеры и программы, которые выдают себя за системные.","Hozir protsessor va xotirani nima yuklayotganini ko‘rsatadi, maynerlarni va o‘zini tizim dasturi qilib ko‘rsatadigan dasturlarni topadi.","Shows what is loading the CPU and memory right now and finds miners and programs pretending to be system ones."],["Запускает встроенный антивирус Windows с обновлением баз.","O‘rnatilgan Windows antivirusini bazalarni yangilab ishga tushiradi.","Runs the built-in Windows antivirus with a definitions update."],["Убирает «ярлыковый вирус» и возвращает спрятанные файлы.","«Yorliq virusi»ni olib tashlaydi va yashirilgan fayllarni qaytaradi.","Removes the «shortcut virus» and brings back hidden files."],["Список всех расширений во всех браузерах и профилях. Рекламные и шпионские можно удалить.","Barcha brauzer va profillardagi kengaytmalar ro‘yxati. Reklama va josuslik kengaytmalarini o‘chirish mumkin.","A list of all extensions in all browsers and profiles. Adware and spyware ones can be removed."],["Починка повреждённых системных файлов и проверка диска встроенными средствами Windows.","Windowsning o‘rnatilgan vositalari bilan shikastlangan tizim fayllarini tuzatish va diskni tekshirish.","Repairs damaged system files and checks the disk with built-in Windows tools."],["Возвращает то, что вирусы блокируют, чтобы их не могли удалить.","Viruslar o‘zlarini o‘chirib bo‘lmasligi uchun bloklaydigan narsalarni qaytaradi.","Restores what viruses block so they can’t be removed."],["Лечит ситуацию «интернет подключён, а сайты не открываются».","«Internet ulangan, lekin saytlar ochilmayapti» holatini davolaydi.","Fixes «internet connected but sites won’t open»."],["Создание «снимка» системы перед рискованными изменениями и откат к нему.","Xavfli o‘zgarishlardan oldin tizim «surati»ni yaratish va unga qaytish.","Create a system «snapshot» before risky changes and roll back to it."],["Всё, что запускается вместе с Windows. Чем меньше — тем быстрее включается компьютер.","Windows bilan birga ishga tushadigan hamma narsa. Qancha kam bo‘lsa — kompyuter shuncha tez yoqiladi.","Everything that starts with Windows. The less there is, the faster the computer boots."],["Отключает рекламу, слежку и лишние фоновые функции Windows. Всё обратимо.","Windowsning reklamasi, kuzatuvi va ortiqcha fon funksiyalarini o‘chiradi. Hammasi qaytariladi.","Turns off Windows ads, tracking and unnecessary background features. Fully reversible."],["Полная информация о железе и системе в одном текстовом файле.","Apparat va tizim haqida to‘liq ma’lumot bitta matn faylida.","Full hardware and system information in one text file."],["Находит папки и файлы, которые занимают больше всего места.","Eng ko‘p joy egallaydigan papka va fayllarni topadi.","Finds the folders and files that take up the most space."],["Разбор синих экранов и внезапных выключений: что случилось, почему и как вылечить.","Ko‘k ekranlar va kutilmagan o‘chishlar tahlili: nima bo‘ldi, nega va qanday davolash.","Analysis of blue screens and unexpected shutdowns: what happened, why and how to fix it."],["Бэкап драйверов перед переустановкой Windows и установка их обратно.","Windowsni qayta o‘rnatishdan oldin drayverlar zaxirasi va ularni qayta o‘rnatish.","Back up drivers before reinstalling Windows and install them back."],["Пароли всех сетей, к которым подключался этот компьютер.","Bu kompyuter ulangan barcha tarmoqlar parollari.","Passwords of all networks this computer has connected to."],["Переименование ПК и пользователя","Kompyuter va foydalanuvchini qayta nomlash","Rename PC and user"],["Меняет имя компьютера и имя пользователя с папкой профиля на латиницу — лечит программы, которые не работают из-за кириллицы в пути C:\\Users\\Иван.","Kompyuter nomini va foydalanuvchi nomini profil papkasi bilan birga lotinchaga o‘zgartiradi — C:\\Users\\Иван yo‘lidagi kirill harflari sababli ishlamaydigan dasturlarni davolaydi.","Changes the computer name and user name with the profile folder to Latin — fixes programs that fail because of Cyrillic in the path C:\\Users\\Иван."],["История всех изменений утилиты. Любое действие можно отменить.","Utilitaning barcha o‘zgarishlari tarixi. Istalgan amalni bekor qilish mumkin.","History of all changes made by the utility. Any action can be undone."],["Что делает каждый раздел.","Har bir bo‘lim nima qiladi.","What each section does."],["{0}  •  сборка {1}  •  пользователь {2}","{0}  •  yig‘ma {1}  •  foydalanuvchi {2}","{0}  •  build {1}  •  user {2}"],["Диск {0}","{0} disk","Drive {0}"],["{0} свободно","{0} bo‘sh","{0} free"],["занято {0}% из {1}","{1} dan {0}% band","{0}% used of {1}"],["{0}% занято","{0}% band","{0}% used"],["{0} из {1} ГБ","{1} GB dan {0}","{0} of {1} GB"],["Включена","Yoqilgan","On"],["Защитник, базы от {0}","Himoyachi, bazalar sanasi {0}","Defender, definitions from {0}"],["Выключена","O‘chirilgan","Off"],["Защитник отключён — см. «Разблокировку»","Himoyachi o‘chirilgan — «Blokdan chiqarish»ga qarang","Defender is off — see «Unblock»"],["Сторонняя","Uchinchi tomon","Third-party"],["Защитник не используется","Himoyachi ishlatilmayapti","Defender is not in use"],["В имени компьютера или папке пользователя есть кириллица — из-за этого некоторые программы не запускаются. Исправить: раздел «Переименование ПК».","Kompyuter nomida yoki foydalanuvchi papkasida kirill harflari bor — shu sababli ba’zi dasturlar ishga tushmaydi. Tuzatish: «Kompyuterni qayta nomlash» bo‘limi.","There is Cyrillic in the computer name or user folder — because of this some programs won’t start. Fix: the «Rename PC» section."],["Подозрительно","Shubhali","Suspicious"],["УГРОЗА","TAHDID","THREAT"],["Норма","Normal","Normal"],["Имя компьютера:  {0}","Kompyuter nomi:  {0}","Computer name:  {0}"],["⚠ кириллица","⚠ kirill harflari","⚠ Cyrillic"],["Пользователь:  {0}   папка: {1}","Foydalanuvchi:  {0}   papka: {1}","User:  {0}   folder: {1}"],["[учётка Microsoft]","[Microsoft hisobi]","[Microsoft account]"],["Компьютер в домене — переименование отсюда недоступно.","Kompyuter domenda — bu yerdan qayta nomlab bo‘lmaydi.","The computer is in a domain — renaming from here is not available."],["⚠ Найдено незавершённое переименование. Если второй этап не прошёл — нажмите «Отменить незавершённое».","⚠ Tugallanmagan qayta nomlash topildi. Agar ikkinchi bosqich o‘tmagan bo‘lsa — «Tugallanmaganini bekor qilish»ni bosing.","⚠ An unfinished rename was found. If stage two didn’t complete, press «Cancel unfinished»."],["(не менять пользователя)","(foydalanuvchini o‘zgartirmaslik)","(don’t change the user)"],["Точек восстановления нет. Нажмите «Создать точку» — защита системы включится автоматически.","Tiklash nuqtalari yo‘q. «Nuqta yaratish»ni bosing — tizim himoyasi avtomatik yoqiladi.","No restore points. Press «Create point» — system protection will be turned on automatically."],["Автозагрузка: найдено программ {0}, включено {1}.","Avtoyuklash: dasturlar topildi {0}, yoqilgan {1}.","Startup: {0} programs found, {1} enabled."],["Всё спокойно","Hammasi tinch","All quiet"],["Синих экранов, внезапных выключений, аппаратных ошибок и ошибок диска не найдено. Если компьютер всё равно сам перезагружается — проверьте температуру и блок питания.","Ko‘k ekranlar, kutilmagan o‘chishlar, apparat va disk xatolari topilmadi. Agar kompyuter baribir o‘zi qayta yuklansa — harorat va quvvat blokini tekshiring.","No blue screens, unexpected shutdowns, hardware or disk errors found. If the computer still restarts by itself, check temperatures and the power supply."],["Найдено синих экранов: {0}","Topilgan ko‘k ekranlar: {0}","Blue screens found: {0}"],["Разных ошибок: {0}. Ниже по каждой — что случилось, почему и как вылечить. Начинайте с самой свежей.","Turli xatolar: {0}. Quyida har biri bo‘yicha — nima bo‘ldi, nega va qanday davolash. Eng yangisidan boshlang.","Different errors: {0}. Below for each: what happened, why and how to fix it. Start with the most recent."],["Синих экранов нет, но есть сбои","Ko‘k ekranlar yo‘q, lekin nosozliklar bor","No blue screens, but there are failures"],["Ниже — что найдено и что с этим делать.","Quyida — nima topilgani va u bilan nima qilish kerakligi.","Below is what was found and what to do about it."],["код","kod","code"],["раз","marta","time"],["раза","marta","times"],["{0} {1} · последний {2}","{0} marta · oxirgisi {2}","{0}× · last {2}"],["Параметры:","Parametrlar:","Parameters:"],["Дамп: {0}","Damp: {0}","Dump: {0}"],["Внезапные выключения без синего экрана","Ko‘k ekransiz kutilmagan o‘chishlar","Unexpected shutdowns without a blue screen"],["{0} за 30 дней","30 kunda {0}","{0} in 30 days"],["Компьютер выключился или перезагрузился без нормального завершения работы. Синего экрана либо не было, либо он не успел записаться.","Kompyuter ishni normal yakunlamasdan o‘chdi yoki qayta yuklandi. Ko‘k ekran yo bo‘lmagan, yoki yozilib ulgurmagan.","The computer turned off or restarted without a normal shutdown. Either there was no blue screen or it didn’t get recorded."],["пропадание питания или плохой контакт кабеля, перегрев, слабый или неисправный блок питания, изношенная батарея ноутбука, зависание и выключение кнопкой, функция «Быстрый запуск».","quvvat uzilishi yoki kabel kontakti yomonligi, qizib ketish, kuchsiz yoki nosoz quvvat bloki, eskirgan noutbuk batareyasi, qotib qolish va tugma bilan o‘chirish, «Tez ishga tushirish» funksiyasi.","power loss or a bad cable contact, overheating, a weak or faulty power supply, a worn laptop battery, freezing and turning off with the button, the «Fast startup» feature."],["Если выключали кнопкой из-за зависания — это нормально, ищите причину зависаний.","Agar qotib qolgani uchun tugma bilan o‘chirgan bo‘lsangiz — bu normal, qotish sababini qidiring.","If you turned it off with the button because it froze, that’s normal — look for the cause of the freezes."],["Проверьте температуру процессора и видеокарты под нагрузкой, почистите от пыли.","Yuklama ostida protsessor va videokarta haroratini tekshiring, changdan tozalang.","Check CPU and GPU temperatures under load, clean out the dust."],["Для ноутбука — посмотрите износ батареи в «Отчёте о компьютере».","Noutbuk uchun — «Kompyuter hisoboti»da batareya eskirishini ko‘ring.","For a laptop, check battery wear in the «Computer report»."],["Для ПК — проверьте блок питания и розетку/удлинитель, при возможности подключите через ИБП.","Kompyuter uchun — quvvat bloki va rozetka/uzaytirgichni tekshiring, imkon bo‘lsa UPS orqali ulang.","For a desktop PC, check the power supply and the outlet/extension cord, connect via a UPS if possible."],["Аппаратные ошибки","Apparat xatolari","Hardware errors"],["Железо компьютера (процессор, память, шина PCIe) сообщило об ошибках. Даже если синих экранов нет — это тревожный признак.","Kompyuter apparati (protsessor, xotira, PCIe shinasi) xatolar haqida xabar berdi. Ko‘k ekranlar bo‘lmasa ham — bu xavotirli belgi.","The computer hardware (processor, memory, PCIe bus) reported errors. Even without blue screens this is a warning sign."],["перегрев, разгон процессора или памяти (XMP), нестабильное питание, устаревший BIOS, начинающаяся неисправность.","qizib ketish, protsessor yoki xotirani tezlashtirish (XMP), beqaror quvvat, eskirgan BIOS, boshlanayotgan nosozlik.","overheating, CPU or memory overclocking (XMP), unstable power, an outdated BIOS, a developing fault."],["Сбросьте настройки BIOS по умолчанию (отключите разгон и XMP).","BIOS sozlamalarini standart holatga qaytaring (tezlashtirish va XMPni o‘chiring).","Reset BIOS settings to defaults (disable overclocking and XMP)."],["Обновите BIOS и драйвер чипсета с сайта производителя.","BIOS va chipset drayverini ishlab chiqaruvchi saytidan yangilang.","Update the BIOS and chipset driver from the manufacturer’s website."],["Ошибки диска","Disk xatolari","Disk errors"],["Windows не смогла прочитать или записать данные на диск, либо нашла повреждения файловой системы.","Windows diskka ma’lumot o‘qiy yoki yoza olmadi yoxud fayl tizimi shikastlanganini topdi.","Windows could not read or write data on the disk, or found file system damage."],["изношенный или умирающий диск/SSD, плохой кабель SATA, внезапные выключения, ошибки файловой системы.","eskirgan yoki ishdan chiqayotgan disk/SSD, yomon SATA kabeli, kutilmagan o‘chishlar, fayl tizimi xatolari.","a worn or dying disk/SSD, a bad SATA cable, unexpected shutdowns, file system errors."],["СРОЧНО сделайте копию важных файлов — диск может отказать.","Muhim fayllardan SHOSHILINCH nusxa oling — disk ishdan chiqishi mumkin.","URGENTLY back up important files — the disk may fail."],["Посмотрите здоровье диска в «Отчёте о компьютере».","«Kompyuter hisoboti»da disk holatini ko‘ring.","Check disk health in the «Computer report»."],["Видеокарта: {0}. Скачайте свежий драйвер с открывшегося сайта и установите его.","Videokarta: {0}. Ochilgan saytdan yangi drayverni yuklab oling va o‘rnating.","Graphics card: {0}. Download a fresh driver from the opened website and install it."],["Откроется сайт BlueScreenView (бесплатно, без установки). Скачайте, запустите — драйвер-виновник подсвечен красным в нижней части окна.","BlueScreenView sayti ochiladi (bepul, o‘rnatishsiz). Yuklab oling, ishga tushiring — aybdor drayver oynaning pastki qismida qizil bilan belgilangan.","The BlueScreenView website will open (free, no install). Download and run it — the culprit driver is highlighted in red in the lower part of the window."],["Найдите устройство из подсказки, правый клик → «Обновить драйвер» или «Свойства → Драйвер → Откатить».","Maslahatdagi qurilmani toping, sichqonchaning o‘ng tugmasi → «Drayverni yangilash» yoki «Xususiyatlar → Drayver → Orqaga qaytarish».","Find the device from the hint, right-click → «Update driver» or «Properties → Driver → Roll Back»."],["Выберите «Выполнить перезагрузку и проверку». Проверка идёт ~15 минут, результат покажется после входа в Windows.","«Qayta yuklash va tekshirish»ni tanlang. Tekshiruv ~15 daqiqa davom etadi, natija Windowsga kirgandan keyin ko‘rinadi.","Choose «Restart now and check for problems». The test takes ~15 minutes, the result appears after you sign in to Windows."],["Установите все обновления, включая «Необязательные обновления» → драйверы.","Barcha yangilanishlarni o‘rnating, jumladan «Ixtiyoriy yangilanishlar» → drayverlar.","Install all updates, including «Optional updates» → drivers."],["Запустить восстановление системных файлов?","Tizim fayllarini tiklash boshlansinmi?","Start system file repair?"],["Откроется отдельное окно, 15–40 минут.","Alohida oyna ochiladi, 15–40 daqiqa.","A separate window will open, 15–40 minutes."],["Включить автоматический выбор размера файла подкачки? Применится после перезагрузки.","Sahifalash fayli hajmini avtomatik tanlash yoqilsinmi? Qayta yuklangandan keyin qo‘llanadi.","Turn on automatic page file sizing? Applies after a restart."],["Готово. Перезагрузите компьютер.","Tayyor. Kompyuterni qayta yuklang.","Done. Restart the computer."],["Отключить «Быстрый запуск»?","«Tez ishga tushirish» o‘chirilsinmi?","Turn off «Fast startup»?"],["Компьютер будет включаться на пару секунд дольше, зато исчезнут сбои при выключении и выходе из сна.","Kompyuter bir-ikki soniya sekinroq yoqiladi, lekin o‘chirish va uyqudan chiqishdagi nosozliklar yo‘qoladi.","The computer will boot a couple of seconds slower, but failures on shutdown and wake-up will go away."],["Быстрый запуск отключён. Вернуть — «Карантин и откат».","Tez ishga tushirish o‘chirildi. Qaytarish — «Karantin va qaytarish».","Fast startup turned off. To undo — «Quarantine & undo»."],["Отключить энергосбережение PCI Express и USB в текущей схеме питания?","Joriy quvvat sxemasida PCI Express va USB energiya tejash o‘chirilsinmi?","Turn off PCI Express and USB power saving in the current power plan?"],["Часто лечит DRIVER_POWER_STATE_FAILURE. Ноутбук от батареи проработает чуть меньше.","Ko‘pincha DRIVER_POWER_STATE_FAILURE ni davolaydi. Noutbuk batareyadan sal kamroq ishlaydi.","Often fixes DRIVER_POWER_STATE_FAILURE. A laptop will last slightly less on battery."],["Готово. Вернуть: Панель управления → Электропитание → «Восстановить параметры по умолчанию».","Tayyor. Qaytarish: Boshqaruv paneli → Quvvat → «Standart parametrlarni tiklash».","Done. To undo: Control Panel → Power Options → «Restore default settings»."],["Отключить проверку драйверов (Driver Verifier)? Нужна перезагрузка.","Drayverlarni tekshirish (Driver Verifier) o‘chirilsinmi? Qayta yuklash kerak.","Turn off driver verification (Driver Verifier)? A restart is required."],["Проверка драйверов отключена. Перезагрузите компьютер.","Drayverlarni tekshirish o‘chirildi. Kompyuterni qayta yuklang.","Driver verification turned off. Restart the computer."],["Увеличить время ожидания ответа видеокарты с 2 до 8 секунд?","Videokarta javobini kutish vaqti 2 dan 8 soniyaga oshirilsinmi?","Increase the graphics card response timeout from 2 to 8 seconds?"],["Помогает при VIDEO_TDR_FAILURE, если карта исправна, но иногда «задумывается».","Karta soz bo‘lsa-yu, ba’zan «o‘ylanib qolsa», VIDEO_TDR_FAILURE da yordam beradi.","Helps with VIDEO_TDR_FAILURE when the card is healthy but sometimes «hesitates»."],["Готово, применится после перезагрузки. Вернуть — «Карантин и откат».","Tayyor, qayta yuklangandan keyin qo‘llanadi. Qaytarish — «Karantin va qaytarish».","Done, applies after a restart. To undo — «Quarantine & undo»."],["{0} синий экран причина решение","{0} ko‘k ekran sababi yechimi","{0} blue screen cause fix"],["Быстрая проверка: процессы, угрозы, очистка...","Tezkor tekshiruv: jarayonlar, tahdidlar, tozalash...","Quick check: processes, threats, cleanup..."],["Найдено подозрительных объектов в автозапуске: {0}, подозрительных процессов: {1}.","Avtoyuklashda shubhali obyektlar topildi: {0}, shubhali jarayonlar: {1}.","Suspicious autorun items found: {0}, suspicious processes: {1}."],["Красные строки уже отмечены — нажмите «Обезвредить отмеченное». Процессы — в разделе «Процессы и майнеры».","Qizil qatorlar allaqachon belgilangan — «Belgilanganlarni zararsizlantirish»ni bosing. Jarayonlar — «Jarayonlar va maynerlar» bo‘limida.","Red rows are already checked — press «Neutralize selected». Processes are in «Processes & miners»."],["Угроз не найдено, мусор почищен. 👍","Tahdidlar topilmadi, axlat tozalandi. 👍","No threats found, junk cleaned. 👍"],["Очистка...","Tozalash...","Cleaning..."],["Очистка завершена. Результат — в журнале.","Tozalash yakunlandi. Natija — jurnalda.","Cleanup finished. Results are in the log."],["Поиск угроз...","Tahdidlar qidirilmoqda...","Scanning for threats..."],["Отметьте галочками, что обезвредить.","Zararsizlantiriladiganlarni belgilang.","Check what to neutralize."],["Обезвредить отмеченное ({0})?","Belgilanganlar zararsizlantirilsinmi ({0})?","Neutralize selected ({0})?"],["Всё будет сохранено в карантин — вернуть можно в разделе «Карантин и откат».","Hammasi karantinga saqlanadi — «Karantin va qaytarish» bo‘limida qaytarish mumkin.","Everything will be saved to quarantine — you can undo it in «Quarantine & undo»."],["Обезвреживание...","Zararsizlantirilmoqda...","Neutralizing..."],["Готово. Рекомендуется перезагрузить компьютер.","Tayyor. Kompyuterni qayta yuklash tavsiya etiladi.","Done. Restarting the computer is recommended."],["Анализ процессов...","Jarayonlar tahlil qilinmoqda...","Analyzing processes..."],["Отметьте процессы галочками.","Jarayonlarni belgilang.","Check the processes."],["Завершить: {0}?","Tugatilsinmi: {0}?","End: {0}?"],["Файлы подозрительных программ из пользовательских папок уйдут в карантин.","Foydalanuvchi papkalaridagi shubhali dasturlar fayllari karantinga yuboriladi.","Files of suspicious programs from user folders will go to quarantine."],["Завершение процессов...","Jarayonlar tugatilmoqda...","Ending processes..."],["Быстрая проверка Защитником...","Himoyachi bilan tezkor tekshiruv...","Defender quick scan..."],["Проверка Защитником завершена. Результат — в журнале.","Himoyachi tekshiruvi yakunlandi. Natija — jurnalda.","Defender scan finished. Results are in the log."],["Полная проверка Защитником (долго)...","Himoyachi bilan to‘liq tekshiruv (uzoq)...","Defender full scan (long)..."],["Полная проверка завершена. Результат — в журнале.","To‘liq tekshiruv yakunlandi. Natija — jurnalda.","Full scan finished. Results are in the log."],["Компьютер перезагрузится примерно через минуту и проверится до запуска Windows (около 15 минут).","Kompyuter taxminan bir daqiqadan keyin qayta yuklanadi va Windows ishga tushishidan oldin tekshiriladi (taxminan 15 daqiqa).","The computer will restart in about a minute and be scanned before Windows starts (about 15 minutes)."],["Сохраните открытые документы. Продолжить?","Ochiq hujjatlarni saqlang. Davom etilsinmi?","Save open documents. Continue?"],["Автономная проверка запланирована, скоро перезагрузка.","Avtonom tekshiruv rejalashtirildi, tez orada qayta yuklanadi.","Offline scan scheduled, restarting soon."],["Вставьте флешку и нажмите «Обновить».","Fleshkani ulang va «Yangilash»ni bosing.","Insert the USB drive and press «Refresh»."],["Лечение {0}...","{0} davolanmoqda...","Curing {0}..."],["Готово. Подробности — в журнале. Откройте флешку и проверьте файлы.","Tayyor. Tafsilotlar — jurnalda. Fleshkani ochib, fayllarni tekshiring.","Done. Details are in the log. Open the USB drive and check the files."],["Поиск расширений...","Kengaytmalar qidirilmoqda...","Searching for extensions..."],["Отметьте расширения галочками.","Kengaytmalarni belgilang.","Check the extensions."],["Удалить расширения ({0})? Браузеры будут закрыты.","Kengaytmalar o‘chirilsinmi ({0})? Brauzerlar yopiladi.","Remove extensions ({0})? Browsers will be closed."],["Расширения сохранятся в карантин.","Kengaytmalar karantinga saqlanadi.","Extensions will be saved to quarantine."],["Удаление расширений...","Kengaytmalar o‘chirilmoqda...","Removing extensions..."],["Откроется отдельное окно, это займёт 15–40 минут.","Alohida oyna ochiladi, bu 15–40 daqiqa davom etadi.","A separate window will open, it takes 15–40 minutes."],["Разблокировка...","Blokdan chiqarilmoqda...","Unblocking..."],["Готово. Изменения применятся после перезахода в систему или перезагрузки.","Tayyor. O‘zgarishlar tizimga qayta kirgandan yoki qayta yuklagandan keyin qo‘llanadi.","Done. Changes apply after signing in again or restarting."],["Сбросить настройки сети?","Tarmoq sozlamalari tiklansinmi?","Reset network settings?"],["Прокси будет отключён (VPN-прокси потом включите заново).","Proksi o‘chiriladi (VPN-proksini keyin qayta yoqing).","The proxy will be turned off (turn your VPN proxy back on afterwards)."],["Сброс сети...","Tarmoq tiklanmoqda...","Resetting network..."],["Готово.","Tayyor.","Done."],["Создание точки восстановления...","Tiklash nuqtasi yaratilmoqda...","Creating a restore point..."],["«{0}» снова будет запускаться вместе с Windows.","«{0}» yana Windows bilan birga ishga tushadi.","«{0}» will start with Windows again."],["«{0}» больше не будет запускаться вместе с Windows.","«{0}» endi Windows bilan birga ishga tushmaydi.","«{0}» will no longer start with Windows."],["Отметьте хотя бы один пункт.","Kamida bitta bandni belgilang.","Check at least one item."],["Применяю настройки...","Sozlamalar qo‘llanmoqda...","Applying settings..."],["Готово. Перезагрузите компьютер, чтобы всё применилось.","Tayyor. Hammasi qo‘llanishi uchun kompyuterni qayta yuklang.","Done. Restart the computer for everything to apply."],["Формирую отчёт...","Hisobot tuzilmoqda...","Creating the report..."],["Сканирую {0} (может занять пару минут)...","{0} skanerlanmoqda (bir-ikki daqiqa olishi mumkin)...","Scanning {0} (may take a couple of minutes)..."],["Папка","Papka","Folder"],["Файл","Fayl","File"],["Выделите строку или поставьте галочку.","Qatorni belgilang yoki belgi qo‘ying.","Select a row or check a box."],["Отметьте галочками, что удалить.","O‘chiriladiganlarni belgilang.","Check what to delete."],["Удалить в корзину:","Savatga o‘chirish:","Delete to Recycle Bin:"],["Убедитесь, что это не нужные вам файлы!","Bu sizga kerakli fayllar emasligiga ishonch hosil qiling!","Make sure these are not files you need!"],["Удаление в корзину...","Savatga o‘chirilmoqda...","Deleting to Recycle Bin..."],["Отключить гибернацию?","Gibernatsiya o‘chirilsinmi?","Turn off hibernation?"],["Файл hiberfil.sys (обычно несколько ГБ) удалится. Режим гибернации и «быстрый запуск» перестанут работать — компьютер будет включаться чуть дольше.","hiberfil.sys fayli (odatda bir necha GB) o‘chiriladi. Gibernatsiya va «tez ishga tushirish» ishlamay qoladi — kompyuter sal sekinroq yoqiladi.","The hiberfil.sys file (usually several GB) will be deleted. Hibernation and «fast startup» will stop working — the computer will boot a bit slower."],["Анализ сбоев...","Nosozliklar tahlil qilinmoqda...","Analyzing crashes..."],["Куда сохранить драйверы (лучше на флешку)","Drayverlarni qayerga saqlash kerak (yaxshisi fleshkaga)","Where to save drivers (preferably a USB drive)"],["Сохранение драйверов...","Drayverlar saqlanmoqda...","Saving drivers..."],["Драйверы сохранены. Папка открыта в проводнике.","Drayverlar saqlandi. Papka Explorer’da ochildi.","Drivers saved. The folder is open in Explorer."],["Папка с сохранёнными драйверами","Saqlangan drayverlar papkasi","Folder with saved drivers"],["Установка драйверов...","Drayverlar o‘rnatilmoqda...","Installing drivers..."],["Установка завершена. Возможно, понадобится перезагрузка.","O‘rnatish yakunlandi. Qayta yuklash kerak bo‘lishi mumkin.","Installation finished. A restart may be needed."],["Читаю сохранённые сети...","Saqlangan tarmoqlar o‘qilmoqda...","Reading saved networks..."],["Сначала нажмите «Показать пароли».","Avval «Parollarni ko‘rsatish»ni bosing.","First press «Show passwords»."],["Пароли Wi-Fi — {0} — {1}","Wi-Fi parollari — {0} — {1}","Wi-Fi passwords — {0} — {1}"],["Сохранено: {0} (файл содержит пароли открытым текстом — не оставляйте его где попало)","Saqlandi: {0} (faylda parollar ochiq matnda — uni qayerda bo‘lsa qoldirmang)","Saved: {0} (the file contains passwords in plain text — don’t leave it lying around)"],["Есть незавершённое переименование — сначала нажмите «Отменить незавершённое».","Tugallanmagan qayta nomlash bor — avval «Tugallanmaganini bekor qilish»ni bosing.","There is an unfinished rename — first press «Cancel unfinished»."],["ПЛАН:","REJA:","PLAN:"],["• Компьютер: {0} → {1}","• Kompyuter: {0} → {1}","• Computer: {0} → {1}"],["• Учётка Microsoft: имя для входа (почта) не меняется","• Microsoft hisobi: kirish nomi (pochta) o‘zgarmaydi","• Microsoft account: the sign-in name (email) does not change"],["• Пользователь: {0} → {1}","• Foydalanuvchi: {0} → {1}","• User: {0} → {1}"],["• Папка: {0} → {1}","• Papka: {0} → {1}","• Folder: {0} → {1}"],["Компьютер перезагрузится ДВА раза. Не трогайте клавиатуру 2–5 минут. Сохраните документы.","Kompyuter IKKI marta qayta yuklanadi. 2–5 daqiqa klaviaturaga tegmang. Hujjatlarni saqlang.","The computer will restart TWICE. Don’t touch the keyboard for 2–5 minutes. Save your documents."],["⚠ Учётка «{0}» уже включена — её пароль будет заменён на случайный.","⚠ «{0}» hisobi allaqachon yoqilgan — uning paroli tasodifiy parolga almashtiriladi.","⚠ Account «{0}» is already enabled — its password will be replaced with a random one."],["Имя применится после перезагрузки.","Nom qayta yuklangandan keyin qo‘llanadi.","The name applies after a restart."],["Начать?","Boshlaymizmi?","Start?"],["Имя компьютера изменено. Перезагрузить сейчас?","Kompyuter nomi o‘zgartirildi. Hozir qayta yuklansinmi?","Computer name changed. Restart now?"],["Компьютер перезагрузится через 15 секунд. Дальше всё произойдёт само — после второй перезагрузки входите как обычно.","Kompyuter 15 soniyadan keyin qayta yuklanadi. Qolgani o‘zi bajariladi — ikkinchi qayta yuklashdan keyin odatdagidek kiring.","The computer will restart in 15 seconds. The rest happens by itself — after the second restart sign in as usual."],["Отменить незавершённое переименование (выключить автовход и Администратора)?","Tugallanmagan qayta nomlash bekor qilinsinmi (avtokirish va Administratorni o‘chirish)?","Cancel the unfinished rename (turn off auto sign-in and Administrator)?"],["Отметьте, что откатить.","Qaytariladiganlarni belgilang.","Check what to undo."],["Откатить отмеченные действия ({0})? Удалённые файлы и настройки вернутся.","Belgilangan amallar qaytarilsinmi ({0})? O‘chirilgan fayllar va sozlamalar qaytadi.","Undo selected actions ({0})? Deleted files and settings will come back."],["Откат...","Qaytarilmoqda...","Undoing..."],["Ещё выполняется операция. Всё равно закрыть?","Amal hali bajarilmoqda. Baribir yopilsinmi?","An operation is still running. Close anyway?"],["PocketCleaner запущен. Данные и отчёты: {0}","PocketCleaner ishga tushdi. Ma’lumotlar va hisobotlar: {0}","PocketCleaner started. Data and reports: {0}"],["Не удалось запустить интерфейс:","Interfeysni ishga tushirib bo‘lmadi:","Could not start the interface:"],["Подробности в логе: {0}","Tafsilotlar logda: {0}","Details in the log: {0}"],["здоровье: {0}","holati: {0}","health: {0}"],["износ {0}%","eskirish {0}%","wear {0}%"],["наработка {0} ч","ishlagan vaqti {0} soat","power-on {0} h"],["ошибки чтения: {0}","o‘qish xatolari: {0}","read errors: {0}"],["код {0}","kod {0}","code {0}"],["Параметры: {0}","Parametrlar: {0}","Parameters: {0}"],["Ошибка: {0}","Xato: {0}","Error: {0}"],["Ошибка интерфейса: {0}","Interfeys xatosi: {0}","Interface error: {0}"],["Не удалось создать точку: {0}","Nuqta yaratib bo‘lmadi: {0}","Could not create the point: {0}"],["Развернуть","Kengaytirish","Expand"],["Свернуть","Yig‘ish","Collapse"],["Язык","Til","Language"],["Точно узнать драйвер-виновник можно бесплатной программой BlueScreenView: она читает файлы дампов (папка Minidump, найдено: {0}) и подсвечивает драйвер, на котором упала система.","Aybdor drayverni bepul BlueScreenView dasturi bilan aniq bilish mumkin: u damp fayllarini o‘qiydi (Minidump papkasi, topildi: {0}) va tizim qaysi drayverda ishdan chiqqanini belgilab beradi.","You can find the exact culprit driver with the free BlueScreenView program: it reads the dump files (Minidump folder, found: {0}) and highlights the driver the system crashed on."],["Язык интерфейса","Interfeys tili","Interface language"],["Автономная (с перезагрузкой)","Avtonom (qayta yuklash bilan)","Offline (with restart)"],["БРАУЗЕР / ПРОФИЛЬ","BRAUZER / PROFIL","BROWSER / PROFILE"],["ВКЛ","YOQ","ON"],["ГДЕ","QAYERDA","WHERE"],["ДАТА","SANA","DATE"],["ЗАЩИТА","HIMOYA","SECURITY"],["ИЗМЕНЕНИЙ","O‘ZGARISHLAR","CHANGES"],["КОГДА","QACHON","WHEN"],["КОМАНДА","BUYRUQ","COMMAND"],["Новые имена (только латиница)","Yangi nomlar (faqat lotin harflarida)","New names (Latin letters only)"],["ОПИСАНИЕ","TAVSIF","DESCRIPTION"],["ОТКУДА","QAYERDAN","SOURCE"],["ПАМЯТЬ, МБ","XOTIRA, MB","MEMORY, MB"],["ПАРОЛЬ","PAROL","PASSWORD"],["ПОЛЬЗОВАТЕЛЬ","FOYDALANUVCHI","USER"],["ПОЧЕМУ","NEGA","WHY"],["ПОЧЕМУ ПОДОЗРИТЕЛЬНО","NEGA SHUBHALI","WHY SUSPICIOUS"],["ПРИЗНАКИ","BELGILAR","SIGNS"],["ПРОГРАММА","DASTUR","PROGRAM"],["ПРОЦЕСС","JARAYON","PROCESS"],["ПУТЬ","YO‘L","PATH"],["ПУТЬ К ФАЙЛУ","FAYL YO‘LI","FILE PATH"],["Починить системные файлы (DISM + SFC)","Tizim fayllarini tuzatish (DISM + SFC)","Repair system files (DISM + SFC)"],["РАЗМЕР","HAJM","SIZE"],["РАСШИРЕНИЕ","KENGAYTMA","EXTENSION"],["СЕТЬ","TARMOQ","NETWORK"],["СТАТУС","HOLAT","STATUS"],["ТИП","TUR","TYPE"],["УРОВЕНЬ","DARAJA","LEVEL"],["ЦП, %","CPU, %","CPU, %"],["ЧТО ДЕЛАЛИ","NIMA QILINGAN","WHAT WAS DONE"],["ЧТО ЗАПУСКАЕТСЯ","NIMA ISHGA TUSHADI","WHAT RUNS"],["синих экранов (всего в журнале)","ko‘k ekranlar (jurnalda jami)","blue screens (total in log)"],["━━━  {0}  ━━━","━━━  {0}  ━━━","━━━  {0}  ━━━"],["{0} / {1}","{0} / {1}","{0} / {1}"],["[{0}] {1}","[{0}] {1}","[{0}] {1}"],["браузер в режиме киоска (блокирует экран)","kiosk rejimidagi brauzer (ekranni bloklaydi)","browser in kiosk mode (locks the screen)"],["AutoIt-скрипт (так работает вирус-блокировщик браузера)","AutoIt-skript (brauzer-bloklovchi virus shunday ishlaydi)","AutoIt script (this is how the browser-locker virus works)"],["ярлык открывает браузер в режиме киоска","yorliq brauzerni kiosk rejimida ochadi","shortcut opens the browser in kiosk mode"],["остановлен процесс PID {0}","PID {0} jarayoni to‘xtatildi","stopped process PID {0}"],["ВИРУС, БЛОКИРУЮЩИЙ ЭКРАН БРАУЗЕРОМ","EKRANNI BRAUZER BILAN BLOKLAYDIGAN VIRUS","VIRUS THAT LOCKS THE SCREEN WITH A BROWSER"],["Сейчас открыт браузер в режиме киоска: {0}","Hozir kiosk rejimida brauzer ochiq: {0}","A browser is open in kiosk mode right now: {0}"],["Браузер в режиме киоска сейчас не запущен.","Hozir kiosk rejimidagi brauzer ishga tushmagan.","No browser is running in kiosk mode right now."],["Браузер в режиме киоска (сейчас)","Kiosk rejimidagi brauzer (hozir)","Browser in kiosk mode (now)"],["Запущенный процесс","Ishlayotgan jarayon","Running process"],["браузер принудительно открыт на весь экран — так вирус заставляет ввести пароль","brauzer majburan butun ekranga ochilgan — virus shu yo‘l bilan parol kiritishga majburlaydi","the browser is forced full-screen — this is how the virus makes you enter a password"],["Запускатель вируса","Virusni ishga tushiruvchi","Virus launcher"],["именно этот процесс открыл браузер в режиме киоска","aynan shu jarayon brauzerni kiosk rejimida ochgan","this exact process opened the browser in kiosk mode"],["Проверяю запущенные процессы...","Ishlayotgan jarayonlar tekshirilmoqda...","Checking running processes..."],["имя известного загрузчика Amadey","mashhur Amadey yuklovchisining nomi","name of the known Amadey loader"],["AutoIt-скрипт из пользовательской папки","foydalanuvchi papkasidagi AutoIt-skript","AutoIt script from a user folder"],["неподписанная программа из случайной папки в Temp (почерк Amadey)","Temp’dagi tasodifiy papkadan imzosiz dastur (Amadey uslubi)","unsigned program from a random folder in Temp (Amadey’s signature)"],["скомпилированный AutoIt-скрипт без подписи","imzosiz kompilyatsiya qilingan AutoIt-skript","unsigned compiled AutoIt script"],["Подозрительный процесс","Shubhali jarayon","Suspicious process"],["Проверяю автозапуск, планировщик и ярлыки...","Avtoyuklash, rejalashtiruvchi va yorliqlar tekshirilmoqda...","Checking autorun, Task Scheduler and shortcuts..."],["запускает вирус-блокировщик браузера","brauzer-bloklovchi virusni ishga tushiradi","launches the browser-locker virus"],["Ищу файлы AutoIt и загрузчика Amadey...","AutoIt va Amadey yuklovchisi fayllari qidirilmoqda...","Looking for AutoIt and Amadey loader files..."],["файл AutoIt-скрипта","AutoIt-skript fayli","AutoIt script file"],["неподписанная программа в папке со случайным именем (почерк Amadey)","tasodifiy nomli papkadagi imzosiz dastur (Amadey uslubi)","unsigned program in a randomly named folder (Amadey’s signature)"],["интерпретатор AutoIt в пользовательской папке","foydalanuvchi papkasidagi AutoIt interpretatori","AutoIt interpreter in a user folder"],["Файл вируса","Virus fayli","Virus file"],["Найдено следов вируса: {0}. Они отмечены — нажмите «Обезвредить отмеченное».","Virus izlari topildi: {0}. Ular belgilangan — «Belgilanganlarni zararsizlantirish»ni bosing.","Virus traces found: {0}. They are checked — press «Neutralize selected»."],["Следов вируса-блокировщика не найдено.","Bloklovchi virus izlari topilmadi.","No traces of the locker virus found."],["Защита от вируса-блокировщика включена: работает в фоне и после перезагрузки.","Bloklovchi virusdan himoya yoqildi: fonda va qayta yuklangandan keyin ham ishlaydi.","Protection against the locker virus is on: it runs in the background and after restarts."],["Не удалось включить защиту: {0}","Himoyani yoqib bo‘lmadi: {0}","Could not turn on protection: {0}"],["Защита от вируса-блокировщика выключена.","Bloklovchi virusdan himoya o‘chirildi.","Protection against the locker virus is off."],["Браузер-блокировщик","Brauzer-bloklovchi","Browser locker"],["Лечит вирус, который сам открывает Chrome или Edge на весь экран и блокирует рабочий стол, чтобы выманить пароль.","Chrome yoki Edge’ni o‘zi butun ekranga ochib, parolni qo‘lga kiritish uchun ish stolini bloklaydigan virusni davolaydi.","Removes the virus that opens Chrome or Edge full-screen by itself and locks the desktop to lure out your password."],["Браузер сам открывается?","Brauzer o‘zi ochilyaptimi?","Browser opens by itself?"],["Вирус блокирует экран — сюда","Virus ekranni bloklaydi — bu yerga","A virus locks the screen — go here"],["Не вводите пароль в окне браузера, которое открылось само на весь экран!","O‘zi butun ekranga ochilgan brauzer oynasiga parol kiritmang!","Don’t enter your password in a browser window that opened full-screen by itself!"],["Это вирус Amadey + StealC: он открывает Chrome или Edge в «режиме киоска» на странице входа Google и ждёт, пока вы введёте пароль, чтобы украсть его. Как выйти прямо сейчас: Ctrl+Shift+Esc → Диспетчер задач → браузер → «Снять задачу».","Bu Amadey + StealC virusi: u Chrome yoki Edge’ni Google’ga kirish sahifasida «kiosk rejimi»da ochadi va parolni o‘g‘irlash uchun uni kiritishingizni kutadi. Hozir qanday chiqish mumkin: Ctrl+Shift+Esc → Vazifalar dispetcheri → brauzer → «Vazifani bekor qilish».","This is the Amadey + StealC virus: it opens Chrome or Edge in «kiosk mode» on the Google sign-in page and waits for you to enter your password so it can steal it. How to get out right now: Ctrl+Shift+Esc → Task Manager → the browser → «End task»."],["Найти и удалить вирус","Virusni topish va o‘chirish","Find and remove the virus"],["Включить защиту","Himoyani yoqish","Turn on protection"],["Выключить защиту","Himoyani o‘chirish","Turn off protection"],["Журнал защиты","Himoya jurnali","Protection log"],["Защита работает в фоне даже без утилиты: если браузер снова откроется в режиме киоска, он закроется за 2 секунды, а запустивший его вирус будет остановлен.","Himoya utilitasiz ham fonda ishlaydi: brauzer yana kiosk rejimida ochilsa, u 2 soniyada yopiladi, uni ishga tushirgan virus esa to‘xtatiladi.","Protection runs in the background even without the utility: if the browser opens in kiosk mode again, it is closed within 2 seconds and the virus that launched it is stopped."],["Защита: работает","Himoya: ishlayapti","Protection: running"],["Защита: включена (запустится после перезагрузки)","Himoya: yoqilgan (qayta yuklangandan keyin ishga tushadi)","Protection: on (starts after a restart)"],["Защита: выключена","Himoya: o‘chirilgan","Protection: off"],["Ищу вирус-блокировщик...","Bloklovchi virus qidirilmoqda...","Looking for the locker virus..."],["Найдено следов вируса: {0}. Они уже отмечены — нажмите «Обезвредить отмеченное».","Virus izlari topildi: {0}. Ular allaqachon belgilangan — «Belgilanganlarni zararsizlantirish»ni bosing.","Virus traces found: {0}. They are already checked — press «Neutralize selected»."],["Следов вируса не найдено. Если браузер всё равно открывается сам — включите защиту и запустите полную проверку Защитником.","Virus izlari topilmadi. Agar brauzer baribir o‘zi ochilsa — himoyani yoqing va Himoyachi bilan to‘liq tekshiruvni ishga tushiring.","No virus traces found. If the browser still opens by itself, turn on protection and run a full Defender scan."],["ОБЯЗАТЕЛЬНО ПОСЛЕ ЛЕЧЕНИЯ:","DAVOLASHDAN KEYIN ALBATTA:","MUST DO AFTER CLEANUP:"],["1. С телефона смените пароль Google и включите двухэтапную проверку.","1. Telefondan Google parolini o‘zgartiring va ikki bosqichli tekshiruvni yoqing.","1. From your phone, change your Google password and turn on 2-Step Verification."],["2. В аккаунте Google проверьте «Устройства» и выйдите на всех чужих.","2. Google hisobida «Qurilmalar»ni tekshiring va barcha begona qurilmalardan chiqing.","2. In your Google account, check «Devices» and sign out of all unfamiliar ones."],["3. Смените пароли, сохранённые в браузере (почта, соцсети, банки).","3. Brauzerda saqlangan parollarni o‘zgartiring (pochta, ijtimoiy tarmoqlar, banklar).","3. Change passwords saved in the browser (email, social networks, banks)."],["4. Включите защиту и запустите полную проверку Защитником.","4. Himoyani yoqing va Himoyachi bilan to‘liq tekshiruvni ishga tushiring.","4. Turn on protection and run a full Defender scan."],["Готово. Обязательно смените пароль Google с телефона — вирус мог его украсть. Затем перезагрузите компьютер и нажмите «Найти и удалить вирус» ещё раз.","Tayyor. Google parolini telefondan albatta o‘zgartiring — virus uni o‘g‘irlagan bo‘lishi mumkin. Keyin kompyuterni qayta yuklang va «Virusni topish va o‘chirish»ni yana bir bor bosing.","Done. Be sure to change your Google password from your phone — the virus may have stolen it. Then restart the computer and press «Find and remove the virus» once more."],["Защита включена. Если браузер снова откроется в режиме киоска, он будет закрыт за 2 секунды.","Himoya yoqildi. Brauzer yana kiosk rejimida ochilsa, 2 soniyada yopiladi.","Protection is on. If the browser opens in kiosk mode again, it will be closed within 2 seconds."],["Выключить защиту от вируса-блокировщика?","Bloklovchi virusdan himoya o‘chirilsinmi?","Turn off protection against the locker virus?"],["Журнал защиты пока пуст: защита ещё ни разу не срабатывала.","Himoya jurnali hozircha bo‘sh: himoya hali bir marta ham ishga tushmagan.","The protection log is empty: protection has not been triggered yet."],["• Браузер-блокировщик — находит и удаляет вирус (Amadey + AutoIt + StealC), который сам открывает Chrome или Edge на весь экран, чтобы выманить пароль Google. Фоновая защита закрывает такое окно за 2 секунды.","• Brauzer-bloklovchi — Google parolini qo‘lga kiritish uchun Chrome yoki Edge’ni o‘zi butun ekranga ochadigan virusni (Amadey + AutoIt + StealC) topadi va o‘chiradi. Fon himoyasi bunday oynani 2 soniyada yopadi.","• Browser locker — finds and removes the virus (Amadey + AutoIt + StealC) that opens Chrome or Edge full-screen by itself to lure out your Google password. Background protection closes such a window within 2 seconds."],["УВЕДОМЛЕНИЯ ОТ САЙТОВ","SAYTLARDAN BILDIRISHNOMALAR","WEBSITE NOTIFICATIONS"],["Сайтов с разрешёнными уведомлениями: {0} (похожих на рекламу: {1}).","Bildirishnomalarga ruxsat berilgan saytlar: {0} (reklamaga o‘xshaydi: {1}).","Sites allowed to send notifications: {0} (look like ads: {1})."],["Ни одному сайту не разрешены уведомления.","Hech bir saytga bildirishnomalar ruxsat etilmagan.","No site is allowed to send notifications."],["ЗАПРЕТ УВЕДОМЛЕНИЙ","BILDIRISHNOMALARNI TAQIQLASH","BLOCKING NOTIFICATIONS"],["  ✔ {0} — {1}","  ✔ {0} — {1}","  ✔ {0} — {1}"],["  ошибка: {0}","  xato: {0}","  error: {0}"],["Готово. Эти сайты больше не смогут показывать уведомления.","Tayyor. Bu saytlar endi bildirishnoma ko‘rsata olmaydi.","Done. These sites can no longer show notifications."],["ПОДМЕНА DNS, ПРОКСИ И СЕРТИФИКАТОВ","DNS, PROKSI VA SERTIFIKATLARNI ALMASHTIRISH","DNS, PROXY AND CERTIFICATE HIJACKING"],["DNS-серверы","DNS-serverlar","DNS servers"],["DNS-сервер (вручную)","DNS-server (qo‘lda)","DNS server (manual)"],["неизвестный DNS-сервер {0} прописан вручную — так вирусы подменяют сайты","noma’lum DNS-server {0} qo‘lda yozilgan — viruslar saytlarni shu yo‘l bilan almashtiradi","unknown DNS server {0} is set manually — this is how viruses spoof websites"],["DNS-сервер (от роутера)","DNS-server (routerdan)","DNS server (from router)"],["DNS {0} выдал роутер или провайдер. Если это не ваш провайдер — роутер мог быть взломан","DNS {0} ni router yoki provayder bergan. Agar bu sizning provayderingiz bo‘lmasa — router buzilgan bo‘lishi mumkin","DNS {0} was assigned by the router or ISP. If it isn’t your ISP, the router may have been hacked"],["Прокси WinHTTP","WinHTTP proksi","WinHTTP proxy"],["системный прокси для служб и обновлений Windows (если это не ваша корпоративная сеть — подозрительно)","Windows xizmatlari va yangilanishlari uchun tizim proksisi (agar bu korporativ tarmog‘ingiz bo‘lmasa — shubhali)","system proxy for Windows services and updates (suspicious unless it’s your corporate network)"],["Прокси и DNS в политиках браузеров","Brauzer siyosatlaridagi proksi va DNS","Proxy and DNS in browser policies"],["Прокси браузера ({0})","Brauzer proksisi ({0})","Browser proxy ({0})"],["политика заставляет браузер работать через чужой прокси или DNS","siyosat brauzerni begona proksi yoki DNS orqali ishlashga majburlaydi","a policy forces the browser to use a foreign proxy or DNS"],["Корневые сертификаты","Ildiz sertifikatlari","Root certificates"],["сертификат для перехвата HTTPS-трафика (если вы не разработчик — удалите)","HTTPS-trafikni ushlab qolish uchun sertifikat (dasturchi bo‘lmasangiz — o‘chiring)","certificate for intercepting HTTPS traffic (remove it unless you’re a developer)"],["недавно добавленный неизвестный корневой сертификат — проверьте, откуда он","yaqinda qo‘shilgan noma’lum ildiz sertifikati — qayerdan kelganini tekshiring","recently added unknown root certificate — check where it came from"],["Корневой сертификат","Ildiz sertifikati","Root certificate"],["{0} (действует до {1})","{0} ({1} gacha amal qiladi)","{0} (valid until {1})"],["ЗДОРОВЬЕ ДИСКОВ","DISKLAR SALOMATLIGI","DISK HEALTH"],["{0}: свободно {1} ({2}%)","{0}: bo‘sh {1} ({2}%)","{0}: {1} free ({2}%)"],["Windows помечает диск как неисправный","Windows diskni nosoz deb belgilagan","Windows marks the disk as unhealthy"],["Windows видит предупреждения SMART","Windows SMART ogohlantirishlarini ko‘rmoqda","Windows sees SMART warnings"],["SMART предсказывает скорый отказ диска","SMART diskning tez orada ishdan chiqishini bashorat qilmoqda","SMART predicts imminent disk failure"],["неисправимые ошибки чтения и записи: {0}","tuzatib bo‘lmaydigan o‘qish va yozish xatolari: {0}","uncorrectable read and write errors: {0}"],["повреждённые сектора в журнале за 30 дней: {0}","30 kunlik jurnalda shikastlangan sektorlar: {0}","bad sectors in the log over 30 days: {0}"],["SSD изношен на {0}%","SSD {0}% eskirgan","SSD is {0}% worn"],["высокая температура: {0} °C","yuqori harorat: {0} °C","high temperature: {0} °C"],["сбои обмена с диском за 30 дней: {0} (кабель, питание или сам диск)","30 kunda disk bilan aloqa uzilishlari: {0} (kabel, quvvat yoki diskning o‘zi)","disk I/O failures over 30 days: {0} (cable, power or the disk itself)"],["меньше 10% свободного места — Windows будет тормозить","10% dan kam bo‘sh joy — Windows sekinlashadi","less than 10% free space — Windows will slow down"],["Диск в порядке. Проверяйте раз в несколько месяцев.","Disk yaxshi. Bir necha oyda bir marta tekshirib turing.","The disk is fine. Check it every few months."],["Есть замечания. Сделайте копию важных файлов и проверьте ещё раз через неделю. Если ошибок становится больше — готовьте замену диска.","Kamchiliklar bor. Muhim fayllarning nusxasini oling va bir haftadan keyin yana tekshiring. Xatolar ko‘paysa — diskni almashtirishga tayyorlaning.","There are issues. Back up important files and check again in a week. If errors grow, prepare to replace the disk."],["Диск может отказать в любой момент! Срочно скопируйте важные данные на другой диск или флешку и замените диск.","Disk istalgan payt ishdan chiqishi mumkin! Muhim ma’lumotlarni zudlik bilan boshqa disk yoki fleshkaga ko‘chiring va diskni almashtiring.","The disk may fail at any moment! Urgently copy important data to another disk or USB drive and replace the disk."],["в порядке","yaxshi","OK"],["есть замечания","kamchiliklar bor","has issues"],["ПЛОХО","YOMON","BAD"],["  {0} ({1}) — {2}","  {0} ({1}) — {2}","  {0} ({1}) — {2}"],["Не удалось получить данные о дисках.","Disklar haqida ma’lumot olib bo‘lmadi.","Could not get disk data."],["Ошибки файловой системы за 30 дней: {0}. Запустите проверку диска (Ремонт → Восстановление Windows).","30 kunlik fayl tizimi xatolari: {0}. Diskni tekshirishni ishga tushiring (Ta’mirlash → Windows’ni tiklash).","File system errors over 30 days: {0}. Run a disk check (Repair → Windows repair)."],["    DNS заменён на Google и Cloudflare. Смените пароль роутера!","    DNS Google va Cloudflare’ga almashtirildi. Router parolini o‘zgartiring!","    DNS switched to Google and Cloudflare. Change your router password!"],["  сертификат возвращён","  sertifikat qaytarildi","  certificate restored"],["ПРОВЕРКА ЗАВЕРШЕНА","TEKSHIRUV YAKUNLANDI","CHECK COMPLETE"],["РАЗДЕЛЫ","BO‘LIMLAR","SECTIONS"],["ЕЩЁ","YANA","MORE"],["Защита и чистка","Himoya va tozalash","Protection & cleanup"],["Ремонт","Ta’mirlash","Repair"],["Скорость","Tezlik","Speed"],["Диагностика","Diagnostika","Diagnostics"],["Обслуживание","Xizmat ko‘rsatish","Maintenance"],["Проверка в один клик","Bir bosishda tekshirish","One-click check"],["Всё сразу: угрозы, сеть, диски","Hammasi birdan: tahdidlar, tarmoq, disklar","Everything at once: threats, network, disks"],["Браузер сам открывается на весь экран","Brauzer o‘zi butun ekranga ochiladi","Browser opens full-screen by itself"],["Что грузит процессор и память","Protsessor va xotirani nima yuklayapti","What loads the CPU and memory"],["Уведомления сайтов","Sayt bildirishnomalari","Website notifications"],["Реклама в углу экрана","Ekran burchagidagi reklama","Ads in the corner of the screen"],["DNS и прокси","DNS va proksi","DNS & proxy"],["Подмена сайтов и перехват трафика","Saytlarni almashtirish va trafikni ushlash","Site spoofing and traffic interception"],["Рекламные и шпионские дополнения","Reklama va josuslik qo‘shimchalari","Adware and spyware add-ons"],["Системные файлы и проверка диска","Tizim fayllari va diskni tekshirish","System files and disk check"],["Диспетчер задач, реестр, Защитник","Vazifalar dispetcheri, reyestr, Himoyachi","Task Manager, registry, Defender"],["Интернет есть, а сайты не открываются","Internet bor, lekin saytlar ochilmaydi","Internet works but sites won’t open"],["Снимок системы и откат","Tizim surati va orqaga qaytarish","System snapshot and rollback"],["Реклама, слежка, лишние функции","Reklama, kuzatuv, ortiqcha funksiyalar","Ads, tracking, extra features"],["Причина и лечение","Sabab va davolash","Cause and fix"],["Здоровье диска","Disk salomatligi","Disk health"],["Износ, температура, ошибки","Eskirish, harorat, xatolar","Wear, temperature, errors"],["Бэкап и установка","Zaxira va o‘rnatish","Backup and install"],["Сохранённые сети","Saqlangan tarmoqlar","Saved networks"],["Имя ПК и пользователя на латинице","Kompyuter va foydalanuvchi nomi lotincha","PC and user name in Latin letters"],["Удалённая помощь","Masofaviy yordam","Remote help"],["Подключиться к коллеге по интернету","Hamkasbga internet orqali ulanish","Connect to a colleague over the internet"],["Вирусы, реклама, майнеры, мусор — всё, что мешает работать.","Viruslar, reklama, maynerlar, keraksiz fayllar — ishlashga xalaqit beradigan hamma narsa.","Viruses, ads, miners, junk — everything that gets in the way."],["Если Windows сломалась, что-то заблокировано или не работает интернет.","Windows buzilgan bo‘lsa, nimadir bloklangan yoki internet ishlamasa.","When Windows is broken, something is blocked or the internet doesn’t work."],["Чтобы компьютер быстрее включался и меньше тормозил.","Kompyuter tezroq yoqilishi va kamroq sekinlashishi uchun.","So the PC boots faster and lags less."],["Что с компьютером: железо, диски, синие экраны, место на диске.","Kompyuterga nima bo‘lgan: qurilmalar, disklar, ko‘k ekranlar, diskdagi joy.","What’s up with the PC: hardware, disks, blue screens, disk space."],["Драйверы, Wi-Fi, переименование и удалённая помощь коллегам.","Drayverlar, Wi-Fi, nomini o‘zgartirish va hamkasblarga masofaviy yordam.","Drivers, Wi-Fi, renaming and remote help for colleagues."],["Всё сразу за несколько минут: угрозы, вирус-блокировщик, процессы, сеть, уведомления, диски и Защитник. В конце — понятный итог.","Bir necha daqiqada hammasi: tahdidlar, bloklovchi virus, jarayonlar, tarmoq, bildirishnomalar, disklar va Himoyachi. Oxirida — tushunarli xulosa.","Everything in a few minutes: threats, the locker virus, processes, network, notifications, disks and Defender. A clear summary at the end."],["Убирает рекламу, которая всплывает в углу экрана от сайтов, которым когда-то нажали «Разрешить уведомления».","Qachondir «Bildirishnomalarga ruxsat berish» bosilgan saytlardan ekran burchagida chiqadigan reklamani olib tashlaydi.","Removes ads that pop up in the corner of the screen from sites that were once allowed to send notifications."],["Находит подмену DNS, прокси и поддельные сертификаты — так вирусы незаметно подсовывают фальшивые сайты банков и почты.","DNS, proksi almashtirilishini va soxta sertifikatlarni topadi — viruslar shu yo‘l bilan bank va pochtaning soxta saytlarini sezdirmay ko‘rsatadi.","Finds spoofed DNS, proxies and fake certificates — how viruses quietly serve fake bank and email sites."],["Показывает, не пора ли менять диск: SMART, износ SSD, температура и ошибки.","Diskni almashtirish vaqti kelmadimi — ko‘rsatadi: SMART, SSD eskirishi, harorat va xatolar.","Shows whether the disk needs replacing: SMART, SSD wear, temperature and errors."],["Подключение к компьютеру коллеги через интернет встроенной «Быстрой помощью» Windows — без AnyDesk и установки.","Windows’ning o‘rnatilgan «Tezkor yordam» vositasi orqali hamkasb kompyuteriga internet orqali ulanish — AnyDesk’siz va o‘rnatmasdan.","Connect to a colleague’s PC over the internet with Windows’ built-in Quick Assist — no AnyDesk, nothing to install."],["Начать проверку","Tekshiruvni boshlash","Start check"],["Проверит по очереди: процессы и майнеры, автозапуск, вирус-блокировщик браузера, DNS и прокси, уведомления сайтов, здоровье дисков и Защитник. Ничего не удаляет без вашего согласия — в конце покажет итог.","Navbat bilan tekshiradi: jarayonlar va maynerlar, avtoyuklash, brauzer-bloklovchi virus, DNS va proksi, sayt bildirishnomalari, disklar salomatligi va Himoyachi. Roziligingizsiz hech narsani o‘chirmaydi — oxirida xulosani ko‘rsatadi.","Checks in turn: processes and miners, autorun, the browser-locker virus, DNS and proxy, site notifications, disk health and Defender. Deletes nothing without your consent — shows a summary at the end."],["Заодно очистить мусор (безопасно)","Shu bilan birga keraksiz fayllarni tozalash (xavfsiz)","Also clean junk (safe)"],["Быстрая проверка Защитником (ещё 5–15 минут)","Himoyachi bilan tezkor tekshiruv (yana 5–15 daqiqa)","Quick Defender scan (5–15 more minutes)"],["Найти","Topish","Find"],["Реклама «в углу экрана» приходит от сайтов, которым когда-то нажали «Разрешить». Проверяются Chrome, Edge, Яндекс, Brave, Opera и Vivaldi во всех профилях.","«Ekran burchagidagi» reklama qachondir «Ruxsat berish» bosilgan saytlardan keladi. Barcha profillardagi Chrome, Edge, Yandex, Brave, Opera va Vivaldi tekshiriladi.","«Corner of the screen» ads come from sites someone once clicked «Allow» on. Chrome, Edge, Yandex, Brave, Opera and Vivaldi are checked in all profiles."],["ОЦЕНКА","BAHO","RATING"],["САЙТ","SAYT","SITE"],["БРАУЗЕР","BRAUZER","BROWSER"],["РАЗРЕШЕНО","RUXSAT BERILGAN","ALLOWED ON"],["Запретить отмеченные","Belgilanganlarni taqiqlash","Block selected"],["Браузеры закроются на пару секунд (вкладки восстановятся). Отменить можно в «Карантине и откате».","Brauzerlar bir-ikki soniyaga yopiladi (vkladkalar tiklanadi). «Karantin va orqaga qaytarish»da bekor qilish mumkin.","Browsers will close for a couple of seconds (tabs will be restored). You can undo it in «Quarantine & undo»."],["Проверить","Tekshirish","Check"],["DNS-серверы, прокси Windows и браузеров, файл hosts и корневые сертификаты — через них вирусы подсовывают поддельные сайты банков и почты.","DNS-serverlar, Windows va brauzerlar proksisi, hosts fayli va ildiz sertifikatlari — viruslar ular orqali bank va pochtaning soxta saytlarini ko‘rsatadi.","DNS servers, Windows and browser proxies, the hosts file and root certificates — viruses use them to serve fake bank and email sites."],["ЗНАЧЕНИЕ","QIYMAT","VALUE"],["Исправить отмеченное","Belgilanganlarni tuzatish","Fix selected"],["DNS вернётся к автоматическому, прокси выключится, сертификат уйдёт в карантин. Всё можно откатить.","DNS avtomatik holatga qaytadi, proksi o‘chadi, sertifikat karantinga o‘tadi. Hammasini orqaga qaytarish mumkin.","DNS goes back to automatic, the proxy is turned off, the certificate goes to quarantine. Everything can be undone."],["Проверить диски","Disklarni tekshirish","Check disks"],["SMART, износ SSD, температура, часы работы и ошибки диска за 30 дней. Подскажет, что диск пора менять, пока он не унёс с собой данные.","SMART, SSD eskirishi, harorat, ishlash soatlari va 30 kunlik disk xatolari. Disk ma’lumotlarni o‘zi bilan olib ketmasidan oldin uni almashtirish vaqti kelganini aytadi.","SMART, SSD wear, temperature, power-on hours and disk errors over 30 days. Tells you when it’s time to replace the disk before it takes your data with it."],["Как подключиться к коллеге","Hamkasbga qanday ulanish mumkin","How to connect to a colleague"],["Встроенная в Windows 10 и 11 «Быстрая помощь»: работает через интернет, ничего ставить не нужно, подключение только по одноразовому коду и только с согласия человека.","Windows 10 va 11 ga o‘rnatilgan «Tezkor yordam»: internet orqali ishlaydi, hech narsa o‘rnatish shart emas, ulanish faqat bir martalik kod bilan va faqat odamning roziligi bilan.","Quick Assist, built into Windows 10 and 11: works over the internet, nothing to install, connects only with a one-time code and only with the person’s consent."],["1. Вы (помогающий): «Открыть Быструю помощь» → «Помочь» (Help someone) → войдите в аккаунт Microsoft. Появится код из 6 символов.","1. Siz (yordam beruvchi): «Tezkor yordamni ochish» → «Yordam berish» (Help someone) → Microsoft hisobingizga kiring. 6 belgili kod paydo bo‘ladi.","1. You (the helper): «Open Quick Assist» → «Help someone» → sign in with a Microsoft account. A 6-character code appears."],["2. Продиктуйте код коллеге по телефону или отправьте в Telegram. Код действует 10 минут.","2. Kodni hamkasbingizga telefonda ayting yoki Telegram’da yuboring. Kod 10 daqiqa amal qiladi.","2. Read the code to your colleague over the phone or send it on Telegram. The code is valid for 10 minutes."],["3. Коллега: открывает утилиту → Обслуживание → Удалённая помощь → «Открыть Быструю помощь», вводит код в поле «Код безопасности» (Security code) → «Отправить».","3. Hamkasb: utilitani ochadi → Xizmat ko‘rsatish → Masofaviy yordam → «Tezkor yordamni ochish», kodni «Xavfsizlik kodi» (Security code) maydoniga kiritadi → «Yuborish».","3. Colleague: opens the utility → Maintenance → Remote help → «Open Quick Assist», enters the code in the «Security code» field → «Submit»."],["4. Вы выбираете «Полный доступ» (Take full control), коллега нажимает «Разрешить» (Allow) — теперь вы видите его экран и управляете мышью и клавиатурой.","4. Siz «To‘liq kirish» (Take full control) ni tanlaysiz, hamkasb «Ruxsat berish» (Allow) ni bosadi — endi siz uning ekranini ko‘rasiz va sichqoncha hamda klaviaturani boshqarasiz.","4. You choose «Take full control», your colleague clicks «Allow» — now you see their screen and control the mouse and keyboard."],["Открыть Быструю помощь","Tezkor yordamni ochish","Open Quick Assist"],["Скопировать данные ПК","Kompyuter ma’lumotlarini nusxalash","Copy PC details"],["Установить / обновить","O‘rnatish / yangilash","Install / update"],["Никогда не вводите код, который продиктовал незнакомец «из банка» или «из Microsoft» — так воруют деньги. Подключение можно прервать в любой момент: кнопка «Завершить» в окне Быстрой помощи.","«Bankdan» yoki «Microsoft’dan» deb qo‘ng‘iroq qilgan notanish odam aytgan kodni hech qachon kiritmang — pul shu yo‘l bilan o‘g‘irlanadi. Ulanishni istalgan payt to‘xtatish mumkin: Tezkor yordam oynasidagi «Yakunlash» tugmasi.","Never enter a code dictated by a stranger «from the bank» or «from Microsoft» — that’s how money gets stolen. You can end the connection at any time with the «End» button in the Quick Assist window."],["• Проверка в один клик — процессы, автозапуск, вирус-блокировщик, DNS и прокси, уведомления, диски и Защитник за один раз, с итогом «светофором».","• Bir bosishda tekshirish — jarayonlar, avtoyuklash, bloklovchi virus, DNS va proksi, bildirishnomalar, disklar va Himoyachi bir martada, «svetofor» ko‘rinishidagi xulosa bilan.","• One-click check — processes, autorun, the locker virus, DNS and proxy, notifications, disks and Defender in one go, with a «traffic light» summary."],["• Уведомления сайтов — находит сайты, которым разрешены уведомления (реклама в углу экрана), и запрещает их.","• Sayt bildirishnomalari — bildirishnomalarga ruxsat berilgan saytlarni (ekran burchagidagi reklama) topadi va ularni taqiqlaydi.","• Website notifications — finds sites allowed to send notifications (ads in the screen corner) and blocks them."],["• DNS и прокси — подменённые DNS-серверы, прокси Windows и браузеров, hosts, поддельные корневые сертификаты.","• DNS va proksi — almashtirilgan DNS-serverlar, Windows va brauzerlar proksisi, hosts, soxta ildiz sertifikatlari.","• DNS & proxy — spoofed DNS servers, Windows and browser proxies, hosts, fake root certificates."],["• Здоровье диска — SMART, износ SSD, температура, ошибки; подскажет, что диск пора менять.","• Disk salomatligi — SMART, SSD eskirishi, harorat, xatolar; diskni almashtirish vaqti kelganini aytadi.","• Disk health — SMART, SSD wear, temperature, errors; tells you when the disk needs replacing."],["• Удалённая помощь — встроенная «Быстрая помощь» Windows: подключение к коллеге по одноразовому коду.","• Masofaviy yordam — Windows’ning o‘rnatilgan «Tezkor yordam»i: hamkasbga bir martalik kod orqali ulanish.","• Remote help — Windows’ built-in Quick Assist: connect to a colleague with a one-time code."],["Известный сайт","Tanish sayt","Known site"],["Похоже на рекламу","Reklamaga o‘xshaydi","Looks like ads"],["Не удалось получить данные о дисках. Возможно, диск подключён через RAID-контроллер или USB-адаптер — посмотрите «Отчёт о компьютере».","Disklar haqida ma’lumot olib bo‘lmadi. Ehtimol, disk RAID-kontroller yoki USB-adapter orqali ulangan — «Kompyuter hisoboti»ni ko‘ring.","Could not get disk data. The disk may be behind a RAID controller or USB adapter — see «PC report»."],["ХОРОШО","YAXSHI","GOOD"],["ВНИМАНИЕ","DIQQAT","WARNING"],["температура","harorat","temperature"],["износ SSD","SSD eskirishi","SSD wear"],["часов работы","ishlash soati","power-on hours"],["ошибок за 30 дней","30 kundagi xatolar","errors in 30 days"],["{0} · {1} · диск {2}","{0} · {1} · disk {2}","{0} · {1} · disk {2}"],["Открыть","Ochish","Open"],["Автозапуск и скрытые угрозы","Avtoyuklash va yashirin tahdidlar","Autorun and hidden threats"],["Угроз: {0}, подозрительных: {1}. Они уже отмечены — откройте и нажмите «Обезвредить отмеченное».","Tahdidlar: {0}, shubhalilar: {1}. Ular allaqachon belgilangan — oching va «Belgilanganlarni zararsizlantirish»ni bosing.","Threats: {0}, suspicious: {1}. They are already checked — open and press «Neutralize selected»."],["Подозрительных объектов: {0} — посмотрите сами, они не отмечены автоматически.","Shubhali obyektlar: {0} — o‘zingiz ko‘rib chiqing, ular avtomatik belgilanmagan.","Suspicious items: {0} — review them yourself, they aren’t checked automatically."],["Чисто: автозапуск, планировщик, службы, WMI, политики браузеров, ярлыки.","Toza: avtoyuklash, rejalashtiruvchi, xizmatlar, WMI, brauzer siyosatlari, yorliqlar.","Clean: autorun, scheduler, services, WMI, browser policies, shortcuts."],["Найдены следы вируса, который открывает браузер на весь экран: {0}.","Brauzerni butun ekranga ochadigan virus izlari topildi: {0}.","Traces of the virus that opens the browser full-screen found: {0}."],["Вирус не найден. Совет: включите фоновую защиту от него.","Virus topilmadi. Maslahat: undan fon himoyasini yoqing.","Virus not found. Tip: turn on background protection against it."],["Вирус не найден, фоновая защита включена.","Virus topilmadi, fon himoyasi yoqilgan.","Virus not found, background protection is on."],["Подозрительных процессов: {0} ({1}).","Shubhali jarayonlar: {0} ({1}).","Suspicious processes: {0} ({1})."],["Процессор сильно загружен: {0} — {1}%.","Protsessor qattiq yuklangan: {0} — {1}%.","CPU is heavily loaded: {0} — {1}%."],["Подозрительных процессов и майнеров нет.","Shubhali jarayonlar va maynerlar yo‘q.","No suspicious processes or miners."],["Найдена подмена сети: {0}. Откройте и нажмите «Исправить отмеченное».","Tarmoq almashtirilgani topildi: {0}. Oching va «Belgilanganlarni tuzatish»ni bosing.","Network hijacking found: {0}. Open and press «Fix selected»."],["Есть что проверить: {0}.","Tekshirish kerak bo‘lgan narsalar bor: {0}.","Things to review: {0}."],["DNS, прокси, hosts и сертификаты в порядке.","DNS, proksi, hosts va sertifikatlar joyida.","DNS, proxy, hosts and certificates are fine."],["Сайтов, которые могут показывать рекламу в уведомлениях: {0}.","Bildirishnomalarda reklama ko‘rsatishi mumkin bo‘lgan saytlar: {0}.","Sites that can show ads in notifications: {0}."],["Уведомления разрешены только известным сайтам: {0}.","Bildirishnomalar faqat tanish saytlarga ruxsat etilgan: {0}.","Notifications are allowed only for known sites: {0}."],["Здоровье дисков","Disklar salomatligi","Disk health"],["Диск в плохом состоянии: {0}. Срочно сделайте копию важных данных!","Disk yomon holatda: {0}. Muhim ma’lumotlarning nusxasini zudlik bilan oling!","Disk in poor condition: {0}. Back up important data urgently!"],["Есть замечания по диску: {0}.","Disk bo‘yicha kamchiliklar bor: {0}.","Disk issues: {0}."],["Все диски в порядке: {0}.","Barcha disklar yaxshi: {0}.","All disks are fine: {0}."],["Антивирус","Antivirus","Antivirus"],["Используется сторонний антивирус.","Boshqa antivirus ishlatilmoqda.","A third-party antivirus is in use."],["Защитник выключен! Включите его в разделе «Разблокировка».","Himoyachi o‘chirilgan! Uni «Blokdan chiqarish» bo‘limida yoqing.","Defender is off! Turn it on in «Unblock»."],["Защитник нашёл и удалил угроз: {0}.","Himoyachi tahdidlarni topib o‘chirdi: {0}.","Defender found and removed threats: {0}."],["Защитник включён, быстрая проверка ничего не нашла.","Himoyachi yoqilgan, tezkor tekshiruv hech narsa topmadi.","Defender is on, the quick scan found nothing."],["Защитник включён.","Himoyachi yoqilgan.","Defender is on."],["Имя компьютера","Kompyuter nomi","Computer name"],["В имени компьютера или папке пользователя есть кириллица — некоторые программы не запустятся.","Kompyuter nomida yoki foydalanuvchi papkasida kirill harflari bor — ba’zi dasturlar ishga tushmaydi.","The computer name or user folder contains Cyrillic — some programs won’t run."],["Освобождено: {0}.","Bo‘shatildi: {0}.","Freed: {0}."],["Найдены проблемы: {0}","Muammolar topildi: {0}","Problems found: {0}"],["Откройте красные пункты и исправьте. Всё, что удаляется, сохраняется в карантин — можно откатить.","Qizil bandlarni oching va tuzating. O‘chirilgan hamma narsa karantinda saqlanadi — orqaga qaytarish mumkin.","Open the red items and fix them. Everything removed is saved to quarantine and can be undone."],["Есть замечания: {0}","Kamchiliklar bor: {0}","Issues to review: {0}"],["Опасного не найдено, но кое-что стоит посмотреть.","Xavfli narsa topilmadi, lekin ba’zi narsalarni ko‘rib chiqish kerak.","Nothing dangerous found, but some things are worth a look."],["Всё в порядке","Hammasi joyida","All good"],["Компьютер чист. Повторяйте проверку раз в месяц или когда компьютер ведёт себя странно.","Kompyuter toza. Tekshiruvni oyda bir marta yoki kompyuter g‘alati ishlasa takrorlang.","The PC is clean. Repeat the check monthly or whenever the PC acts strange."],["Проверка в один клик...","Bir bosishda tekshirish...","One-click check..."],["Проверка завершена — итог на экране.","Tekshiruv yakunlandi — xulosa ekranda.","Check complete — the summary is on screen."],["Ищу уведомления сайтов...","Sayt bildirishnomalari qidirilmoqda...","Looking for site notifications..."],["Отметьте галочками, что запретить.","Nimani taqiqlashni belgilang.","Check what to block."],["Запретить уведомления для отмеченных сайтов ({0})?\n\nБраузеры закроются на пару секунд.","Belgilangan saytlar ({0}) uchun bildirishnomalar taqiqlansinmi?\n\nBrauzerlar bir-ikki soniyaga yopiladi.","Block notifications for the selected sites ({0})?\n\nBrowsers will close for a couple of seconds."],["Запрещаю уведомления...","Bildirishnomalar taqiqlanmoqda...","Blocking notifications..."],["Готово. Реклама от этих сайтов больше не появится.","Tayyor. Bu saytlardan reklama endi chiqmaydi.","Done. Ads from these sites won’t appear anymore."],["Проверяю DNS, прокси и сертификаты...","DNS, proksi va sertifikatlar tekshirilmoqda...","Checking DNS, proxy and certificates..."],["Отметьте галочками, что исправить.","Nimani tuzatishni belgilang.","Check what to fix."],["Исправить отмеченное ({0})?\n\nВсё будет сохранено в карантин — вернуть можно в разделе «Карантин и откат».","Belgilanganlar ({0}) tuzatilsinmi?\n\nHammasi karantinga saqlanadi — «Karantin va orqaga qaytarish» bo‘limida qaytarish mumkin.","Fix the selected items ({0})?\n\nEverything will be saved to quarantine — you can restore it in «Quarantine & undo»."],["Исправляю...","Tuzatilmoqda...","Fixing..."],["Готово. Перезагрузите компьютер, чтобы изменения сети вступили в силу.","Tayyor. Tarmoq o‘zgarishlari kuchga kirishi uchun kompyuterni qayta yuklang.","Done. Restart the PC for the network changes to take effect."],["Проверяю диски...","Disklar tekshirilmoqda...","Checking disks..."],["Быстрая помощь не установлена — открываю Microsoft Store, нажмите «Получить».","Tezkor yordam o‘rnatilmagan — Microsoft Store ochilmoqda, «Olish»ni bosing.","Quick Assist isn’t installed — opening Microsoft Store, click «Get»."],["Компьютер: {0}","Kompyuter: {0}","Computer: {0}"],["Пользователь: {0}","Foydalanuvchi: {0}","User: {0}"],["IP-адрес: {0}","IP-manzil: {0}","IP address: {0}"],["Данные скопированы — вставьте их в чат помощнику (Ctrl+V).","Ma’lumotlar nusxalandi — ularni yordamchiga chatda yuboring (Ctrl+V).","Details copied — paste them into the chat with your helper (Ctrl+V)."],["  пропущено ({0}): {1}","  o‘tkazib yuborildi ({0}): {1}","  skipped ({0}): {1}"],["Безопасный режим","Xavfsiz rejim","Safe mode"],["Выйти из безопасного режима","Xavfsiz rejimdan chiqish","Exit safe mode"],["Перезагрузить компьютер в безопасный режим (с интернетом)?\n\nТам вирус не запускается, и его можно спокойно удалить. После перезагрузки снова откройте этот файл PocketCleaner — он сам откроет нужный раздел.\n\nСохраните открытые документы!","Kompyuter xavfsiz rejimda (internet bilan) qayta yuklansinmi?\n\nU yerda virus ishga tushmaydi va uni bemalol o‘chirish mumkin. Qayta yuklangandan keyin PocketCleaner faylini yana oching — u kerakli bo‘limni o‘zi ochadi.\n\nOchiq hujjatlarni saqlang!","Restart the computer in safe mode (with networking)?\n\nThe virus does not start there, so it can be removed calmly. After the restart, open this PocketCleaner file again — it will open the right section by itself.\n\nSave your open documents!"],["Не удалось включить безопасный режим.","Xavfsiz rejimni yoqib bo‘lmadi.","Could not turn on safe mode."],["Выйти из безопасного режима и перезагрузить компьютер в обычный режим?","Xavfsiz rejimdan chiqib, kompyuter oddiy rejimda qayta yuklansinmi?","Exit safe mode and restart the computer in normal mode?"],["Не удалось выключить безопасный режим. Вручную: Win+R → msconfig → Загрузка → снимите «Безопасный режим».","Xavfsiz rejimni o‘chirib bo‘lmadi. Qo‘lda: Win+R → msconfig → Yuklash → «Xavfsiz rejim» belgisini olib tashlang.","Could not turn off safe mode. Manually: Win+R → msconfig → Boot → uncheck «Safe boot»."],["Компьютер в безопасном режиме. Нажмите «Найти и удалить вирус» → «Обезвредить отмеченное», затем «Выйти из безопасного режима».","Kompyuter xavfsiz rejimda. «Virusni topish va o‘chirish» → «Belgilanganlarni zararsizlantirish»ni bosing, keyin «Xavfsiz rejimdan chiqish»ni bosing.","The computer is in safe mode. Press «Find and remove the virus» → «Neutralize selected», then «Exit safe mode»."],["• Браузер-блокировщик — находит и удаляет вирус (Amadey + AutoIt + StealC), который сам открывает Chrome или Edge на весь экран, чтобы выманить пароль Google. Фоновая защита закрывает такое окно за 2 секунды. Если вирус мешает работать — кнопка «Безопасный режим».","• Brauzer-bloklovchi — Google parolini qo‘lga kiritish uchun Chrome yoki Edge’ni o‘zi butun ekranga ochadigan virusni (Amadey + AutoIt + StealC) topadi va o‘chiradi. Fon himoyasi bunday oynani 2 soniyada yopadi. Agar virus ishlashga xalaqit bersa — «Xavfsiz rejim» tugmasi.","• Browser locker — finds and removes the virus (Amadey + AutoIt + StealC) that opens Chrome or Edge full-screen by itself to lure out your Google password. Background protection closes such a window within 2 seconds. If the virus gets in the way, use the «Safe mode» button."],["Поисковик подменён ({0})","Qidiruv tizimi almashtirilgan ({0})","Search engine hijacked ({0})"],["поиск в браузере уходит на чужой сайт — так работают рекламные угонщики","brauzerdagi qidiruv begona saytga ketadi — reklama o‘g‘rilari shunday ishlaydi","browser searches go to a foreign site — this is how adware hijackers work"],["Домашняя страница ({0})","Bosh sahifa ({0})","Home page ({0})"],["домашняя страница браузера — неизвестный сайт","brauzerning bosh sahifasi — noma’lum sayt","the browser home page is an unknown site"],["Стартовые страницы ({0})","Boshlang‘ich sahifalar ({0})","Startup pages ({0})"],["при запуске браузер сам открывает неизвестные сайты","brauzer ishga tushganda noma’lum saytlarni o‘zi ochadi","the browser opens unknown sites by itself on startup"],["Firefox: user.js","Firefox: user.js","Firefox: user.js"],["файл принудительно меняет домашнюю страницу, поиск, прокси или расширения Firefox","fayl Firefox’ning bosh sahifasi, qidiruvi, proksisi yoki kengaytmalarini majburan o‘zgartiradi","the file forcibly changes Firefox’s home page, search, proxy or extensions"],["Firefox: политики","Firefox: siyosatlar","Firefox: policies"],["политика принудительно меняет настройки или ставит расширения в Firefox","siyosat Firefox sozlamalarini majburan o‘zgartiradi yoki kengaytma o‘rnatadi","a policy forcibly changes settings or installs extensions in Firefox"],["Перехват ссылок","Havolalarni ushlab qolish","Link hijacking"],["ссылки открываются с подгрузкой расширения или в режиме киоска","havolalar kengaytma yuklangan holda yoki kiosk rejimida ochiladi","links open with an injected extension or in kiosk mode"],["к каждой ссылке подмешивается чужой сайт","har bir havolaga begona sayt qo‘shib yuboriladi","a foreign site is mixed into every link"],["ссылки открывает не браузер, а другая программа","havolalarni brauzer emas, boshqa dastur ochadi","links are opened by another program, not a browser"],["Расширение через реестр","Reyestr orqali kengaytma","Extension via registry"],["расширение устанавливается в браузер программой, а не вами","kengaytmani brauzerga siz emas, dastur o‘rnatadi","the extension is installed into the browser by a program, not by you"],["файл расширения лежит в пользовательской папке","kengaytma fayli foydalanuvchi papkasida joylashgan","the extension file is in a user folder"],["обновляется не из магазина","do‘kondan emas, boshqa joydan yangilanadi","updates from outside the store"],["Проверяю настройки браузеров: поиск, домашняя страница, ссылки, расширения...","Brauzer sozlamalari tekshirilmoqda: qidiruv, bosh sahifa, havolalar, kengaytmalar...","Checking browser settings: search, home page, links, extensions..."],["    настройка сброшена — браузер вернёт значение по умолчанию","    sozlama tiklandi — brauzer standart qiymatni qaytaradi","    setting reset — the browser will restore the default"],["Лечит вирусы в браузерах: сам открывает Chrome или Edge на весь экран, открывает кучу вкладок, подменяет поиск и домашнюю страницу, подсовывает расширения.","Brauzerlardagi viruslarni davolaydi: Chrome yoki Edge’ni o‘zi butun ekranga ochadi, ko‘p vkladkalar ochadi, qidiruv va bosh sahifani almashtiradi, kengaytmalar qo‘shadi.","Cures browser viruses: opens Chrome or Edge full-screen by itself, opens piles of tabs, hijacks search and the home page, injects extensions."],["Запретить запуск браузера","Brauzer ishga tushishini taqiqlash","Block browser from starting"],["Если вирус открывает браузер без конца. Пока запрет включён, браузер не откроется вообще — выключите его после лечения.","Agar virus brauzerni to‘xtovsiz ochsa. Taqiq yoqilgan ekan, brauzer umuman ochilmaydi — davolagandan keyin uni o‘chiring.","If a virus keeps opening the browser. While the block is on, the browser won’t open at all — turn it off after the cleanup."],["Запретить запуск браузера {0}?\n\nОн будет закрыт и не откроется, пока вы не выключите запрет здесь же. Включайте, только если вирус открывает его без конца.","{0} brauzerining ishga tushishi taqiqlansinmi?\n\nU yopiladi va taqiqni shu yerda o‘chirmaguningizcha ochilmaydi. Faqat virus uni to‘xtovsiz ochayotgan bo‘lsa yoqing.","Block the {0} browser from starting?\n\nIt will be closed and won’t open until you turn the block off here. Only turn this on if a virus keeps opening it."],["{0}: запуск запрещён. После лечения не забудьте снять запрет.","{0}: ishga tushirish taqiqlandi. Davolagandan keyin taqiqni olib tashlashni unutmang.","{0}: blocked from starting. Don’t forget to remove the block after the cleanup."],["{0}: запуск снова разрешён.","{0}: ishga tushirishga yana ruxsat berildi.","{0}: allowed to start again."],["Не удалось изменить запрет. Запустите утилиту от имени администратора.","Taqiqni o‘zgartirib bo‘lmadi. Utilitani administrator sifatida ishga tushiring.","Could not change the block. Run the utility as administrator."],["Запрет запуска браузера","Brauzerni ishga tushirish taqiqi","Browser start block"],["Запуск запрещён: {0}. Если вирус уже удалён — снимите запрет.","Ishga tushirish taqiqlangan: {0}. Virus o‘chirilgan bo‘lsa — taqiqni olib tashlang.","Blocked from starting: {0}. If the virus is already removed, lift the block."],["ЛЕЧЕНИЕ БРАУЗЕРА — АВТОМАТИЧЕСКИ","BRAUZERNI DAVOLASH — AVTOMATIK","BROWSER CURE — AUTOMATIC"],["Шаг 1 из 5. Закрываю и блокирую браузеры, чтобы вирус не мог их открыть...","5 dan 1-qadam. Virus ochmasligi uchun brauzerlar yopilmoqda va bloklanmoqda...","Step 1 of 5. Closing and blocking browsers so the virus can’t open them..."],["Шаг 2 из 5. Ищу вирус...","5 dan 2-qadam. Virus qidirilmoqda...","Step 2 of 5. Looking for the virus..."],["Шаг 3 из 5. Удаляю найденное (всё сохраняется в карантин)...","5 dan 3-qadam. Topilganlar o‘chirilmoqda (hammasi karantinga saqlanadi)...","Step 3 of 5. Removing what was found (everything is saved to quarantine)..."],["Удалять нечего.","O‘chiradigan narsa yo‘q.","Nothing to remove."],["Шаг 4 из 5. Проверяю ещё раз...","5 dan 4-qadam. Yana bir bor tekshirilmoqda...","Step 4 of 5. Checking again..."],["Шаг 5 из 5. Включаю защиту и возвращаю браузеры...","5 dan 5-qadam. Himoya yoqilmoqda va brauzerlar qaytarilmoqda...","Step 5 of 5. Turning on protection and restoring browsers..."],["Браузеры снова работают.","Brauzerlar yana ishlayapti.","Browsers work again."],["ОБЯЗАТЕЛЬНО: с телефона смените пароль Google и проверьте в аккаунте «Устройства».","ALBATTA: telefondan Google parolini o‘zgartiring va hisobdagi «Qurilmalar»ni tekshiring.","IMPORTANT: from your phone, change your Google password and check «Devices» in your account."],["Вирус удалён не полностью (осталось: {0}). Браузеры оставлены заблокированными.","Virus to‘liq o‘chirilmadi (qoldi: {0}). Brauzerlar bloklangan holda qoldirildi.","The virus was not fully removed ({0} left). Browsers are left blocked."],["Нажмите «Безопасный режим», после перезагрузки снова запустите PocketCleaner и нажмите «Вылечить».","«Xavfsiz rejim»ni bosing, qayta yuklangandan keyin PocketCleaner’ni yana ishga tushiring va «Davolash»ni bosing.","Press «Safe mode», after the restart launch PocketCleaner again and press «Cure»."],["Вылечить","Davolash","Cure"],["Вылечить браузер одной кнопкой","Brauzerni bitta tugma bilan davolash","Cure the browser with one button"],["Сама закроет и заблокирует браузеры, найдёт и удалит вирус, проверит ещё раз, включит защиту и вернёт браузеры. Больше ничего нажимать не нужно — 2–5 минут.","Brauzerlarni o‘zi yopadi va bloklaydi, virusni topib o‘chiradi, yana tekshiradi, himoyani yoqadi va brauzerlarni qaytaradi. Boshqa hech narsa bosish shart emas — 2–5 daqiqa.","Closes and blocks the browsers, finds and removes the virus, checks again, turns on protection and restores the browsers by itself. Nothing else to press — 2–5 minutes."],["Вылечить браузер автоматически?\n\nВсе браузеры будут закрыты на 2–5 минут — сохраните то, что открыто в браузере.","Brauzer avtomatik davolansinmi?\n\nBarcha brauzerlar 2–5 daqiqaga yopiladi — brauzerda ochiq narsalarni saqlang.","Cure the browser automatically?\n\nAll browsers will be closed for 2–5 minutes — save whatever is open in the browser."],["Лечу браузер — подождите 2–5 минут...","Brauzer davolanmoqda — 2–5 daqiqa kuting...","Curing the browser — wait 2–5 minutes..."],["Удалено: {0}, но вирус ещё остался ({1}). Браузеры пока заблокированы. Нажмите «Безопасный режим», после перезагрузки снова откройте PocketCleaner и нажмите «Вылечить».","O‘chirildi: {0}, lekin virus hali qoldi ({1}). Brauzerlar hozircha bloklangan. «Xavfsiz rejim»ni bosing, qayta yuklangandan keyin PocketCleaner’ni yana oching va «Davolash»ni bosing.","Removed: {0}, but the virus is still there ({1} left). Browsers are blocked for now. Press «Safe mode», after the restart open PocketCleaner again and press «Cure»."],["Готово! Удалено следов вируса: {0}. Браузеры снова работают, защита включена. Обязательно смените пароль Google с телефона.","Tayyor! O‘chirilgan virus izlari: {0}. Brauzerlar yana ishlayapti, himoya yoqildi. Google parolini telefondan albatta o‘zgartiring.","Done! Virus traces removed: {0}. Browsers work again, protection is on. Be sure to change your Google password from your phone."],["Вирус не найден. Браузеры снова работают, защита включена.","Virus topilmadi. Brauzerlar yana ishlayapti, himoya yoqildi.","No virus found. Browsers work again, protection is on."],["Компьютер в безопасном режиме. Нажмите зелёную кнопку «Вылечить», дождитесь конца, затем нажмите «Выйти из безопасного режима».","Kompyuter xavfsiz rejimda. Yashil «Davolash» tugmasini bosing, tugashini kuting, keyin «Xavfsiz rejimdan chiqish»ni bosing.","The computer is in safe mode. Press the green «Cure» button, wait until it finishes, then press «Exit safe mode»."],["АВТОЛЕЧЕНИЕ — ПРОГРАММА ВСЁ ДЕЛАЕТ САМА","AVTODAVOLASH — DASTUR HAMMASINI O‘ZI QILADI","AUTO-CURE — THE PROGRAM DOES EVERYTHING ITSELF"],["Закрываю и временно блокирую браузеры, чтобы вирус не мешал...","Virus xalaqit bermasligi uchun brauzerlar yopilmoqda va vaqtincha bloklanmoqda...","Closing and temporarily blocking browsers so the virus can’t interfere..."],["Останавливаю опасные процессы...","Xavfli jarayonlar to‘xtatilmoqda...","Stopping dangerous processes..."],["Проход {0} из 3: ищу угрозы...","3 dan {0}-o‘tish: tahdidlar qidirilmoqda...","Pass {0} of 3: looking for threats..."],["Найдено угроз: {0}. Удаляю...","Tahdidlar topildi: {0}. O‘chirilmoqda...","Threats found: {0}. Removing..."],["Финальная проверка...","Yakuniy tekshiruv...","Final check..."],["ГОТОВО. Удалено угроз: {0}. Компьютер чист.","TAYYOR. O‘chirilgan tahdidlar: {0}. Kompyuter toza.","DONE. Threats removed: {0}. The computer is clean."],["Осталось угроз: {0} — нужен безопасный режим.","Qolgan tahdidlar: {0} — xavfsiz rejim kerak.","Threats left: {0} — safe mode is needed."],["Еженедельное автолечение включено (каждую среду в 13:00, в фоне).","Haftalik avtodavolash yoqildi (har chorshanba 13:00 da, fonda).","Weekly auto-cure is on (every Wednesday at 13:00, in the background)."],["Вылечить всё","Hammasini davolash","Cure everything"],["Вылечить всё автоматически","Hammasini avtomatik davolash","Cure everything automatically"],["Только проверить","Faqat tekshirish","Check only"],["«Вылечить всё» — программа сама найдёт и удалит угрозы, повторит, пока не станет чисто, при необходимости сама перезагрузится в безопасный режим и обратно, включит защиту и еженедельную фоновую проверку. «Только проверить» — ничего не удаляет, только показывает итог.","«Hammasini davolash» — dastur tahdidlarni o‘zi topib o‘chiradi, toza bo‘lguncha takrorlaydi, kerak bo‘lsa xavfsiz rejimga va qaytib o‘zi qayta yuklanadi, himoya va haftalik fon tekshiruvini yoqadi. «Faqat tekshirish» — hech narsani o‘chirmaydi, faqat xulosani ko‘rsatadi.","«Cure everything» — the program finds and removes threats by itself, repeats until clean, restarts into safe mode and back if needed, and turns on protection and a weekly background check. «Check only» — removes nothing, just shows a summary."],["Вирус удалён не полностью","Virus to‘liq o‘chirilmadi","The virus was not fully removed"],["Осталось угроз: {0}. Программа продолжит лечение в безопасном режиме.","Qolgan tahdidlar: {0}. Dastur davolashni xavfsiz rejimda davom ettiradi.","Threats left: {0}. The program will continue the cure in safe mode."],["Вылечено! Удалено угроз: {0}","Davolandi! O‘chirilgan tahdidlar: {0}","Cured! Threats removed: {0}"],["Компьютер чист. Обязательно смените пароль Google и пароли от почты и банков — с телефона.","Kompyuter toza. Google, pochta va bank parollarini telefondan albatta o‘zgartiring.","The computer is clean. Be sure to change your Google, email and bank passwords from your phone."],["Угроз не найдено. Защита включена, раз в неделю программа сама проверит компьютер.","Tahdidlar topilmadi. Himoya yoqilgan, dastur haftada bir marta kompyuterni o‘zi tekshiradi.","No threats found. Protection is on; the program will check the computer itself once a week."],["Удалено угроз","O‘chirilgan tahdidlar","Threats removed"],["{0} (проходов проверки: {1}). Всё сохранено в карантин — можно вернуть.","{0} (tekshiruv o‘tishlari: {1}). Hammasi karantinda saqlangan — qaytarish mumkin.","{0} (scan passes: {1}). Everything is saved to quarantine and can be restored."],["Осталось угроз","Qolgan tahdidlar","Threats left"],["{0}. Нужна перезагрузка в безопасный режим.","{0}. Xavfsiz rejimda qayta yuklash kerak.","{0}. A restart into safe mode is needed."],["Остановлено опасных процессов","To‘xtatilgan xavfli jarayonlar","Dangerous processes stopped"],["Запрещены рекламные уведомления","Reklama bildirishnomalari taqiqlandi","Ad notifications blocked"],["Сайтов: {0}.","Saytlar: {0}.","Sites: {0}."],["Защитник нашёл и удалил","Himoyachi topdi va o‘chirdi","Defender found and removed"],["Защита от браузер-блокировщика","Brauzer-bloklovchidan himoya","Browser-locker protection"],["Работает в фоне постоянно.","Doimiy ravishda fonda ishlaydi.","Always running in the background."],["Еженедельное автолечение","Haftalik avtodavolash","Weekly auto-cure"],["Каждую среду в 13:00 программа сама проверит и вылечит компьютер в фоне.","Har chorshanba 13:00 da dastur kompyuterni fonda o‘zi tekshiradi va davolaydi.","Every Wednesday at 13:00 the program checks and cures the computer in the background."],["Смените пароли","Parollarni o‘zgartiring","Change your passwords"],["Вирус мог украсть пароли из браузера. С телефона смените пароль Google, почты и банков, проверьте «Устройства» в аккаунте Google.","Virus brauzerdagi parollarni o‘g‘irlagan bo‘lishi mumkin. Telefondan Google, pochta va bank parollarini o‘zgartiring, Google hisobidagi «Qurilmalar»ni tekshiring.","The virus may have stolen browser passwords. From your phone, change your Google, email and bank passwords and check «Devices» in your Google account."],["Вылечить всё автоматически?\n\nПрограмма сама найдёт и удалит всё опасное (с сохранением в карантин), закроет браузеры на время лечения и, если понадобится, сама перезагрузит компьютер в безопасный режим и обратно.\n\nСохраните открытые документы. Займёт 10–30 минут.","Hammasi avtomatik davolansinmi?\n\nDastur barcha xavfli narsalarni o‘zi topib o‘chiradi (karantinga saqlab), davolash vaqtida brauzerlarni yopadi va kerak bo‘lsa kompyuterni xavfsiz rejimga va qaytib o‘zi qayta yuklaydi.\n\nOchiq hujjatlarni saqlang. 10–30 daqiqa vaqt oladi.","Cure everything automatically?\n\nThe program will find and remove everything dangerous (saving it to quarantine), close browsers during the cure and, if needed, restart the computer into safe mode and back by itself.\n\nSave your open documents. Takes 10–30 minutes."],["Автолечение — программа всё делает сама...","Avtodavolash — dastur hammasini o‘zi qilmoqda...","Auto-cure — the program is doing everything itself..."],["Лечение в безопасном режиме закончено. Через 15 секунд компьютер перезагрузится в обычный режим.","Xavfsiz rejimda davolash tugadi. 15 soniyadan keyin kompyuter oddiy rejimda qayta yuklanadi.","The safe-mode cure is finished. The computer will restart in normal mode in 15 seconds."],["Вирус сопротивляется. Через 30 секунд компьютер сам перезагрузится в безопасный режим, программа запустится сама и долечит. Если Windows спросит разрешение — нажмите «Да».","Virus qarshilik ko‘rsatmoqda. 30 soniyadan keyin kompyuter xavfsiz rejimda o‘zi qayta yuklanadi, dastur o‘zi ishga tushib davolashni tugatadi. Agar Windows ruxsat so‘rasa — «Ha»ni bosing.","The virus is fighting back. In 30 seconds the computer will restart into safe mode, the program will start by itself and finish the cure. If Windows asks for permission, click «Yes»."],["Не удалось перейти в безопасный режим. Нажмите «Безопасный режим» в разделе «Браузер-блокировщик».","Xavfsiz rejimga o‘tib bo‘lmadi. «Brauzer-bloklovchi» bo‘limida «Xavfsiz rejim»ni bosing.","Could not switch to safe mode. Press «Safe mode» in the «Browser locker» section."],["Даже после безопасного режима часть угроз осталась. Скачайте бесплатный Kaspersky Virus Removal Tool (KVRT) и запустите полную проверку.","Xavfsiz rejimdan keyin ham ba’zi tahdidlar qoldi. Bepul Kaspersky Virus Removal Tool (KVRT) ni yuklab oling va to‘liq tekshiruvni ishga tushiring.","Some threats remain even after safe mode. Download the free Kaspersky Virus Removal Tool (KVRT) and run a full scan."],["Вылечено! Смените пароль Google с телефона.","Davolandi! Google parolini telefondan o‘zgartiring.","Cured! Change your Google password from your phone."],["Угроз не найдено — компьютер чист.","Tahdidlar topilmadi — kompyuter toza.","No threats found — the computer is clean."],["Продолжаю автолечение в безопасном режиме — ничего нажимать не нужно.","Avtodavolash xavfsiz rejimda davom etmoqda — hech narsa bosish shart emas.","Continuing the auto-cure in safe mode — nothing to press."],["Автолечение завершено. Удалено угроз: {0}. Компьютер чист — смените пароль Google с телефона.","Avtodavolash yakunlandi. O‘chirilgan tahdidlar: {0}. Kompyuter toza — Google parolini telefondan o‘zgartiring.","Auto-cure complete. Threats removed: {0}. The computer is clean — change your Google password from your phone."],["Автолечение завершено, но осталось угроз: {0}. Нажмите «Вылечить всё» ещё раз или проверьте компьютер KVRT.","Avtodavolash yakunlandi, lekin tahdidlar qoldi: {0}. «Hammasini davolash»ni yana bosing yoki kompyuterni KVRT bilan tekshiring.","Auto-cure complete, but threats remain: {0}. Press «Cure everything» again or scan the computer with KVRT."],["TELEGRAM НЕ РАБОТАЕТ — ПОЧИНКА","TELEGRAM ISHLAMAYAPTI — TUZATISH","TELEGRAM NOT WORKING — REPAIR"],["Telegram: {0}","Telegram: {0}","Telegram: {0}"],["Telegram Desktop не найден в обычных папках — проверю сеть и систему.","Telegram Desktop odatiy papkalarda topilmadi — tarmoq va tizimni tekshiraman.","Telegram Desktop wasn’t found in the usual folders — checking the network and system."],["1. Проверяю время на компьютере...","1. Kompyuterdagi vaqt tekshirilmoqda...","1. Checking the computer clock..."],["  часы отстают/спешат на {0} сек — синхронизирую","  soat {0} soniya farq qilmoqda — sinxronlanmoqda","  the clock is off by {0} s — syncing"],["  время выставлено по серверу в интернете","  vaqt internetdagi server bo‘yicha o‘rnatildi","  time set from an internet server"],["Время на компьютере","Kompyuterdagi vaqt","Computer clock"],["Было сбито на {0} сек — исправлено. Если сбивается после каждого выключения, замените батарейку CR2032 на материнской плате.","{0} soniyaga noto‘g‘ri edi — tuzatildi. Agar har o‘chirishdan keyin buzilsa, ona platadagi CR2032 batareyasini almashtiring.","It was off by {0} s — fixed. If it drifts after every shutdown, replace the CR2032 battery on the motherboard."],["Верное, синхронизация с интернетом включена.","To‘g‘ri, internet bilan sinxronlash yoqilgan.","Correct; internet time sync is on."],["Часовой пояс","Vaqt mintaqasi","Time zone"],["Сейчас: {0}. Для Узбекистана нужен UTC+5 (Ташкент) — проверьте в Параметры → Время.","Hozir: {0}. O‘zbekiston uchun UTC+5 (Toshkent) kerak — Sozlamalar → Vaqt bo‘limida tekshiring.","Currently: {0}. Uzbekistan needs UTC+5 (Tashkent) — check Settings → Time."],["2. Проверяю брандмауэр...","2. Brandmauer tekshirilmoqda...","2. Checking the firewall..."],["Брандмауэр","Brandmauer","Firewall"],["Удалено правил, блокировавших Telegram: {0}.","Telegram’ni bloklagan qoidalar o‘chirildi: {0}.","Rules that blocked Telegram removed: {0}."],["Блокировок нет, Telegram разрешён.","Bloklar yo‘q, Telegram’ga ruxsat berilgan.","No blocks; Telegram is allowed."],["3. Проверяю hosts и прокси...","3. hosts va proksi tekshirilmoqda...","3. Checking hosts and proxy..."],["hosts и прокси","hosts va proksi","hosts and proxy"],["Исправлено: {0}.","Tuzatildi: {0}.","Fixed: {0}."],["Чисто.","Toza.","Clean."],["4. Проверяю связь с серверами Telegram...","4. Telegram serverlari bilan aloqa tekshirilmoqda...","4. Checking connection to Telegram servers..."],["  серверов доступно: {0} из {1}","  mavjud serverlar: {1} tadan {0}","  servers reachable: {0} of {1}"],["  серверы недоступны — сбрасываю сеть Windows...","  serverlar mavjud emas — Windows tarmog‘i tiklanmoqda...","  servers unreachable — resetting Windows networking..."],["Серверы Telegram","Telegram serverlari","Telegram servers"],["Доступны: {0} из {1}.","Mavjud: {1} tadan {0}.","Reachable: {0} of {1}."],["Интернет работает, но серверы Telegram недоступны: их режет роутер или провайдер. Компьютер тут ни при чём — переустановка Windows не поможет.","Internet ishlayapti, lekin Telegram serverlari mavjud emas: ularni router yoki provayder to‘sib qo‘ygan. Kompyuter aybdor emas — Windows’ni qayta o‘rnatish yordam bermaydi.","The internet works but Telegram servers are unreachable: the router or ISP is blocking them. The computer isn’t the problem — reinstalling Windows won’t help."],["Интернет","Internet","Internet"],["Интернета нет совсем. Проверьте кабель, Wi-Fi и роутер.","Internet umuman yo‘q. Kabel, Wi-Fi va routerni tekshiring.","No internet at all. Check the cable, Wi-Fi and router."],["Сторонний антивирус","Boshqa antivirus","Third-party antivirus"],["Установлен: {0}. Если Telegram снова отвалится — добавьте Telegram в исключения его веб-защиты или файрвола.","O‘rnatilgan: {0}. Agar Telegram yana uzilsa — Telegram’ni uning veb-himoyasi yoki faervoli istisnolariga qo‘shing.","Installed: {0}. If Telegram drops again, add Telegram to its web protection or firewall exclusions."],["  версия Telegram {0} устарела — обновляю...","  Telegram {0} versiyasi eskirgan — yangilanmoqda...","  Telegram version {0} is outdated — updating..."],["Версия Telegram","Telegram versiyasi","Telegram version"],["Была {0} — обновлена до последней.","{0} edi — eng so‘nggisiga yangilandi.","Was {0} — updated to the latest."],["Устарела ({0}). Скачайте новую с desktop.telegram.org.","Eskirgan ({0}). Yangisini desktop.telegram.org dan yuklab oling.","Outdated ({0}). Download the new one from desktop.telegram.org."],["{0} — актуальная.","{0} — dolzarb.","{0} — up to date."],["5. Запускаю Telegram и жду подключения...","5. Telegram ishga tushirilmoqda va ulanish kutilmoqda...","5. Starting Telegram and waiting for it to connect..."],["Telegram подключился!","Telegram ulandi!","Telegram connected!"],["Telegram запущен, но подключение пока не подтвердилось.","Telegram ishga tushdi, lekin ulanish hali tasdiqlanmadi.","Telegram started, but the connection isn’t confirmed yet."],["Совет: в Telegram → Настройки → Продвинутые → Тип соединения включите прокси. Или раздайте интернет с телефона и проверьте.","Maslahat: Telegram → Sozlamalar → Kengaytirilgan → Ulanish turi bo‘limida proksini yoqing. Yoki telefondan internet tarqatib tekshiring.","Tip: in Telegram → Settings → Advanced → Connection type, turn on a proxy. Or share internet from your phone and check."],["Частые проблемы","Ko‘p uchraydigan muammolar","Common problems"],["Что-то не работает? Выберите проблему — программа сама найдёт причину и починит.","Nimadir ishlamayaptimi? Muammoni tanlang — dastur sababini o‘zi topib tuzatadi.","Something not working? Pick the problem — the program finds the cause and fixes it itself."],["Telegram не работает","Telegram ishlamayapti","Telegram not working"],["Крутится «Соединение» и сообщения не приходят. Программа сама проверит время, брандмауэр, hosts, прокси, сеть и связь с серверами Telegram и всё починит.","«Ulanish» aylanib turadi va xabarlar kelmaydi. Dastur vaqt, brandmauer, hosts, proksi, tarmoq va Telegram serverlari bilan aloqani o‘zi tekshirib, hammasini tuzatadi.","«Connecting» keeps spinning and messages don’t arrive. The program checks the clock, firewall, hosts, proxy, network and connection to Telegram servers and fixes everything."],["Крутится «Соединение»","«Ulanish» aylanib turibdi","«Connecting» keeps spinning"],["Починить","Tuzatish","Fix"],["Починить Telegram одной кнопкой","Telegram’ni bitta tugma bilan tuzatish","Fix Telegram with one button"],["Синхронизирует время, уберёт блокировки в брандмауэре и hosts, сбросит прокси и сеть, обновит Telegram, запустит его и проверит, что он подключился. 1–3 минуты.","Vaqtni sinxronlaydi, brandmauer va hosts’dagi bloklarni olib tashlaydi, proksi va tarmoqni tiklaydi, Telegram’ni yangilaydi, ishga tushiradi va ulanganini tekshiradi. 1–3 daqiqa.","Syncs the clock, removes firewall and hosts blocks, resets proxy and network, updates Telegram, starts it and checks that it connected. 1–3 minutes."],["Telegram работает!","Telegram ishlayapti!","Telegram works!"],["Подключение к серверам Telegram подтверждено.","Telegram serverlariga ulanish tasdiqlandi.","The connection to Telegram servers is confirmed."],["Telegram блокирует сеть, а не компьютер","Telegram’ni kompyuter emas, tarmoq bloklayapti","The network is blocking Telegram, not the computer"],["Серверы Telegram недоступны через этот интернет. Включите прокси в Telegram (Настройки → Продвинутые → Тип соединения) или проверьте роутер. Переустановка Windows не поможет.","Bu internet orqali Telegram serverlari mavjud emas. Telegram’da proksini yoqing (Sozlamalar → Kengaytirilgan → Ulanish turi) yoki routerni tekshiring. Windows’ni qayta o‘rnatish yordam bermaydi.","Telegram servers are unreachable through this internet connection. Turn on a proxy in Telegram (Settings → Advanced → Connection type) or check the router. Reinstalling Windows won’t help."],["Нет интернета","Internet yo‘q","No internet"],["Проверьте кабель, Wi-Fi и роутер, затем нажмите «Починить» ещё раз.","Kabel, Wi-Fi va routerni tekshiring, keyin «Tuzatish»ni yana bosing.","Check the cable, Wi-Fi and router, then press «Fix» again."],["Исправлено, но подключение не подтвердилось","Tuzatildi, lekin ulanish tasdiqlanmadi","Fixed, but the connection isn’t confirmed"],["Перезагрузите компьютер (сеть была сброшена) и откройте Telegram. Если снова не работает — нажмите «Починить» ещё раз.","Kompyuterni qayta yuklang (tarmoq tiklandi) va Telegram’ni oching. Yana ishlamasa — «Tuzatish»ni yana bosing.","Restart the computer (the network was reset) and open Telegram. If it still doesn’t work, press «Fix» again."],["Чиню Telegram — 1–3 минуты...","Telegram tuzatilmoqda — 1–3 daqiqa...","Fixing Telegram — 1–3 minutes..."],["Подробности — на экране.","Tafsilotlar — ekranda.","Details are on screen."],["• Telegram не работает (Частые проблемы) — одной кнопкой: время, брандмауэр, hosts, прокси, сброс сети, обновление Telegram и проверка подключения.","• Telegram ishlamayapti (Ko‘p uchraydigan muammolar) — bitta tugma bilan: vaqt, brandmauer, hosts, proksi, tarmoqni tiklash, Telegram’ni yangilash va ulanishni tekshirish.","• Telegram not working (Common problems) — one button: clock, firewall, hosts, proxy, network reset, Telegram update and connection check."],["ПРИНТЕР НЕ ПЕЧАТАЕТ — ПОЧИНКА","PRINTER CHOP ETMAYAPTI — TUZATISH","PRINTER NOT PRINTING — REPAIR"],["Служба печати","Chop etish xizmati","Print service"],["Перезапущена, удалено зависших заданий: {0}.","Qayta ishga tushirildi, osilib qolgan vazifalar o‘chirildi: {0}.","Restarted, stuck jobs removed: {0}."],["Не запускается. Запустите «Восстановление Windows» в разделе «Ремонт».","Ishga tushmayapti. «Ta’mirlash» bo‘limida «Windows’ni tiklash»ni ishga tushiring.","Won’t start. Run «Windows repair» in the «Repair» section."],["Служба печати сломана","Chop etish xizmati buzilgan","The print service is broken"],["Без неё Windows не может печатать.","Usiz Windows chop eta olmaydi.","Windows can’t print without it."],["Принтеры","Printerlar","Printers"],["Ни одного настоящего принтера не установлено. Подключите принтер и установите драйвер с сайта производителя.","Birorta ham haqiqiy printer o‘rnatilmagan. Printerni ulang va ishlab chiqaruvchi saytidan drayverni o‘rnating.","No real printer is installed. Connect the printer and install the driver from the manufacturer’s website."],["Принтер не установлен","Printer o‘rnatilmagan","Printer not installed"],["В Windows нет ни одного физического принтера.","Windows’da birorta ham jismoniy printer yo‘q.","Windows has no physical printer."],["Был в режиме «Работать автономно» — включён обратно.","«Avtonom ishlash» rejimida edi — qayta yoqildi.","Was set to «Use printer offline» — turned back on."],["Принтер по умолчанию","Standart printer","Default printer"],["Был «{0}» — теперь «{1}».","«{0}» edi — endi «{1}».","Was «{0}» — now «{1}»."],["Связь с принтером","Printer bilan aloqa","Printer connection"],["Принтер отвечает по сети ({0}).","Printer tarmoq orqali javob bermoqda ({0}).","The printer responds over the network ({0})."],["Принтер не отвечает по сети ({0}). Проверьте, что он включён и подключён к той же сети (кабель или Wi-Fi).","Printer tarmoq orqali javob bermayapti ({0}). U yoqilgan va shu tarmoqqa ulanganini tekshiring (kabel yoki Wi-Fi).","The printer doesn’t respond over the network ({0}). Check that it’s on and connected to the same network (cable or Wi-Fi)."],["Пробная страница","Sinov sahifasi","Test page"],["Отправлена на «{0}».","«{0}» ga yuborildi.","Sent to «{0}»."],["Не удалось отправить — переустановите драйвер принтера.","Yuborib bo‘lmadi — printer drayverini qayta o‘rnating.","Couldn’t send — reinstall the printer driver."],["Принтер готов","Printer tayyor","Printer ready"],["Пробная страница отправлена. Если она не вышла — проверьте бумагу, картридж и кабель.","Sinov sahifasi yuborildi. Agar chiqmasa — qog‘oz, kartrij va kabelni tekshiring.","The test page was sent. If it didn’t come out, check the paper, cartridge and cable."],["Принтер починен не полностью","Printer to‘liq tuzatilmadi","Printer not fully fixed"],["Смотрите пункты ниже.","Quyidagi bandlarni ko‘ring.","See the items below."],["НЕТ ИНТЕРНЕТА — ДИАГНОСТИКА И ПОЧИНКА","INTERNET YO‘Q — DIAGNOSTIKA VA TUZATISH","NO INTERNET — DIAGNOSIS AND REPAIR"],["Сетевые адаптеры","Tarmoq adapterlari","Network adapters"],["Включено отключённых: {0}.","O‘chirilganlar yoqildi: {0}.","Re-enabled: {0}."],["Подключение","Ulanish","Connection"],["Кабель не подключён и Wi-Fi не подключён ни к одной сети. Вставьте кабель или выберите Wi-Fi внизу справа.","Kabel ulanmagan va Wi-Fi hech bir tarmoqqa ulanmagan. Kabelni ulang yoki pastki o‘ng burchakda Wi-Fi’ni tanlang.","No cable is plugged in and Wi-Fi isn’t connected to any network. Plug in the cable or pick a Wi-Fi network at the bottom right."],["Нет подключения к сети","Tarmoqqa ulanish yo‘q","No network connection"],["Компьютер не подключён ни кабелем, ни по Wi-Fi.","Kompyuter na kabel, na Wi-Fi orqali ulangan.","The computer isn’t connected by cable or Wi-Fi."],["Активно: {0}.","Faol: {0}.","Active: {0}."],["  адрес не получен — запрашиваю заново...","  manzil olinmadi — qayta so‘ralmoqda...","  no address — requesting again..."],["IP-адрес","IP-manzil","IP address"],["Роутер не выдаёт адрес. Выключите роутер из розетки на 30 секунд и включите снова.","Router manzil bermayapti. Routerni 30 soniyaga rozetkadan uzing va qayta yoqing.","The router isn’t handing out an address. Unplug the router for 30 seconds and plug it back in."],["Проблема в роутере","Muammo routerda","The problem is the router"],["Компьютер подключён, но роутер не выдаёт ему адрес.","Kompyuter ulangan, lekin router unga manzil bermayapti.","The computer is connected but the router isn’t giving it an address."],["{0}, роутер {1}.","{0}, router {1}.","{0}, router {1}."],["  роутер не отвечает — перезапускаю сетевой адаптер...","  router javob bermayapti — tarmoq adapteri qayta ishga tushirilmoqda...","  router not responding — restarting the network adapter..."],["Роутер","Router","Router"],["Роутер {0} не отвечает. Проверьте кабель или перезагрузите роутер.","Router {0} javob bermayapti. Kabelni tekshiring yoki routerni qayta yuklang.","Router {0} isn’t responding. Check the cable or restart the router."],["Проблема в роутере или кабеле","Muammo routerda yoki kabelda","The problem is the router or cable"],["Компьютер не может достучаться до роутера.","Kompyuter routerga ulana olmayapti.","The computer can’t reach the router."],["Отвечает.","Javob bermoqda.","Responding."],["  интернета нет — сбрасываю сеть Windows...","  internet yo‘q — Windows tarmog‘i tiklanmoqda...","  no internet — resetting Windows networking..."],["Роутер работает, но интернета через него нет. Позвоните провайдеру или проверьте оплату.","Router ishlayapti, lekin u orqali internet yo‘q. Provayderga qo‘ng‘iroq qiling yoki to‘lovni tekshiring.","The router works but there’s no internet through it. Call your ISP or check your payment."],["Проблема у провайдера","Muammo provayderda","The problem is the ISP"],["Компьютер и роутер в порядке, интернет не приходит от провайдера.","Kompyuter va router joyida, internet provayderdan kelmayapti.","The computer and router are fine; internet isn’t coming from the ISP."],["Есть.","Bor.","Yes."],["Не работал — включён DNS Google и Cloudflare.","Ishlamadi — Google va Cloudflare DNS yoqildi.","Wasn’t working — switched to Google and Cloudflare DNS."],["Названия сайтов не открываются даже через DNS Google.","Sayt nomlari hatto Google DNS orqali ham ochilmayapti.","Site names don’t resolve even with Google DNS."],["Работает.","Ishlayapti.","Works."],["Удалён чужой прокси: {0}.","Begona proksi o‘chirildi: {0}.","Foreign proxy removed: {0}."],["Интернет работает","Internet ishlayapti","Internet works"],["Сайты открываются.","Saytlar ochilmoqda.","Sites open."],["Сеть есть, но сайты пока не открываются","Tarmoq bor, lekin saytlar hali ochilmayapti","Network is up, but sites don’t open yet"],["Перезагрузите компьютер — сеть была сброшена.","Kompyuterni qayta yuklang — tarmoq tiklandi.","Restart the computer — the network was reset."],["ОБНОВЛЕНИЯ WINDOWS — СБРОС","WINDOWS YANGILANISHLARI — TIKLASH","WINDOWS UPDATE — RESET"],["Кэш обновлений","Yangilanishlar keshi","Update cache"],["Сброшен ({0} из 2 папок).","Tiklandi (2 papkadan {0}).","Reset ({0} of 2 folders)."],["Службы обновлений","Yangilanish xizmatlari","Update services"],["Были отключены (кем-то специально?) — включены: {0}.","O‘chirilgan edi (kimdir ataylabmi?) — yoqildi: {0}.","Were disabled (on purpose?) — enabled: {0}."],["Поиск обновлений","Yangilanishlarni qidirish","Update search"],["Запущен заново.","Qayta ishga tushirildi.","Restarted."],["Место на диске C","C diskdagi joy","Space on drive C"],["Свободно только {0} — для обновлений нужно минимум 10 ГБ.","Faqat {0} bo‘sh — yangilanishlar uchun kamida 10 GB kerak.","Only {0} free — updates need at least 10 GB."],["Центр обновлений сброшен","Yangilanish markazi tiklandi","Windows Update reset"],["Откройте Параметры → Центр обновления Windows → «Проверить наличие обновлений». Если ошибка повторится — «Ремонт» → «Восстановление Windows».","Sozlamalar → Windows Update → «Yangilanishlarni tekshirish»ni oching. Xato takrorlansa — «Ta’mirlash» → «Windows’ni tiklash».","Open Settings → Windows Update → «Check for updates». If the error repeats — «Repair» → «Windows repair»."],["ПУСК, ПОИСК И ПАНЕЛЬ ЗАДАЧ — ПОЧИНКА","PUSK, QIDIRUV VA VAZIFALAR PANELI — TUZATISH","START, SEARCH AND TASKBAR — REPAIR"],["Служба поиска","Qidiruv xizmati","Search service"],["Была отключена — включена.","O‘chirilgan edi — yoqildi.","Was disabled — enabled."],["Компоненты Пуска","Pusk komponentlari","Start components"],["Перерегистрировано: {0}.","Qayta ro‘yxatdan o‘tkazildi: {0}.","Re-registered: {0}."],["Проводник и панель задач","Explorer va vazifalar paneli","Explorer and taskbar"],["Перезапущены.","Qayta ishga tushirildi.","Restarted."],["Пуск и поиск перезапущены","Pusk va qidiruv qayta ishga tushirildi","Start and search restarted"],["Нажмите кнопку Пуск. Если всё ещё не работает — перезагрузите компьютер.","Pusk tugmasini bosing. Hali ham ishlamasa — kompyuterni qayta yuklang.","Press the Start button. If it still doesn’t work, restart the computer."],["НЕТ ЗВУКА ИЛИ МИКРОФОНА — ПОЧИНКА","OVOZ YOKI MIKROFON YO‘Q — TUZATISH","NO SOUND OR MICROPHONE — REPAIR"],["Службы звука","Ovoz xizmatlari","Audio services"],["Не запускаются — запустите «Восстановление Windows».","Ishga tushmayapti — «Windows’ni tiklash»ni ishga tushiring.","Won’t start — run «Windows repair»."],["Звуковые устройства","Ovoz qurilmalari","Audio devices"],["Включено отключённых или сбойных: {0}.","O‘chirilgan yoki nosozlari yoqildi: {0}.","Disabled or failing devices enabled: {0}."],["звук был выключен","ovoz o‘chirilgan edi","sound was muted"],["громкость была почти на нуле","ovoz balandligi deyarli nolda edi","volume was almost zero"],["Динамики","Karnaylar","Speakers"],[" — исправлено."," — tuzatildi."," — fixed."],["исправлено.","tuzatildi.","fixed."],["Громкость {0}%.","Ovoz balandligi {0}%.","Volume {0}%."],["Устройство вывода звука не найдено. Подключите колонки или наушники; если подключены — установите драйвер звука (обычно Realtek) с сайта производителя.","Ovoz chiqarish qurilmasi topilmadi. Karnay yoki quloqchinni ulang; ulangan bo‘lsa — ishlab chiqaruvchi saytidan ovoz drayverini (odatda Realtek) o‘rnating.","No audio output device found. Connect speakers or headphones; if connected, install the audio driver (usually Realtek) from the manufacturer’s website."],["микрофон был выключен","mikrofon o‘chirilgan edi","the microphone was muted"],["чувствительность была низкой","sezgirlik past edi","sensitivity was low"],["Микрофон","Mikrofon","Microphone"],["Включён.","Yoqilgan.","On."],["Микрофон не найден. Подключите его; у наушников с одним штекером нужен разъём «комбо».","Mikrofon topilmadi. Uni ulang; bitta shtekerli quloqchinlarga «kombo» ulagich kerak.","No microphone found. Connect one; single-plug headsets need a «combo» jack."],["Доступ к микрофону","Mikrofonga ruxsat","Microphone access"],["Был запрещён в настройках конфиденциальности — разрешён.","Maxfiylik sozlamalarida taqiqlangan edi — ruxsat berildi.","Was blocked in privacy settings — allowed."],["Звук починен","Ovoz tuzatildi","Sound fixed"],["Должен был прозвучать сигнал. Не слышно — проверьте, что колонки включены и выбраны в значке звука внизу справа.","Signal eshitilishi kerak edi. Eshitilmasa — karnaylar yoqilganini va pastki o‘ngdagi ovoz belgisida tanlanganini tekshiring.","You should have heard a beep. If not, check that the speakers are on and selected in the sound icon at the bottom right."],["Звук починен не полностью","Ovoz to‘liq tuzatilmadi","Sound not fully fixed"],["КОМПЬЮТЕР ТОРМОЗИТ — УСКОРЕНИЕ","KOMPYUTER SEKIN ISHLAYAPTI — TEZLASHTIRISH","PC IS SLOW — SPEED UP"],["Опасные процессы","Xavfli jarayonlar","Dangerous processes"],["Остановлено и отправлено в карантин: {0}.","To‘xtatildi va karantinga yuborildi: {0}.","Stopped and quarantined: {0}."],["Грузят процессор","Protsessorni yuklamoqda","Loading the CPU"],["Убрано из автозапуска: {0}. Сами программы остались и открываются вручную.","Avtoyuklashdan olib tashlandi: {0}. Dasturlarning o‘zi qoldi va qo‘lda ochiladi.","Removed from startup: {0}. The programs themselves remain and open manually."],["Лишнего нет.","Ortiqcha narsa yo‘q.","Nothing extra."],["Мусор","Keraksiz fayllar","Junk"],["Свободно только {0}. Откройте «Диагностика» → «Большие файлы».","Faqat {0} bo‘sh. «Diagnostika» → «Katta fayllar»ni oching.","Only {0} free. Open «Diagnostics» → «Large files»."],["Электропитание","Quvvat","Power"],["Был режим «Экономия энергии» — включён «Сбалансированный».","«Energiya tejash» rejimi edi — «Muvozanatli» yoqildi.","Was on «Power saver» — switched to «Balanced»."],["Оперативная память","Operativ xotira","RAM"],["Всего {0} ГБ. Для Windows 10/11 нужно минимум 8 ГБ — это главная причина тормозов.","Jami {0} GB. Windows 10/11 uchun kamida 8 GB kerak — sekinlikning asosiy sababi shu.","Only {0} GB. Windows 10/11 needs at least 8 GB — this is the main cause of slowness."],["Windows стоит на обычном жёстком диске (HDD). Замена на SSD ускорит компьютер в 3–5 раз.","Windows oddiy qattiq diskda (HDD) turibdi. SSD ga almashtirish kompyuterni 3–5 barobar tezlashtiradi.","Windows is on a regular hard drive (HDD). Replacing it with an SSD will make the PC 3–5 times faster."],["Компьютер ускорен","Kompyuter tezlashtirildi","PC sped up"],["Перезагрузите компьютер, чтобы изменения автозагрузки вступили в силу.","Avtoyuklash o‘zgarishlari kuchga kirishi uchun kompyuterni qayta yuklang.","Restart the computer for startup changes to take effect."],["НЕ ВИДИТ ФЛЕШКУ — ПОЧИНКА","FLESHKANI KO‘RMAYAPTI — TUZATISH","USB DRIVE NOT DETECTED — REPAIR"],["Запрет флешек","Fleshka taqiqi","USB drive block"],["Флешки были запрещены в системе — запрет снят.","Fleshkalar tizimda taqiqlangan edi — taqiq olib tashlandi.","USB drives were blocked in the system — block lifted."],["Политика","Siyosat","Policy"],["Политика запрета съёмных дисков удалена.","Olinadigan disklarni taqiqlash siyosati o‘chirildi.","The removable-disk block policy was removed."],["Сбойные устройства","Nosoz qurilmalar","Failing devices"],["Перезапущено: {0}.","Qayta ishga tushirildi: {0}.","Restarted: {0}."],["Буква диска","Disk harfi","Drive letter"],["Флешке не была назначена буква — назначена: {0}.","Fleshkaga harf berilmagan edi — berildi: {0}.","The USB drive had no letter — assigned: {0}."],["Энергосбережение USB","USB energiya tejash","USB power saving"],["Отключено (порты больше не засыпают).","O‘chirildi (portlar endi uxlamaydi).","Turned off (ports no longer sleep)."],["Флешка видна","Fleshka ko‘rinmoqda","USB drive visible"],["Найдено: {0}. Если файлы стали ярлыками — откройте «Лечение флешки».","Topildi: {0}. Fayllar yorliqqa aylangan bo‘lsa — «Fleshkani davolash»ni oching.","Found: {0}. If files turned into shortcuts, open «USB drive repair»."],["Флешка пока не появилась","Fleshka hali paydo bo‘lmadi","The USB drive hasn’t appeared yet"],["Вставьте её в другой USB-порт (лучше сзади системного блока) и нажмите «Починить» ещё раз. Если её не видит ни один компьютер — флешка неисправна.","Uni boshqa USB-portga (yaxshisi tizim blokining orqasidagi) ulang va «Tuzatish»ni yana bosing. Agar uni hech bir kompyuter ko‘rmasa — fleshka nosoz.","Plug it into another USB port (preferably at the back of the PC) and press «Fix» again. If no computer sees it, the drive is faulty."],["WORD, EXCEL, 1С — ПОЧИНКА","WORD, EXCEL, 1C — TUZATISH","WORD, EXCEL, 1C — REPAIR"],["Зависшие программы","Qotib qolgan dasturlar","Hung programs"],["Закрыто: {0}.","Yopildi: {0}.","Closed: {0}."],["Шаблон Word","Word shabloni","Word template"],["Повреждённый шаблон Normal.dotm заменён (Word создаст новый, старый сохранён рядом).","Shikastlangan Normal.dotm shabloni almashtirildi (Word yangisini yaratadi, eskisi yonida saqlandi).","The damaged Normal.dotm template was replaced (Word will create a new one; the old one is kept next to it)."],["Отключённые надстройки","O‘chirilgan qo‘shimchalar","Disabled add-ins"],["Сброшен список аварийно отключённых элементов Office.","Office’ning favqulodda o‘chirilgan elementlari ro‘yxati tiklandi.","Office’s list of crash-disabled items was reset."],["  быстрое восстановление Office (несколько минут)...","  Office tezkor tiklanmoqda (bir necha daqiqa)...","  quick Office repair (a few minutes)..."],["Восстановление Office","Office’ni tiklash","Office repair"],["Выполнено быстрое восстановление.","Tezkor tiklash bajarildi.","Quick repair done."],["Старая версия Office — при необходимости восстановите через Панель управления → Программы → Microsoft Office → Изменить → Восстановить.","Office’ning eski versiyasi — kerak bo‘lsa Boshqaruv paneli → Dasturlar → Microsoft Office → O‘zgartirish → Tiklash orqali tiklang.","Old Office version — if needed, repair via Control Panel → Programs → Microsoft Office → Change → Repair."],["Кэш 1С","1C keshi","1C cache"],["Очищен ({0} папок). Базы и настройки не тронуты.","Tozalandi ({0} papka). Bazalar va sozlamalarga tegilmadi.","Cleared ({0} folders). Databases and settings untouched."],["Проверка","Tekshiruv","Check"],["Проблем не найдено.","Muammolar topilmadi.","No problems found."],["Office и 1С подготовлены","Office va 1C tayyorlandi","Office and 1C prepared"],["Откройте программу снова. Если Word всё равно не открывается — Win+R → winword /safe.","Dasturni yana oching. Word baribir ochilmasa — Win+R → winword /safe.","Open the program again. If Word still won’t open — Win+R → winword /safe."],["НЕ ОТКРЫВАЮТСЯ ФАЙЛЫ — ПОЧИНКА","FAYLLAR OCHILMAYAPTI — TUZATISH","FILES WON’T OPEN — REPAIR"],["Ассоциации файлов","Fayl bog‘lanishlari","File associations"],["Запуск программ","Dasturlarni ishga tushirish","Program launching"],["Вирус перехватывал запуск программ или ярлыков — исправлено: {0}.","Virus dastur yoki yorliqlarni ishga tushirishni ushlab qolgan — tuzatildi: {0}.","A virus was hijacking program or shortcut launching — fixed: {0}."],["В порядке.","Joyida.","OK."],["Типы файлов","Fayl turlari","File types"],["Сброшены сломанные привязки (программа была удалена): {0}. При открытии Windows предложит выбрать программу.","Buzilgan bog‘lanishlar tiklandi (dastur o‘chirilgan edi): {0}. Ochishda Windows dastur tanlashni taklif qiladi.","Broken associations reset (the program was removed): {0}. Windows will ask you to pick a program when opening."],["Привязки в порядке.","Bog‘lanishlar joyida.","Associations are fine."],["Открытие файлов исправлено","Fayllarni ochish tuzatildi","File opening fixed"],["Если файл всё равно не открывается: правой кнопкой → «Открыть с помощью» → выберите программу и отметьте «Всегда».","Fayl baribir ochilmasa: o‘ng tugma → «Ochish yordamida» → dasturni tanlang va «Doimo»ni belgilang.","If a file still won’t open: right-click → «Open with» → pick a program and tick «Always»."],["E-IMZO — ПОЧИНКА","E-IMZO — TUZATISH","E-IMZO — REPAIR"],["Время","Vaqt","Time"],["Было сбито на {0} сек — исправлено (из-за этого подпись не работает).","{0} soniyaga noto‘g‘ri edi — tuzatildi (shu sababli imzo ishlamaydi).","Was off by {0} s — fixed (this breaks signing)."],["Верное.","To‘g‘ri.","Correct."],["Программа E-IMZO не найдена. Скачайте и установите её с сайта e-imzo.uz.","E-IMZO dasturi topilmadi. Uni e-imzo.uz saytidan yuklab o‘rnating.","E-IMZO not found. Download and install it from e-imzo.uz."],["E-IMZO не установлена","E-IMZO o‘rnatilmagan","E-IMZO not installed"],["Установите E-IMZO с e-imzo.uz и нажмите «Починить» ещё раз.","E-IMZO’ni e-imzo.uz dan o‘rnating va «Tuzatish»ni yana bosing.","Install E-IMZO from e-imzo.uz and press «Fix» again."],["Была не запущена — запущена.","Ishga tushmagan edi — ishga tushirildi.","Wasn’t running — started."],["Не запускается. Переустановите E-IMZO с сайта e-imzo.uz (нужна свежая версия).","Ishga tushmayapti. E-IMZO’ni e-imzo.uz saytidan qayta o‘rnating (yangi versiya kerak).","Won’t start. Reinstall E-IMZO from e-imzo.uz (a fresh version is needed)."],["Ключи ЭЦП","ERI kalitlari","Signature keys"],["Найдено ключей: {0} (папка DSKEYS).","Topilgan kalitlar: {0} (DSKEYS papkasi).","Keys found: {0} (DSKEYS folder)."],["Ключи не найдены. Вставьте флешку с ключом — на ней должна быть папка DSKEYS с файлом .pfx.","Kalitlar topilmadi. Kalitli fleshkani ulang — unda .pfx faylli DSKEYS papkasi bo‘lishi kerak.","No keys found. Insert the USB drive with your key — it should have a DSKEYS folder with a .pfx file."],["Установлен {0}. Если подпись не работает — добавьте E-IMZO в его исключения.","{0} o‘rnatilgan. Imzo ishlamasa — E-IMZO’ni uning istisnolariga qo‘shing.","{0} is installed. If signing fails, add E-IMZO to its exclusions."],["E-IMZO работает","E-IMZO ishlayapti","E-IMZO works"],["Обновите страницу сайта (F5) и выберите ключ.","Sayt sahifasini yangilang (F5) va kalitni tanlang.","Refresh the site page (F5) and choose your key."],["E-IMZO не запускается","E-IMZO ishga tushmayapti","E-IMZO won’t start"],["Переустановите E-IMZO с e-imzo.uz.","E-IMZO’ni e-imzo.uz dan qayta o‘rnating.","Reinstall E-IMZO from e-imzo.uz."],["Чиню: {0}...","Tuzatilmoqda: {0}...","Fixing: {0}..."],["Ничего не нашлось. Попробуйте другое слово — или откройте «Частые проблемы» и «Вылечить всё» на главной.","Hech narsa topilmadi. Boshqa so‘zni sinab ko‘ring — yoki «Ko‘p uchraydigan muammolar» va bosh sahifadagi «Hammasini davolash»ni oching.","Nothing found. Try another word — or open «Common problems» and «Cure everything» on the home page."],["Найдено: {0}. Enter — открыть первое.","Topildi: {0}. Enter — birinchisini ochish.","Found: {0}. Enter opens the first."],["Поиск: браузер, пуск, ворд…","Qidiruv: brauzer, pusk, word…","Search: browser, start, word…"],["• Частые проблемы — каждая одной кнопкой: принтер, интернет, обновления Windows, Пуск и поиск, звук и микрофон, тормоза, флешка, Word/Excel/1С, открытие файлов, E-IMZO.","• Ko‘p uchraydigan muammolar — har biri bitta tugma bilan: printer, internet, Windows yangilanishlari, Pusk va qidiruv, ovoz va mikrofon, sekinlik, fleshka, Word/Excel/1C, fayllarni ochish, E-IMZO.","• Common problems — each with one button: printer, internet, Windows updates, Start and search, sound and microphone, slowness, USB drive, Word/Excel/1C, opening files, E-IMZO."],["• Поиск — поле над меню (или Ctrl+F): напишите «браузер», «принтер», «ворд», «пуск» — Enter откроет нужное.","• Qidiruv — menyu ustidagi maydon (yoki Ctrl+F): «brauzer», «printer», «word», «pusk» deb yozing — Enter keraklisini ochadi.","• Search — the box above the menu (or Ctrl+F): type «browser», «printer», «word», «start» — Enter opens the right one."],["Принтер не печатает","Printer chop etmayapti","Printer not printing"],["Очередь, драйвер, принтер по умолчанию","Navbat, drayver, standart printer","Queue, driver, default printer"],["Документы висят в очереди, принтер «автономно» или печатает не тот. Программа сама очистит очередь, перезапустит печать, выберет нужный принтер и отправит пробную страницу.","Hujjatlar navbatda osilib qolgan, printer «avtonom» yoki boshqasi chop etyapti. Dastur navbatni o‘zi tozalaydi, chop etishni qayta ishga tushiradi, kerakli printerni tanlaydi va sinov sahifasini yuboradi.","Documents stuck in the queue, printer «offline» or the wrong one prints. The program clears the queue, restarts printing, picks the right printer and sends a test page."],["Очистит зависшую очередь, перезапустит службу печати, включит принтер из «автономного» режима, выберет принтер по умолчанию, проверит связь и напечатает пробную страницу.","Osilib qolgan navbatni tozalaydi, chop etish xizmatini qayta ishga tushiradi, printerni «avtonom» rejimdan chiqaradi, standart printerni tanlaydi, aloqani tekshiradi va sinov sahifasini chop etadi.","Clears the stuck queue, restarts the print service, brings the printer out of «offline», picks the default printer, checks the connection and prints a test page."],["Сайты не открываются","Saytlar ochilmayapti","Sites won’t open"],["Пошагово проверит кабель или Wi-Fi, адрес, роутер, провайдера, DNS и прокси — починит, что можно, и скажет, где обрыв.","Kabel yoki Wi-Fi, manzil, router, provayder, DNS va proksini bosqichma-bosqich tekshiradi — imkoni borini tuzatadi va uzilish qayerdaligini aytadi.","Checks cable or Wi-Fi, address, router, ISP, DNS and proxy step by step — fixes what it can and tells you where the break is."],["Включит отключённые адаптеры, получит адрес заново, проверит роутер и провайдера, сбросит сеть и DNS, уберёт чужой прокси — и скажет, где именно проблема.","O‘chirilgan adapterlarni yoqadi, manzilni qayta oladi, router va provayderni tekshiradi, tarmoq va DNS’ni tiklaydi, begona proksini olib tashlaydi — va muammo aynan qayerdaligini aytadi.","Re-enables adapters, gets a new address, checks the router and ISP, resets network and DNS, removes a foreign proxy — and says exactly where the problem is."],["Обновления не ставятся","Yangilanishlar o‘rnatilmayapti","Updates won’t install"],["Ошибки Центра обновления","Yangilanish markazi xatolari","Windows Update errors"],["Сбрасывает Центр обновления Windows: кэш, службы и поиск обновлений.","Windows yangilanish markazini tiklaydi: kesh, xizmatlar va yangilanishlarni qidirish.","Resets Windows Update: cache, services and update search."],["Остановит службы обновлений, сбросит их кэш, включит службы, если их отключили, и запустит поиск обновлений заново.","Yangilanish xizmatlarini to‘xtatadi, keshini tiklaydi, o‘chirilgan bo‘lsa xizmatlarni yoqadi va yangilanishlarni qidirishni qayta boshlaydi.","Stops the update services, resets their cache, re-enables services if disabled and restarts the update search."],["Не работает Пуск или поиск","Pusk yoki qidiruv ishlamayapti","Start or search not working"],["Пуск, поиск, панель задач","Pusk, qidiruv, vazifalar paneli","Start, search, taskbar"],["Кнопка Пуск не нажимается, поиск пустой, панель задач зависла. Программа перезапустит и перерегистрирует компоненты.","Pusk tugmasi bosilmayapti, qidiruv bo‘sh, vazifalar paneli qotib qolgan. Dastur komponentlarni qayta ishga tushiradi va ro‘yxatdan o‘tkazadi.","The Start button doesn’t respond, search is empty, the taskbar is frozen. The program restarts and re-registers the components."],["Перезапустит поиск и Проводник, перерегистрирует компоненты Пуска и панели задач. Экран на пару секунд мигнёт — это нормально.","Qidiruv va Explorer’ni qayta ishga tushiradi, Pusk va vazifalar paneli komponentlarini qayta ro‘yxatdan o‘tkazadi. Ekran bir-ikki soniya miltillaydi — bu normal.","Restarts search and Explorer, re-registers Start and taskbar components. The screen will flicker for a couple of seconds — that’s normal."],["Нет звука или микрофона","Ovoz yoki mikrofon yo‘q","No sound or microphone"],["Колонки, наушники, микрофон","Karnaylar, quloqchinlar, mikrofon","Speakers, headphones, microphone"],["Перезапустит звук, включит отключённые устройства, уберёт «без звука», включит микрофон и доступ к нему.","Ovozni qayta ishga tushiradi, o‘chirilgan qurilmalarni yoqadi, «ovozsiz»ni olib tashlaydi, mikrofonni va unga ruxsatni yoqadi.","Restarts audio, enables disabled devices, unmutes, turns on the microphone and access to it."],["Перезапустит службы звука, включит выключенные устройства, снимет «без звука» и поднимет громкость, включит микрофон и разрешит к нему доступ.","Ovoz xizmatlarini qayta ishga tushiradi, o‘chirilgan qurilmalarni yoqadi, «ovozsiz»ni olib tashlaydi va ovozni ko‘taradi, mikrofonni yoqadi va unga ruxsat beradi.","Restarts audio services, enables disabled devices, unmutes and raises the volume, turns on the microphone and allows access to it."],["Компьютер тормозит","Kompyuter sekin ishlayapti","PC is slow"],["Ускорить за одну кнопку","Bitta tugma bilan tezlashtirish","Speed up with one button"],["Всё сразу: опасные процессы, лишняя автозагрузка, мусор, режим питания — и подскажет, если не хватает памяти или нужен SSD.","Hammasi birdan: xavfli jarayonlar, ortiqcha avtoyuklash, keraksiz fayllar, quvvat rejimi — va xotira yetmasa yoki SSD kerak bo‘lsa aytadi.","Everything at once: dangerous processes, extra startup items, junk, power mode — and tells you if RAM is short or an SSD is needed."],["Остановит опасные процессы, уберёт лишнее из автозагрузки (Steam, торренты и т.п.), почистит мусор, включит нормальный режим питания и найдёт «железные» причины.","Xavfli jarayonlarni to‘xtatadi, avtoyuklashdan ortiqchasini olib tashlaydi (Steam, torrentlar va h.k.), keraksiz fayllarni tozalaydi, normal quvvat rejimini yoqadi va «temir» sabablarini topadi.","Stops dangerous processes, removes extras from startup (Steam, torrents, etc.), cleans junk, sets a normal power mode and finds hardware causes."],["Не видит флешку","Fleshkani ko‘rmayapti","USB drive not detected"],["USB, буква диска","USB, disk harfi","USB, drive letter"],["Компьютер не показывает флешку. Программа снимет запреты, перезапустит USB-устройства и назначит флешке букву.","Kompyuter fleshkani ko‘rsatmayapti. Dastur taqiqlarni olib tashlaydi, USB-qurilmalarni qayta ishga tushiradi va fleshkaga harf beradi.","The computer doesn’t show the USB drive. The program lifts blocks, restarts USB devices and assigns the drive a letter."],["Снимет запрет флешек, перезапустит сбойные USB-устройства, назначит флешке букву диска и отключит засыпание USB-портов.","Fleshka taqiqini olib tashlaydi, nosoz USB-qurilmalarni qayta ishga tushiradi, fleshkaga disk harfini beradi va USB-portlar uxlashini o‘chiradi.","Lifts the USB block, restarts failing USB devices, assigns a drive letter and stops USB ports from sleeping."],["Word, Excel или 1С не работают","Word, Excel yoki 1C ishlamayapti","Word, Excel or 1C not working"],["Не открывается, зависает","Ochilmaydi, qotib qoladi","Won’t open, freezes"],["Закроет зависшие Word, Excel и 1С, заменит повреждённый шаблон, восстановит Office и очистит кэш 1С.","Qotib qolgan Word, Excel va 1C’ni yopadi, shikastlangan shablonni almashtiradi, Office’ni tiklaydi va 1C keshini tozalaydi.","Closes hung Word, Excel and 1C, replaces the damaged template, repairs Office and clears the 1C cache."],["Закроет зависшие программы, заменит повреждённый шаблон Word, сбросит отключённые надстройки, запустит быстрое восстановление Office и очистит кэш 1С (базы не трогаются).","Qotib qolgan dasturlarni yopadi, Word’ning shikastlangan shablonini almashtiradi, o‘chirilgan qo‘shimchalarni tiklaydi, Office’ni tezkor tiklaydi va 1C keshini tozalaydi (bazalarga tegilmaydi).","Closes hung programs, replaces the damaged Word template, resets disabled add-ins, runs a quick Office repair and clears the 1C cache (databases untouched)."],["Word, Excel, PowerPoint и 1С будут закрыты. Сохраните документы!\n\nПродолжить?","Word, Excel, PowerPoint va 1C yopiladi. Hujjatlarni saqlang!\n\nDavom etilsinmi?","Word, Excel, PowerPoint and 1C will be closed. Save your documents!\n\nContinue?"],["Не открываются файлы","Fayllar ochilmayapti","Files won’t open"],["Программы, ярлыки, PDF, фото","Dasturlar, yorliqlar, PDF, rasmlar","Programs, shortcuts, PDF, photos"],["Не запускаются программы или ярлыки, файлы открываются не той программой. Программа уберёт перехват вирусом и сломанные привязки.","Dasturlar yoki yorliqlar ishga tushmaydi, fayllar boshqa dasturda ochiladi. Dastur virus ushlab qolishini va buzilgan bog‘lanishlarni olib tashlaydi.","Programs or shortcuts won’t launch, files open in the wrong program. The program removes virus hijacking and broken associations."],["Уберёт перехват запуска программ и ярлыков вирусом и сбросит привязки к удалённым программам (PDF, фото, документы).","Virusning dastur va yorliqlarni ishga tushirishni ushlab qolishini olib tashlaydi va o‘chirilgan dasturlarga bog‘lanishlarni tiklaydi (PDF, rasmlar, hujjatlar).","Removes virus hijacking of program and shortcut launching and resets associations to removed programs (PDF, photos, documents)."],["E-IMZO не работает","E-IMZO ishlamayapti","E-IMZO not working"],["Электронная подпись","Elektron imzo","Electronic signature"],["Сайт не видит ключ или подпись не проходит. Программа исправит время, запустит E-IMZO и найдёт ключи.","Sayt kalitni ko‘rmayapti yoki imzo o‘tmayapti. Dastur vaqtni tuzatadi, E-IMZO’ni ishga tushiradi va kalitlarni topadi.","The site doesn’t see the key or signing fails. The program fixes the time, starts E-IMZO and finds your keys."],["Исправит время (из-за него ломается подпись), запустит E-IMZO, проверит, что она отвечает браузеру, и найдёт ваши ключи DSKEYS.","Vaqtni tuzatadi (imzo shu sababli buziladi), E-IMZO’ni ishga tushiradi, brauzerga javob berishini tekshiradi va DSKEYS kalitlaringizni topadi.","Fixes the time (it breaks signing), starts E-IMZO, checks that it answers the browser and finds your DSKEYS keys."],["Напишите, что не работает или что нужно сделать — например «браузер», «принтер», «ворд», «пуск».","Nima ishlamayotganini yoki nima qilish kerakligini yozing — masalan «brauzer», «printer», «word», «pusk».","Type what isn’t working or what you need — for example «browser», «printer», «word», «start»."],["  {0}: {1}","  {0}: {1}","  {0}: {1}"],["Позвать мастера","Ustani chaqirish","Call the technician"],["Заявка в Telegram со скриншотом","Skrinshot bilan Telegram’ga ariza","Request via Telegram with a screenshot"],["Проблема? Мастер получит её в Telegram","Muammo bormi? Usta uni Telegram’da oladi","A problem? The technician gets it in Telegram"],["Кто вы — чтобы мастер знал, кому перезвонить","Siz kimsiz — usta kimga qo‘ng‘iroq qilishni bilishi uchun","Who are you — so the technician knows whom to call back"],["Имя","Ism","Name"],["Телефон","Telefon","Phone"],["Где (аптека, отдел, адрес)","Qayerda (dorixona, bo‘lim, manzil)","Where (pharmacy, department, address)"],["Что случилось?","Nima bo‘ldi?","What happened?"],["Приложить скриншот экрана (окно утилиты на секунду свернётся)","Ekran skrinshotini qo‘shish (utilita oynasi bir soniyaga yig‘iladi)","Attach a screenshot (the utility window will minimize for a second)"],["Отправить мастеру","Ustaga yuborish","Send to technician"],["Ответы мастера","Usta javoblari","Technician replies"],["Сообщение от мастера","Ustadan xabar","Message from the technician"],["Связь с мастером ещё не настроена.","Usta bilan aloqa hali sozlanmagan.","Contact with the technician isn’t set up yet."],["Связь с мастером ещё не настроена. Попросите мастера прислать настроенный файл утилиты.","Usta bilan aloqa hali sozlanmagan. Ustadan sozlangan utilita faylini yuborishini so‘rang.","Contact with the technician isn’t set up yet. Ask the technician to send you the configured utility file."],["Укажите имя и телефон — чтобы мастер знал, кому перезвонить.","Ism va telefonni kiriting — usta kimga qo‘ng‘iroq qilishni bilishi uchun.","Enter your name and phone so the technician knows whom to call back."],["Отправляю мастеру...","Ustaga yuborilmoqda...","Sending to the technician..."],["Отправлено. Ответ мастера появится ниже.","Yuborildi. Usta javobi pastda chiqadi.","Sent. The technician’s reply will appear below."],["Отправлено! Мастер получил заявку и скоро свяжется с вами.","Yuborildi! Usta arizani oldi va tez orada siz bilan bog‘lanadi.","Sent! The technician got your request and will contact you soon."],["Не удалось отправить: {0}","Yuborib bo‘lmadi: {0}","Couldn’t send: {0}"],["связь с мастером не настроена","usta bilan aloqa sozlanmagan","technician contact isn’t set up"],["Telegram не ответил (нет интернета или неверный токен)","Telegram javob bermadi (internet yo‘q yoki token noto‘g‘ri)","Telegram didn’t respond (no internet or wrong token)"],["Настройки мастера","Usta sozlamalari","Technician settings"],["Найдена новая версия {0} — перезапускаю утилиту...","Yangi {0} versiya topildi — utilita qayta ishga tushirilmoqda...","New version {0} found — restarting the utility..."],["Утилита обновлена до версии {0}. Новая версия откроется при следующем запуске.","Utilita {0} versiyasigacha yangilandi. Yangi versiya keyingi ishga tushirishda ochiladi.","The utility was updated to version {0}. The new version opens next time you start it."],["КАМЕРА НЕ РАБОТАЕТ — ПОЧИНКА","KAMERA ISHLAMAYAPTI — TUZATISH","CAMERA NOT WORKING — REPAIR"],["Доступ к камере","Kameraga ruxsat","Camera access"],["Камера была запрещена политикой — запрет снят.","Kamera siyosat bilan taqiqlangan edi — taqiq olib tashlandi.","The camera was blocked by policy — block removed."],["Камера","Kamera","Camera"],["Камера не найдена. На ноутбуке проверьте шторку или клавишу с камерой (F8/F10), внешнюю камеру переподключите в другой USB-порт.","Kamera topilmadi. Noutbukda kamera pardasi yoki kamera tugmasini (F8/F10) tekshiring, tashqi kamerani boshqa USB-portga ulang.","No camera found. On a laptop check the privacy shutter or camera key (F8/F10); plug an external camera into another USB port."],["Камера не найдена","Kamera topilmadi","No camera found"],["Windows не видит ни одной камеры.","Windows birorta ham kamerani ko‘rmayapti.","Windows doesn’t see any camera."],["Была отключена или сбоила — перезапущена: {0}.","O‘chirilgan yoki nosoz edi — qayta ishga tushirildi: {0}.","Was disabled or failing — restarted: {0}."],["Найдена: {0}.","Topildi: {0}.","Found: {0}."],["Камера может быть занята","Kamera band bo‘lishi mumkin","The camera may be in use"],["Камеру одновременно может держать только одна программа. Открыты: {0} — закройте лишние.","Kamerani bir vaqtda faqat bitta dastur ishlata oladi. Ochiq: {0} — ortiqchalarini yoping.","Only one program can use the camera at a time. Open: {0} — close the extra ones."],["Камера починена","Kamera tuzatildi","Camera fixed"],["Открылось приложение «Камера» — если там есть изображение, камера работает.","«Kamera» ilovasi ochildi — tasvir bo‘lsa, kamera ishlayapti.","The «Camera» app opened — if there’s a picture, the camera works."],["РАСКЛАДКА И КЛАВИАТУРА — ПОЧИНКА","TIL VA KLAVIATURA — TUZATISH","KEYBOARD AND LAYOUT — REPAIR"],["Языки","Tillar","Languages"],["Добавлено: {0}.","Qo‘shildi: {0}.","Added: {0}."],["Переключение языка","Tilni almashtirish","Language switching"],["Сочетание клавиш было отключено — включено Alt+Shift (и Ctrl+Shift).","Tugmalar birikmasi o‘chirilgan edi — Alt+Shift (va Ctrl+Shift) yoqildi.","The hotkey was off — Alt+Shift (and Ctrl+Shift) turned on."],["Ё / `","Ё / `","Ё / `"],["Языковая панель","Til paneli","Language bar"],["Будет включаться сам при запуске Windows.","Windows ishga tushganda o‘zi yoqiladi.","Will turn on by itself when Windows starts."],["Залипание клавиш","Tugmalarning yopishib qolishi","Sticky keys"],["Отключены залипание и фильтрация клавиш (из-за них клавиши «тормозят» или не нажимаются).","Tugmalarning yopishishi va filtrlash o‘chirildi (ular tufayli tugmalar «sekinlashadi» yoki bosilmaydi).","Sticky and filter keys turned off (they make keys lag or not register)."],["Клавиатура","Klaviatura","Keyboard"],["Сбойных устройств перезапущено: {0}.","Nosoz qurilmalar qayta ishga tushirildi: {0}.","Failing devices restarted: {0}."],["Клавиатура и раскладка исправлены","Klaviatura va til tuzatildi","Keyboard and layout fixed"],["Переключайте язык Alt+Shift или Win+Пробел. Часть настроек применится после выхода из системы.","Tilni Alt+Shift yoki Win+Probel bilan almashtiring. Ba’zi sozlamalar tizimdan chiqqandan keyin qo‘llanadi.","Switch language with Alt+Shift or Win+Space. Some settings apply after signing out."],["МОНИТОР И ЭКРАН — ПОЧИНКА","MONITOR VA EKRAN — TUZATISH","MONITOR AND DISPLAY — REPAIR"],["Видеокарта","Videokarta","Graphics card"],["Не установлен драйвер видеокарты — отсюда низкое разрешение и мерцание. Откройте «Обслуживание» → «Драйверы» или сайт производителя (Intel / AMD / NVIDIA).","Videokarta drayveri o‘rnatilmagan — past aniqlik va miltillash shundan. «Xizmat ko‘rsatish» → «Drayverlar»ni yoki ishlab chiqaruvchi saytini (Intel / AMD / NVIDIA) oching.","No graphics driver installed — hence low resolution and flicker. Open «Maintenance» → «Drivers» or the manufacturer’s site (Intel / AMD / NVIDIA)."],["{0}, драйвер {1}.","{0}, drayver {1}.","{0}, driver {1}."],["Устройства экрана","Ekran qurilmalari","Display devices"],["Сбойных перезапущено: {0}.","Nosozlari qayta ishga tushirildi: {0}.","Failing ones restarted: {0}."],["Второй монитор","Ikkinchi monitor","Second monitor"],["Был подключён, но не работал — включён режим «Расширить».","Ulangan, lekin ishlamagan edi — «Kengaytirish» rejimi yoqildi.","Was connected but not working — «Extend» mode turned on."],["Мониторы","Monitorlar","Monitors"],["Подключено: {0}, работает: {1}.","Ulangan: {0}, ishlayapti: {1}.","Connected: {0}, working: {1}."],["Разрешение","Aniqlik","Resolution"],["Экран {0}×{1} — слишком мало. Параметры → Система → Дисплей → выберите «Рекомендуется».","Ekran {0}×{1} — juda kichik. Sozlamalar → Tizim → Displey → «Tavsiya etiladi»ni tanlang.","Screen {0}×{1} is too small. Settings → System → Display → choose «Recommended»."],["Экран проверен","Ekran tekshirildi","Display checked"],["Если монитор чёрный — проверьте кабель и кнопку источника (Input/Source) на самом мониторе.","Monitor qora bo‘lsa — kabelni va monitordagi manba tugmasini (Input/Source) tekshiring.","If the monitor is black, check the cable and the Input/Source button on the monitor itself."],["СЕТЕВЫЕ ПАПКИ И КОМПЬЮТЕРЫ — ПОЧИНКА","TARMOQ PAPKALARI VA KOMPYUTERLAR — TUZATISH","NETWORK FOLDERS AND COMPUTERS — REPAIR"],["Тип сети","Tarmoq turi","Network type"],["Сеть «{0}» была «Общественной» (всё скрыто) — сделана «Частной».","«{0}» tarmog‘i «Ommaviy» edi (hammasi yashirin) — «Xususiy» qilindi.","Network «{0}» was «Public» (everything hidden) — made «Private»."],["Сетевое обнаружение и общий доступ запущены.","Tarmoqni aniqlash va umumiy kirish ishga tushirildi.","Network discovery and sharing started."],["Разрешены общий доступ к файлам и принтерам и сетевое обнаружение.","Fayl va printerlarga umumiy kirish hamda tarmoqni aniqlashga ruxsat berildi.","File and printer sharing and network discovery allowed."],["гостевой доступ","mehmon kirishi","guest access"],["обязательная подпись SMB","majburiy SMB imzosi","required SMB signing"],["Совместимость","Moslik","Compatibility"],["Для старых сетевых папок и хранилищ: {0}.","Eski tarmoq papkalari va xotiralar uchun: {0}.","For older network folders and storage: {0}."],["Сетевой доступ включён","Tarmoq kirishi yoqildi","Network access enabled"],["Откройте Проводник → «Сеть». Если нужный компьютер не виден — запустите эту же починку и на нём, или введите в Проводнике \\\\ИМЯ-ПК.","Explorer → «Tarmoq»ni oching. Kerakli kompyuter ko‘rinmasa — shu tuzatishni unda ham ishga tushiring yoki Explorer’da \\\\KOMPYUTER-NOMI ni kiriting.","Open Explorer → «Network». If the computer isn’t visible, run this same fix on it too, or type \\\\PC-NAME in Explorer."],["СКАНЕР — ПОЧИНКА","SKANER — TUZATISH","SCANNER — REPAIR"],["Служба сканирования","Skanerlash xizmati","Scanning service"],["Перезапущена.","Qayta ishga tushirildi.","Restarted."],["Сканер","Skaner","Scanner"],["Сканер не найден. Подключите USB-кабель и установите ПОЛНЫЙ пакет драйверов МФУ с сайта производителя (не только драйвер принтера).","Skaner topilmadi. USB-kabelni ulang va ishlab chiqaruvchi saytidan MFP drayverlarining TO‘LIQ paketini o‘rnating (faqat printer drayverini emas).","No scanner found. Connect the USB cable and install the FULL MFP driver package from the manufacturer (not just the printer driver)."],["Сканер не найден","Skaner topilmadi","No scanner found"],["Windows не видит ни одного сканера.","Windows birorta ham skanerni ko‘rmayapti.","Windows doesn’t see any scanner."],[" — перезапущен"," — qayta ishga tushirildi"," — restarted"],["Сканер готов","Skaner tayyor","Scanner ready"],["Открылась программа «Факсы и сканирование» — нажмите «Новое сканирование».","«Faks va skanerlash» dasturi ochildi — «Yangi skanerlash»ni bosing.","«Windows Fax and Scan» opened — click «New Scan»."],["ГОССАЙТЫ — ПОЧИНКА","DAVLAT SAYTLARI — TUZATISH","GOVERNMENT SITES — REPAIR"],["Было сбито на {0} сек — исправлено (из-за этого сайты пишут «соединение не защищено»).","{0} soniyaga noto‘g‘ri edi — tuzatildi (shu sababli saytlar «ulanish himoyalanmagan» deb yozadi).","Was off by {0} s — fixed (this makes sites say «connection not secure»)."],["Защищённое соединение","Himoyalangan ulanish","Secure connection"],["Включён TLS 1.2 для программ.","Dasturlar uchun TLS 1.2 yoqildi.","TLS 1.2 enabled for programs."],["Кэш браузеров","Brauzerlar keshi","Browser cache"],["Очищен (пароли, вкладки и входы на сайты сохранены).","Tozalandi (parollar, vkladkalar va saytlarga kirishlar saqlandi).","Cleared (passwords, tabs and site logins kept)."],["Доступность сайтов","Saytlar mavjudligi","Site availability"],["Не отвечают: {0}. Если остальной интернет работает — сайт временно недоступен или его режет провайдер.","Javob bermayapti: {0}. Qolgan internet ishlasa — sayt vaqtincha ishlamayapti yoki uni provayder to‘syapti.","Not responding: {0}. If the rest of the internet works, the site is temporarily down or blocked by the ISP."],["my.gov.uz, soliq.uz, didox.uz, e-imzo.uz — открываются.","my.gov.uz, soliq.uz, didox.uz, e-imzo.uz — ochilmoqda.","my.gov.uz, soliq.uz, didox.uz, e-imzo.uz — reachable."],["Не запущена — для подписи запустите «E-IMZO не работает».","Ishga tushmagan — imzo uchun «E-IMZO ishlamayapti»ni ishga tushiring.","Not running — to sign, run «E-IMZO not working»."],["Госсайты подготовлены","Davlat saytlari tayyorlandi","Government sites prepared"],["Откройте сайт заново. Для подписи документов должна быть запущена E-IMZO.","Saytni qayta oching. Hujjatlarni imzolash uchun E-IMZO ishga tushgan bo‘lishi kerak.","Open the site again. E-IMZO must be running to sign documents."],["BLUETOOTH, МЫШЬ, ТАЧПАД — ПОЧИНКА","BLUETOOTH, SICHQONCHA, TACHPAD — TUZATISH","BLUETOOTH, MOUSE, TOUCHPAD — REPAIR"],["Был отключён или сбоил — перезапущен.","O‘chirilgan yoki nosoz edi — qayta ishga tushirildi.","Was off or failing — restarted."],["Bluetooth-адаптер не найден (на ПК без Bluetooth это нормально — нужен USB-адаптер).","Bluetooth-adapter topilmadi (Bluetooth’siz kompyuterda bu normal — USB-adapter kerak).","No Bluetooth adapter found (normal on a PC without Bluetooth — you need a USB adapter)."],["Мышь и тачпад","Sichqoncha va tachpad","Mouse and touchpad"],["Устройства в порядке.","Qurilmalar joyida.","Devices are fine."],["Тачпад","Tachpad","Touchpad"],["Был выключен в настройках — включён.","Sozlamalarda o‘chirilgan edi — yoqildi.","Was off in settings — turned on."],["Отключено — беспроводная мышь не будет «засыпать».","O‘chirildi — simsiz sichqoncha «uxlab qolmaydi».","Turned off — the wireless mouse won’t «fall asleep»."],["Bluetooth и мышь проверены","Bluetooth va sichqoncha tekshirildi","Bluetooth and mouse checked"],["Беспроводная мышь не работает — замените батарейку и переткните приёмник в другой порт.","Simsiz sichqoncha ishlamasa — batareyani almashtiring va qabul qilgichni boshqa portga ulang.","Wireless mouse still dead? Replace the battery and move the receiver to another port."],["ЧЕКОВЫЙ ПРИНТЕР И СКАНЕР ШТРИХКОДОВ — ПОЧИНКА","CHEK PRINTERI VA SHTRIX-KOD SKANERI — TUZATISH","RECEIPT PRINTER AND BARCODE SCANNER — REPAIR"],["COM-порты","COM-portlar","COM ports"],[" — сбойные перезапущены"," — nosozlari qayta ishga tushirildi"," — failing ones restarted"],["Нет драйвера","Drayver yo‘q","No driver"],["Устройство «{0}» без драйвера — установите драйвер {1} (обычно идёт с кассой или сканером).","«{0}» qurilmasida drayver yo‘q — {1} drayverini o‘rnating (odatda kassa yoki skaner bilan birga keladi).","Device «{0}» has no driver — install the {1} driver (usually supplied with the register or scanner)."],["Чековый принтер","Chek printeri","Receipt printer"],["«{0}»: очередь очищена, пробный чек {1}.","«{0}»: navbat tozalandi, sinov cheki {1}.","«{0}»: queue cleared, test receipt {1}."],["отправлен","yuborildi","sent"],["не отправился","yuborilmadi","not sent"],["В Windows не найден. Если касса печатает чеки сама (через COM-порт) — это нормально.","Windows’da topilmadi. Agar kassa cheklarni o‘zi (COM-port orqali) chop etsa — bu normal.","Not found in Windows. If the register prints receipts itself (via COM port), that’s normal."],["Сканер штрихкодов","Shtrix-kod skaneri","Barcode scanner"],["Отдельно не виден — большинство сканеров работают как клавиатура, это нормально.","Alohida ko‘rinmaydi — ko‘pchilik skanerlar klaviatura kabi ishlaydi, bu normal.","Not shown separately — most scanners work as a keyboard, that’s normal."],["Касса проверена","Kassa tekshirildi","Register checked"],["Открылся Блокнот — отсканируйте любой штрихкод: должны появиться цифры. Если касса не видит сканер — в её настройках выберите правильный COM-порт.","Bloknot ochildi — istalgan shtrix-kodni skanerlang: raqamlar paydo bo‘lishi kerak. Kassa skanerni ko‘rmasa — uning sozlamalarida to‘g‘ri COM-portni tanlang.","Notepad opened — scan any barcode: digits should appear. If the register doesn’t see the scanner, choose the right COM port in its settings."],["Не работает камера","Kamera ishlamayapti","Camera not working"],["Zoom, Telegram, Meet","Zoom, Telegram, Meet","Zoom, Telegram, Meet"],["Камера не включается в Zoom, Telegram или браузере. Программа разрешит доступ, снимет запреты и перезапустит камеру.","Kamera Zoom, Telegram yoki brauzerda yoqilmayapti. Dastur ruxsat beradi, taqiqlarni olib tashlaydi va kamerani qayta ishga tushiradi.","The camera won’t turn on in Zoom, Telegram or the browser. The program allows access, lifts blocks and restarts the camera."],["Разрешит доступ к камере, снимет запрет политикой, перезапустит камеру и службу видео, подскажет, какая программа её занимает, и откроет «Камеру» для проверки.","Kameraga ruxsat beradi, siyosat taqiqini olib tashlaydi, kamera va video xizmatini qayta ishga tushiradi, uni qaysi dastur band qilganini aytadi va tekshirish uchun «Kamera»ni ochadi.","Allows camera access, lifts the policy block, restarts the camera and video service, shows which program holds it and opens «Camera» to check."],["Раскладка и клавиатура","Til va klaviatura","Keyboard and layout"],["Язык не переключается, NumLock","Til almashmayapti, NumLock","Language won’t switch, NumLock"],["Не переключается язык, пропала раскладка, NumLock выключается, клавиши залипают. Программа всё вернёт.","Til almashmayapti, til yo‘qoldi, NumLock o‘chib qoladi, tugmalar yopishadi. Dastur hammasini qaytaradi.","Language won’t switch, a layout vanished, NumLock turns off, keys stick. The program restores everything."],["Добавит русский и английский, включит Alt+Shift, запустит языковую панель, включит NumLock при старте и отключит залипание клавиш.","Rus va ingliz tillarini qo‘shadi, Alt+Shift’ni yoqadi, til panelini ishga tushiradi, ishga tushganda NumLock’ni yoqadi va tugmalar yopishishini o‘chiradi.","Adds Russian and English, enables Alt+Shift, starts the language bar, turns NumLock on at startup and disables sticky keys."],["Монитор и экран","Monitor va ekran","Monitor and display"],["Второй монитор, разрешение","Ikkinchi monitor, aniqlik","Second monitor, resolution"],["Не работает второй монитор, низкое разрешение или мерцание. Программа проверит драйвер видеокарты и включит мониторы.","Ikkinchi monitor ishlamayapti, aniqlik past yoki miltillaydi. Dastur videokarta drayverini tekshiradi va monitorlarni yoqadi.","The second monitor doesn’t work, resolution is low or the screen flickers. The program checks the graphics driver and turns on monitors."],["Проверит драйвер видеокарты, перезапустит сбойные устройства, включит подключённый второй монитор и проверит разрешение.","Videokarta drayverini tekshiradi, nosoz qurilmalarni qayta ishga tushiradi, ulangan ikkinchi monitorni yoqadi va aniqlikni tekshiradi.","Checks the graphics driver, restarts failing devices, turns on a connected second monitor and checks the resolution."],["Не видно сетевых папок","Tarmoq papkalari ko‘rinmayapti","Network folders not visible"],["Общие папки, компьютеры в офисе","Umumiy papkalar, ofisdagi kompyuterlar","Shared folders, office PCs"],["Не открываются общие папки, не видно других компьютеров в сети. Программа включит сетевое обнаружение и общий доступ.","Umumiy papkalar ochilmayapti, tarmoqdagi boshqa kompyuterlar ko‘rinmayapti. Dastur tarmoqni aniqlash va umumiy kirishni yoqadi.","Shared folders won’t open, other PCs aren’t visible. The program turns on network discovery and sharing."],["Сделает сеть «частной», запустит службы обнаружения и общего доступа, откроет их в брандмауэре и включит совместимость со старыми хранилищами.","Tarmoqni «xususiy» qiladi, aniqlash va umumiy kirish xizmatlarini ishga tushiradi, ularni brandmauerda ochadi va eski xotiralar bilan moslikni yoqadi.","Makes the network «private», starts discovery and sharing services, opens them in the firewall and enables compatibility with older storage."],["Не работает сканер","Skaner ishlamayapti","Scanner not working"],["МФУ, сканирование","MFP, skanerlash","MFP, scanning"],["Сканер или МФУ не сканирует. Программа перезапустит службу сканирования и устройство.","Skaner yoki MFP skanerlamayapti. Dastur skanerlash xizmati va qurilmani qayta ishga tushiradi.","The scanner or MFP won’t scan. The program restarts the scanning service and the device."],["Перезапустит службу сканирования (WIA), перезапустит сканер и откроет «Факсы и сканирование» для проверки.","Skanerlash xizmatini (WIA) va skanerni qayta ishga tushiradi va tekshirish uchun «Faks va skanerlash»ni ochadi.","Restarts the scanning service (WIA) and the scanner and opens «Fax and Scan» to check."],["Не открываются госсайты","Davlat saytlari ochilmayapti","Government sites won’t open"],["soliq, didox, my.gov.uz","soliq, didox, my.gov.uz","soliq, didox, my.gov.uz"],["my.gov.uz, soliq.uz, didox.uz пишут ошибку или не открываются. Программа исправит время, защищённое соединение, hosts, прокси и кэш браузеров.","my.gov.uz, soliq.uz, didox.uz xato yozmoqda yoki ochilmayapti. Dastur vaqt, himoyalangan ulanish, hosts, proksi va brauzerlar keshini tuzatadi.","my.gov.uz, soliq.uz, didox.uz show errors or won’t open. The program fixes the time, secure connection, hosts, proxy and browser cache."],["Исправит время, включит TLS 1.2, уберёт подмену в hosts и прокси, очистит кэш браузеров (пароли сохранятся) и проверит, отвечают ли сайты.","Vaqtni tuzatadi, TLS 1.2 ni yoqadi, hosts va proksidagi almashtirishni olib tashlaydi, brauzerlar keshini tozalaydi (parollar saqlanadi) va saytlar javob berishini tekshiradi.","Fixes the time, enables TLS 1.2, removes hosts and proxy spoofing, clears browser cache (passwords kept) and checks that sites respond."],["Браузеры будут закрыты на несколько секунд — сохраните то, что в них открыто.\n\nПродолжить?","Brauzerlar bir necha soniyaga yopiladi — ularda ochiq narsalarni saqlang.\n\nDavom etilsinmi?","Browsers will close for a few seconds — save what’s open in them.\n\nContinue?"],["Bluetooth, мышь, тачпад","Bluetooth, sichqoncha, tachpad","Bluetooth, mouse, touchpad"],["Не подключается, не реагирует","Ulanmayapti, javob bermayapti","Won’t connect, unresponsive"],["Bluetooth не включается, мышь или тачпад не реагируют. Программа перезапустит устройства и службы.","Bluetooth yoqilmayapti, sichqoncha yoki tachpad javob bermayapti. Dastur qurilmalar va xizmatlarni qayta ishga tushiradi.","Bluetooth won’t turn on, the mouse or touchpad is unresponsive. The program restarts devices and services."],["Запустит службу Bluetooth, включит адаптер, перезапустит сбойные мыши и тачпад, включит тачпад в настройках и отключит засыпание USB.","Bluetooth xizmatini ishga tushiradi, adapterni yoqadi, nosoz sichqoncha va tachpadni qayta ishga tushiradi, sozlamalarda tachpadni yoqadi va USB uxlashini o‘chiradi.","Starts the Bluetooth service, enables the adapter, restarts failing mice and touchpad, turns the touchpad on in settings and stops USB from sleeping."],["Чековый принтер и сканер штрихкодов","Chek printeri va shtrix-kod skaneri","Receipt printer and barcode scanner"],["Касса: COM-порты, чеки","Kassa: COM-portlar, cheklar","Register: COM ports, receipts"],["Не печатает чековый принтер, касса не видит сканер штрихкодов. Программа проверит COM-порты, драйверы и очереди.","Chek printeri chop etmayapti, kassa shtrix-kod skanerini ko‘rmayapti. Dastur COM-portlar, drayverlar va navbatlarni tekshiradi.","The receipt printer won’t print, the register doesn’t see the barcode scanner. The program checks COM ports, drivers and queues."],["Перезапустит COM-порты, найдёт устройства без драйвера (CH340, Prolific, CP210x), очистит очередь чекового принтера и напечатает пробный чек, откроет Блокнот для проверки сканера.","COM-portlarni qayta ishga tushiradi, drayversiz qurilmalarni topadi (CH340, Prolific, CP210x), chek printeri navbatini tozalaydi va sinov chekini chop etadi, skanerni tekshirish uchun Bloknotni ochadi.","Restarts COM ports, finds devices without drivers (CH340, Prolific, CP210x), clears the receipt printer queue and prints a test receipt, opens Notepad to test the scanner."],["  Ещё: камера, раскладка и клавиатура, монитор, сетевые папки, сканер, госсайты, Bluetooth и мышь, чековый принтер и сканер штрихкодов.","  Yana: kamera, til va klaviatura, monitor, tarmoq papkalari, skaner, davlat saytlari, Bluetooth va sichqoncha, chek printeri va shtrix-kod skaneri.","  Also: camera, keyboard and layout, monitor, network folders, scanner, government sites, Bluetooth and mouse, receipt printer and barcode scanner."],["Отправлено. Мастер свяжется с вами.","Yuborildi. Usta siz bilan bog‘lanadi.","Sent. The technician will contact you."],["В заявке вам придут имя, телефон, описание проблемы, скриншот экрана и данные компьютера (включая ID AnyDesk). Свяжитесь с коллегой по телефону.","Arizada sizga ism, telefon, muammo tavsifi, ekran skrinshoti va kompyuter ma’lumotlari (AnyDesk ID bilan) keladi. Hamkasbingiz bilan telefon orqali bog‘laning.","The request brings you the name, phone, problem description, a screenshot and PC details (including the AnyDesk ID). Contact the colleague by phone."],["Опишите проблему — мастер получит её в Telegram со скриншотом и данными компьютера и свяжется с вами по телефону.","Muammoni yozing — usta uni Telegram’da skrinshot va kompyuter ma’lumotlari bilan oladi va telefon orqali siz bilan bog‘lanadi.","Describe the problem — the technician gets it in Telegram with a screenshot and PC details and will call you."],["• Позвать мастера — заявка мастеру в Telegram: ваше имя и телефон, описание, скриншот, данные компьютера и ID AnyDesk. Мастер свяжется с вами по телефону.","• Ustani chaqirish — ustaga Telegram orqali ariza: ismingiz va telefoningiz, tavsif, skrinshot, kompyuter ma’lumotlari va AnyDesk ID. Usta telefon orqali siz bilan bog‘lanadi.","• Call the technician — a Telegram request: your name and phone, description, screenshot, PC details and AnyDesk ID. The technician will call you."]]
'@

# ---------------------------------------------------------------- языки (RU / UZ / EN)
$script:Lang = 'ru'
if ($Sync -and $Sync.Lang) { $script:Lang = [string]$Sync.Lang }
$script:I18n = $null
$script:I18nT = $null
function Init-I18n {
    if ($script:I18n) { return }
    $script:I18n = New-Object 'System.Collections.Generic.Dictionary[string,object]'
    $tl = New-Object System.Collections.ArrayList
    $o = ConvertFrom-Json $I18nJson
    foreach ($e in @($o)) {
        $k = [string]$e[0]; $v = @([string]$e[1], [string]$e[2])
        if ($k -match '\{\d+\}') {
            $rx = '^' + ([regex]::Escape($k) -replace '\\\{(\d+)\}', '(?<g$1>.+?)') + '$'
            [void]$tl.Add(@{ K = $k; Rx = (New-Object System.Text.RegularExpressions.Regex($rx, 'Singleline')); V = $v })
        } else { $script:I18n[$k] = $v }
    }
    $script:I18nT = @($tl | Sort-Object { $_.K.Length } -Descending)
}
function Tr-Inner([string]$s, [int]$depth) {
    if (-not $s -or $depth -gt 4) { return $s }
    if ($s -notmatch '[А-Яа-яЁё]') { return $s }
    $idx = 0; if ($script:Lang -eq 'en') { $idx = 1 }
    $core = $s.Trim(); if (-not $core) { return $s }
    $lead = $s.Substring(0, $s.IndexOf($core)); $trail = $s.Substring($s.IndexOf($core) + $core.Length)
    if ($script:I18n.ContainsKey($core)) { $v = $script:I18n[$core]; if ($v -and $v[$idx]) { return $lead + [string]$v[$idx] + $trail } }
    foreach ($t in $script:I18nT) {
        $m = $t.Rx.Match($core)
        if ($m.Success) {
            $out = [string]$t.V[$idx]
            for ($g = 0; $g -lt 10; $g++) {
                $gr = $m.Groups["g$g"]
                if (-not $gr.Success) { continue }
                $out = $out.Replace("{$g}", (Tr-Inner $gr.Value ($depth + 1)))
            }
            return $lead + $out + $trail
        }
    }
    foreach ($sep in @("`r`n", "`n", '; ', ' | ', ' — ', ', ')) {
        if ($core.Contains($sep)) {
            $parts = $core -split [regex]::Escape($sep)
            $tp = @(); $changed = $false
            foreach ($pp in $parts) { $x = Tr-Inner $pp ($depth + 1); if ($x -ne $pp) { $changed = $true }; $tp += $x }
            if ($changed) { return $lead + ($tp -join $sep) + $trail }
        }
    }
    return $s
}
$script:TrCache = New-Object 'System.Collections.Generic.Dictionary[string,string]'
function T([string]$s) {
    if ($script:Lang -eq 'ru' -or -not $s) { return $s }
    $ck = $script:Lang + '|' + $s
    if ($script:TrCache.ContainsKey($ck)) { return $script:TrCache[$ck] }
    Init-I18n
    $r = Tr-Inner $s 0
    if ($script:TrCache.Count -lt 20000) { $script:TrCache[$ck] = $r }
    return $r
}

$Profiles = @(Get-CimInstance Win32_UserProfile | Where-Object { -not $_.Special -and $_.LocalPath -and (Test-Path -LiteralPath $_.LocalPath) } | ForEach-Object { $_.LocalPath })
if (-not $Profiles -or $Profiles.Count -eq 0) { $Profiles = @($env:USERPROFILE) }

function Get-UserHives {
    Get-ChildItem -LiteralPath 'Registry::HKEY_USERS' | Where-Object { $_.PSChildName -match '^S-1-5-21-[\d-]+$' } | ForEach-Object { 'Registry::HKEY_USERS\' + $_.PSChildName }
}
function Get-FreeC { try { return (Get-PSDrive -Name ($env:SystemDrive.TrimEnd(':'))).Free } catch { return 0 } }

# ---------------------------------------------------------------- карантин / отслеживание изменений
function New-QSession([string]$label) {
    $script:QDir = Join-Path $QRoot ('quarantine_' + (Get-Date -Format 'yyyy-MM-dd_HH-mm-ss-fff'))
    New-Item -ItemType Directory -Path (Join-Path $script:QDir 'files') -Force | Out-Null
    $script:Manifest = New-Object System.Collections.ArrayList
    Set-Content -LiteralPath (Join-Path $script:QDir 'label.txt') -Value $label -Encoding UTF8
    return $script:QDir
}
function Get-QDir {
    if (-not $script:QDir) { New-QSession 'Изменения' | Out-Null }
    return $script:QDir
}
function Save-Manifest {
    if ($script:QDir -and $script:Manifest -and $script:Manifest.Count -gt 0) {
        ConvertTo-Json -InputObject @($script:Manifest) -Depth 6 | Set-Content -LiteralPath (Join-Path $script:QDir 'manifest.json') -Encoding UTF8
    }
}
function Add-Rec($h) { Get-QDir | Out-Null; [void]$script:Manifest.Add($h); Save-Manifest }

function Set-RegTracked([string]$key, [string]$name, $value, [string]$kind = 'DWord') {
    $k = Get-Item -LiteralPath $key
    $vn = $name; if ($name -eq '(default)') { $vn = '' }
    if ($k -and ($k.GetValueNames() -contains $vn)) {
        $old = $k.GetValue($vn, $null, 'DoNotExpandEnvironmentNames')
        if ("$old" -eq "$value") { return $false }
        Add-Rec @{ Type = 'RegValue'; Key = $key; Name = $name; Value = $old; Kind = $k.GetValueKind($vn).ToString() }
    } else {
        Add-Rec @{ Type = 'RegAbsent'; Key = $key; Name = $name }
    }
    if (-not (Test-Path -LiteralPath $key)) { New-Item -Path $key -Force | Out-Null }
    New-ItemProperty -LiteralPath $key -Name $name -Value $value -PropertyType $kind -Force | Out-Null
    return $true
}
function Remove-RegTracked([string]$key, [string]$name) {
    $k = Get-Item -LiteralPath $key
    if (-not $k -or ($k.GetValueNames() -notcontains $name)) { return $false }
    Add-Rec @{ Type = 'RegValue'; Key = $key; Name = $name; Value = $k.GetValue($name, $null, 'DoNotExpandEnvironmentNames'); Kind = $k.GetValueKind($name).ToString() }
    Remove-ItemProperty -LiteralPath $key -Name $name -Force
    return $true
}
function Remove-KeyTracked([string]$key) {
    if (-not (Test-Path -LiteralPath $key)) { return $false }
    $q = Get-QDir
    $f = Join-Path $q ('key_{0}.reg' -f $script:Manifest.Count)
    & reg.exe export ($key -replace '^Registry::', '') "$f" /y | Out-Null
    Add-Rec @{ Type = 'RegKeyFile'; File = $f; Key = $key }
    Remove-Item -LiteralPath $key -Recurse -Force
    return $true
}
function Set-ServiceTracked([string]$name) {
    $s = Get-CimInstance Win32_Service -Filter "Name='$name'"
    if (-not $s -or $s.StartMode -eq 'Disabled') { return }
    Add-Rec @{ Type = 'Service'; Name = $name; StartMode = $s.StartMode }
    Stop-Service -Name $name -Force
    & sc.exe config $name start= disabled | Out-Null
    Say "  служба $name — отключена" Green
}

function Quarantine-File([string]$f) {
    if (-not $f -or -not (Test-Path -LiteralPath $f -PathType Leaf)) { return }
    $q = Get-QDir
    foreach ($p in Get-CimInstance Win32_Process) {
        if ($p.ProcessId -eq $PID) { continue }
        $hit = ($p.ExecutablePath -and $p.ExecutablePath -ieq $f) -or ($p.CommandLine -and $p.CommandLine.IndexOf($f, [StringComparison]::OrdinalIgnoreCase) -ge 0)
        if ($hit -and $p.Name -notmatch '(?i)^(explorer|svchost|lsass|csrss|winlogon|services)\.exe$') { Stop-Process -Id $p.ProcessId -Force; Say "    остановлен процесс $($p.Name) (PID $($p.ProcessId))" DarkYellow }
    }
    Start-Sleep -Milliseconds 300
    $dest = Join-Path (Join-Path $q 'files') ('{0}_{1}.quar' -f $script:Manifest.Count, [IO.Path]::GetFileName($f))
    try {
        Move-Item -LiteralPath $f -Destination $dest -Force -ErrorAction Stop
        Add-Rec @{ Type = 'File'; Original = $f; Stored = $dest }
        Say "    в карантин: $f" Green
    } catch { Say "    не удалось переместить $f — $($_.Exception.Message)" Red }
}
function Quarantine-Dir([string]$d) {
    if (-not $d -or -not (Test-Path -LiteralPath $d -PathType Container)) { return $false }
    $q = Get-QDir
    $dest = Join-Path (Join-Path $q 'files') ('{0}_{1}' -f $script:Manifest.Count, [IO.Path]::GetFileName($d.TrimEnd('\')))
    try {
        Move-Item -LiteralPath $d -Destination $dest -Force -ErrorAction Stop
        Add-Rec @{ Type = 'DirMove'; Original = $d; Stored = $dest }
        return $true
    } catch {
        try {
            Copy-Item -LiteralPath $d -Destination $dest -Recurse -Force -ErrorAction Stop
            Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction Stop
            Add-Rec @{ Type = 'DirMove'; Original = $d; Stored = $dest }
            return $true
        } catch { Say "    не удалось убрать папку $d — $($_.Exception.Message)" Red; return $false }
    }
}

# ---------------------------------------------------------------- эвристика
$UserWritable = '(?i)^[a-z]:\\(users\\|programdata\\|windows\\temp\\|perflogs\\|\$recycle\.bin\\|temp\\|intel\\)'
$PathRx = '(?i)[a-z]:\\[^"<>|*?\r\n,;]+?\.(exe|dll|vbs|vbe|js|jse|wsf|wsh|hta|ps1|bat|cmd|scr|pif)(?=$|[\s",;])'
$LolBins = '(?i)\\?(powershell|pwsh|wscript|cscript|mshta|rundll32|regsvr32|cmd|conhost)(\.exe)?$'

$SusPatterns = @(
    @{ R = '(?i)\s-e(nc|ncodedcommand|c)?\s+[A-Za-z0-9+/=]{24,}'; W = 4; T = 'закодированная PowerShell-команда' },
    @{ R = '(?i)\s-(w|win|window|windowstyle)\s+(h|hid|hidden)\b'; W = 2; T = 'запуск в скрытом окне' },
    @{ R = '(?i)(\biex\b|invoke-expression|downloadstring|downloaddata|downloadfile|net\.webclient|invoke-webrequest|\biwr\b|invoke-restmethod|start-bitstransfer|frombase64string)'; W = 3; T = 'скачивание/выполнение кода' },
    @{ R = '(?i)\b(powershell|pwsh)(\.exe)?\b'; W = 1; T = 'PowerShell в автозапуске' },
    @{ R = '(?i)\s-(ep|exec|executionpolicy)\s+bypass'; W = 1; T = 'обход политики выполнения' },
    @{ R = '(?i)\bmshta(\.exe)?\b'; W = 3; T = 'mshta (HTA-скрипты)' },
    @{ R = '(?i)\b(wscript|cscript)(\.exe)?\b'; W = 1; T = 'Windows Script Host' },
    @{ R = '(?i)\.(vbs|vbe|js|jse|wsf|wsh|hta)\b'; W = 2; T = 'скриптовый файл' },
    @{ R = '(?i)regsvr32.*(/i:|scrobj)'; W = 4; T = 'regsvr32 со скриптом' },
    @{ R = '(?i)rundll32(\.exe)?.*(javascript:|\\appdata\\|\\temp\\|\\users\\public\\|\\programdata\\)'; W = 3; T = 'rundll32 с библиотекой из пользовательской папки' },
    @{ R = '(?i)(certutil.*(-urlcache|-decode)|bitsadmin.*/transfer|curl(\.exe)?\s.*https?://)'; W = 3; T = 'скачивание файла системной утилитой' },
    @{ R = '(?i)(stratum\+(tcp|ssl)|--donate-level|xmrig|nanominer|phoenixminer|lolminer|nbminer|gminer|cryptonight|randomx|nicehash|\bminerd\b|ethminer|--cpu-max-threads-hint)'; W = 6; T = 'признаки МАЙНЕРА' },
    @{ R = '(?i)(\\appdata\\local\\temp\\|\\windows\\temp\\|\\users\\public\\)'; W = 2; T = 'запуск из Temp/Public' },
    @{ R = '(?i)\.scr\b'; W = 2; T = 'файл заставки .scr (частая маскировка)' },
    @{ R = '(?i)https?://'; W = 1; T = 'интернет-адрес в команде' },
    @{ R = '(?i)--kiosk\b|--edge-kiosk-type'; W = 5; T = 'браузер в режиме киоска (блокирует экран)' },
    @{ R = '(?i)autoit3?(_x64)?\.exe|\.a3x\b|\.au3\b'; W = 4; T = 'AutoIt-скрипт (так работает вирус-блокировщик браузера)' }
)

function Get-Sig([string]$p) {
    if (-not $p) { return 'Missing' }
    if ($SigCache.ContainsKey($p)) { return $SigCache[$p] }
    $r = 'Missing'
    if (Test-Path -LiteralPath $p -PathType Leaf) {
        try { $s = Get-AuthenticodeSignature -LiteralPath $p -ErrorAction Stop; if ($s -and $s.Status -eq 'Valid') { $r = 'Valid' } else { $r = 'Unsigned' } } catch { $r = 'Unsigned' }
    }
    $SigCache[$p] = $r
    return $r
}
function Get-ExePath([string]$c) {
    if (-not $c) { return $null }
    $c = $c.Trim()
    if ($c -match '^"([^"]+)"') { return $matches[1] }
    if ($c -match '(?i)^(.+?\.(exe|bat|cmd|vbs|vbe|js|jse|ps1|scr|com|dll|hta|pif))(\s|,|$)') { return $matches[1] }
    return ($c -split '\s')[0]
}
function Score-Text([string]$text) {
    $sc = 0; $rs = New-Object System.Collections.ArrayList
    if (-not $text) { return @{ Score = 0; Reasons = $rs } }
    foreach ($p in $SusPatterns) { if ($text -match $p.R) { $sc += $p.W; [void]$rs.Add($p.T) } }
    return @{ Score = $sc; Reasons = $rs }
}
function Analyze-Command([string]$cmd) {
    $res = @{ Score = 0; Reasons = (New-Object System.Collections.ArrayList); Files = (New-Object System.Collections.ArrayList); Exe = $null; Sig = $null }
    if ([string]::IsNullOrWhiteSpace($cmd)) { return $res }
    $x = [Environment]::ExpandEnvironmentVariables($cmd)
    $t = Score-Text (' ' + $x)
    $res.Score = $t.Score; foreach ($r in $t.Reasons) { [void]$res.Reasons.Add($r) }
    $exe = Get-ExePath $x
    $res.Exe = $exe
    if ($exe -and $exe.Contains('\')) {
        $sig = Get-Sig $exe; $res.Sig = $sig
        if ($sig -eq 'Missing') { $res.Score += 1; [void]$res.Reasons.Add('файл не найден (мусорная запись)') }
        elseif ($sig -eq 'Unsigned' -and $exe -match $UserWritable) { $res.Score += 2; [void]$res.Reasons.Add('неподписанная программа в пользовательской папке') }
    }
    $payload = $false
    foreach ($m in [regex]::Matches($x, $PathRx)) {
        $f = $m.Value.Trim('"', ' ')
        if ($f -match $UserWritable -and (Test-Path -LiteralPath $f -PathType Leaf) -and (Get-Sig $f) -ne 'Valid' -and -not $res.Files.Contains($f)) {
            [void]$res.Files.Add($f)
            if ($f -ne $exe) { $payload = $true }
        }
    }
    if ($payload -and $exe -match $LolBins) { $res.Score += 2; [void]$res.Reasons.Add('системная утилита запускает неподписанный файл из пользовательской папки') }
    return $res
}

$script:Findings = New-Object System.Collections.ArrayList
function Add-Finding {
    param([string]$Cat, [string]$Type, [string]$Name, [string]$Loc, [string]$Disp, [int]$Score, $Reasons, $Files, $Data)
    if ($Score -lt 2) { return }
    # собственные файлы, папки и задачи PocketCleaner — не считать угрозой
    $selfProbe = "$Name|$Loc|$Disp|" + $(try { [string]$Data.Path } catch { '' })
    if ($selfProbe -match '(?i)\\PocketCleaner(_Data)?\\' -or $selfProbe -match '(?i)\bPocketCleaner_[A-Za-z0-9]+' -or $selfProbe -match '(?i)\\(backend|agent)\.ps1\b' -or $selfProbe -match '(?i)\bPocketCleaner\.(cmd|zip)\b') { return }
    [void]$script:Findings.Add([pscustomobject]@{
        Cat = $Cat; Type = $Type; Name = $Name; Loc = $Loc; Disp = $Disp; Score = $Score
        Reasons = @($Reasons | Where-Object { $_ } | Select-Object -Unique); Files = @($Files | Where-Object { $_ }); Data = $Data
    })
}

# ---------------------------------------------------------------- сканеры угроз
function Scan-RunKeys {
    $roots = @('Registry::HKEY_LOCAL_MACHINE') + @(Get-UserHives)
    $subs = @(
        'Software\Microsoft\Windows\CurrentVersion\Run',
        'Software\Microsoft\Windows\CurrentVersion\RunOnce',
        'Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run',
        'Software\WOW6432Node\Microsoft\Windows\CurrentVersion\RunOnce',
        'Software\Microsoft\Windows\CurrentVersion\Policies\Explorer\Run'
    )
    foreach ($r in $roots) {
        foreach ($s in $subs) {
            $kp = "$r\$s"
            $k = Get-Item -LiteralPath $kp
            if (-not $k) { continue }
            foreach ($n in $k.GetValueNames()) {
                if (-not $n) { continue }
                $v = $k.GetValue($n, $null, 'DoNotExpandEnvironmentNames')
                if ($v -isnot [string]) { continue }
                $an = Analyze-Command $v
                Add-Finding -Cat 'Автозапуск (реестр)' -Type 'RegValue' -Name $n -Loc (RegShow $kp) -Disp $v -Score $an.Score -Reasons $an.Reasons -Files $an.Files `
                    -Data @{ Key = $kp; Name = $n; Value = $v; Kind = $k.GetValueKind($n).ToString() }
            }
        }
    }
}
function Scan-Winlogon {
    $wl = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
    $k = Get-Item -LiteralPath $wl
    if ($k) {
        $shell = [string]$k.GetValue('Shell')
        if ($shell -and $shell.Trim() -notmatch '(?i)^explorer\.exe$') {
            $an = Analyze-Command $shell
            Add-Finding -Cat 'Подмена оболочки Windows' -Type 'RegValue' -Name 'Shell' -Loc (RegShow $wl) -Disp $shell -Score (5 + $an.Score) `
                -Reasons (@('вместо explorer.exe запускается другое') + @($an.Reasons)) -Files $an.Files `
                -Data @{ Key = $wl; Name = 'Shell'; Value = $shell; Kind = 'String'; NewValue = 'explorer.exe'; NewKind = 'String' }
        }
        $ui = [string]$k.GetValue('Userinit')
        if ($ui -and $ui.Trim() -notmatch '(?i)^[a-z]:\\windows\\system32\\userinit\.exe,?$') {
            $an = Analyze-Command $ui
            Add-Finding -Cat 'Подмена входа в систему' -Type 'RegValue' -Name 'Userinit' -Loc (RegShow $wl) -Disp $ui -Score (5 + $an.Score) `
                -Reasons (@('к userinit.exe дописана посторонняя программа') + @($an.Reasons)) -Files $an.Files `
                -Data @{ Key = $wl; Name = 'Userinit'; Value = $ui; Kind = 'String'; NewValue = "$env:SystemRoot\system32\userinit.exe,"; NewKind = 'String' }
        }
    }
    foreach ($h in Get-UserHives) {
        $kp = "$h\Software\Microsoft\Windows NT\CurrentVersion\Winlogon"
        $k = Get-Item -LiteralPath $kp
        if (-not $k) { continue }
        $v = [string]$k.GetValue('Shell')
        if ($v) {
            $an = Analyze-Command $v
            Add-Finding -Cat 'Подмена оболочки (пользователь)' -Type 'RegValue' -Name 'Shell' -Loc (RegShow $kp) -Disp $v -Score (4 + $an.Score) `
                -Reasons (@('пользовательская подмена оболочки') + @($an.Reasons)) -Files $an.Files `
                -Data @{ Key = $kp; Name = 'Shell'; Value = $v; Kind = $k.GetValueKind('Shell').ToString() }
        }
    }
}
function Scan-IFEO {
    foreach ($base in @('Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options',
                        'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows NT\CurrentVersion\Image File Execution Options')) {
        foreach ($sk in Get-ChildItem -LiteralPath $base) {
            $d = [string]$sk.GetValue('Debugger')
            if (-not $d) { continue }
            if ([string]$sk.GetValue('PocketCleanerBlock') -eq '1') { continue }
            $an = Analyze-Command $d
            $sc = 4; if ($an.Sig -eq 'Valid' -and $an.Exe -notmatch $UserWritable) { $sc = 2 }
            $kp = $sk.PSPath -replace '^Microsoft\.PowerShell\.Core\\Registry::', 'Registry::'
            Add-Finding -Cat 'Перехват запуска программы (IFEO)' -Type 'RegValue' -Name $sk.PSChildName -Loc (RegShow $kp) -Disp $d -Score ($sc + $an.Score) `
                -Reasons (@("при запуске $($sk.PSChildName) стартует другое") + @($an.Reasons)) -Files $an.Files `
                -Data @{ Key = $kp; Name = 'Debugger'; Value = $d; Kind = 'String' }
        }
    }
}
function Scan-StartupFolders {
    $wsh = New-Object -ComObject WScript.Shell
    $folders = @("$env:ProgramData\Microsoft\Windows\Start Menu\Programs\StartUp")
    foreach ($u in $Profiles) { $folders += "$u\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup" }
    foreach ($fd in $folders) {
        if (-not (Test-Path -LiteralPath $fd)) { continue }
        foreach ($f in Get-ChildItem -LiteralPath $fd -File -Force) {
            if ($f.Name -ieq 'desktop.ini') { continue }
            $ext = $f.Extension.ToLower()
            $extraSc = 0; $extraR = @()
            if ($ext -eq '.lnk') {
                $sc = $wsh.CreateShortcut($f.FullName)
                $cmd = ('"{0}" {1}' -f $sc.TargetPath, $sc.Arguments)
                $an = Analyze-Command $cmd
                $disp = $cmd
            } elseif ($ext -match '^\.(vbs|vbe|js|jse|wsf|hta|bat|cmd|ps1)$') {
                $an = Analyze-Command ('"{0}"' -f $f.FullName)
                $extraSc = 1; $extraR += 'скрипт прямо в папке автозагрузки'
                if ($f.Length -lt 1MB) {
                    $txt = Get-Content -LiteralPath $f.FullName -Raw
                    $ts = Score-Text (' ' + $txt)
                    $extraSc += $ts.Score; foreach ($r in $ts.Reasons) { $extraR += "в коде: $r" }
                    if ($txt -match '(?i)(chr\(\d+\)\s*&\s*){10,}|[A-Za-z0-9+/=]{400,}') { $extraSc += 2; $extraR += 'обфусцированный код' }
                }
                $disp = $f.FullName
            } else {
                $an = Analyze-Command ('"{0}"' -f $f.FullName)
                $extraSc = 1; $extraR += 'программа прямо в папке автозагрузки'
                $disp = $f.FullName
            }
            $files = @($an.Files) + @($f.FullName)
            Add-Finding -Cat 'Папка автозагрузки' -Type 'File' -Name $f.Name -Loc $fd -Disp $disp -Score ($an.Score + $extraSc) `
                -Reasons (@($an.Reasons) + $extraR) -Files $files -Data @{ Path = $f.FullName }
        }
    }
}
function Scan-Tasks {
    foreach ($t in Get-ScheduledTask) {
        if ($t.TaskName -like 'PocketCleaner_*') { continue }
        $best = $null; $disp = @()
        foreach ($a in $t.Actions) {
            if (-not $a.Execute) { continue }
            $cmd = ('"{0}" {1}' -f $a.Execute.Trim('"'), $a.Arguments)
            $disp += $cmd
            $an = Analyze-Command $cmd
            if (-not $best -or $an.Score -gt $best.Score) { $best = $an }
        }
        if (-not $best) { continue }
        $sc = $best.Score
        if ($t.TaskPath -like '\Microsoft\*' -and $sc -lt 3) { continue }
        if ($t.Settings.Hidden -and $sc -ge 2) { $sc += 1; [void]$best.Reasons.Add('скрытая задача') }
        Add-Finding -Cat 'Планировщик заданий' -Type 'Task' -Name ($t.TaskPath + $t.TaskName) -Loc 'Планировщик' -Disp ($disp -join ' | ') -Score $sc `
            -Reasons $best.Reasons -Files $best.Files -Data @{ TaskName = $t.TaskName; TaskPath = $t.TaskPath }
    }
}
function Scan-Services {
    foreach ($s in Get-CimInstance Win32_Service) {
        $pn = $s.PathName
        if (-not $pn) { continue }
        if ($s.StartMode -eq 'Disabled' -and $s.State -ne 'Running') { continue }
        $an = Analyze-Command $pn
        if ($pn -match '(?i)\\svchost\.exe' -and $an.Score -lt 3) { continue }
        Add-Finding -Cat 'Служба Windows' -Type 'Service' -Name ("{0} ({1})" -f $s.Name, $s.DisplayName) -Loc ("запуск: {0}, состояние: {1}" -f $s.StartMode, $s.State) `
            -Disp $pn -Score $an.Score -Reasons $an.Reasons -Files $an.Files -Data @{ Name = $s.Name; StartMode = $s.StartMode }
    }
}
function Scan-WMI {
    $cons = @(Get-CimInstance -Namespace root\subscription -ClassName CommandLineEventConsumer) + @(Get-CimInstance -Namespace root\subscription -ClassName ActiveScriptEventConsumer)
    foreach ($c in $cons) {
        if (-not $c) { continue }
        if ($c.Name -in @('SCM Event Log Consumer', 'BVTConsumer')) { continue }
        $txt = $c.CommandLineTemplate; if (-not $txt) { $txt = $c.ScriptText }; if (-not $txt) { $txt = $c.ScriptFileName }
        $an = Analyze-Command ([string]$txt)
        Add-Finding -Cat 'Скрытый WMI-автозапуск' -Type 'Wmi' -Name $c.Name -Loc ('root\subscription : ' + $c.CimClass.CimClassName) -Disp ([string]$txt) `
            -Score (5 + $an.Score) -Reasons (@('WMI-подписка — приём бесфайловых вирусов') + @($an.Reasons)) -Files $an.Files `
            -Data @{ Name = $c.Name; Class = $c.CimClass.CimClassName }
    }
}
function Scan-Defender {
    $mp = Get-MpPreference
    if ($mp) {
        foreach ($p in @($mp.ExclusionPath)) {
            if (-not $p -or $p -like 'N/A*') { continue }
            $sc = 2; $r = 'исключение в Защитнике (проверьте, ставили ли его сами)'
            if ($p -match '(?i)^[a-z]:\\?$|\\users\\?$|\\appdata|\\temp\\?|^[a-z]:\\programdata\\?$|^[a-z]:\\windows\\?$|\\system32') { $sc = 4; $r = 'слишком широкое исключение — так вирусы прячутся' }
            Add-Finding -Cat 'Исключения Защитника' -Type 'DefenderExcl' -Name $p -Loc 'Папка/файл' -Disp $p -Score $sc -Reasons @($r) -Data @{ Kind = 'Path'; Value = $p }
        }
        foreach ($p in @($mp.ExclusionProcess)) {
            if (-not $p -or $p -like 'N/A*') { continue }
            $sc = 2; if ($p -match $UserWritable -or $p -match $LolBins) { $sc = 4 }
            Add-Finding -Cat 'Исключения Защитника' -Type 'DefenderExcl' -Name $p -Loc 'Процесс' -Disp $p -Score $sc -Reasons @('процесс исключён из проверки') -Data @{ Kind = 'Process'; Value = $p }
        }
        foreach ($p in @($mp.ExclusionExtension)) {
            if (-not $p -or $p -like 'N/A*') { continue }
            $sc = 2; if ($p.TrimStart('.') -match '(?i)^(exe|dll|ps1|vbs|js|bat|cmd|scr|hta)$') { $sc = 4 }
            Add-Finding -Cat 'Исключения Защитника' -Type 'DefenderExcl' -Name $p -Loc 'Расширение' -Disp $p -Score $sc -Reasons @('тип файлов исключён из проверки') -Data @{ Kind = 'Extension'; Value = $p }
        }
    }
    $pol = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Windows Defender'
    foreach ($pair in @(@($pol, 'DisableAntiSpyware'), @("$pol\Real-Time Protection", 'DisableRealtimeMonitoring'), @("$pol\Real-Time Protection", 'DisableBehaviorMonitoring'))) {
        $k = Get-Item -LiteralPath $pair[0]
        if ($k -and $k.GetValue($pair[1]) -eq 1) {
            Add-Finding -Cat 'Защитник отключён политикой' -Type 'RegValue' -Name $pair[1] -Loc (RegShow $pair[0]) -Disp "$($pair[1]) = 1" -Score 3 `
                -Reasons @('Защитник отключён через реестр') -Data @{ Key = $pair[0]; Name = $pair[1]; Value = 1; Kind = 'DWord' }
        }
    }
}
function Scan-BrowserPolicies {
    $roots = @('Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Policies', 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Policies') + @(Get-UserHives | ForEach-Object { "$_\Software\Policies" })
    $brs = @('Google\Chrome', 'Microsoft\Edge', 'YandexBrowser', 'BraveSoftware\Brave', 'Chromium', 'Vivaldi')
    $vals = @{ 'HomepageLocation' = 'навязанная домашняя страница'; 'NewTabPageLocation' = 'навязанная новая вкладка'; 'DefaultSearchProviderSearchURL' = 'навязанный поисковик'
               'DefaultSearchProviderName' = 'навязанный поисковик'; 'ProxyServer' = 'прокси через политику'; 'ProxyPacUrl' = 'прокси через политику'; 'ProxyMode' = 'прокси через политику' }
    foreach ($r in $roots) {
        foreach ($b in $brs) {
            $bp = "$r\$b"
            $k = Get-Item -LiteralPath $bp
            if (-not $k) { continue }
            foreach ($n in $k.GetValueNames()) {
                if ($vals.ContainsKey($n)) {
                    $v = $k.GetValue($n)
                    Add-Finding -Cat "Политика браузера ($b)" -Type 'RegValue' -Name $n -Loc (RegShow $bp) -Disp ([string]$v) -Score 3 -Reasons @($vals[$n]) `
                        -Data @{ Key = $bp; Name = $n; Value = $v; Kind = $k.GetValueKind($n).ToString() }
                }
            }
            foreach ($sub in @('ExtensionInstallForcelist', 'RestoreOnStartupURLs')) {
                $sp = "$bp\$sub"
                $sk = Get-Item -LiteralPath $sp
                if (-not $sk) { continue }
                foreach ($n in $sk.GetValueNames()) {
                    $v = [string]$sk.GetValue($n)
                    $sc = 3; $rr = 'навязанная стартовая страница'
                    if ($sub -eq 'ExtensionInstallForcelist') { $sc = 4; $rr = 'принудительное расширение (не удаляется из браузера)' }
                    Add-Finding -Cat "Политика браузера ($b)" -Type 'RegValue' -Name "$sub\$n" -Loc (RegShow $sp) -Disp $v -Score $sc -Reasons @($rr) `
                        -Data @{ Key = $sp; Name = $n; Value = $v; Kind = $sk.GetValueKind($n).ToString() }
                }
            }
        }
    }
}
function Scan-Proxy {
    foreach ($h in Get-UserHives) {
        $is = "$h\Software\Microsoft\Windows\CurrentVersion\Internet Settings"
        $k = Get-Item -LiteralPath $is
        if (-not $k) { continue }
        $pe = $k.GetValue('ProxyEnable'); $ps = [string]$k.GetValue('ProxyServer'); $ac = [string]$k.GetValue('AutoConfigURL')
        if ($pe -eq 1 -and $ps) {
            Add-Finding -Cat 'Прокси Windows' -Type 'RegValue' -Name 'ProxyEnable' -Loc (RegShow $is) -Disp "прокси: $ps" -Score 3 `
                -Reasons @('весь трафик идёт через прокси (если это не ваш VPN — подозрительно)') `
                -Data @{ Key = $is; Name = 'ProxyEnable'; Value = 1; Kind = 'DWord'; NewValue = 0; NewKind = 'DWord' }
        }
        if ($ac) {
            Add-Finding -Cat 'Прокси Windows' -Type 'RegValue' -Name 'AutoConfigURL' -Loc (RegShow $is) -Disp $ac -Score 3 `
                -Reasons @('скрипт автонастройки прокси (так подменяют сайты)') -Data @{ Key = $is; Name = 'AutoConfigURL'; Value = $ac; Kind = 'String' }
        }
    }
}
function Scan-Hosts {
    $hp = "$env:SystemRoot\System32\drivers\etc\hosts"
    if (-not (Test-Path -LiteralPath $hp)) { return }
    $lines = @(Get-Content -LiteralPath $hp)
    $av = '(?i)(kaspersky|drweb|eset|avast|avg\.|malwarebytes|bitdefender|norton|mcafee|virustotal|sophos|emsisoft|f-secure|trendmicro|360totalsecurity|adwcleaner|hitmanpro|zemana)'
    $vip = '(?i)(google|yandex|mail\.ru|vk\.com|ok\.ru|facebook|instagram|telegram|whatsapp|youtube|paypal|sber|bank|click\.uz|payme|uzum|uzcard|humo|steam|epicgames|microsoft|live\.com|apple|icloud|discord)'
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $l = $lines[$i].Trim()
        if (-not $l -or $l.StartsWith('#')) { continue }
        $l = ($l -split '#')[0].Trim()
        $parts = $l -split '\s+'
        if ($parts.Count -lt 2) { continue }
        $ip = $parts[0]; $hosts = ($parts[1..($parts.Count - 1)] -join ' ')
        if ($hosts -match '^(?i)(localhost|localhost\.localdomain|local|broadcasthost|ip6-\S+)(\s|$)') { continue }
        $loop = $ip -match '^(127\.|0\.0\.0\.0$|::1$|::$)'
        $sc = 0; $r = ''
        if ($loop -and $hosts -match $av) { $sc = 4; $r = 'заблокирован сайт антивируса' }
        elseif ($loop -and $hosts -match '(?i)(microsoft|windowsupdate)') { $sc = 2; $r = 'заблокированы сайты Microsoft (может ломать обновления)' }
        elseif (-not $loop -and $hosts -match $vip) { $sc = 5; $r = 'популярный сайт перенаправлен на чужой адрес — возможен фишинг!' }
        elseif (-not $loop) { $sc = 3; $r = 'сайт перенаправлен на другой IP' }
        if ($sc -gt 0) { Add-Finding -Cat 'Файл hosts' -Type 'Hosts' -Name $hosts -Loc $hp -Disp $lines[$i] -Score $sc -Reasons @($r) -Data @{ Line = $i } }
    }
}
function Scan-Shortcuts {
    $wsh = New-Object -ComObject WScript.Shell
    $dirs = @("$env:PUBLIC\Desktop", "$env:ProgramData\Microsoft\Windows\Start Menu\Programs")
    foreach ($u in $Profiles) {
        $dirs += "$u\Desktop", "$u\OneDrive\Desktop", "$u\OneDrive\Рабочий стол",
                 "$u\AppData\Roaming\Microsoft\Windows\Start Menu\Programs",
                 "$u\AppData\Roaming\Microsoft\Internet Explorer\Quick Launch"
    }
    $browserExe = '(?i)\\(chrome|msedge|firefox|browser|opera|launcher|brave|vivaldi|iexplore)\.exe$'
    $browserName = '(?i)(chrome|edge|firefox|yandex|яндекс|opera|brave|vivaldi|браузер|browser|internet explorer)'
    foreach ($d in $dirs) {
        if (-not (Test-Path -LiteralPath $d)) { continue }
        foreach ($f in Get-ChildItem -LiteralPath $d -Recurse -Filter *.lnk -Force) {
            $sc = $wsh.CreateShortcut($f.FullName)
            $tp = [string]$sc.TargetPath; $ar = [string]$sc.Arguments
            if ($tp -match $browserExe) {
                $rs = @()
                if ($ar -match '(?i)https?://|www\.') { $rs += 'ярлык браузера открывает навязанный сайт' }
                if ($ar -match '(?i)--load-extension') { $rs += 'ярлык подгружает стороннее расширение' }
                if ($ar -match '(?i)--kiosk') { $rs += 'ярлык открывает браузер в режиме киоска' }
                if ($rs.Count) { Add-Finding -Cat 'Ярлык браузера' -Type 'Lnk' -Name $f.Name -Loc $f.DirectoryName -Disp ("$tp $ar") -Score 4 -Reasons $rs -Data @{ Path = $f.FullName } }
            } elseif ($f.BaseName -match $browserName -and ($tp -match $LolBins -or $tp -match '(?i)\.(vbs|js|bat|cmd|hta|ps1)$')) {
                $an = Analyze-Command ("`"$tp`" $ar")
                Add-Finding -Cat 'Поддельный ярлык браузера' -Type 'File' -Name $f.Name -Loc $f.DirectoryName -Disp ("$tp $ar") -Score (5 + $an.Score) `
                    -Reasons (@('ярлык выглядит как браузер, но запускает скрипт') + @($an.Reasons)) -Files $an.Files -Data @{ Path = $f.FullName }
            }
        }
    }
}

function Invoke-Scan {
    Head 'ПОИСК УГРОЗ И РЕКЛАМНОГО МУСОРА'
    $script:Findings = New-Object System.Collections.ArrayList
    $steps = @(
        @{ N = 'Автозапуск в реестре'; F = { Scan-RunKeys } },
        @{ N = 'Подмена оболочки Windows'; F = { Scan-Winlogon } },
        @{ N = 'Перехват запуска программ'; F = { Scan-IFEO } },
        @{ N = 'Папки автозагрузки'; F = { Scan-StartupFolders } },
        @{ N = 'Планировщик заданий'; F = { Scan-Tasks } },
        @{ N = 'Службы'; F = { Scan-Services } },
        @{ N = 'Скрытые WMI-подписки'; F = { Scan-WMI } },
        @{ N = 'Защитник Windows'; F = { Scan-Defender } },
        @{ N = 'Политики браузеров'; F = { Scan-BrowserPolicies } },
        @{ N = 'Прокси'; F = { Scan-Proxy } },
        @{ N = 'Файл hosts'; F = { Scan-Hosts } },
        @{ N = 'Ярлыки браузеров'; F = { Scan-Shortcuts } }
    )
    foreach ($s in $steps) {
        $before = $script:Findings.Count
        & $s.F
        $n = $script:Findings.Count - $before
        if ($n -gt 0) { Say ("  {0} — найдено: {1}" -f $s.N, $n) Yellow } else { Say ("  {0} — чисто" -f $s.N) Green }
    }
    $items = @($script:Findings | Sort-Object Score -Descending)
    foreach ($it in $items) { Log ("FIND [{0}] {1} | {2} | {3} | {4}" -f $it.Score, $it.Cat, $it.Name, $it.Disp, ($it.Reasons -join '; ')) }
    $red = @($items | Where-Object { $_.Score -ge 4 }).Count
    if ($items.Count -eq 0) { Say 'Ничего подозрительного не найдено.' Green }
    else { Say ("Найдено: {0} (угроз: {1}, подозрительных: {2}). Отметьте, что обезвредить." -f $items.Count, $red, ($items.Count - $red)) Yellow }
    return $items
}

function Fix-Item($it) {
    $d = $it.Data
    switch ($it.Type) {
        'RegValue' {
            Add-Rec @{ Type = 'RegValue'; Key = $d.Key; Name = $d.Name; Value = $d.Value; Kind = $d.Kind }
            if ($d.ContainsKey('NewValue')) { New-ItemProperty -LiteralPath $d.Key -Name $d.Name -Value $d.NewValue -PropertyType $d.NewKind -Force | Out-Null }
            else { Remove-ItemProperty -LiteralPath $d.Key -Name $d.Name -Force }
        }
        'File' { Quarantine-File $d.Path }
        'RegKey' { [void](Remove-KeyTracked $d.Key) }
        'BrPref' {
            Stop-Process -Name $d.Proc -Force; Start-Sleep -Milliseconds 1500
            $js = Get-JsonSer
            $o = $js.DeserializeObject([IO.File]::ReadAllText($d.File))
            $bk = Join-Path (Join-Path (Get-QDir) 'files') ('{0}_{1}' -f $script:Manifest.Count, [IO.Path]::GetFileName($d.File))
            Copy-Item -LiteralPath $d.File -Destination $bk -Force
            Add-Rec @{ Type = 'CopyBack'; Original = $d.File; Stored = $bk }
            foreach ($pth in @($d.Paths)) { [void](Remove-JKey $o ([string[]]($pth -split '\.'))) }
            [IO.File]::WriteAllText($d.File, $js.Serialize($o), (New-Object Text.UTF8Encoding $false))
            Say '    настройка сброшена — браузер вернёт значение по умолчанию' DarkYellow
        }
        'Dns' {
            [void](Set-RegTracked $d.Key 'NameServer' '' 'String')
            if ($d.Fam -eq 'IPv4') { Set-DnsClientServerAddress -InterfaceIndex $d.Index -ResetServerAddresses }
            Clear-DnsClientCache
        }
        'DnsDhcp' {
            $srv = '8.8.8.8,1.1.1.1'; if ($d.Fam -eq 'IPv6') { $srv = '2001:4860:4860::8888,2606:4700:4700::1111' }
            [void](Set-RegTracked $d.Key 'NameServer' $srv 'String')
            Set-DnsClientServerAddress -InterfaceIndex $d.Index -ServerAddresses ($srv -split ',')
            Clear-DnsClientCache
            Say '    DNS заменён на Google и Cloudflare. Смените пароль роутера!' Yellow
        }
        'Cert' {
            $cp = "Cert:\$($d.Store)\Root\$($d.Thumb)"
            $c = Get-Item -Path $cp
            if ($c) {
                $cf = Join-Path (Get-QDir) ('cert_{0}.cer' -f $script:Manifest.Count)
                [IO.File]::WriteAllBytes($cf, $c.Export('Cert'))
                Add-Rec @{ Type = 'Cert'; File = $cf; Store = $d.Store }
                Remove-Item -Path $cp -Force
            }
        }
        'Proc' {
            Stop-Process -Id $d.Pid -Force
            Say "    остановлен процесс PID $($d.Pid)" DarkYellow
            if ($d.Path) { Start-Sleep -Milliseconds 400; Quarantine-File $d.Path }
        }
        'Task' {
            $q = Get-QDir
            $xf = Join-Path $q ('task_{0}.xml' -f $script:Manifest.Count)
            Export-ScheduledTask -TaskName $d.TaskName -TaskPath $d.TaskPath | Set-Content -LiteralPath $xf -Encoding Unicode
            Stop-ScheduledTask -TaskName $d.TaskName -TaskPath $d.TaskPath
            Unregister-ScheduledTask -TaskName $d.TaskName -TaskPath $d.TaskPath -Confirm:$false
            Add-Rec @{ Type = 'Task'; TaskName = $d.TaskName; TaskPath = $d.TaskPath; Xml = $xf }
        }
        'Service' {
            Stop-Service -Name $d.Name -Force
            & sc.exe config "$($d.Name)" start= disabled | Out-Null
            Add-Rec @{ Type = 'Service'; Name = $d.Name; StartMode = $d.StartMode }
        }
        'Wmi' {
            $q = Get-QDir
            $c = Get-CimInstance -Namespace root\subscription -ClassName $d.Class | Where-Object { $_.Name -eq $d.Name }
            $txt = ($c | Format-List * | Out-String)
            foreach ($b in Get-CimInstance -Namespace root\subscription -ClassName __FilterToConsumerBinding) {
                if ($b.Consumer.Name -eq $d.Name) {
                    $fn = $b.Filter.Name
                    $flt = Get-CimInstance -Namespace root\subscription -ClassName __EventFilter | Where-Object { $_.Name -eq $fn }
                    $txt += "`r`n--- FILTER ---`r`n" + ($flt | Format-List * | Out-String)
                    $b | Remove-CimInstance
                    $flt | Remove-CimInstance
                }
            }
            $wf = Join-Path $q ('wmi_{0}.txt' -f $script:Manifest.Count)
            $txt | Set-Content -LiteralPath $wf -Encoding UTF8
            $c | Remove-CimInstance
            Add-Rec @{ Type = 'Wmi'; Name = $d.Name; Saved = $wf }
        }
        'DefenderExcl' {
            switch ($d.Kind) {
                'Path' { Remove-MpPreference -ExclusionPath $d.Value }
                'Process' { Remove-MpPreference -ExclusionProcess $d.Value }
                'Extension' { Remove-MpPreference -ExclusionExtension $d.Value }
            }
            Add-Rec @{ Type = 'DefenderExcl'; Kind = $d.Kind; Value = $d.Value }
        }
        'Lnk' {
            $q = Get-QDir
            $bk = Join-Path (Join-Path $q 'files') ('{0}_{1}' -f $script:Manifest.Count, [IO.Path]::GetFileName($d.Path))
            Copy-Item -LiteralPath $d.Path -Destination $bk -Force
            Add-Rec @{ Type = 'CopyBack'; Original = $d.Path; Stored = $bk }
            $wsh = New-Object -ComObject WScript.Shell
            $sc = $wsh.CreateShortcut($d.Path)
            $sc.Arguments = (($sc.Arguments -replace '(?i)"?(https?://|www\.)[^\s"]*"?', '' -replace '(?i)--load-extension=("[^"]*"|\S+)', '') -replace '\s{2,}', ' ').Trim()
            $sc.Save()
        }
    }
    if ($it.Type -ne 'Hosts') { foreach ($f in $it.Files) { Quarantine-File $f } }
    Say ("  ✔ {0}: {1}" -f $it.Cat, $it.Name) Green
}
function Fix-Hosts($items) {
    if (-not $items -or $items.Count -eq 0) { return }
    $hp = "$env:SystemRoot\System32\drivers\etc\hosts"
    $q = Get-QDir
    $bk = Join-Path (Join-Path $q 'files') 'hosts.backup'
    Copy-Item -LiteralPath $hp -Destination $bk -Force
    Add-Rec @{ Type = 'CopyBack'; Original = $hp; Stored = $bk }
    $lines = @(Get-Content -LiteralPath $hp)
    $idx = @($items | ForEach-Object { $_.Data.Line })
    for ($i = 0; $i -lt $lines.Count; $i++) { if ($idx -contains $i) { $lines[$i] = '# [PocketCleaner] ' + $lines[$i] } }
    & attrib.exe -r -s -h $hp 2>$null
    Set-Content -LiteralPath $hp -Value $lines -Encoding ASCII
    Clear-DnsClientCache
    Say ("  ✔ hosts: отключено строк — {0}" -f $idx.Count) Green
}
function Invoke-FixFindings($chosen) {
    $chosen = @(@($chosen) | Sort-Object { if ($_.Type -eq 'Proc') { 0 } else { 1 } })
    if ($chosen.Count -eq 0) { Say 'Ничего не отмечено.' DarkGray; return }
    Head 'ОБЕЗВРЕЖИВАНИЕ'
    Say 'Создаю точку восстановления системы...' DarkGray
    try { Checkpoint-Computer -Description 'PocketCleaner' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop; Say '  точка создана' DarkGray }
    catch { Say '  точка не создана (выключена защита системы или уже была сегодня) — есть свой карантин' DarkGray }
    New-QSession 'Поиск угроз' | Out-Null
    Fix-Hosts @($chosen | Where-Object { $_.Type -eq 'Hosts' })
    foreach ($it in ($chosen | Where-Object { $_.Type -ne 'Hosts' })) { Fix-Item $it }
    Save-Manifest
    Say 'Готово. Если что-то перестало работать — раздел «Карантин и откат».' Green
    Say 'Рекомендуется перезагрузить компьютер.' Yellow
}

# ---------------------------------------------------------------- очистка
function Clear-Dir([string]$path, [int]$minAgeHours = 0) {
    $freed = [long]0
    if (-not $path -or -not [IO.Directory]::Exists($path)) { return $freed }
    $cut = (Get-Date).AddHours(-$minAgeHours)
    $stack = New-Object System.Collections.Stack
    $stack.Push($path)
    $dirs = New-Object System.Collections.ArrayList
    while ($stack.Count -gt 0) {
        $d = $stack.Pop()
        $entries = $null
        try { $entries = [IO.Directory]::GetFileSystemEntries($d) } catch { $entries = @() }
        foreach ($e in $entries) {
            $attr = $null
            try { $attr = [IO.File]::GetAttributes($e) } catch { }
            if ($null -eq $attr) { continue }
            if ($attr -band [IO.FileAttributes]::ReparsePoint) { continue }
            if ($attr -band [IO.FileAttributes]::Directory) { $stack.Push($e); [void]$dirs.Add($e); continue }
            try {
                $fi = New-Object IO.FileInfo $e
                if ($minAgeHours -gt 0 -and $fi.LastWriteTime -gt $cut) { continue }
                $len = $fi.Length
                if ($fi.Attributes -band [IO.FileAttributes]::ReadOnly) { $fi.Attributes = [IO.FileAttributes]::Normal }
                $fi.Delete()
                $freed += $len
            } catch { }
        }
    }
    foreach ($dd in ($dirs | Sort-Object Length -Descending)) { try { [IO.Directory]::Delete($dd, $false) } catch { } }
    return $freed
}
function Invoke-Clean([bool]$CloseBrowsers, [bool]$RecycleBin) {
    Head 'ОЧИСТКА'
    $free0 = Get-FreeC
    if ($CloseBrowsers) {
        foreach ($n in 'chrome', 'msedge', 'firefox', 'browser', 'opera', 'brave', 'vivaldi') { Stop-Process -Name $n -Force }
        Start-Sleep -Seconds 2
        Say 'Браузеры закрыты.' DarkGray
    }
    $T = New-Object System.Collections.ArrayList
    function AddT($label, $path, $age = 0) { [void]$T.Add(@{ L = $label; P = $path; A = $age }) }
    foreach ($u in $Profiles) {
        $un = Split-Path $u -Leaf
        $L = "$u\AppData\Local"; $R = "$u\AppData\Roaming"
        AddT "[$un] Temp" "$L\Temp" 1
        AddT "[$un] Кэш IE/Windows" "$L\Microsoft\Windows\INetCache"
        AddT "[$un] Отчёты об ошибках" "$L\Microsoft\Windows\WER"
        AddT "[$un] Дампы падений" "$L\CrashDumps"
        AddT "[$un] Кэш шейдеров DirectX" "$L\D3DSCache"
        AddT "[$un] Кэш NVIDIA" "$L\NVIDIA\DXCache"
        AddT "[$un] Кэш NVIDIA GL" "$L\NVIDIA\GLCache"
        AddT "[$un] Кэш AMD" "$L\AMD\DxCache"
        foreach ($b in @{ N = 'Chrome'; P = 'Google\Chrome' }, @{ N = 'Edge'; P = 'Microsoft\Edge' }, @{ N = 'Яндекс'; P = 'Yandex\YandexBrowser' },
                       @{ N = 'Brave'; P = 'BraveSoftware\Brave-Browser' }, @{ N = 'Vivaldi'; P = 'Vivaldi' }, @{ N = 'Chromium'; P = 'Chromium' }) {
            $ud = "$L\$($b.P)\User Data"
            if (-not (Test-Path -LiteralPath $ud)) { continue }
            foreach ($pr in Get-ChildItem -LiteralPath $ud -Directory | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' -or $_.Name -eq 'Guest Profile' }) {
                foreach ($c in 'Cache', 'Code Cache', 'GPUCache', 'Service Worker\CacheStorage', 'Service Worker\ScriptCache', 'DawnCache', 'DawnGraphiteCache', 'DawnWebGPUCache') {
                    AddT "[$un] $($b.N): $($pr.Name) $c" "$($pr.FullName)\$c"
                }
            }
            foreach ($c in 'ShaderCache', 'GrShaderCache', 'GraphiteDawnCache') { AddT "[$un] $($b.N): $c" "$ud\$c" }
        }
        if (Test-Path -LiteralPath "$L\Opera Software") {
            foreach ($op in Get-ChildItem -LiteralPath "$L\Opera Software" -Directory) { AddT "[$un] $($op.Name) кэш" "$($op.FullName)\Cache" }
        }
        if (Test-Path -LiteralPath "$L\Mozilla\Firefox\Profiles") {
            foreach ($fp in Get-ChildItem -LiteralPath "$L\Mozilla\Firefox\Profiles" -Directory) {
                AddT "[$un] Firefox кэш" "$($fp.FullName)\cache2"
                AddT "[$un] Firefox startupCache" "$($fp.FullName)\startupCache"
            }
        }
        foreach ($app in 'discord', 'Microsoft\Teams', 'Code', 'Slack') {
            foreach ($c in 'Cache', 'Code Cache', 'GPUCache') { AddT "[$un] $app $c" "$R\$app\$c" }
        }
    }
    AddT 'Windows\Temp' "$env:SystemRoot\Temp" 1
    AddT 'Отчёты об ошибках (система)' "$env:ProgramData\Microsoft\Windows\WER\ReportArchive"
    AddT 'Очередь отчётов (система)' "$env:ProgramData\Microsoft\Windows\WER\ReportQueue"
    AddT 'Дампы памяти' "$env:SystemRoot\Minidump"
    AddT 'Отчёты ядра' "$env:SystemRoot\LiveKernelReports"

    $total = [long]0
    foreach ($t in $T) {
        $f = Clear-Dir $t.P $t.A
        if ($f -gt 0) { $total += $f; Say ('  {0} — {1}' -f $t.L, (Fmt $f)) }
    }
    if (Test-Path -LiteralPath "$env:SystemRoot\MEMORY.DMP") {
        $len = (Get-Item -LiteralPath "$env:SystemRoot\MEMORY.DMP").Length
        Remove-Item -LiteralPath "$env:SystemRoot\MEMORY.DMP" -Force
        if (-not (Test-Path -LiteralPath "$env:SystemRoot\MEMORY.DMP")) { $total += $len; Say ('  MEMORY.DMP — {0}' -f (Fmt $len)) }
    }
    Say '  Кэш Windows Update...' DarkGray
    Stop-Service -Name wuauserv, bits -Force
    $f = Clear-Dir "$env:SystemRoot\SoftwareDistribution\Download"
    Start-Service -Name wuauserv, bits
    if ($f -gt 0) { $total += $f; Say ('  Загрузки Windows Update — {0}' -f (Fmt $f)) }
    if (Get-Command Delete-DeliveryOptimizationCache) { Delete-DeliveryOptimizationCache -Force | Out-Null; Say '  Кэш оптимизации доставки — очищен' }
    Clear-DnsClientCache; Say '  DNS-кэш — сброшен'
    if ($RecycleBin) { Clear-RecycleBin -Force; Say '  Корзина — очищена' }
    $free1 = Get-FreeC
    Say ('Удалено файлов на {0}.' -f (Fmt $total)) Green
    if ($free1 -gt $free0) { Say ('Свободно на {0} стало больше на {1} (сейчас {2}).' -f $env:SystemDrive, (Fmt ($free1 - $free0)), (Fmt $free1)) Green }
    Say 'Занятые программами файлы пропущены — это нормально.' DarkGray
}

# ---------------------------------------------------------------- процессы
function Get-ProcessReport {
    Head 'АНАЛИЗ ПРОЦЕССОВ'
    Say 'Замеряю нагрузку (3 секунды)...' DarkGray
    $t1 = @{}
    foreach ($p in Get-Process) { if ($p.TotalProcessorTime) { $t1[$p.Id] = $p.TotalProcessorTime.TotalMilliseconds } }
    Start-Sleep -Seconds 3
    $cores = [Environment]::ProcessorCount
    $cim = @{}; foreach ($w in Get-CimInstance Win32_Process) { $cim[[int]$w.ProcessId] = $w }
    $rows = New-Object System.Collections.ArrayList
    foreach ($p in Get-Process) {
        if ($p.Id -le 4 -or $p.Id -eq $PID) { continue }
        $cpu = 0
        if ($p.TotalProcessorTime -and $t1.ContainsKey($p.Id)) { $cpu = [math]::Round(($p.TotalProcessorTime.TotalMilliseconds - $t1[$p.Id]) / (3000 * $cores) * 100, 1) }
        $w = $cim[$p.Id]; $path = $w.ExecutablePath; $cl = $w.CommandLine
        $src = $cl; if (-not $src -and $path) { $src = '"' + $path + '"' }
        $an = Analyze-Command $src
        $sc = $an.Score; $rs = @($an.Reasons)
        if ($cpu -ge 20 -and $path -match $UserWritable -and $an.Sig -ne 'Valid') { $sc += 2; $rs += 'сильно грузит процессор, без подписи, из пользовательской папки' }
        if ($path -and $p.ProcessName -match '(?i)^(svchost|csrss|lsass|winlogon|services|smss|explorer|dwm|conhost|rundll32)$' -and $path -notmatch '(?i)^[a-z]:\\windows\\') {
            $sc += 5; $rs += 'системное имя, но запущен НЕ из папки Windows — маскировка'
        }
        [void]$rows.Add([pscustomobject]@{ Id = $p.Id; Name = $p.ProcessName; Cpu = $cpu; Ram = [math]::Round($p.WorkingSet64 / 1MB); Path = $path; Score = $sc; Reasons = $rs; Files = @($an.Files) })
    }
    $sus = @($rows | Where-Object { $_.Score -ge 3 })
    foreach ($r in $sus) { Say ("  ПОДОЗРИТЕЛЬНО: {0} — {1}" -f $r.Name, ($r.Reasons -join '; ')) Red }
    $os = Get-CimInstance Win32_OperatingSystem
    if ($os) { Say ('ОЗУ занято: {0:N1} из {1:N1} ГБ' -f (($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / 1MB), ($os.TotalVisibleMemorySize / 1MB)) DarkGray }
    if ($sus.Count) { Say 'Подозрительные процессы отмечены красным. После завершения запустите «Поиск угроз» — найти, откуда они стартуют.' Yellow }
    else { Say 'Подозрительных процессов не найдено.' Green }
    $sorted = @($sus | Sort-Object Score -Descending) + @($rows | Where-Object { $_.Score -lt 3 } | Sort-Object { $_.Cpu * 100000 + $_.Ram } -Descending)
    return $sorted
}
function Stop-Procs($rows, [bool]$Quarantine) {
    $protect = '(?i)^(system|idle|registry|csrss|wininit|winlogon|lsass|lsaiso|services|smss|svchost|dwm|fontdrvhost|memory compression|msmpeng|sihost|audiodg|spoolsv|ctfmon)$'
    if ($Quarantine) { New-QSession 'Процессы' | Out-Null }
    foreach ($r in @($rows)) {
        if ($r.Name -match $protect -and $r.Score -lt 3) { Say "  $($r.Name) — системный процесс, не трогаю" Yellow; continue }
        Stop-Process -Id $r.Id -Force
        Say "  завершён: $($r.Name) (PID $($r.Id))" Green
        if ($Quarantine -and $r.Path -and $r.Path -match $UserWritable) { Quarantine-File $r.Path; foreach ($f in $r.Files) { Quarantine-File $f } }
        elseif ($Quarantine -and $r.Path) { Say "    $($r.Path) — не в пользовательской папке, в карантин не отправляю" DarkGray }
    }
    Save-Manifest
}

# ---------------------------------------------------------------- Защитник
function Invoke-DefenderScan([int]$Type) {
    Head 'ПРОВЕРКА ЗАЩИТНИКОМ WINDOWS'
    $mp = "$env:ProgramFiles\Windows Defender\MpCmdRun.exe"
    if (-not (Test-Path -LiteralPath $mp)) { Say 'Защитник Windows не найден.' Red; return }
    $st = Get-MpComputerStatus
    if ($st -and -not $st.AntivirusEnabled) { Say 'Защитник выключен (стоит другой антивирус или его отключили) — проверка может не запуститься.' Yellow }
    Say 'Обновляю антивирусные базы...' DarkGray
    & $mp -SignatureUpdate 2>&1 | ForEach-Object { if ("$_".Trim()) { Say ("  " + $_) DarkGray } }
    if ($Type -eq 1) { Say 'Быстрая проверка (5–15 минут)...' } else { Say 'Полная проверка (может занять час и больше)...' }
    & $mp -Scan -ScanType $Type 2>&1 | ForEach-Object { if ("$_".Trim()) { Say ("  " + $_) DarkGray } }
    $th = @(Get-MpThreatDetection | Sort-Object InitialDetectionTime -Descending | Select-Object -First 20)
    if ($th.Count) {
        Say 'Обнаружения Защитника:' Yellow
        $names = @{}; foreach ($t in Get-MpThreat) { $names[$t.ThreatID] = $t.ThreatName }
        foreach ($t in $th) { Say ("  {0:g}  {1}  {2}" -f $t.InitialDetectionTime, $names[$t.ThreatID], ($t.Resources -join ', ')) Yellow }
        Remove-MpThreat
        Say 'Активные угрозы отправлены на удаление.' Green
    } else { Say 'Защитник ничего не нашёл.' Green }
}

# ---------------------------------------------------------------- сеть
function Invoke-NetReset([bool]$Winsock) {
    Head 'СБРОС СЕТИ'
    foreach ($h in Get-UserHives) {
        $is = "$h\Software\Microsoft\Windows\CurrentVersion\Internet Settings"
        if (Test-Path -LiteralPath $is) {
            Set-ItemProperty -LiteralPath $is -Name ProxyEnable -Value 0
            Remove-ItemProperty -LiteralPath $is -Name AutoConfigURL
        }
    }
    & netsh.exe winhttp reset proxy | Out-Null
    Say '  прокси — отключены' Green
    Clear-DnsClientCache; & ipconfig.exe /flushdns | Out-Null
    Say '  DNS-кэш — сброшен' Green
    if ($Winsock) { & netsh.exe winsock reset | Out-Null; & netsh.exe int ip reset | Out-Null; Say '  Winsock и TCP/IP сброшены. ПЕРЕЗАГРУЗИТЕ компьютер.' Yellow }
}

# ---------------------------------------------------------------- откат
function Get-QSessions {
    $res = @()
    foreach ($s in (Get-ChildItem -LiteralPath $QRoot -Directory | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'manifest.json') } | Sort-Object Name -Descending)) {
        $lb = Get-Content -LiteralPath (Join-Path $s.FullName 'label.txt') -Raw -Encoding UTF8
        if (-not $lb) { $lb = 'Изменения' }
        $cnt = @(Get-Content -LiteralPath (Join-Path $s.FullName 'manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json).Count
        $dt = $s.Name -replace '^quarantine_', '' -replace '_(\d\d)-(\d\d)-(\d\d)(-\d+)?$', ' $1:$2:$3'
        $res += [pscustomobject]@{ Dir = $s.FullName; Date = $dt; Label = $lb.Trim(); Count = $cnt }
    }
    return $res
}
function Restore-QSession([string]$dir) {
    Head 'ОТКАТ ИЗМЕНЕНИЙ'
    $mf = Join-Path $dir 'manifest.json'
    $recs = @(Get-Content -LiteralPath $mf -Raw -Encoding UTF8 | ConvertFrom-Json)
    [array]::Reverse($recs)
    foreach ($r in $recs) {
        try {
            switch ($r.Type) {
                'File' {
                    $pd = Split-Path -Parent $r.Original
                    if (-not (Test-Path -LiteralPath $pd)) { New-Item -ItemType Directory -Path $pd -Force | Out-Null }
                    Move-Item -LiteralPath $r.Stored -Destination $r.Original -Force -ErrorAction Stop
                    Say "  файл возвращён: $($r.Original)" Green
                }
                'DirMove' {
                    $pd = Split-Path -Parent $r.Original
                    if (-not (Test-Path -LiteralPath $pd)) { New-Item -ItemType Directory -Path $pd -Force | Out-Null }
                    Move-Item -LiteralPath $r.Stored -Destination $r.Original -Force -ErrorAction Stop
                    Say "  папка возвращена: $($r.Original)" Green
                }
                'CopyBack' { Copy-Item -LiteralPath $r.Stored -Destination $r.Original -Force -ErrorAction Stop; Say "  восстановлен: $($r.Original)" Green }
                'DirBack' {
                    if (-not (Test-Path -LiteralPath $r.Original)) { Copy-Item -LiteralPath $r.Stored -Destination $r.Original -Recurse -Force -ErrorAction Stop }
                    Say "  папка восстановлена: $($r.Original)" Green
                }
                'RegValue' {
                    if (-not (Test-Path -LiteralPath $r.Key)) { New-Item -Path $r.Key -Force | Out-Null }
                    $v = $r.Value
                    if ($r.Kind -eq 'Binary') { $v = [byte[]]@($v) } elseif ($r.Kind -eq 'MultiString') { $v = [string[]]@($v) }
                    New-ItemProperty -LiteralPath $r.Key -Name $r.Name -Value $v -PropertyType $r.Kind -Force -ErrorAction Stop | Out-Null
                    Say "  реестр: $(RegShow $r.Key) \ $($r.Name)" Green
                }
                'RegAbsent' { Remove-ItemProperty -LiteralPath $r.Key -Name $r.Name -Force; Say "  реестр: убран параметр $(RegShow $r.Key) \ $($r.Name)" Green }
                'RegKeyFile' { & reg.exe import "$($r.File)" 2>$null | Out-Null; Say "  раздел реестра возвращён: $(RegShow $r.Key)" Green }
                'Task' { Register-ScheduledTask -Xml (Get-Content -LiteralPath $r.Xml -Raw) -TaskName $r.TaskName -TaskPath $r.TaskPath -Force -ErrorAction Stop | Out-Null; Say "  задача: $($r.TaskPath)$($r.TaskName)" Green }
                'Service' {
                    $m = @{ Auto = 'auto'; Manual = 'demand'; Disabled = 'disabled'; Boot = 'boot'; System = 'system' }[[string]$r.StartMode]
                    if (-not $m) { $m = 'demand' }
                    & sc.exe config "$($r.Name)" start= $m | Out-Null; Say "  служба: $($r.Name) → $m" Green
                }
                'DefenderExcl' {
                    switch ($r.Kind) { 'Path' { Add-MpPreference -ExclusionPath $r.Value } 'Process' { Add-MpPreference -ExclusionProcess $r.Value } 'Extension' { Add-MpPreference -ExclusionExtension $r.Value } }
                    Say "  исключение Защитника: $($r.Value)" Green
                }
                'Cert' { Import-Certificate -FilePath $r.File -CertStoreLocation ("Cert:\{0}\Root" -f $r.Store) -ErrorAction Stop | Out-Null; Say '  сертификат возвращён' Green }
                'Power' { & powercfg.exe /setactive $r.Guid | Out-Null; Say '  схема электропитания возвращена' Green }
                'Wmi' { Say "  WMI-подписка $($r.Name) автоматически не возвращается (описание: $($r.Saved))" Yellow }
            }
        } catch { Say "  ошибка: $($_.Exception.Message)" Red }
    }
    Rename-Item -LiteralPath $mf -NewName 'manifest.restored.json'
    Say 'Откат завершён. Перезагрузите компьютер.' Green
}

# ---------------------------------------------------------------- 9. переименование
$RenDir = Join-Path $env:ProgramData 'PocketCleaner\rename'
$RenTask = 'PocketCleaner_RenameStage2'
$WlKey = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
$PwLessKey = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\PasswordLess\Device'

# Этап 2 — выполняется автоматически после перезагрузки под встроенным Администратором
$Stage2Code = @'
$ErrorActionPreference = 'Continue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
$Dir = Join-Path $env:ProgramData 'PocketCleaner\rename'
$CfgPath = Join-Path $Dir 'config.json'
$Log = Join-Path $Dir 'result.txt'
$me = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
if ($me -notmatch '-500$') { exit }
if (-not (Test-Path -LiteralPath $CfgPath)) { exit }
$cfg = Get-Content -LiteralPath $CfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
$Host.UI.RawUI.WindowTitle = 'PocketCleaner — идёт переименование, НЕ закрывайте окно'
function L($m) { $line = '[{0}] {1}' -f (Get-Date -Format 'HH:mm:ss'), $m; Write-Host $line; Add-Content -LiteralPath $Log -Value $line -Encoding UTF8 }

function Replace-InKey([Microsoft.Win32.RegistryKey]$k, [string]$rx, [string]$new) {
    $n = 0
    foreach ($vn in $k.GetValueNames()) {
        try {
            $kind = $k.GetValueKind($vn)
            if ($kind -eq 'String' -or $kind -eq 'ExpandString') {
                $v = [string]$k.GetValue($vn, $null, 'DoNotExpandEnvironmentNames')
                if ($v -and $v -match $rx) { $k.SetValue($vn, ($v -replace $rx, $new.Replace('$', '$$')), $kind); $n++ }
            } elseif ($kind -eq 'MultiString') {
                $arr = [string[]]$k.GetValue($vn); $ch = $false
                for ($i = 0; $i -lt $arr.Length; $i++) { if ($arr[$i] -and $arr[$i] -match $rx) { $arr[$i] = $arr[$i] -replace $rx, $new.Replace('$', '$$'); $ch = $true } }
                if ($ch) { $k.SetValue($vn, $arr, $kind); $n++ }
            }
        } catch {}
    }
    foreach ($sn in $k.GetSubKeyNames()) {
        try { $sk = $k.OpenSubKey($sn, $true); if ($sk) { $n += (Replace-InKey $sk $rx $new); $sk.Close() } } catch {}
    }
    return $n
}

$notified = $false
function Set-Notify([string]$profilePath) {
    $hive = Join-Path $profilePath 'NTUSER.DAT'
    if (-not (Test-Path -LiteralPath $hive)) { return }
    & reg.exe load 'HKU\PC_REN_N' "$hive" | Out-Null
    $k = [Microsoft.Win32.Registry]::Users.OpenSubKey('PC_REN_N', $true)
    if ($k) {
        $ro = $k.CreateSubKey('Software\Microsoft\Windows\CurrentVersion\RunOnce')
        $ro.SetValue('PocketCleanerResult', "notepad.exe `"$Log`"")
        $ro.Close(); $k.Close()
        $script:notified = $true
    }
    [GC]::Collect(); [GC]::WaitForPendingFinalizers(); Start-Sleep -Seconds 1
    & reg.exe unload 'HKU\PC_REN_N' | Out-Null
}

L '=== ЭТАП 2: временный вход под Администратором ==='
Start-Sleep -Seconds 5
$old = $cfg.OldPath; $new = $cfg.NewPath; $sid = $cfg.Sid
$plKey = "Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$sid"
try {
    if ($new -and $old -and $new -ne $old) {
        if (Test-Path -LiteralPath "Registry::HKEY_USERS\$sid") { throw 'Пользователь всё ещё в системе (профиль загружен) — папку переименовать нельзя.' }
        L "Папка профиля: $old  ->  $new"
        $moved = $false
        for ($i = 1; $i -le 10 -and -not $moved; $i++) {
            try { [IO.Directory]::Move($old, $new); $moved = $true } catch { L "  попытка ${i}: $($_.Exception.Message)"; Start-Sleep -Seconds 3 }
        }
        if (-not $moved) { throw 'Папка профиля занята — переименовать не удалось.' }
        Set-ItemProperty -LiteralPath $plKey -Name ProfileImagePath -Value $new
        L '  ProfileList (путь профиля в реестре) — обновлён'

        $rx = '(?i)' + [regex]::Escape($old) + '(?=$|[\\;"\s,])'
        foreach ($h in @(@{ F = "$new\NTUSER.DAT"; N = 'PC_REN1' }, @{ F = "$new\AppData\Local\Microsoft\Windows\UsrClass.dat"; N = 'PC_REN2' })) {
            if (-not (Test-Path -LiteralPath $h.F)) { continue }
            & reg.exe load "HKU\$($h.N)" "$($h.F)" | Out-Null
            $k = [Microsoft.Win32.Registry]::Users.OpenSubKey($h.N, $true)
            if ($k) {
                $c = Replace-InKey $k $rx $new
                if ($h.N -eq 'PC_REN1') {
                    $ro = $k.CreateSubKey('Software\Microsoft\Windows\CurrentVersion\RunOnce')
                    $ro.SetValue('PocketCleanerResult', "notepad.exe `"$Log`""); $ro.Close(); $notified = $true
                }
                $k.Close()
                L ("  реестр пользователя ({0}): исправлено путей — {1}" -f [IO.Path]::GetFileName($h.F), $c)
            }
            [GC]::Collect(); [GC]::WaitForPendingFinalizers(); Start-Sleep -Seconds 1
            & reg.exe unload "HKU\$($h.N)" | Out-Null
        }
        $c = 0
        foreach ($p in 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', 'SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths') {
            $k = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($p, $true)
            if ($k) { $c += (Replace-InKey $k $rx $new); $k.Close() }
        }
        L "  реестр системы (установленные программы): исправлено путей — $c"
        & cmd.exe /c mklink /J "$old" "$new" | Out-Null
        if (Test-Path -LiteralPath $old) { & attrib.exe +h +s "$old" /L | Out-Null; L '  создана скрытая ссылка со старого пути на новый (для старых ярлыков и настроек)' }
    }
    if ($cfg.NewUser -and $cfg.IsLocal) {
        $u = Get-LocalUser -SID $sid
        if ($u -and $u.Name -ne $cfg.NewUser) { Rename-LocalUser -SID $sid -NewName $cfg.NewUser -ErrorAction Stop; L "Имя учётной записи: $($u.Name) -> $($cfg.NewUser)" }
        if ($cfg.SetFullName) { Set-LocalUser -SID $sid -FullName $cfg.NewUser; L "Отображаемое имя: $($cfg.NewUser)" }
    }
    L 'УСПЕШНО.'
} catch {
    L ("ОШИБКА: " + $_.Exception.Message)
    L 'Изменения, сделанные до ошибки, сохранены; ваш профиль доступен как раньше.'
} finally {
    L 'Возвращаю всё обратно: автовход, учётка Администратора...'
    $wl = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
    Remove-ItemProperty -LiteralPath $wl -Name DefaultPassword -Force
    Remove-ItemProperty -LiteralPath $wl -Name AutoLogonCount -Force
    $aal = [string]$cfg.Prev.AutoAdminLogon; if (-not $aal) { $aal = '0' }
    Set-ItemProperty -LiteralPath $wl -Name AutoAdminLogon -Value $aal
    $fu = [string]$cfg.FinalUser
    $curU = Get-LocalUser -SID $sid; if ($curU) { $fu = $curU.Name }
    Set-ItemProperty -LiteralPath $wl -Name DefaultUserName -Value $fu
    Set-ItemProperty -LiteralPath $wl -Name DefaultDomainName -Value $env:COMPUTERNAME
    $lui = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Authentication\LogonUI'
    Set-ItemProperty -LiteralPath $lui -Name LastLoggedOnUser -Value ".\$fu"
    Set-ItemProperty -LiteralPath $lui -Name LastLoggedOnSAMUser -Value ".\$fu"
    Set-ItemProperty -LiteralPath $lui -Name LastLoggedOnUserSID -Value $sid
    Remove-ItemProperty -LiteralPath $lui -Name LastLoggedOnDisplayName -Force
    if ($null -ne $cfg.Prev.PwLess) { Set-ItemProperty -LiteralPath 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\PasswordLess\Device' -Name DevicePasswordLessBuildVersion -Value ([int]$cfg.Prev.PwLess) }
    if (-not $cfg.AdminWasEnabled) { Disable-LocalUser -SID $me; L 'Учётная запись Администратора — отключена' }
    Unregister-ScheduledTask -TaskName 'PocketCleaner_RenameStage2' -Confirm:$false
    Rename-Item -LiteralPath $CfgPath -NewName ('config_done_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.json')
    if (-not $notified) { $pp = (Get-ItemProperty -LiteralPath $plKey).ProfileImagePath; if ($pp) { Set-Notify $pp } }
    L 'Перезагрузка через 15 секунд. После неё входите под своей учётной записью, пароль прежний.'
    & shutdown.exe /r /t 15 /c "PocketCleaner: переименование завершено, перезагрузка" | Out-Null
}
'@


function Undo-RenamePrep {
    $cfgPath = Join-Path $RenDir 'config.json'
    if (-not (Test-Path -LiteralPath $cfgPath)) { return }
    $cfg = Get-Content -LiteralPath $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
    Remove-ItemProperty -LiteralPath $WlKey -Name DefaultPassword -Force
    Remove-ItemProperty -LiteralPath $WlKey -Name AutoLogonCount -Force
    $aal = [string]$cfg.Prev.AutoAdminLogon; if (-not $aal) { $aal = '0' }
    Set-ItemProperty -LiteralPath $WlKey -Name AutoAdminLogon -Value $aal
    if ($cfg.Prev.DefaultUserName) { Set-ItemProperty -LiteralPath $WlKey -Name DefaultUserName -Value ([string]$cfg.Prev.DefaultUserName) }
    if ($null -ne $cfg.Prev.PwLess) { Set-ItemProperty -LiteralPath $PwLessKey -Name DevicePasswordLessBuildVersion -Value ([int]$cfg.Prev.PwLess) }
    if (-not $cfg.AdminWasEnabled) { $adm = Get-LocalUser | Where-Object { $_.SID.Value -match '-500$' }; if ($adm) { Disable-LocalUser -SID $adm.SID } }
    Unregister-ScheduledTask -TaskName $RenTask -Confirm:$false
    Rename-Item -LiteralPath $cfgPath -NewName ('config_cancelled_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.json')
    Say 'Подготовка переименования отменена: автовход выключен, Администратор отключён.' Green
    if ($cfg.NewPc) { Say "Новое имя компьютера ($($cfg.NewPc)) всё равно применится после перезагрузки." Yellow }
}

function Get-RenameInfo {
    $pl = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList'
    $rows = @()
    foreach ($u in Get-LocalUser) {
        if ($u.SID.Value -match '-(500|501|503|504)$') { continue }
        $pp = (Get-ItemProperty -LiteralPath "$pl\$($u.SID.Value)").ProfileImagePath
        if (-not $pp) { continue }
        $rows += [pscustomobject]@{
            Name = $u.Name; Sid = $u.SID.Value; Path = $pp; FullName = $u.FullName
            Ms = ([string]$u.PrincipalSource -eq 'MicrosoftAccount')
            Bad = (-not (Test-Latin $u.Name) -or -not (Test-Latin $pp))
        }
    }
    $adm = Get-LocalUser | Where-Object { $_.SID.Value -match '-500$' } | Select-Object -First 1
    return [pscustomobject]@{
        Pc = $env:COMPUTERNAME; PcBad = (-not (Test-Latin $env:COMPUTERNAME)); Users = $rows
        Pending = (Test-Path -LiteralPath (Join-Path $RenDir 'config.json'))
        Domain = [bool](Get-CimInstance Win32_ComputerSystem).PartOfDomain
        AdminEnabled = [bool]$adm.Enabled; AdminName = $adm.Name
    }
}
function Test-RenameInput([string]$newPc, $user, [string]$newUser) {
    if ($newPc -and -not ($newPc -match '^(?!-)(?![0-9]+$)[A-Za-z0-9-]{1,15}$' -and -not $newPc.EndsWith('-'))) { return 'Имя компьютера: только латинские буквы, цифры и дефис, до 15 символов, не одни цифры.' }
    if ($user) {
        if ($newUser -notmatch '^[A-Za-z][A-Za-z0-9._-]{0,19}$' -or $newUser.EndsWith('.')) { return 'Имя пользователя: латиница, цифры, точка, дефис, подчёркивание; начинается с буквы; до 20 символов.' }
        $ex = Get-LocalUser -Name $newUser
        if ($ex -and $ex.SID.Value -ne $user.Sid) { return "Пользователь $newUser уже существует." }
        $np = Join-Path (Split-Path -Parent $user.Path) $newUser
        if ($np -ne $user.Path -and (Test-Path -LiteralPath $np)) { return "Папка $np уже существует — выберите другое имя." }
    }
    if (-not $newPc -and -not $user) { return 'Ничего не задано: укажите новое имя компьютера и/или выберите пользователя.' }
    return ''
}
# возвращает '' при успехе (компьютер уйдёт в перезагрузку) или текст ошибки; 'PCONLY' — переименован только ПК
function Start-Rename([string]$newPc, $user, [string]$newUser) {
    $err = Test-RenameInput $newPc $user $newUser
    if ($err) { return $err }
    if (-not $user) {
        try { Rename-Computer -NewName $newPc -Force -ErrorAction Stop } catch { return $_.Exception.Message }
        Say "Имя компьютера станет $newPc после перезагрузки." Green
        return 'PCONLY'
    }
    $isMs = [bool]$user.Ms
    $newPath = Join-Path (Split-Path -Parent $user.Path) $newUser
    $setFull = $false
    if (-not $isMs -and $user.FullName -and -not (Test-Latin $user.FullName)) { $setFull = $true }
    $adm = Get-LocalUser | Where-Object { $_.SID.Value -match '-500$' } | Select-Object -First 1
    if (-not $adm) { return 'Встроенный Администратор не найден.' }
    $admWas = [bool]$adm.Enabled
    New-Item -ItemType Directory -Path $RenDir -Force | Out-Null
    $wlp = Get-ItemProperty -LiteralPath $WlKey
    $pwl = (Get-ItemProperty -LiteralPath $PwLessKey).DevicePasswordLessBuildVersion
    $cfg = [ordered]@{
        Sid = $user.Sid; OldPath = $user.Path; NewPath = $newPath
        NewUser = $(if ($isMs) { '' } else { $newUser }); IsLocal = (-not $isMs); SetFullName = $setFull
        FinalUser = $(if ($isMs) { $user.Name } else { $newUser }); NewPc = $newPc; OldPc = $env:COMPUTERNAME
        AdminWasEnabled = $admWas
        Prev = [ordered]@{ AutoAdminLogon = $wlp.AutoAdminLogon; DefaultUserName = $wlp.DefaultUserName; DefaultDomainName = $wlp.DefaultDomainName; PwLess = $pwl }
    }
    try {
        ConvertTo-Json -InputObject $cfg -Depth 4 | Set-Content -LiteralPath (Join-Path $RenDir 'config.json') -Encoding UTF8 -ErrorAction Stop
        Set-Content -LiteralPath (Join-Path $RenDir 'stage2.ps1') -Value $Stage2Code -Encoding UTF8 -ErrorAction Stop
        Remove-Item -LiteralPath (Join-Path $RenDir 'result.txt') -Force
        $chars = [char[]]'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789'
        $pw = (-join (1..16 | ForEach-Object { $chars | Get-Random })) + 'a9#Z'
        Set-LocalUser -SID $adm.SID -Password (ConvertTo-SecureString $pw -AsPlainText -Force) -ErrorAction Stop
        Enable-LocalUser -SID $adm.SID -ErrorAction Stop
        Say "  Администратор '$($adm.Name)' временно включён" DarkGray
        $grp = (New-Object Security.Principal.SecurityIdentifier 'S-1-5-32-544').Translate([Security.Principal.NTAccount]).Value
        $act = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ("-NoProfile -ExecutionPolicy Bypass -File `"{0}`"" -f (Join-Path $RenDir 'stage2.ps1'))
        $prn = New-ScheduledTaskPrincipal -GroupId $grp -RunLevel Highest
        $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 2)
        Register-ScheduledTask -TaskName $RenTask -Action $act -Trigger (New-ScheduledTaskTrigger -AtLogOn) -Principal $prn -Settings $set -Force -ErrorAction Stop | Out-Null
        if ($null -ne $pwl) { Set-ItemProperty -LiteralPath $PwLessKey -Name DevicePasswordLessBuildVersion -Value 0 }
        $dom = $env:COMPUTERNAME; if ($newPc) { $dom = $newPc }
        Set-ItemProperty -LiteralPath $WlKey -Name AutoAdminLogon -Value '1'
        Set-ItemProperty -LiteralPath $WlKey -Name DefaultUserName -Value $adm.Name
        Set-ItemProperty -LiteralPath $WlKey -Name DefaultDomainName -Value $dom
        Set-ItemProperty -LiteralPath $WlKey -Name DefaultPassword -Value $pw
        New-ItemProperty -LiteralPath $WlKey -Name AutoLogonCount -Value 1 -PropertyType DWord -Force | Out-Null
        if ($newPc) { Rename-Computer -NewName $newPc -Force -ErrorAction Stop }
    } catch {
        $m = $_.Exception.Message
        if (Test-Path -LiteralPath (Join-Path $RenDir 'config.json')) { Undo-RenamePrep }
        return "Ошибка подготовки: $m"
    }
    Log "RENAME prepared: $($user.Path) -> $newPath, user -> $newUser, pc -> $newPc"
    Say 'Подготовка готова. Перезагрузка через 15 секунд...' Green
    & shutdown.exe /r /t 15 /c "PocketCleaner: переименование, этап 2" | Out-Null
    return ''
}

# ---------------------------------------------------------------- ремонт Windows
function Start-SysRepair {
    Say 'Открываю окно восстановления (DISM + SFC). Не закрывайте его до надписи ГОТОВО.' Cyan
    $cmd = 'chcp 65001>nul & title Восстановление системных файлов & echo === Шаг 1/2: DISM (нужен интернет, 5-30 мин) === & DISM /Online /Cleanup-Image /RestoreHealth & echo. & echo === Шаг 2/2: SFC (5-15 мин) === & sfc /scannow & echo. & echo ===== ГОТОВО. Перезагрузите компьютер. Если SFC не смог что-то исправить - запустите ещё раз после перезагрузки. ===== & pause'
    Start-Process -FilePath 'cmd.exe' -ArgumentList "/c $cmd"
}
function Start-DiskCheck {
    Say 'Открываю окно проверки диска (chkdsk /scan — без перезагрузки).' Cyan
    $cmd = "chcp 65001>nul & title Проверка диска & chkdsk $env:SystemDrive /scan & echo. & echo ===== ГОТОВО. Если найдены ошибки - запустите: chkdsk $env:SystemDrive /f (потребует перезагрузку) ===== & pause"
    Start-Process -FilePath 'cmd.exe' -ArgumentList "/c $cmd"
}

# ---------------------------------------------------------------- разблокировка
function Invoke-Unblock([bool]$ResetGP) {
    Head 'РАЗБЛОКИРОВКА ТОГО, ЧТО ЛОМАЮТ ВИРУСЫ'
    New-QSession 'Разблокировка' | Out-Null
    $n = 0
    foreach ($r in @('Registry::HKEY_LOCAL_MACHINE') + @(Get-UserHives)) {
        $pol = "$r\Software\Microsoft\Windows\CurrentVersion\Policies"
        $list = @(
            @("$pol\System", 'DisableTaskMgr', 'Диспетчер задач'),
            @("$pol\System", 'DisableRegistryTools', 'Редактор реестра'),
            @("$pol\System", 'DisableChangePassword', 'Смена пароля'),
            @("$pol\System", 'DisableLockWorkstation', 'Блокировка экрана'),
            @("$pol\Explorer", 'NoFolderOptions', 'Параметры папок'),
            @("$pol\Explorer", 'NoControlPanel', 'Панель управления'),
            @("$pol\Explorer", 'NoRun', 'Окно «Выполнить»'),
            @("$pol\Explorer", 'NoViewContextMenu', 'Контекстное меню'),
            @("$pol\Explorer", 'NoDrives', 'Скрытые диски'),
            @("$pol\Explorer", 'NoViewOnDrive', 'Запрет доступа к дискам'),
            @("$pol\Explorer", 'NoTrayContextMenu', 'Меню панели задач'),
            @("$pol\Explorer", 'NoFind', 'Поиск'),
            @("$pol\Explorer", 'DisallowRun', 'Запрет запуска программ'),
            @("$pol\Explorer", 'RestrictRun', 'Разрешены только избранные программы'),
            @("$r\Software\Policies\Microsoft\Windows\System", 'DisableCMD', 'Командная строка'),
            @("$r\Software\Policies\Microsoft\MMC", 'RestrictToPermittedSnapins', 'Оснастки MMC')
        )
        foreach ($p in $list) { if (Remove-RegTracked $p[0] $p[1]) { Say ("  ✔ разблокировано: {0} ({1})" -f $p[2], (RegShow $p[0])) Green; $n++ } }
    }
    # показ скрытых файлов и расширений
    $adv = 'Registry::HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    if (Set-RegTracked $adv 'Hidden' 1) { Say '  ✔ включён показ скрытых файлов' Green; $n++ }
    if (Set-RegTracked $adv 'HideFileExt' 0) { Say '  ✔ включён показ расширений файлов (видно, что «фото.jpg.exe» — программа)' Green; $n++ }
    if (Set-RegTracked 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced\Folder\Hidden\SHOWALL' 'CheckedValue' 1) { Say '  ✔ починен переключатель «показывать скрытые»' Green; $n++ }
    # ассоциации исполняемых файлов
    foreach ($c in 'exefile', 'comfile', 'batfile', 'cmdfile', 'piffile') {
        $k = "Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Classes\$c\shell\open\command"
        $cur = (Get-Item -LiteralPath $k).GetValue('')
        if ($null -ne $cur -and $cur -ne '"%1" %*') { if (Set-RegTracked $k '(default)' '"%1" %*' 'String') { Say "  ✔ восстановлен запуск файлов ($c)" Green; $n++ } }
    }
    foreach ($e in @(@('.exe', 'exefile'), @('.bat', 'batfile'), @('.cmd', 'cmdfile'), @('.com', 'comfile'))) {
        $k = "Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Classes\$($e[0])"
        $cur = (Get-Item -LiteralPath $k).GetValue('')
        if ($cur -ne $e[1]) { if (Set-RegTracked $k '(default)' $e[1] 'String') { Say "  ✔ восстановлена связь $($e[0]) → $($e[1])" Green; $n++ } }
    }
    foreach ($h in Get-UserHives) {
        foreach ($c in '.exe', 'exefile', '.com', 'comfile', '.bat', 'batfile', '.cmd', 'cmdfile') {
            if (Remove-KeyTracked "$h\Software\Classes\$c") { Say "  ✔ удалён пользовательский перехват $c" Green; $n++ }
        }
    }
    # Защитник
    $pol = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Windows Defender'
    foreach ($p in @(@($pol, 'DisableAntiSpyware'), @($pol, 'DisableAntiVirus'), @("$pol\Real-Time Protection", 'DisableRealtimeMonitoring'),
                     @("$pol\Real-Time Protection", 'DisableBehaviorMonitoring'), @("$pol\Real-Time Protection", 'DisableOnAccessProtection'), @("$pol\Real-Time Protection", 'DisableScanOnRealtimeEnable'))) {
        if (Remove-RegTracked $p[0] $p[1]) { Say "  ✔ снят запрет Защитника: $($p[1])" Green; $n++ }
    }
    Set-MpPreference -DisableRealtimeMonitoring $false
    Start-Service -Name WinDefend
    # безопасный режим
    if (-not (Test-Path -LiteralPath 'Registry::HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\SafeBoot\Minimal')) {
        Say '  ⚠ Безопасный режим повреждён (удалены ключи SafeBoot). Нужен .reg-файл SafeBoot с исправного ПК той же версии Windows.' Red
    }
    if ($ResetGP) {
        foreach ($gp in "$env:SystemRoot\System32\GroupPolicy", "$env:SystemRoot\System32\GroupPolicyUsers") {
            if (Test-Path -LiteralPath $gp) {
                $q = Get-QDir
                $dst = Join-Path (Join-Path $q 'files') ('{0}_{1}' -f $script:Manifest.Count, (Split-Path $gp -Leaf))
                Copy-Item -LiteralPath $gp -Destination $dst -Recurse -Force
                Add-Rec @{ Type = 'DirBack'; Original = $gp; Stored = $dst }
                Remove-Item -LiteralPath $gp -Recurse -Force
                Say "  ✔ сброшены локальные групповые политики: $gp" Green; $n++
            }
        }
        & gpupdate.exe /force 2>&1 | Out-Null
    }
    Save-Manifest
    if ($n -eq 0) { Say 'Блокировок не найдено — всё в порядке.' Green } else { Say "Готово, исправлено: $n. Изменения вступят в силу после перезахода или перезагрузки." Green }
}

# ---------------------------------------------------------------- точки восстановления
function Get-RestorePointsList {
    $res = @()
    foreach ($p in @(Get-ComputerRestorePoint | Sort-Object SequenceNumber -Descending)) {
        $dt = $p.CreationTime
        try { $dt = $p.ConvertToDateTime($p.CreationTime).ToString('dd.MM.yyyy HH:mm') } catch {}
        $res += [pscustomobject]@{ Date = $dt; Desc = $p.Description; Seq = $p.SequenceNumber }
    }
    return $res
}
function New-RestorePointNow([string]$desc) {
    Head 'ТОЧКА ВОССТАНОВЛЕНИЯ'
    if (-not $desc) { $desc = 'PocketCleaner — вручную' }
    Enable-ComputerRestore -Drive "$env:SystemDrive\"
    $srk = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $old = (Get-ItemProperty -LiteralPath $srk).SystemRestorePointCreationFrequency
    New-ItemProperty -LiteralPath $srk -Name SystemRestorePointCreationFrequency -Value 0 -PropertyType DWord -Force | Out-Null
    try { Checkpoint-Computer -Description $desc -RestorePointType MODIFY_SETTINGS -ErrorAction Stop; Say "Точка «$desc» создана." Green }
    catch { Say ('Не удалось создать точку: ' + $_.Exception.Message) Red }
    if ($null -eq $old) { Remove-ItemProperty -LiteralPath $srk -Name SystemRestorePointCreationFrequency -Force }
    else { Set-ItemProperty -LiteralPath $srk -Name SystemRestorePointCreationFrequency -Value $old }
}

# ---------------------------------------------------------------- флешки
function Get-DrivesForUsb {
    $res = @()
    foreach ($d in Get-CimInstance Win32_LogicalDisk) {
        if ($d.DeviceID -eq $env:SystemDrive) { continue }
        if ($d.DriveType -ne 2 -and $d.DriveType -ne 3) { continue }
        $t = 'Диск'; if ($d.DriveType -eq 2) { $t = 'Флешка' }; $t = T $t
        $res += [pscustomobject]@{ Letter = $d.DeviceID; Text = ('{0}  {1}  «{2}»  {3}' -f $d.DeviceID, $t, $d.VolumeName, (Fmt $d.Size)); Removable = ($d.DriveType -eq 2) }
    }
    return $res
}
function Invoke-UsbClean([string]$letter, [bool]$NoAutorun) {
    Head "ЧИСТКА НАКОПИТЕЛЯ $letter"
    $root = $letter.TrimEnd('\') + '\'
    if (-not (Test-Path -LiteralPath $root)) { Say 'Диск не найден.' Red; return }
    $removable = (Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$($letter.TrimEnd('\'))'").DriveType -eq 2
    New-QSession "Флешка $letter" | Out-Null
    $n = 0
    foreach ($p in Get-CimInstance Win32_Process) {
        if ($p.CommandLine -and $p.CommandLine.IndexOf($root, [StringComparison]::OrdinalIgnoreCase) -ge 0 -and $p.Name -match '(?i)^(wscript|cscript|mshta|cmd|powershell)\.exe$') {
            Stop-Process -Id $p.ProcessId -Force; Say "  остановлен процесс вируса: $($p.Name)" Red; $n++
        }
    }
    $wsh = New-Object -ComObject WScript.Shell
    $skip = '(?i)\\(System Volume Information|\$RECYCLE\.BIN)(\\|$)'
    $items = @(Get-ChildItem -LiteralPath $root -Force -Recurse -Depth 1 -File | Where-Object { $_.FullName -notmatch $skip })
    foreach ($f in $items) {
        $ext = $f.Extension.ToLower()
        $bad = $false; $why = ''
        if ($ext -eq '.lnk') {
            $sc = $wsh.CreateShortcut($f.FullName)
            $tp = [string]$sc.TargetPath; $ar = [string]$sc.Arguments
            if ($tp -match $LolBins -or $tp -match '(?i)\.(vbs|vbe|js|jse|wsf|hta|bat|cmd|scr)$' -or $ar -match '(?i)\.(vbs|vbe|js|jse|wsf|hta|exe|bat|cmd)\b') { $bad = $true; $why = 'ярлык-вирус' }
        } elseif ($f.Name -ieq 'autorun.inf') { $bad = $true; $why = 'autorun.inf'
        } elseif ($ext -match '^\.(vbs|vbe|js|jse|wsf|wsh|hta|scr|pif)$') { $bad = $true; $why = 'скрипт-вирус'
        } elseif ($ext -match '^\.(exe|dll|bat|cmd)$' -and ($f.Attributes -band [IO.FileAttributes]::Hidden) -and ($f.Attributes -band [IO.FileAttributes]::System)) { $bad = $true; $why = 'скрытый системный исполняемый файл' }
        if ($bad) { Say "  [$why] $($f.FullName)" Yellow; Quarantine-File $f.FullName; $n++ }
    }
    if ($removable) {
        foreach ($rd in 'RECYCLER', '$RECYCLE.BIN', 'Recycled') {
            $p = Join-Path $root $rd
            if (Test-Path -LiteralPath $p) {
                foreach ($f in Get-ChildItem -LiteralPath $p -Recurse -Force -File | Where-Object { $_.Extension -match '(?i)^\.(exe|dll|vbs|js|bat|cmd|scr)$' }) {
                    Say "  [вирус в фальшивой корзине] $($f.FullName)" Yellow; Quarantine-File $f.FullName; $n++
                }
            }
        }
    }
    # снимаем атрибуты «скрытый/системный»
    $unh = 0
    $stack = New-Object System.Collections.Stack; $stack.Push($root)
    while ($stack.Count -gt 0) {
        $d = $stack.Pop()
        $entries = @(); try { $entries = [IO.Directory]::GetFileSystemEntries($d) } catch {}
        foreach ($e in $entries) {
            if ($e -match $skip) { continue }
            try { $a = [IO.File]::GetAttributes($e) } catch { continue }
            if ($a -band [IO.FileAttributes]::ReparsePoint) { continue }
            if ($a -band ([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)) {
                try { [IO.File]::SetAttributes($e, ($a -band (-bnot ([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)))); $unh++ } catch {}
            }
            if ($a -band [IO.FileAttributes]::Directory) { $stack.Push($e) }
        }
    }
    if ($unh) { Say "  ✔ показано скрытых файлов и папок: $unh" Green }
    # папки с «пустыми» именами, куда вирус прячет файлы
    $i = 1
    foreach ($dd in Get-ChildItem -LiteralPath $root -Directory -Force) {
        if ($dd.Name -match '^[\s  -‏  　_\.]+$' -or [string]::IsNullOrWhiteSpace($dd.Name)) {
            $nn = Join-Path $root ('Восстановленные_файлы' + $(if ($i -gt 1) { "_$i" } else { '' }))
            try { [IO.Directory]::Move($dd.FullName, $nn); Say "  ✔ папка без имени переименована в $nn (ваши файлы там)" Green; $i++ } catch {}
        }
    }
    if ($NoAutorun) {
        if (Set-RegTracked 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer' 'NoDriveTypeAutoRun' 255) { Say '  ✔ автозапуск со всех флешек и дисков отключён' Green }
    }
    Save-Manifest
    if ($n -eq 0) { Say 'Вирусов на накопителе не найдено.' Green } else { Say "Обезврежено объектов: $n." Green }
    Say 'Совет: запустите «Поиск угроз» на этом компьютере — флешки обычно заражает вирус, сидящий в автозапуске ПК.' Yellow
}

# ---------------------------------------------------------------- расширения браузеров
function Get-ExtInfo([string]$dir) {
    $mf = Join-Path $dir 'manifest.json'
    try { $m = Get-Content -LiteralPath $mf -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return $null }
    $name = [string]$m.name
    if ($name -match '^__MSG_(.+)__$') {
        $key = $matches[1]
        foreach ($loc in @('ru', [string]$m.default_locale, 'en', 'en_US')) {
            if (-not $loc) { continue }
            $mp = Join-Path $dir "_locales\$loc\messages.json"
            if (-not (Test-Path -LiteralPath $mp)) { continue }
            try { $msgs = Get-Content -LiteralPath $mp -Raw -Encoding UTF8 | ConvertFrom-Json } catch { continue }
            foreach ($p in $msgs.PSObject.Properties) { if ($p.Name -ieq $key) { $name = [string]$p.Value.message; break } }
            if ($name -notmatch '^__MSG_') { break }
        }
    }
    return @{ Name = $name; M = $m }
}
function Get-BrowserExtensions {
    Head 'РАСШИРЕНИЯ БРАУЗЕРОВ'
    $res = @()
    $bases = @(@{ N = 'Chrome'; P = 'Google\Chrome\User Data' }, @{ N = 'Edge'; P = 'Microsoft\Edge\User Data' }, @{ N = 'Яндекс'; P = 'Yandex\YandexBrowser\User Data' },
               @{ N = 'Brave'; P = 'BraveSoftware\Brave-Browser\User Data' }, @{ N = 'Vivaldi'; P = 'Vivaldi\User Data' })
    foreach ($u in $Profiles) {
        $un = Split-Path $u -Leaf
        $profDirs = @()
        foreach ($b in $bases) {
            $ud = "$u\AppData\Local\$($b.P)"
            if (-not (Test-Path -LiteralPath $ud)) { continue }
            foreach ($pr in Get-ChildItem -LiteralPath $ud -Directory | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' }) { $profDirs += @{ B = "$($b.N) / $($pr.Name)"; D = "$($pr.FullName)\Extensions" } }
        }
        foreach ($op in 'Opera Stable', 'Opera GX Stable') { $d = "$u\AppData\Roaming\Opera Software\$op\Extensions"; if (Test-Path -LiteralPath $d) { $profDirs += @{ B = $op; D = $d } } }
        foreach ($pd in $profDirs) {
            if (-not (Test-Path -LiteralPath $pd.D)) { continue }
            foreach ($ext in Get-ChildItem -LiteralPath $pd.D -Directory) {
                if ($ext.Name -eq 'Temp') { continue }
                $ver = Get-ChildItem -LiteralPath $ext.FullName -Directory | Sort-Object LastWriteTime -Descending | Select-Object -First 1
                if (-not $ver) { continue }
                $info = Get-ExtInfo $ver.FullName
                if (-not $info) { continue }
                $m = $info.M
                $flags = @(); $sc = 0
                $uu = [string]$m.update_url
                if (-not $uu -or $uu -notmatch '(?i)(clients2\.google\.com|edge\.microsoft\.com|yandex|opera\.com|brave)') { $flags += 'не из магазина'; $sc += 2 }
                $perm = (@($m.permissions) + @($m.host_permissions)) -join ' '
                if ($perm -match '<all_urls>|\*://\*/\*|http://\*/\*|https://\*/\*') { $flags += 'доступ ко всем сайтам'; $sc += 1 }
                if ($perm -match '(?i)\bproxy\b') { $flags += 'управляет прокси'; $sc += 1 }
                if ($perm -match '(?i)\bmanagement\b') { $flags += 'управляет другими расширениями'; $sc += 1 }
                if ($m.chrome_settings_overrides) { $flags += 'меняет поиск/стартовую'; $sc += 2 }
                $res += [pscustomobject]@{ User = $un; Browser = $pd.B; Name = $info.Name; Id = $ext.Name; Dir = $ext.FullName; Flags = ($flags -join ', '); Score = $sc; Kind = 'Chromium' }
            }
        }
        # Firefox
        $ffp = "$u\AppData\Roaming\Mozilla\Firefox\Profiles"
        if (Test-Path -LiteralPath $ffp) {
            foreach ($pr in Get-ChildItem -LiteralPath $ffp -Directory) {
                $ej = Join-Path $pr.FullName 'extensions.json'
                if (-not (Test-Path -LiteralPath $ej)) { continue }
                try { $j = Get-Content -LiteralPath $ej -Raw -Encoding UTF8 | ConvertFrom-Json } catch { continue }
                foreach ($a in @($j.addons | Where-Object { $_.location -eq 'app-profile' -and $_.type -eq 'extension' })) {
                    $res += [pscustomobject]@{ User = $un; Browser = "Firefox / $($pr.Name)"; Name = [string]$a.defaultLocale.name; Id = $a.id; Dir = [string]$a.path; Flags = ''; Score = 0; Kind = 'Firefox' }
                }
            }
        }
    }
    Say ("Найдено расширений: {0}, с подозрительными признаками: {1}." -f $res.Count, @($res | Where-Object { $_.Score -ge 2 }).Count) Cyan
    return @($res | Sort-Object Score -Descending)
}
function Remove-BrowserExtensions($items) {
    $items = @($items)
    if (-not $items.Count) { return }
    Head 'УДАЛЕНИЕ РАСШИРЕНИЙ'
    foreach ($n in 'chrome', 'msedge', 'firefox', 'browser', 'opera', 'brave', 'vivaldi') { Stop-Process -Name $n -Force }
    Start-Sleep -Seconds 2
    New-QSession 'Расширения браузеров' | Out-Null
    foreach ($it in $items) {
        $ok = $false
        if ($it.Kind -eq 'Firefox') { if ($it.Dir -and (Test-Path -LiteralPath $it.Dir)) { Quarantine-File $it.Dir; $ok = $true } }
        else { $ok = Quarantine-Dir $it.Dir }
        if ($ok) { Say "  ✔ удалено: $($it.Name) ($($it.Browser))" Green }
    }
    Save-Manifest
    Say 'Если в браузере включена синхронизация — удалите расширения и там, иначе они вернутся.' Yellow
}

# ---------------------------------------------------------------- автозагрузка
$StartupApprovedBase = 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
function Get-Approved([string]$sa, [string]$name) {
    $k = Get-Item -LiteralPath $sa
    if (-not $k) { return $true }
    $b = $k.GetValue($name)
    if ($b -is [byte[]] -and $b.Length -gt 0) { return (($b[0] -band 1) -eq 0) }
    return $true
}
function Get-StartupItems {
    $res = @()
    $sa = $StartupApprovedBase
    $srcs = @(
        @{ Run = 'Registry::HKEY_LOCAL_MACHINE\Software\Microsoft\Windows\CurrentVersion\Run'; SA = "Registry::HKEY_LOCAL_MACHINE\$sa\Run"; W = 'Все пользователи' },
        @{ Run = 'Registry::HKEY_LOCAL_MACHINE\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; SA = "Registry::HKEY_LOCAL_MACHINE\$sa\Run32"; W = 'Все пользователи (32-бит)' },
        @{ Run = 'Registry::HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Run'; SA = "Registry::HKEY_CURRENT_USER\$sa\Run"; W = 'Текущий пользователь' }
    )
    foreach ($s in $srcs) {
        $k = Get-Item -LiteralPath $s.Run
        if (-not $k) { continue }
        foreach ($n in $k.GetValueNames()) {
            if (-not $n) { continue }
            $res += [pscustomobject]@{ Kind = 'Reg'; Name = $n; Cmd = [string]$k.GetValue($n); Where = $s.W; SA = $s.SA; Val = $n; Enabled = (Get-Approved $s.SA $n); TaskName = ''; TaskPath = '' }
        }
    }
    $wsh = New-Object -ComObject WScript.Shell
    foreach ($f in @(@{ F = [Environment]::GetFolderPath('Startup'); SA = "Registry::HKEY_CURRENT_USER\$sa\StartupFolder"; W = 'Папка автозагрузки (пользователь)' },
                     @{ F = "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\StartUp"; SA = "Registry::HKEY_LOCAL_MACHINE\$sa\StartupFolder"; W = 'Папка автозагрузки (все)' })) {
        if (-not $f.F -or -not (Test-Path -LiteralPath $f.F)) { continue }
        foreach ($file in Get-ChildItem -LiteralPath $f.F -File -Force | Where-Object { $_.Name -ine 'desktop.ini' }) {
            $cmd = $file.FullName
            if ($file.Extension -ieq '.lnk') { $sc = $wsh.CreateShortcut($file.FullName); $cmd = ('{0} {1}' -f $sc.TargetPath, $sc.Arguments).Trim() }
            $res += [pscustomobject]@{ Kind = 'Reg'; Name = $file.BaseName; Cmd = $cmd; Where = $f.W; SA = $f.SA; Val = $file.Name; Enabled = (Get-Approved $f.SA $file.Name); TaskName = ''; TaskPath = '' }
        }
    }
    foreach ($t in Get-ScheduledTask) {
        if ($t.TaskPath -like '\Microsoft\*') { continue }
        $lt = @($t.Triggers | Where-Object { $_.CimClass.CimClassName -in @('MSFT_TaskLogonTrigger', 'MSFT_TaskBootTrigger') })
        if (-not $lt.Count) { continue }
        $a = @($t.Actions)[0]
        $res += [pscustomobject]@{ Kind = 'Task'; Name = $t.TaskName; Cmd = ('{0} {1}' -f $a.Execute, $a.Arguments).Trim(); Where = 'Планировщик (при входе/старте)'; SA = ''; Val = ''; Enabled = ($t.State -ne 'Disabled'); TaskName = $t.TaskName; TaskPath = $t.TaskPath }
    }
    return $res
}
function Set-StartupItem($it, [bool]$en) {
    if ($it.Kind -eq 'Task') {
        if ($en) { Enable-ScheduledTask -TaskName $it.TaskName -TaskPath $it.TaskPath | Out-Null } else { Disable-ScheduledTask -TaskName $it.TaskName -TaskPath $it.TaskPath | Out-Null }
    } else {
        if (-not (Test-Path -LiteralPath $it.SA)) { New-Item -Path $it.SA -Force | Out-Null }
        $b = New-Object byte[] 12
        if ($en) { $b[0] = 2 } else { $b[0] = 3; $ft = [BitConverter]::GetBytes((Get-Date).ToFileTime()); [Array]::Copy($ft, 0, $b, 4, 8) }
        New-ItemProperty -LiteralPath $it.SA -Name $it.Val -Value $b -PropertyType Binary -Force | Out-Null
    }
    $st = 'выключено'; if ($en) { $st = 'включено' }
    Say "  $($it.Name) — $st" $(if ($en) { 'Green' } else { 'DarkGray' })
}

# ---------------------------------------------------------------- ускорение
function Invoke-Tweaks([string[]]$keys) {
    Head 'УСКОРЕНИЕ WINDOWS'
    New-QSession 'Ускорение Windows' | Out-Null
    $HKLM = 'Registry::HKEY_LOCAL_MACHINE'; $HKCU = 'Registry::HKEY_CURRENT_USER'
    if ($keys -contains 'tele') {
        Say 'Телеметрия и сбор данных...' Cyan
        Set-RegTracked "$HKLM\SOFTWARE\Policies\Microsoft\Windows\DataCollection" 'AllowTelemetry' 0 | Out-Null
        Set-RegTracked "$HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection" 'AllowTelemetry' 0 | Out-Null
        Set-RegTracked "$HKLM\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo" 'DisabledByGroupPolicy' 1 | Out-Null
        Set-RegTracked "$HKCU\Software\Microsoft\Windows\CurrentVersion\Privacy" 'TailoredExperiencesWithDiagnosticDataEnabled' 0 | Out-Null
        Set-ServiceTracked 'DiagTrack'
        Set-ServiceTracked 'dmwappushservice'
        Say '  ✔ готово' Green
    }
    if ($keys -contains 'ads') {
        Say 'Реклама, «рекомендации», автоустановка приложений...' Cyan
        $cdm = "$HKCU\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"
        foreach ($v in 'SilentInstalledAppsEnabled', 'SystemPaneSuggestionsEnabled', 'SoftLandingEnabled', 'PreInstalledAppsEnabled', 'OemPreInstalledAppsEnabled',
                       'SubscribedContent-338388Enabled', 'SubscribedContent-338389Enabled', 'SubscribedContent-353694Enabled', 'SubscribedContent-353696Enabled', 'SubscribedContent-310093Enabled') {
            Set-RegTracked $cdm $v 0 | Out-Null
        }
        Set-RegTracked "$HKCU\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo" 'Enabled' 0 | Out-Null
        Set-RegTracked "$HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" 'Start_IrisRecommendations' 0 | Out-Null
        Set-RegTracked "$HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" 'ShowSyncProviderNotifications' 0 | Out-Null
        Set-RegTracked "$HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent" 'DisableWindowsConsumerFeatures' 1 | Out-Null
        Say '  ✔ готово' Green
    }
    if ($keys -contains 'bg') {
        Say 'Фоновые приложения...' Cyan
        Set-RegTracked "$HKCU\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications" 'GlobalUserDisabled' 1 | Out-Null
        Set-RegTracked "$HKCU\Software\Microsoft\Windows\CurrentVersion\Search" 'BackgroundAppGlobalToggle' 0 | Out-Null
        Say '  ✔ готово' Green
    }
    if ($keys -contains 'cortana') {
        Say 'Cortana и интернет-поиск в «Пуске»...' Cyan
        Set-RegTracked "$HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Search" 'AllowCortana' 0 | Out-Null
        Set-RegTracked "$HKCU\Software\Policies\Microsoft\Windows\Explorer" 'DisableSearchBoxSuggestions' 1 | Out-Null
        Set-RegTracked "$HKCU\Software\Microsoft\Windows\CurrentVersion\Search" 'BingSearchEnabled' 0 | Out-Null
        Say '  ✔ готово' Green
    }
    if ($keys -contains 'game') {
        Say 'Игровая панель и фоновая запись...' Cyan
        Set-RegTracked "$HKCU\System\GameConfigStore" 'GameDVR_Enabled' 0 | Out-Null
        Set-RegTracked "$HKCU\Software\Microsoft\Windows\CurrentVersion\GameDVR" 'AppCaptureEnabled' 0 | Out-Null
        Set-RegTracked "$HKLM\SOFTWARE\Policies\Microsoft\Windows\GameDVR" 'AllowGameDVR' 0 | Out-Null
        Say '  ✔ готово' Green
    }
    if ($keys -contains 'visual') {
        Say 'Визуальные эффекты — на быстродействие...' Cyan
        Set-RegTracked "$HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects" 'VisualFXSetting' 2 | Out-Null
        Set-RegTracked "$HKCU\Control Panel\Desktop\WindowMetrics" 'MinAnimate' '0' 'String' | Out-Null
        Set-RegTracked "$HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" 'TaskbarAnimations' 0 | Out-Null
        Set-RegTracked "$HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize" 'EnableTransparency' 0 | Out-Null
        Say '  ✔ готово (полностью применится после перезахода)' Green
    }
    if ($keys -contains 'power') {
        Say 'Электропитание «Максимальная производительность»...' Cyan
        $cur = (& powercfg.exe /getactivescheme | Out-String)
        if ($cur -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})') {
            $curGuid = $matches[1]
            $out = (& powercfg.exe -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 | Out-String)
            if ($out -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})') {
                & powercfg.exe /setactive $matches[1] | Out-Null
                Add-Rec @{ Type = 'Power'; Guid = $curGuid }
                Say '  ✔ схема включена' Green
            } else {
                & powercfg.exe /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c | Out-Null
                Add-Rec @{ Type = 'Power'; Guid = $curGuid }
                Say '  ✔ включена «Высокая производительность»' Green
            }
        }
        if (Get-CimInstance Win32_Battery) { Say '  Это ноутбук: от батареи он теперь разряжается быстрее.' Yellow }
    }
    Save-Manifest
    Say 'Готово. Часть изменений применится после перезагрузки. Отменить — раздел «Карантин и откат» → «Ускорение Windows».' Green
}

# ---------------------------------------------------------------- отчёт о ПК
function Get-WinKeyFromRegistry {
    try {
        $dp = (Get-ItemProperty -LiteralPath 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion').DigitalProductId
        if (-not $dp -or $dp.Length -lt 67) { return '' }
        $key = New-Object int[] 15
        for ($i = 0; $i -lt 15; $i++) { $key[$i] = [int]$dp[52 + $i] }
        $isWin8 = [int]([math]::Floor($key[14] / 6)) -band 1
        $key[14] = ($key[14] -band 0xF7) -bor (($isWin8 -band 2) * 4)
        $chars = 'BCDFGHJKMPQRTVWXY2346789'
        $out = ''; $last = 0
        for ($i = 24; $i -ge 0; $i--) {
            $cur = 0
            for ($j = 14; $j -ge 0; $j--) {
                $cur = $cur * 256 + $key[$j]
                $key[$j] = [int][math]::Floor($cur / 24)
                $cur = $cur % 24
            }
            $out = $chars[$cur] + $out
            $last = $cur
        }
        if ($isWin8 -eq 1) { $s = $out.Substring(1); $out = $s.Insert($last, 'N') }
        return ('{0}-{1}-{2}-{3}-{4}' -f $out.Substring(0, 5), $out.Substring(5, 5), $out.Substring(10, 5), $out.Substring(15, 5), $out.Substring(20, 5))
    } catch { return '' }
}
function Get-BsodLines {
    $L = New-Object System.Collections.ArrayList
    $codes = @{
        '0x0000000a' = 'IRQL_NOT_LESS_OR_EQUAL — драйвер обратился к неверной памяти (драйверы, ОЗУ)'
        '0x0000001a' = 'MEMORY_MANAGEMENT — скорее всего ОЗУ (проверьте память)'
        '0x0000001e' = 'KMODE_EXCEPTION_NOT_HANDLED — сбой драйвера'
        '0x00000019' = 'BAD_POOL_HEADER — драйвер или ОЗУ'
        '0x0000003b' = 'SYSTEM_SERVICE_EXCEPTION — драйвер, видеодрайвер или антивирус'
        '0x0000004e' = 'PFN_LIST_CORRUPT — ОЗУ или драйвер'
        '0x00000050' = 'PAGE_FAULT_IN_NONPAGED_AREA — ОЗУ, драйвер или антивирус'
        '0x00000077' = 'KERNEL_STACK_INPAGE_ERROR — диск или кабель'
        '0x0000007a' = 'KERNEL_DATA_INPAGE_ERROR — диск, кабель SATA или файл подкачки'
        '0x0000007e' = 'SYSTEM_THREAD_EXCEPTION_NOT_HANDLED — драйвер'
        '0x0000007f' = 'UNEXPECTED_KERNEL_MODE_TRAP — железо или разгон'
        '0x0000009c' = 'MACHINE_CHECK_EXCEPTION — аппаратная ошибка'
        '0x0000009f' = 'DRIVER_POWER_STATE_FAILURE — драйвер при сне/выходе из сна'
        '0x000000c2' = 'BAD_POOL_CALLER — драйвер'
        '0x000000c5' = 'DRIVER_CORRUPTED_EXPOOL — драйвер'
        '0x000000d1' = 'DRIVER_IRQL_NOT_LESS_OR_EQUAL — сетевой, USB или видеодрайвер'
        '0x000000ef' = 'CRITICAL_PROCESS_DIED — системные файлы или диск (раздел «Восстановление Windows»)'
        '0x000000f4' = 'CRITICAL_OBJECT_TERMINATION — диск или системные файлы'
        '0x00000101' = 'CLOCK_WATCHDOG_TIMEOUT — процессор, разгон, BIOS'
        '0x00000116' = 'VIDEO_TDR_FAILURE — видеокарта или видеодрайвер'
        '0x00000117' = 'VIDEO_TDR_TIMEOUT_DETECTED — видеодрайвер'
        '0x00000124' = 'WHEA_UNCORRECTABLE_ERROR — АППАРАТНАЯ ошибка: перегрев, разгон, питание, процессор'
        '0x00000133' = 'DPC_WATCHDOG_VIOLATION — драйвер SSD/SATA или прошивка SSD'
        '0x00000139' = 'KERNEL_SECURITY_CHECK_FAILURE — драйвер или ОЗУ'
        '0x000001a1' = 'WIN32K_CALLOUT_WATCHDOG — драйвер/обновление Windows'
    }
    $ev = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001 } -MaxEvents 15)
    if ($ev.Count) {
        [void]$L.Add("Синих экранов в журнале: $($ev.Count) (последние):")
        foreach ($e in $ev) {
            $txt = [string]$e.Properties[0].Value; if (-not $txt) { $txt = $e.Message }
            $code = ''; if ($txt -match '0x[0-9a-fA-F]{8}') { $code = $matches[0].ToLower() }
            $desc = $codes[$code]; if (-not $desc) { $desc = 'код не из списка частых — поищите его в интернете' }
            [void]$L.Add(('  {0:dd.MM.yyyy HH:mm}  {1}  {2}' -f $e.TimeCreated, $code, $desc))
        }
    } else { [void]$L.Add('Синих экранов в журнале не найдено.') }
    $since = (Get-Date).AddDays(-30)
    $kp = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41; StartTime = $since }).Count
    $wh = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WHEA-Logger'; StartTime = $since }).Count
    $dk = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'disk'; Id = 7, 51, 153; StartTime = $since }).Count
    $nt = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Ntfs'; Id = 55; StartTime = $since }).Count
    [void]$L.Add("За 30 дней: внезапных выключений/зависаний — $kp; аппаратных ошибок (WHEA) — $wh; ошибок диска — $dk; ошибок файловой системы — $nt")
    if ($wh -gt 0) { [void]$L.Add('  ⚠ Есть аппаратные ошибки: проверьте перегрев, разгон, блок питания.') }
    if ($dk -gt 0 -or $nt -gt 0) { [void]$L.Add('  ⚠ Есть ошибки диска: проверьте здоровье диска в отчёте и сделайте бэкап.') }
    if ($kp -gt 3) { [void]$L.Add('  ⚠ Частые внезапные выключения: питание, перегрев или зависания.') }
    $md = @(Get-ChildItem -LiteralPath "$env:SystemRoot\Minidump" -Filter *.dmp -Force | Sort-Object LastWriteTime -Descending)
    if ($md.Count) { [void]$L.Add("Файлов дампов: $($md.Count) в $env:SystemRoot\Minidump (точный виновник — программой BlueScreenView или WinDbg)") }
    return $L
}
function Get-BsodData {
    Head 'СИНИЕ ЭКРАНЫ И СБОИ'
    $since = (Get-Date).AddDays(-30)
    $crashes = New-Object System.Collections.ArrayList
    foreach ($e in @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001 } -MaxEvents 60)) {
        $txt = ''; try { $txt = [string]$e.Properties[0].Value } catch {}
        if (-not $txt) { $txt = [string]$e.Message }
        $code = ''; if ($txt -match '0x[0-9a-fA-F]{8}') { $code = $matches[0].ToLower() }
        if (-not $code) { continue }
        $dump = ''; try { $dump = [string]$e.Properties[1].Value } catch {}
        [void]$crashes.Add([pscustomobject]@{ Time = $e.TimeCreated; Code = $code; Params = $txt; Dump = $dump })
    }
    $kp = 0
    foreach ($e in @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41 } -MaxEvents 100)) {
        $bc = [int64]0; try { $bc = [int64]$e.Properties[0].Value } catch {}
        if ($bc -ne 0) {
            $dup = $false
            foreach ($c in $crashes) { if ([math]::Abs(($c.Time - $e.TimeCreated).TotalMinutes) -lt 15) { $dup = $true; break } }
            if (-not $dup) { $code = '0x{0:x8}' -f $bc; [void]$crashes.Add([pscustomobject]@{ Time = $e.TimeCreated; Code = $code; Params = "$code (записано в журнал Kernel-Power, дамп не сохранился)"; Dump = '' }) }
        } elseif ($e.TimeCreated -ge $since) { $kp++ }
    }
    $whea = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WHEA-Logger'; StartTime = $since }).Count
    $disk = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'disk'; Id = 7, 51, 153; StartTime = $since }).Count
    $ntfs = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Ntfs'; Id = 55; StartTime = $since }).Count
    $dumps = @(Get-ChildItem -LiteralPath "$env:SystemRoot\Minidump" -Filter *.dmp -Force).Count
    Say ("Синих экранов в журнале: {0}; за 30 дней — внезапных выключений: {1}, аппаратных ошибок: {2}, ошибок диска: {3}" -f $crashes.Count, $kp, $whea, ($disk + $ntfs)) Cyan
    return @{ Crashes = @($crashes | Sort-Object Time -Descending); KP = $kp; Whea = $whea; Disk = ($disk + $ntfs); Dumps = $dumps }
}
function Invoke-Bsod {
    Head 'СИНИЕ ЭКРАНЫ И СБОИ'
    foreach ($l in Get-BsodLines) { $c = 'Gray'; if ($l -match '⚠') { $c = 'Yellow' }; Say $l $c }
}
function New-PCReport {
    Head 'ОТЧЁТ О КОМПЬЮТЕРЕ'
    Say 'Собираю информацию (до минуты)...' DarkGray
    $R = New-Object System.Collections.ArrayList
    function A([string]$s) { [void]$R.Add($s) }
    $os = Get-CimInstance Win32_OperatingSystem; $cs = Get-CimInstance Win32_ComputerSystem; $bios = Get-CimInstance Win32_BIOS; $bb = Get-CimInstance Win32_BaseBoard
    A "ОТЧЁТ О КОМПЬЮТЕРЕ $env:COMPUTERNAME — $(Get-Date -Format 'dd.MM.yyyy HH:mm')"
    A ('=' * 70)
    A ''
    A '[СИСТЕМА]'
    A ("  Windows:        {0} ({1}, сборка {2})" -f $os.Caption, $os.OSArchitecture, $os.BuildNumber)
    $dv = (Get-ItemProperty -LiteralPath 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion').DisplayVersion
    if ($dv) { A "  Версия:         $dv" }
    A ("  Установлена:    {0:dd.MM.yyyy}" -f $os.InstallDate)
    A ("  Включён с:      {0:dd.MM.yyyy HH:mm}" -f $os.LastBootUpTime)
    $lic = Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL" | Where-Object { $_.Name -like 'Windows*' } | Select-Object -First 1
    $lst = @{ 0 = 'Не активирована'; 1 = 'Активирована'; 2 = 'Пробный период'; 3 = 'Пробный период'; 4 = 'Неподлинная'; 5 = 'Требуется активация'; 6 = 'Пробный период' }
    if ($lic) { A ("  Активация:      {0} (канал {1})" -f $lst[[int]$lic.LicenseStatus], $lic.ProductKeyChannel) }
    $oem = (Get-CimInstance SoftwareLicensingService).OA3xOriginalProductKey
    if ($oem) { A "  Ключ из BIOS:   $oem" }
    $rk = Get-WinKeyFromRegistry
    if ($rk) { A "  Ключ в системе: $rk (при цифровой лицензии бывает общим)" }
    A ''
    A '[КОМПЬЮТЕР]'
    A ("  Модель:         {0} {1}" -f $cs.Manufacturer, $cs.Model)
    A ("  Плата:          {0} {1}" -f $bb.Manufacturer, $bb.Product)
    A ("  BIOS:           {0} от {1:dd.MM.yyyy}" -f $bios.SMBIOSBIOSVersion, $bios.ReleaseDate)
    A ("  Серийный номер: {0}" -f $bios.SerialNumber)
    foreach ($c in Get-CimInstance Win32_Processor) { A ("  Процессор:      {0} ({1} ядер / {2} потоков, до {3} МГц)" -f $c.Name.Trim(), $c.NumberOfCores, $c.NumberOfLogicalProcessors, $c.MaxClockSpeed) }
    $mods = @(Get-CimInstance Win32_PhysicalMemory)
    $slots = (Get-CimInstance Win32_PhysicalMemoryArray | Measure-Object MemoryDevices -Sum).Sum
    A ("  ОЗУ:            {0:N1} ГБ, планок {1} из {2} слотов" -f ($cs.TotalPhysicalMemory / 1GB), $mods.Count, $slots)
    foreach ($m in $mods) { A ("                  {0} ГБ {1} МГц {2} {3}" -f ($m.Capacity / 1GB), $m.Speed, ([string]$m.Manufacturer).Trim(), ([string]$m.PartNumber).Trim()) }
    $vram = @{}
    foreach ($k in Get-ChildItem -LiteralPath 'Registry::HKEY_LOCAL_MACHINE\SYSTEM\ControlSet001\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}') {
        $q = $k.GetValue('HardwareInformation.qwMemorySize'); $dd = $k.GetValue('DriverDesc')
        if ($q -and $dd) { $vram[[string]$dd] = [double]$q }
    }
    foreach ($g in Get-CimInstance Win32_VideoController) {
        $mem = $vram[[string]$g.Name]; if (-not $mem) { $mem = [double]$g.AdapterRAM }
        A ("  Видеокарта:     {0}, {1}, драйвер {2}" -f $g.Name, (Fmt $mem), $g.DriverVersion)
    }
    A ''
    A '[ДИСКИ]'
    $hs = @{ 'Healthy' = 'исправен'; 'Warning' = 'ПРЕДУПРЕЖДЕНИЕ'; 'Unhealthy' = 'НЕИСПРАВЕН' }
    foreach ($pd in Get-PhysicalDisk) {
        $rc = $pd | Get-StorageReliabilityCounter
        $h = $hs[[string]$pd.HealthStatus]; if (-not $h) { $h = [string]$pd.HealthStatus }
        $line = "  {0} | {1} {2} | {3} | здоровье: {4}" -f $pd.FriendlyName, $pd.MediaType, $pd.BusType, (Fmt $pd.Size), $h
        if ($rc) {
            if ($rc.Temperature) { $line += " | {0}°C" -f $rc.Temperature }
            if ($null -ne $rc.Wear) { $line += " | износ {0}%" -f $rc.Wear }
            if ($rc.PowerOnHours) { $line += " | наработка {0} ч" -f $rc.PowerOnHours }
            if ($rc.ReadErrorsUncorrected) { $line += " | ошибки чтения: {0}" -f $rc.ReadErrorsUncorrected }
        }
        A $line
    }
    foreach ($f in Get-CimInstance -Namespace root\wmi -ClassName MSStorageDriver_FailurePredictStatus) { if ($f.PredictFailure) { A '  ⚠ SMART предсказывает ОТКАЗ ДИСКА — срочно сделайте копию данных!' } }
    foreach ($v in Get-Volume | Where-Object { $_.DriveLetter -and $_.Size -gt 0 }) {
        A ("  {0}:  {1}  свободно {2} из {3} ({4:N0}%)" -f $v.DriveLetter, $v.FileSystemLabel, (Fmt $v.SizeRemaining), (Fmt $v.Size), ($v.SizeRemaining / $v.Size * 100))
    }
    $bs = Get-CimInstance -Namespace root\wmi -ClassName BatteryStaticData | Select-Object -First 1
    $bf = Get-CimInstance -Namespace root\wmi -ClassName BatteryFullChargedCapacity | Select-Object -First 1
    if ($bs -and $bf -and $bs.DesignedCapacity -gt 0) {
        A ''
        A '[БАТАРЕЯ]'
        $wear = 100 - ($bf.FullChargedCapacity / $bs.DesignedCapacity * 100)
        A ("  Ёмкость: {0} из {1} мВт·ч по паспорту — износ {2:N0}%" -f $bf.FullChargedCapacity, $bs.DesignedCapacity, [math]::Max(0, $wear))
        $cc = (Get-CimInstance -Namespace root\wmi -ClassName BatteryCycleCount | Select-Object -First 1).CycleCount
        if ($cc) { A "  Циклов заряда: $cc" }
    }
    A ''
    A '[СЕТЬ]'
    foreach ($na in Get-NetAdapter | Where-Object { $_.Status -eq 'Up' }) {
        $ip = (Get-NetIPAddress -InterfaceIndex $na.ifIndex -AddressFamily IPv4).IPAddress -join ', '
        A ("  {0} ({1}) — MAC {2}, {3}, IP {4}" -f $na.Name, $na.InterfaceDescription, $na.MacAddress, $na.LinkSpeed, $ip)
    }
    A ''
    A '[ЗАЩИТА]'
    foreach ($av in Get-CimInstance -Namespace root\SecurityCenter2 -ClassName AntiVirusProduct) { A "  Антивирус: $($av.displayName)" }
    $st = Get-MpComputerStatus
    if ($st) { A ("  Защитник: защита {0}, базы от {1:dd.MM.yyyy}" -f $(if ($st.RealTimeProtectionEnabled) { 'включена' } else { 'ВЫКЛЮЧЕНА' }), $st.AntivirusSignatureLastUpdated) }
    A ''
    A '[СБОИ]'
    foreach ($l in Get-BsodLines) { A "  $l" }
    A ''
    A '[УСТАНОВЛЕННЫЕ ПРОГРАММЫ]'
    $progs = @()
    foreach ($p in 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', 'Registry::HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Uninstall') {
        foreach ($k in Get-ChildItem -LiteralPath $p) {
            $n = $k.GetValue('DisplayName'); if (-not $n) { continue }
            if ($k.GetValue('SystemComponent') -eq 1 -or $k.GetValue('ParentKeyName')) { continue }
            $progs += ('  {0}  {1}  ({2})' -f $n, $k.GetValue('DisplayVersion'), $k.GetValue('Publisher'))
        }
    }
    foreach ($p in ($progs | Sort-Object -Unique)) { A $p }
    $file = Join-Path $QRoot ("Отчёт_{0}_{1}.txt" -f $env:COMPUTERNAME, (Get-Date -Format 'yyyy-MM-dd_HH-mm'))
    $R | ForEach-Object { T $_ } | Set-Content -LiteralPath $file -Encoding UTF8
    foreach ($l in $R) { if ($l -eq '[УСТАНОВЛЕННЫЕ ПРОГРАММЫ]') { break }; $c = 'Gray'; if ($l -match '^\[') { $c = 'Cyan' } elseif ($l -match '⚠|НЕИСПРАВЕН|ПРЕДУПРЕЖДЕНИЕ|ВЫКЛЮЧЕНА|Не активирована') { $c = 'Red' }; Say $l $c }
    Say "Полный отчёт (со списком программ) сохранён: $file" Green
    Start-Process notepad.exe -ArgumentList "`"$file`""
}

# ---------------------------------------------------------------- большие файлы
function Find-BigFiles([string]$root) {
    Head "БОЛЬШИЕ ФАЙЛЫ И ПАПКИ: $root"
    if ($root -match '^[a-zA-Z]:?$') { $root = $root.Substring(0, 1) + ':\' }
    if (-not [IO.Directory]::Exists($root)) { Say 'Папка не найдена.' Red; return $null }
    $root = [IO.Path]::GetFullPath($root)
    if (-not $root.EndsWith('\')) { $root += '\' }
    $folders = @{}; $big = New-Object System.Collections.ArrayList
    $cnt = 0; $total = [long]0
    $stack = New-Object System.Collections.Stack; $stack.Push($root)
    $RP = [IO.FileAttributes]::ReparsePoint
    while ($stack.Count -gt 0) {
        $d = $stack.Pop()
        $di = New-Object IO.DirectoryInfo $d
        try {
            foreach ($fi in $di.EnumerateFiles()) {
                $len = $fi.Length; $total += $len; $cnt++
                if ($len -ge 100MB) { [void]$big.Add([pscustomobject]@{ Path = $fi.FullName; Size = $len; IsDir = $false }) }
                $rel = $fi.FullName.Substring($root.Length)
                $parts = $rel.Split('\')
                if ($parts.Count -ge 2) {
                    $k1 = $root + $parts[0]; $folders[$k1] += $len
                    if ($parts.Count -ge 3) { $folders[$k1 + '\' + $parts[1]] += $len }
                }
                if ($cnt % 50000 -eq 0) { Say "  просмотрено файлов: $cnt..." DarkGray }
            }
        } catch {}
        try { foreach ($sd in $di.EnumerateDirectories()) { if (-not ($sd.Attributes -band $RP)) { $stack.Push($sd.FullName) } } } catch {}
    }
    Say ("Просмотрено файлов: {0}, общий объём: {1}" -f $cnt, (Fmt $total)) Green
    $res = @()
    $res += @($folders.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 30 | ForEach-Object { [pscustomobject]@{ Path = $_.Key; Size = [long]$_.Value; IsDir = $true } })
    $res += @($big | Sort-Object Size -Descending | Select-Object -First 40)
    $hib = Join-Path $root 'hiberfil.sys'
    if (Test-Path -LiteralPath $hib) { $hs = (Get-Item -LiteralPath $hib -Force).Length; if ($hs -gt 1GB) { Say ("Файл гибернации hiberfil.sys занимает {0} — его можно убрать кнопкой «Отключить гибернацию»." -f (Fmt $hs)) Yellow } }
    return @($res | Sort-Object Size -Descending)
}
function Remove-ToRecycle([string]$p) {
    if ($p -match '(?i)^[a-z]:\\(windows|program files|program files \(x86\)|programdata)(\\|$)|\\(pagefile|hiberfil|swapfile)\.sys$|^[a-z]:\\$') { Say "  $p — системный путь, удалять не буду" Red; return }
    Add-Type -AssemblyName Microsoft.VisualBasic
    try {
        if (Test-Path -LiteralPath $p -PathType Container) { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($p, 'OnlyErrorDialogs', 'SendToRecycleBin') }
        else { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($p, 'OnlyErrorDialogs', 'SendToRecycleBin') }
        Say "  ✔ в корзине: $p" Green
    } catch { Say "  не удалось удалить $p — $($_.Exception.Message)" Red }
}
function Disable-Hibernation { & powercfg.exe -h off | Out-Null; Say 'Гибернация отключена, hiberfil.sys удалён. (Вернуть: powercfg -h on)' Green }

# ---------------------------------------------------------------- драйверы
function Export-Drivers([string]$dst) {
    Head 'БЭКАП ДРАЙВЕРОВ'
    New-Item -ItemType Directory -Path $dst -Force | Out-Null
    Say "Сохраняю сторонние драйверы в $dst ..." DarkGray
    & pnputil.exe /export-driver * "$dst" 2>&1 | Out-Null
    if (-not (Get-ChildItem -LiteralPath $dst -Recurse -Filter *.inf)) { Export-WindowsDriver -Online -Destination $dst | Out-Null }
    $infs = @(Get-ChildItem -LiteralPath $dst -Recurse -Filter *.inf)
    $size = (Get-ChildItem -LiteralPath $dst -Recurse -File | Measure-Object Length -Sum).Sum
    Say ("Готово: драйверов {0}, объём {1}." -f $infs.Count, (Fmt $size)) Green
    Say 'После переустановки Windows: этот раздел → «Установить драйверы из папки».' Cyan
    Start-Process explorer.exe -ArgumentList "`"$dst`""
}
function Install-Drivers([string]$src) {
    Head 'УСТАНОВКА ДРАЙВЕРОВ'
    if (-not (Test-Path -LiteralPath $src)) { Say 'Папка не найдена.' Red; return }
    Say "Устанавливаю драйверы из $src ..." DarkGray
    & pnputil.exe /add-driver "$src\*.inf" /subdirs /install 2>&1 | ForEach-Object { $s = "$_".Trim(); if ($s -match '(?i)(added|install|успешно|добавлен|total|всего|failed|ошибка)') { Say "  $s" DarkGray } }
    Say 'Готово. Некоторым устройствам может понадобиться перезагрузка.' Green
}

# ---------------------------------------------------------------- Wi-Fi
function Get-WifiPasswords {
    Head 'ПАРОЛИ WI-FI'
    $tmp = Join-Path $env:SystemRoot ('Temp\wlan_' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    & netsh.exe wlan export profile key=clear "folder=$tmp" | Out-Null
    $rows = @()
    foreach ($f in Get-ChildItem -LiteralPath $tmp -Filter *.xml) {
        try { [xml]$x = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 } catch { continue }
        $name = [string]$x.WLANProfile.SSIDConfig.SSID.name; if (-not $name) { $name = [string]$x.WLANProfile.name }
        $auth = [string]$x.WLANProfile.MSM.security.authEncryption.authentication
        $key = [string]$x.WLANProfile.MSM.security.sharedKey.keyMaterial
        if (-not $key) { if ($auth -match '(?i)open') { $key = '(без пароля)' } else { $key = '(корпоративная сеть / нет сохранённого пароля)' } }
        $rows += [pscustomobject]@{ Name = $name; Key = $key; Auth = $auth }
    }
    Remove-Item -LiteralPath $tmp -Recurse -Force
    if ($rows.Count) { Say "Сохранённых сетей: $($rows.Count)." Green } else { Say 'Сохранённых Wi-Fi сетей нет (или на компьютере нет Wi-Fi).' Yellow }
    return $rows
}


# ---------------------------------------------------------------- вирус, блокирующий экран браузером (Amadey + AutoIt + StealC)
$AmadeyNames = '(?i)^(axplong|explorti|skotes|oneetx|legola|bstyoops|rapes|nudoss|gxtuum|utsysc|amadey|bnsfxi|cosstq|kqiqo|bayaep|futors|ramez|nhdues)\.exe$'
$KioskRx = '(?i)--kiosk\b|--edge-kiosk-type'
$BrowserProcRx = '(?i)^(chrome|msedge|brave|browser|opera|vivaldi|firefox|iexplore)\.exe$'
function Test-AutoItFile([string]$p) {
    try {
        $fi = New-Object IO.FileInfo $p
        if ($fi.Length -gt 8MB -or $fi.Length -lt 2KB) { return $false }
        $txt = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($p))
        return ($txt.Contains('AU3!EA06') -or $txt.Contains('>>>AUTOIT SCRIPT<<<') -or $txt.Contains('AutoIt v3'))
    } catch { return $false }
}
function Find-KioskThreat {
    Head 'ВИРУС, БЛОКИРУЮЩИЙ ЭКРАН БРАУЗЕРОМ'
    $script:Findings = New-Object System.Collections.ArrayList
    $seen = @{}
    $procs = @(Get-CimInstance Win32_Process)
    $byId = @{}; foreach ($p in $procs) { $byId[[int]$p.ProcessId] = $p }
    $kiosk = @($procs | Where-Object { $_.Name -match $BrowserProcRx -and $_.CommandLine -match $KioskRx })
    if ($kiosk.Count) { Say ("Сейчас открыт браузер в режиме киоска: {0}" -f $kiosk.Count) Red } else { Say 'Браузер в режиме киоска сейчас не запущен.' DarkGray }
    foreach ($k in $kiosk) {
        Add-Finding -Cat 'Браузер в режиме киоска (сейчас)' -Type 'Proc' -Name ("{0} (PID {1})" -f $k.Name, $k.ProcessId) -Loc 'Запущенный процесс' -Disp ([string]$k.CommandLine) -Score 5 `
            -Reasons @('браузер принудительно открыт на весь экран — так вирус заставляет ввести пароль') -Data @{ Pid = [int]$k.ProcessId; Path = '' }
        $par = $byId[[int]$k.ParentProcessId]; $depth = 0
        while ($par -and $depth -lt 3) {
            if ($par.Name -match '(?i)^(explorer|svchost|services|wininit|winlogon|userinit|taskeng|taskhostw|sihost|powershell)\.exe$' -or $par.Name -match $BrowserProcRx) { break }
            if ($par.ExecutablePath -and -not $seen.ContainsKey($par.ExecutablePath)) {
                $seen[$par.ExecutablePath] = 1
                Add-Finding -Cat 'Запускатель вируса' -Type 'Proc' -Name $par.Name -Loc $par.ExecutablePath -Disp ([string]$par.CommandLine) -Score 6 `
                    -Reasons @('именно этот процесс открыл браузер в режиме киоска') -Data @{ Pid = [int]$par.ProcessId; Path = $par.ExecutablePath }
            }
            $par = $byId[[int]$par.ParentProcessId]; $depth++
        }
    }
    Say 'Проверяю запущенные процессы...' DarkGray
    foreach ($p in $procs) { try {
        $path = $p.ExecutablePath
        if (-not $path -or $seen.ContainsKey($path) -or $p.ProcessId -eq $PID) { continue }
        $why = $null
        if ($p.Name -match $AmadeyNames) { $why = 'имя известного загрузчика Amadey' }
        elseif ($path -match $UserWritable -and ($p.Name -match '(?i)autoit' -or $p.CommandLine -match '(?i)\.a3x\b|\.au3\b')) { $why = 'AutoIt-скрипт из пользовательской папки' }
        elseif ($path -match '(?i)\\appdata\\local\\temp\\[0-9a-f]{8,12}\\[^\\]+\.exe$' -and (Get-Sig $path) -ne 'Valid') { $why = 'неподписанная программа из случайной папки в Temp (почерк Amadey)' }
        elseif ($path -match $UserWritable -and (Get-Sig $path) -ne 'Valid' -and (Test-AutoItFile $path)) { $why = 'скомпилированный AutoIt-скрипт без подписи' }
        if ($why) {
            $seen[$path] = 1
            Add-Finding -Cat 'Подозрительный процесс' -Type 'Proc' -Name $p.Name -Loc $path -Disp ([string]$p.CommandLine) -Score 5 -Reasons @($why) -Data @{ Pid = [int]$p.ProcessId; Path = $path }
        }
    } catch { } }
    Say 'Проверяю автозапуск, планировщик и ярлыки...' DarkGray
    $keep = $script:Findings
    $script:Findings = New-Object System.Collections.ArrayList
    foreach ($sf in @('Scan-RunKeys', 'Scan-Winlogon', 'Scan-StartupFolders', 'Scan-Tasks', 'Scan-WMI', 'Scan-Shortcuts', 'Scan-IFEO', 'Scan-BrowserPolicies', 'Scan-Proxy')) {
        try { & $sf } catch { Say ("  пропущено ({0}): {1}" -f $sf, $_.Exception.Message) DarkGray }
    }
    $pers = @($script:Findings)
    $script:Findings = $keep
    foreach ($f in $pers) {
        $txt = ([string]$f.Disp) + ' ' + (@($f.Files) -join ' ')
        $specific = ($txt -match $KioskRx) -or ($txt -match '(?i)accounts\.google\.com|(explorer|iexplore)(\.exe)?"?\s+"?https?://|\bstart\s+(""\s+)?"?https?://') -or ($txt -match '(?i)autoit|\.a3x\b|\.au3\b') -or ($txt -match '(?i)\\temp\\[0-9a-f]{8,12}\\') -or (@($f.Files | Where-Object { [IO.Path]::GetFileName($_) -match $AmadeyNames }).Count -gt 0)
        foreach ($x in @($f.Files)) { if ($x -and -not $specific -and (Test-AutoItFile $x)) { $specific = $true } }
        if ($specific) {
            $f.Score = [math]::Max($f.Score, 6)
            $f.Reasons = @($f.Reasons) + @('запускает вирус-блокировщик браузера')
            [void]$script:Findings.Add($f)
        } elseif ($f.Score -ge 4) { [void]$script:Findings.Add($f) }
        foreach ($x in @($f.Files)) { if ($x) { $seen[$x] = 1 } }
    }
    Say 'Проверяю настройки браузеров: поиск, домашняя страница, ссылки, расширения...' DarkGray
    $keep2 = $script:Findings
    $script:Findings = New-Object System.Collections.ArrayList
    try { Find-BrowserHijack } catch { Say ("  пропущено ({0}): {1}" -f 'Find-BrowserHijack', $_.Exception.Message) DarkGray }
    foreach ($f in @($script:Findings)) { [void]$keep2.Add($f) }
    $script:Findings = $keep2
    Say 'Ищу файлы AutoIt и загрузчика Amadey...' DarkGray
    $roots = @()
    foreach ($u in $Profiles) { $roots += "$u\AppData\Local\Temp", "$u\AppData\Roaming", "$u\AppData\Local", "$u\AppData\LocalLow" }
    $roots += "$env:ProgramData", "$env:PUBLIC", "$env:SystemRoot\Temp"
    $skipRx = '(?i)\\(Microsoft|Packages|Google\\Chrome\\Application|Mozilla Firefox|NVIDIA Corporation|JetBrains|Programs\\Microsoft VS Code)\\'
    foreach ($r in $roots) {
        if (-not (Test-Path -LiteralPath $r)) { continue }
        $isTemp = $r -match '(?i)\\temp$'
        $fl = @()
        try { $fl = @(Get-ChildItem -LiteralPath $r -Recurse -Depth 2 -File -Force -Include *.a3x, *.au3, *.exe -ErrorAction SilentlyContinue) } catch { }
        foreach ($f in $fl) { try {
            $fp = $f.FullName
            if ($seen.ContainsKey($fp) -or $fp -match $skipRx) { continue }
            $why = $null; $sc = 5
            $ext = $f.Extension.ToLower()
            if ($ext -eq '.a3x' -or $ext -eq '.au3') { $why = 'файл AutoIt-скрипта' }
            elseif ($f.Name -match $AmadeyNames) { $why = 'имя известного загрузчика Amadey'; $sc = 6 }
            elseif ($f.Directory.Name -match '^[0-9a-f]{10}$' -and (Get-Sig $fp) -ne 'Valid') { $why = 'неподписанная программа в папке со случайным именем (почерк Amadey)' }
            elseif ($f.Name -match '(?i)^autoit3(_x64)?\.exe$' -and $fp -match $UserWritable) { $why = 'интерпретатор AutoIt в пользовательской папке'; $sc = 4 }
            elseif (($isTemp -or $f.Directory.FullName -eq $r -or $f.Directory.Parent.FullName -eq $r) -and (Get-Sig $fp) -ne 'Valid' -and (Test-AutoItFile $fp)) { $why = 'скомпилированный AutoIt-скрипт без подписи' }
            if ($why) {
                $seen[$fp] = 1
                Add-Finding -Cat 'Файл вируса' -Type 'File' -Name $f.Name -Loc $f.DirectoryName -Disp $fp -Score $sc -Reasons @($why) -Data @{ Path = $fp }
            }
        } catch { } }
    }
    $items = @($script:Findings | Sort-Object Score -Descending)
    if ($items.Count) { Say ("Найдено следов вируса: {0}. Они отмечены — нажмите «Обезвредить отмеченное»." -f $items.Count) Red }
    else { Say 'Следов вируса-блокировщика не найдено.' Green }
    return $items
}

$GuardTask = 'PocketCleaner_KioskGuard'
$GuardDir = Join-Path $env:ProgramData 'PocketCleaner'
$GuardLog = Join-Path $GuardDir 'kioskguard.log'
$GuardScript = @'
$log = Join-Path $env:ProgramData 'PocketCleaner\kioskguard.log'
function L($m) { try { Add-Content -LiteralPath $log -Value ('[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m) -Encoding UTF8 } catch {} }
L 'Guard started / Сторож запущен'
$filter = "Name='chrome.exe' OR Name='msedge.exe' OR Name='brave.exe' OR Name='browser.exe' OR Name='opera.exe' OR Name='vivaldi.exe' OR Name='iexplore.exe'"
while ($true) {
    try {
        foreach ($p in @(Get-CimInstance Win32_Process -Filter $filter)) {
            $cl = [string]$p.CommandLine
            if ($cl -match '(?i)--kiosk\b|--edge-kiosk-type' -or ($cl -match '(?i)accounts\.google\.com' -and $cl -notmatch '--type=')) {
                $par = Get-CimInstance Win32_Process -Filter ("ProcessId={0}" -f $p.ParentProcessId)
                Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
                L ('KIOSK browser killed: {0} PID {1} | parent: {2} {3}' -f $p.Name, $p.ProcessId, $par.Name, $par.ExecutablePath)
                if ($par -and $par.ExecutablePath -and $par.Name -notmatch '(?i)^(explorer|svchost|services|wininit|winlogon|userinit|chrome|msedge|brave|browser|opera|vivaldi)\.exe$' -and $par.ExecutablePath -match '(?i)\\(appdata|temp|programdata|users\\public)\\') {
                    $sig = Get-AuthenticodeSignature -LiteralPath $par.ExecutablePath
                    if ($sig.Status -ne 'Valid') { Stop-Process -Id $par.ProcessId -Force -ErrorAction SilentlyContinue; L ('Launcher killed: ' + $par.ExecutablePath) }
                }
            }
        }
    } catch {}
    Start-Sleep -Seconds 2
}
'@
function Get-KioskGuardState {
    $t = Get-ScheduledTask -TaskName $GuardTask
    if (-not $t) { return 'off' }
    if ([string]$t.State -eq 'Running') { return 'running' }
    return 'installed'
}
function Enable-KioskGuard {
    New-Item -ItemType Directory -Path $GuardDir -Force | Out-Null
    $gp = Join-Path $GuardDir 'kioskguard.ps1'
    Set-Content -LiteralPath $gp -Value $GuardScript -Encoding UTF8
    $act = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ("-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"{0}`"" -f $gp)
    $prn = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 5 -RestartInterval (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew
    try {
        Register-ScheduledTask -TaskName $GuardTask -Action $act -Trigger (New-ScheduledTaskTrigger -AtStartup) -Principal $prn -Settings $set -Force -ErrorAction Stop | Out-Null
        Start-ScheduledTask -TaskName $GuardTask
        Say 'Защита от вируса-блокировщика включена: работает в фоне и после перезагрузки.' Green
        return $true
    } catch { Say ('Не удалось включить защиту: ' + $_.Exception.Message) Red; return $false }
}
function Disable-KioskGuard {
    Stop-ScheduledTask -TaskName $GuardTask
    Unregister-ScheduledTask -TaskName $GuardTask -Confirm:$false
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match 'kioskguard\.ps1' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
    Say 'Защита от вируса-блокировщика выключена.' Yellow
}

# ---------------------------------------------------------------- уведомления сайтов
$ChromiumList = @(
    @{ N = 'Chrome'; R = 'AppData\Local\Google\Chrome\User Data'; P = 'chrome' },
    @{ N = 'Edge'; R = 'AppData\Local\Microsoft\Edge\User Data'; P = 'msedge' },
    @{ N = 'Яндекс'; R = 'AppData\Local\Yandex\YandexBrowser\User Data'; P = 'browser' },
    @{ N = 'Brave'; R = 'AppData\Local\BraveSoftware\Brave-Browser\User Data'; P = 'brave' },
    @{ N = 'Vivaldi'; R = 'AppData\Local\Vivaldi\User Data'; P = 'vivaldi' },
    @{ N = 'Opera'; R = 'AppData\Roaming\Opera Software\Opera Stable'; P = 'opera'; Flat = $true },
    @{ N = 'Opera GX'; R = 'AppData\Roaming\Opera Software\Opera GX Stable'; P = 'opera'; Flat = $true }
)
$NotifOk = '(?i)(^|\.)(google\.com|youtube\.com|telegram\.org|whatsapp\.com|facebook\.com|messenger\.com|instagram\.com|vk\.com|ok\.ru|mail\.ru|yandex\.(ru|uz|com)|linkedin\.com|slack\.com|microsoft\.com|office\.com|live\.com|outlook\.com|zoom\.us|discord\.com|github\.com|notion\.so|trello\.com|bitrix24\.\w+|amocrm\.\w+|hh\.(ru|uz)|olx\.uz|gov\.uz|soliq\.uz|didox\.uz|faktura\.uz|uzum\.uz)$'
function Get-JsonSer {
    Add-Type -AssemblyName System.Web.Extensions
    $j = New-Object System.Web.Script.Serialization.JavaScriptSerializer
    $j.MaxJsonLength = [int]::MaxValue; $j.RecursionLimit = 1000
    return $j
}
function Get-JPath($o, [string[]]$path) {
    foreach ($p in $path) { if ($o -is [System.Collections.Generic.Dictionary[string, object]] -and $o.ContainsKey($p)) { $o = $o[$p] } else { return $null } }
    return $o
}
function Get-SiteNotifications {
    Head 'УВЕДОМЛЕНИЯ ОТ САЙТОВ'
    $js = Get-JsonSer
    $res = New-Object System.Collections.ArrayList
    $multi = @($Profiles).Count -gt 1
    foreach ($u in $Profiles) {
        $un = Split-Path $u -Leaf
        foreach ($b in $ChromiumList) {
            $root = Join-Path $u $b.R
            if (-not (Test-Path -LiteralPath $root)) { continue }
            if ($b.Flat) { $dirs = @($root) }
            else { $dirs = @(Get-ChildItem -LiteralPath $root -Directory | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' } | ForEach-Object { $_.FullName }) }
            foreach ($d in $dirs) {
                $pf = Join-Path $d 'Preferences'
                if (-not (Test-Path -LiteralPath $pf)) { continue }
                $o = $null
                try { $o = $js.DeserializeObject([IO.File]::ReadAllText($pf)) } catch { continue }
                $ex = Get-JPath $o @('profile', 'content_settings', 'exceptions', 'notifications')
                if (-not $ex) { continue }
                $pn = [string](Get-JPath $o @('profile', 'name')); if (-not $pn) { $pn = Split-Path $d -Leaf }
                $lbl = "$($b.N) · $pn"; if ($multi) { $lbl += " ($un)" }
                foreach ($k in @($ex.Keys)) {
                    $v = $ex[$k]
                    if (-not ($v -is [System.Collections.Generic.Dictionary[string, object]]) -or -not $v.ContainsKey('setting') -or [int]$v['setting'] -ne 1) { continue }
                    $site = ($k -split ',')[0] -replace ':443$', '' -replace '^https?://', '' -replace '^\[\*\.\]', ''
                    $hn = ($site -split '/')[0] -replace ':\d+$', ''
                    $when = ''
                    if ($v.ContainsKey('last_modified')) { try { $lm = [long]$v['last_modified']; if ($lm -gt 0) { $when = [DateTime]::FromFileTimeUtc($lm * 10).ToLocalTime().ToString('dd.MM.yyyy') } } catch { } }
                    [void]$res.Add([pscustomobject]@{ Browser = $lbl; Site = $site; When = $when; Known = ($hn -match $NotifOk); File = $pf; Pattern = $k; Proc = $b.P })
                }
            }
        }
    }
    $unk = @($res | Where-Object { -not $_.Known }).Count
    if ($res.Count) { Say ("Сайтов с разрешёнными уведомлениями: {0} (похожих на рекламу: {1})." -f $res.Count, $unk) Yellow }
    else { Say 'Ни одному сайту не разрешены уведомления.' Green }
    return @($res | Sort-Object Known, Site)
}
function Block-SiteNotifications($items) {
    Head 'ЗАПРЕТ УВЕДОМЛЕНИЙ'
    $items = @($items | Where-Object { $_ })
    if (-not $items.Count) { return }
    New-QSession 'Уведомления сайтов' | Out-Null
    foreach ($pn in @($items | ForEach-Object { $_.Proc } | Select-Object -Unique)) { Stop-Process -Name $pn -Force }
    Start-Sleep -Seconds 2
    $js = Get-JsonSer
    $now = [string][math]::Floor([DateTime]::UtcNow.ToFileTimeUtc() / 10)
    foreach ($g in ($items | Group-Object File)) {
        $pf = $g.Name
        try {
            $o = $js.DeserializeObject([IO.File]::ReadAllText($pf))
            $ex = Get-JPath $o @('profile', 'content_settings', 'exceptions', 'notifications')
            if (-not $ex) { continue }
            $q = Get-QDir
            $bk = Join-Path (Join-Path $q 'files') ('{0}_Preferences' -f $script:Manifest.Count)
            Copy-Item -LiteralPath $pf -Destination $bk -Force
            Add-Rec @{ Type = 'CopyBack'; Original = $pf; Stored = $bk }
            foreach ($it in $g.Group) {
                if ($ex.ContainsKey($it.Pattern)) {
                    $ex[$it.Pattern]['setting'] = 2; $ex[$it.Pattern]['last_modified'] = $now
                    Say ("  ✔ {0} — {1}" -f $it.Site, $it.Browser) Green
                }
            }
            [IO.File]::WriteAllText($pf, $js.Serialize($o), (New-Object Text.UTF8Encoding $false))
        } catch { Say ("  ошибка: {0}" -f $_.Exception.Message) Red }
    }
    Save-Manifest
    Say 'Готово. Эти сайты больше не смогут показывать уведомления.' Green
}

# ---------------------------------------------------------------- подмена DNS, прокси, сертификатов
$KnownDns = '^(8\.8\.8\.8|8\.8\.4\.4|1\.1\.1\.1|1\.0\.0\.1|9\.9\.9\.9|149\.112\.112\.112|208\.67\.22[02]\.22[02]|77\.88\.8\.(1|2|3|7|8|88)|94\.140\.1[45]\.1[456]|76\.76\.(2|10)\.\d+|185\.228\.16[89]\.\d+|64\.6\.6[45]\.6|4\.2\.2\.[1-6]|2001:4860:4860::88(88|44)|2606:4700:4700::1(111|001)|2620:fe::(fe|9)|2a02:6b8::feed:0ff|2a10:50c0::ad[12]:ff)$'
function Test-PrivateIp([string]$ip) { return ($ip -match '(?i)^(10\.|127\.|192\.168\.|169\.254\.|172\.(1[6-9]|2\d|3[01])\.|100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.|0\.0\.0\.0$|::1$|f[cd][0-9a-f]{2}:|fe[89ab][0-9a-f]:|fec0:)') }
$CertBad = '(?i)(DO_NOT_TRUST|Superfish|eDellRoot|DSDTestProvider|mitmproxy|Charles Proxy|PortSwigger|Komodia|PrivDog|WebMinder|Sendori|NetFilter SDK|Fiddler)'
$CertOk = '(?i)(Microsoft|DigiCert|GlobalSign|Sectigo|Comodo|USERTrust|Entrust|GoDaddy|Go Daddy|Starfield|Baltimore|VeriSign|Symantec|Thawte|GeoTrust|ISRG|Let.s Encrypt|Amazon|Google Trust|GTS Root|IdenTrust|QuoVadis|Certum|SwissSign|Buypass|Telekom|Actalis|HARICA|Certigna|SSL\.com|AAA Certificate|Apple|Kaspersky|ESET|Avast|AVG|Bitdefender|Dr\.?Web|Adguard|Norton|Sophos|Fortinet|Zscaler|Cisco|Palo Alto|Check Point|Yandex|E-IMZO|UZINFOCOM|Uzinfocom|soliq|Uzbek|localhost|IIS Express|ASP\.NET|Intel|NVIDIA|Realtek|Lenovo|Dell|HP Inc)'
function Find-NetHijack {
    Head 'ПОДМЕНА DNS, ПРОКСИ И СЕРТИФИКАТОВ'
    $script:Findings = New-Object System.Collections.ArrayList
    $ad = @{}; foreach ($a in Get-NetAdapter -IncludeHidden) { $ad[([string]$a.InterfaceGuid).ToUpper()] = $a }
    $steps = @(
        @{ N = 'DNS-серверы'; F = {
            foreach ($fam in @(@{ K = 'Tcpip'; V = 'IPv4' }, @{ K = 'Tcpip6'; V = 'IPv6' })) {
                $base = "Registry::HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\$($fam.K)\Parameters\Interfaces"
                foreach ($ik in Get-ChildItem -LiteralPath $base) {
                    $guid = $ik.PSChildName
                    $a = $ad[$guid.ToUpper()]
                    if (-not $a) { continue }
                    $key = "$base\$guid"
                    $an = "$($a.Name) ($($fam.V))"
                    $st = ([string]$ik.GetValue('NameServer')).Trim()
                    $dh = ([string]$ik.GetValue('DhcpNameServer')).Trim()
                    if ($st) {
                        $bad = @($st -split '[,\s]+' | Where-Object { $_ -and -not (Test-PrivateIp $_) -and $_ -notmatch $KnownDns })
                        if ($bad.Count) {
                            Add-Finding -Cat 'DNS-сервер (вручную)' -Type 'Dns' -Name $an -Loc (RegShow $key) -Disp $st -Score 5 `
                                -Reasons @(("неизвестный DNS-сервер {0} прописан вручную — так вирусы подменяют сайты" -f ($bad -join ' '))) -Data @{ Key = $key; Index = [int]$a.ifIndex; Fam = $fam.V }
                        }
                    } elseif ($dh) {
                        $bad = @($dh -split '[,\s]+' | Where-Object { $_ -and -not (Test-PrivateIp $_) -and $_ -notmatch $KnownDns })
                        if ($bad.Count) {
                            Add-Finding -Cat 'DNS-сервер (от роутера)' -Type 'DnsDhcp' -Name $an -Loc (RegShow $key) -Disp $dh -Score 2 `
                                -Reasons @(("DNS {0} выдал роутер или провайдер. Если это не ваш провайдер — роутер мог быть взломан" -f ($bad -join ' '))) -Data @{ Key = $key; Index = [int]$a.ifIndex; Fam = $fam.V }
                        }
                    }
                }
            } } },
        @{ N = 'Прокси Windows'; F = {
            Scan-Proxy
            $wk = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Internet Settings\Connections'
            $wi = Get-Item -LiteralPath $wk
            if ($wi) {
                $wb = $wi.GetValue('WinHttpSettings')
                if ($wb -is [byte[]] -and $wb.Length -ge 16) {
                    $len = [BitConverter]::ToInt32($wb, 12)
                    if ($len -gt 0 -and $len -lt 4096 -and $wb.Length -ge 16 + $len) {
                        $px = [Text.Encoding]::ASCII.GetString($wb, 16, $len)
                        Add-Finding -Cat 'Прокси WinHTTP' -Type 'RegValue' -Name 'WinHttpSettings' -Loc (RegShow $wk) -Disp ("прокси: {0}" -f $px) -Score 3 `
                            -Reasons @('системный прокси для служб и обновлений Windows (если это не ваша корпоративная сеть — подозрительно)') -Data @{ Key = $wk; Name = 'WinHttpSettings'; Value = $wb; Kind = 'Binary' }
                    }
                }
            } } },
        @{ N = 'Прокси и DNS в политиках браузеров'; F = {
            foreach ($pp in @('Google\Chrome', 'Microsoft\Edge', 'BraveSoftware\Brave', 'YandexBrowser')) {
                foreach ($hv in @('HKEY_LOCAL_MACHINE', 'HKEY_CURRENT_USER')) {
                    $k = "Registry::$hv\SOFTWARE\Policies\$pp"
                    $kk = Get-Item -LiteralPath $k
                    if (-not $kk) { continue }
                    foreach ($n in 'ProxyServer', 'ProxyPacUrl', 'ProxyMode', 'ProxySettings', 'DnsOverHttpsTemplates') {
                        if ($kk.GetValueNames() -notcontains $n) { continue }
                        $v = $kk.GetValue($n)
                        if ("$v" -match '^(direct|system|auto_detect)?$') { continue }
                        Add-Finding -Cat ("Прокси браузера ({0})" -f ($pp -split '\\')[-1]) -Type 'RegValue' -Name $n -Loc (RegShow $k) -Disp ([string]$v) -Score 4 `
                            -Reasons @('политика заставляет браузер работать через чужой прокси или DNS') -Data @{ Key = $k; Name = $n; Value = $v; Kind = $kk.GetValueKind($n).ToString() }
                    }
                }
            } } },
        @{ N = 'Файл hosts'; F = { Scan-Hosts } },
        @{ N = 'Корневые сертификаты'; F = {
            $seenT = @{}
            foreach ($store in 'LocalMachine', 'CurrentUser') {
                foreach ($c in Get-ChildItem -Path "Cert:\$store\Root") {
                    if ($seenT.ContainsKey($c.Thumbprint)) { continue }
                    $seenT[$c.Thumbprint] = 1
                    $sc = 0; $r = ''
                    if ($c.Subject -match $CertBad -or $c.Issuer -match $CertBad) { $sc = 4; $r = 'сертификат для перехвата HTTPS-трафика (если вы не разработчик — удалите)' }
                    elseif ($c.Subject -notmatch $CertOk -and $c.NotBefore -gt (Get-Date).AddDays(-180)) { $sc = 2; $r = 'недавно добавленный неизвестный корневой сертификат — проверьте, откуда он' }
                    if ($sc) {
                        $nm = $c.FriendlyName; if (-not $nm) { $nm = ($c.Subject -replace '^.*?CN=([^,]+).*$', '$1') }
                        Add-Finding -Cat 'Корневой сертификат' -Type 'Cert' -Name $nm -Loc "Cert:\$store\Root" -Disp ("{0} (действует до {1})" -f $c.Subject, $c.NotAfter.ToString('dd.MM.yyyy')) -Score $sc -Reasons @($r) -Data @{ Store = $store; Thumb = $c.Thumbprint }
                    }
                }
            } } }
    )
    foreach ($stp in $steps) {
        $before = $script:Findings.Count
        & $stp.F
        $n = $script:Findings.Count - $before
        if ($n -gt 0) { Say ("  {0} — найдено: {1}" -f $stp.N, $n) Yellow } else { Say ("  {0} — чисто" -f $stp.N) Green }
    }
    $items = @($script:Findings | Sort-Object Score -Descending)
    $red = @($items | Where-Object { $_.Score -ge 4 }).Count
    if ($items.Count -eq 0) { Say 'Ничего подозрительного не найдено.' Green }
    else { Say ("Найдено: {0} (угроз: {1}, подозрительных: {2}). Отметьте, что обезвредить." -f $items.Count, $red, ($items.Count - $red)) Yellow }
    return $items
}

# ---------------------------------------------------------------- здоровье дисков
function Get-DiskHealth {
    Head 'ЗДОРОВЬЕ ДИСКОВ'
    $since = (Get-Date).AddDays(-30)
    $ev = @{}; $fs = 0
    foreach ($pv in 'disk', 'Ntfs', 'stornvme', 'storahci', 'iaStorA', 'iaStorAC', 'iaStorAVC') {
        foreach ($e in @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = $pv; StartTime = $since } -MaxEvents 2000)) {
            if ($e.Level -gt 3) { continue }
            if ($pv -eq 'Ntfs') { if ($e.Id -eq 55 -or $e.Id -eq 98) { $fs++ }; continue }
            $num = -1; if ($e.Message -match 'Harddisk(\d+)') { $num = [int]$matches[1] }
            if (-not $ev.ContainsKey($num)) { $ev[$num] = @{ Bad = 0; Warn = 0 } }
            if ($pv -eq 'disk' -and $e.Id -eq 7) { $ev[$num].Bad++ } else { $ev[$num].Warn++ }
        }
    }
    $pred = @(Get-CimInstance -Namespace root\wmi -ClassName MSStorageDriver_FailurePredictStatus | Where-Object { $_.PredictFailure })
    $list = New-Object System.Collections.ArrayList
    foreach ($pd in @(Get-PhysicalDisk | Sort-Object { [int]$_.DeviceId })) {
        $rc = $pd | Get-StorageReliabilityCounter
        $num = [int]$pd.DeviceId
        $model = ([string]$pd.FriendlyName).Trim()
        $type = [string]$pd.MediaType
        if ([string]$pd.BusType -eq 'NVMe') { $type = 'NVMe SSD' } elseif ($type -notin @('SSD', 'HDD')) { $type = [string]$pd.BusType }
        $isSsd = $type -match 'SSD'
        $temp = $rc.Temperature; $tmax = $rc.TemperatureMax; $wear = $rc.Wear; $hours = $rc.PowerOnHours
        $rerr = [long]$rc.ReadErrorsUncorrected + [long]$rc.WriteErrorsUncorrected
        $pf = $false; $tok = ($model -split '\s+')[0]
        foreach ($w in $pred) { if ($tok -and $w.InstanceName -match [regex]::Escape($tok)) { $pf = $true } }
        if ($pred.Count -and @(Get-PhysicalDisk).Count -eq 1) { $pf = $true }
        $evBad = 0; $evWarn = 0; if ($ev.ContainsKey($num)) { $evBad = $ev[$num].Bad; $evWarn = $ev[$num].Warn }
        $vols = @(); $low = $false
        foreach ($p in @(Get-Partition -DiskNumber $num)) {
            $dl = "$($p.DriveLetter)"
            if ($dl -notmatch '^[A-Za-z]$') { continue }
            $v = Get-Volume -DriveLetter $dl
            if ($v -and $v.Size) {
                $pct = [math]::Round($v.SizeRemaining / $v.Size * 100)
                $vols += ("{0}: свободно {1} ({2}%)" -f $dl, (Fmt $v.SizeRemaining), $pct)
                if ($pct -lt 10) { $low = $true }
            }
        }
        $lvl = 0; $notes = New-Object System.Collections.ArrayList
        $hs = [string]$pd.HealthStatus
        if ($hs -eq 'Unhealthy') { $lvl = 2; [void]$notes.Add('Windows помечает диск как неисправный') }
        elseif ($hs -eq 'Warning') { $lvl = [math]::Max($lvl, 1); [void]$notes.Add('Windows видит предупреждения SMART') }
        if ($pf) { $lvl = 2; [void]$notes.Add('SMART предсказывает скорый отказ диска') }
        if ($rerr -gt 0) { $lvl = 2; [void]$notes.Add(("неисправимые ошибки чтения и записи: {0}" -f $rerr)) }
        if ($evBad -gt 0) { $lvl = 2; [void]$notes.Add(("повреждённые сектора в журнале за 30 дней: {0}" -f $evBad)) }
        if ($null -ne $wear -and $wear -ge 90) { $lvl = 2; [void]$notes.Add(("SSD изношен на {0}%" -f $wear)) }
        elseif ($null -ne $wear -and $wear -ge 70) { $lvl = [math]::Max($lvl, 1); [void]$notes.Add(("SSD изношен на {0}%" -f $wear)) }
        $lim = 55; if ($isSsd) { $lim = 70 }
        if ($null -ne $temp -and $temp -ge $lim) { $lvl = [math]::Max($lvl, 1); [void]$notes.Add(("высокая температура: {0} °C" -f $temp)) }
        if ($evWarn -gt 0) { $lvl = [math]::Max($lvl, 1); [void]$notes.Add(("сбои обмена с диском за 30 дней: {0} (кабель, питание или сам диск)" -f $evWarn)) }
        if ($low) { $lvl = [math]::Max($lvl, 1); [void]$notes.Add('меньше 10% свободного места — Windows будет тормозить') }
        $adv = @('Диск в порядке. Проверяйте раз в несколько месяцев.',
                 'Есть замечания. Сделайте копию важных файлов и проверьте ещё раз через неделю. Если ошибок становится больше — готовьте замену диска.',
                 'Диск может отказать в любой момент! Срочно скопируйте важные данные на другой диск или флешку и замените диск.')[$lvl]
        $sw = @('в порядке', 'есть замечания', 'ПЛОХО')[$lvl]
        Say ("  {0} ({1}) — {2}" -f $model, $type, $sw) (@('Green', 'Yellow', 'Red')[$lvl])
        foreach ($n in $notes) { Say ("      {0}" -f $n) DarkGray }
        [void]$list.Add([pscustomobject]@{ Num = $num; Model = $model; Type = $type; Size = (Fmt $pd.Size); Temp = $temp; TempMax = $tmax; Wear = $wear; Hours = $hours
            Errors = ($rerr + $evBad); EvWarn = $evWarn; Vols = $vols; Level = $lvl; Notes = @($notes); Advice = $adv })
    }
    if (-not $list.Count) { Say 'Не удалось получить данные о дисках.' Yellow }
    if ($fs) { Say ("Ошибки файловой системы за 30 дней: {0}. Запустите проверку диска (Ремонт → Восстановление Windows)." -f $fs) Yellow }
    return @{ Disks = @($list); Fs = $fs }
}

function Test-SafeMode {
    $v = (Get-ItemProperty -LiteralPath 'Registry::HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\SafeBoot\Option' -Name OptionValue).OptionValue
    return [bool]($v -or $env:SAFEBOOT_OPTION)
}
function Set-SafeBoot([bool]$on) {
    if ($on) { $o = & bcdedit.exe /set '{current}' safeboot network 2>&1 } else { $o = & bcdedit.exe /deletevalue '{current}' safeboot 2>&1 }
    return ($LASTEXITCODE -eq 0)
}

# ---------------------------------------------------------------- глубокая проверка браузеров
$GoodSearch = '(?i)^https?://([a-z0-9-]+\.)*(google\.[a-z.]+|yandex\.[a-z.]+|ya\.ru|bing\.com|duckduckgo\.com|mail\.ru|yahoo\.com|ecosia\.org|search\.brave\.com|startpage\.com|qwant\.com|baidu\.com)(/|$)'
$GoodHome = '(?i)^(about:|chrome:|edge:|brave:|browser:|opera:|vivaldi:|chrome-search:|$)|^https?://([a-z0-9-]+\.)*(google\.[a-z.]+|yandex\.[a-z.]+|ya\.ru|bing\.com|msn\.com|microsoft\.com|mail\.ru|duckduckgo\.com|youtube\.com|gov\.uz|my\.gov\.uz)(/|$)'
$HijackLook = '(?i)search|query|[?&](q|p|s|k|text)=|find|feed|start|home|newtab|tab|safe|secure|results|go\.'
function Remove-JKey($o, [string[]]$path) {
    $cur = $o
    for ($i = 0; $i -lt $path.Count - 1; $i++) { $cur = Get-JPath $cur @($path[$i]); if (-not $cur) { return $false } }
    if ($cur -is [System.Collections.Generic.Dictionary[string, object]] -and $cur.ContainsKey($path[-1])) { [void]$cur.Remove($path[-1]); return $true }
    return $false
}
function Find-BrowserHijack {
    $js = Get-JsonSer
    foreach ($u in $Profiles) {
        foreach ($b in $ChromiumList) {
            $root = Join-Path $u $b.R
            if (-not (Test-Path -LiteralPath $root)) { continue }
            if ($b.Flat) { $dirs = @($root) } else { $dirs = @(Get-ChildItem -LiteralPath $root -Directory | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' } | ForEach-Object { $_.FullName }) }
            foreach ($d in $dirs) {
                foreach ($fn in 'Preferences', 'Secure Preferences') {
                    $pf = Join-Path $d $fn
                    if (-not (Test-Path -LiteralPath $pf)) { continue }
                    $o = $null
                    try { $o = $js.DeserializeObject([IO.File]::ReadAllText($pf)) } catch { continue }
                    $lbl = "$($b.N) · $(Split-Path $d -Leaf)"
                    $sp = [string](Get-JPath $o @('default_search_provider_data', 'template_url_data', 'url'))
                    if ($sp -and $sp -notmatch $GoodSearch) {
                        Add-Finding -Cat ("Поисковик подменён ({0})" -f $lbl) -Type 'BrPref' -Name 'default_search_provider_data' -Loc $pf -Disp $sp -Score 5 `
                            -Reasons @('поиск в браузере уходит на чужой сайт — так работают рекламные угонщики') -Data @{ File = $pf; Proc = $b.P; Paths = @('default_search_provider_data') }
                    }
                    $hp = [string](Get-JPath $o @('homepage'))
                    if ($hp -and $hp -notmatch $GoodHome) {
                        $sc = 2; if ($hp -match $HijackLook) { $sc = 4 }
                        Add-Finding -Cat ("Домашняя страница ({0})" -f $lbl) -Type 'BrPref' -Name 'homepage' -Loc $pf -Disp $hp -Score $sc `
                            -Reasons @('домашняя страница браузера — неизвестный сайт') -Data @{ File = $pf; Proc = $b.P; Paths = @('homepage', 'homepage_is_newtabpage') }
                    }
                    $su = @(Get-JPath $o @('session', 'startup_urls') | Where-Object { $_ })
                    $bad = @($su | Where-Object { [string]$_ -notmatch $GoodHome })
                    if ($bad.Count) {
                        $sc = 2; if (@($bad | Where-Object { [string]$_ -match $HijackLook }).Count) { $sc = 4 }
                        Add-Finding -Cat ("Стартовые страницы ({0})" -f $lbl) -Type 'BrPref' -Name 'session.startup_urls' -Loc $pf -Disp ($bad -join ' ') -Score $sc `
                            -Reasons @('при запуске браузер сам открывает неизвестные сайты') -Data @{ File = $pf; Proc = $b.P; Paths = @('session.startup_urls', 'session.restore_on_startup') }
                    }
                }
            }
        }
        # Firefox
        $ffp = Join-Path $u 'AppData\Roaming\Mozilla\Firefox\Profiles'
        foreach ($pd in @(Get-ChildItem -LiteralPath $ffp -Directory)) {
            $uj = Join-Path $pd.FullName 'user.js'
            if (Test-Path -LiteralPath $uj) {
                $t = ''; try { $t = [IO.File]::ReadAllText($uj) } catch { }
                if ($t -match '(?i)browser\.startup\.homepage|network\.proxy|browser\.search|keyword\.URL|extensions\.|xpinstall') {
                    Add-Finding -Cat 'Firefox: user.js' -Type 'File' -Name $pd.Name -Loc $pd.FullName -Disp (Short (($t -split "`n" | Where-Object { $_ -match 'user_pref' } | Select-Object -First 4) -join ' ') 300) -Score 4 `
                        -Reasons @('файл принудительно меняет домашнюю страницу, поиск, прокси или расширения Firefox') -Data @{ Path = $uj }
                }
            }
        }
    }
    foreach ($ff in @("$env:ProgramFiles\Mozilla Firefox", "${env:ProgramFiles(x86)}\Mozilla Firefox")) {
        $pj = Join-Path $ff 'distribution\policies.json'
        if (Test-Path -LiteralPath $pj) {
            $t = ''; try { $t = [IO.File]::ReadAllText($pj) } catch { }
            if ($t -match '(?i)Homepage|Proxy|SearchEngines|ExtensionSettings|Extensions') {
                Add-Finding -Cat 'Firefox: политики' -Type 'File' -Name 'policies.json' -Loc (Split-Path $pj) -Disp (Short $t 300) -Score 4 -Reasons @('политика принудительно меняет настройки или ставит расширения в Firefox') -Data @{ Path = $pj }
            }
        }
    }
    # перехват ссылок (ассоциации)
    $progs = @('http', 'https', 'htmlfile', 'ChromeHTML', 'MSEdgeHTM', 'BraveHTML', 'YandexHTML', 'OperaStable', 'IE.HTTP', 'IE.HTTPS')
    foreach ($hv in @('HKEY_CURRENT_USER\Software\Classes', 'HKEY_LOCAL_MACHINE\SOFTWARE\Classes')) {
        foreach ($pg in $progs) {
            $k = "Registry::$hv\$pg\shell\open\command"
            $kk = Get-Item -LiteralPath $k
            if (-not $kk) { continue }
            $cmd = [string]$kk.GetValue('')
            if (-not $cmd) { continue }
            $exe = Get-ExePath $cmd
            $why = @()
            if ($cmd -match '(?i)--load-extension|--kiosk|--disable-extensions-except') { $why += 'ссылки открываются с подгрузкой расширения или в режиме киоска' }
            if (($cmd -replace '"?%1"?', '') -match '(?i)https?://') { $why += 'к каждой ссылке подмешивается чужой сайт' }
            if ($exe -and [IO.Path]::GetFileName($exe) -notmatch $BrowserProcRx -and [IO.Path]::GetFileName($exe) -notmatch '(?i)^(launcher|opera|iexplore|firefox|rundll32|explorer)\.exe$') { $why += 'ссылки открывает не браузер, а другая программа' }
            if ($exe -and $exe -match $UserWritable -and (Get-Sig $exe) -ne 'Valid' -and $exe -notmatch '(?i)\\(Yandex|Opera|Programs)\\') { $why += 'неподписанная программа в пользовательской папке' }
            if ($why.Count) {
                Add-Finding -Cat 'Перехват ссылок' -Type 'RegKey' -Name $pg -Loc (RegShow $k) -Disp $cmd -Score 5 -Reasons $why -Data @{ Key = "Registry::$hv\$pg\shell\open\command" }
            }
        }
    }
    # расширения, подсунутые через реестр
    foreach ($ek in @('HKEY_LOCAL_MACHINE\SOFTWARE\Google\Chrome\Extensions', 'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Google\Chrome\Extensions', 'HKEY_CURRENT_USER\Software\Google\Chrome\Extensions',
                       'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Edge\Extensions', 'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Edge\Extensions', 'HKEY_CURRENT_USER\Software\Microsoft\Edge\Extensions',
                       'HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Yandex\YandexBrowser\Extensions', 'HKEY_LOCAL_MACHINE\SOFTWARE\BraveSoftware\Brave-Browser\Extensions')) {
        foreach ($sk in @(Get-ChildItem -LiteralPath "Registry::$ek")) {
            $path = [string]$sk.GetValue('path'); $upd = [string]$sk.GetValue('update_url')
            $sc = 3; $why = @('расширение устанавливается в браузер программой, а не вами')
            if ($path -and $path -match $UserWritable) { $sc = 5; $why += 'файл расширения лежит в пользовательской папке' }
            elseif ($upd -and $upd -notmatch '(?i)clients2\.google\.com|edge\.microsoft\.com') { $sc = 4; $why += 'обновляется не из магазина' }
            Add-Finding -Cat 'Расширение через реестр' -Type 'RegKey' -Name $sk.PSChildName -Loc (RegShow $sk.Name) -Disp (@($path, $upd) -join ' ').Trim() -Score $sc -Reasons $why -Data @{ Key = "Registry::$($sk.Name)" }
        }
    }
}

# ---------------------------------------------------------------- запрет запуска браузеров (IFEO)
$IfeoBase = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options'
$BlockList = [ordered]@{ 'msedge.exe' = 'Edge'; 'chrome.exe' = 'Chrome'; 'browser.exe' = 'Яндекс'; 'brave.exe' = 'Brave'; 'opera.exe' = 'Opera'; 'firefox.exe' = 'Firefox' }
function Get-BrowserBlocks {
    $r = @{}
    foreach ($exe in $BlockList.Keys) {
        $k = Get-Item -LiteralPath "$IfeoBase\$exe"
        $r[$exe] = [bool]($k -and [string]$k.GetValue('PocketCleanerBlock') -eq '1' -and [string]$k.GetValue('Debugger'))
    }
    return $r
}
function Set-BrowserBlock([string]$exe, [bool]$on) {
    $k = "$IfeoBase\$exe"
    try {
        if ($on) {
            if (-not (Test-Path -LiteralPath $k)) { New-Item -Path $k -Force -ErrorAction Stop | Out-Null }
            New-ItemProperty -LiteralPath $k -Name 'Debugger' -Value 'systray.exe' -PropertyType String -Force -ErrorAction Stop | Out-Null
            New-ItemProperty -LiteralPath $k -Name 'PocketCleanerBlock' -Value '1' -PropertyType String -Force -ErrorAction Stop | Out-Null
            Stop-Process -Name ([IO.Path]::GetFileNameWithoutExtension($exe)) -Force
            if ($exe -eq 'msedge.exe') {
                $pk = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Edge'
                if (-not (Test-Path -LiteralPath $pk)) { New-Item -Path $pk -Force | Out-Null }
                New-ItemProperty -LiteralPath $pk -Name 'StartupBoostEnabled' -Value 0 -PropertyType DWord -Force | Out-Null
                New-ItemProperty -LiteralPath $pk -Name 'BackgroundModeEnabled' -Value 0 -PropertyType DWord -Force | Out-Null
            }
        } else {
            $kk = Get-Item -LiteralPath $k
            if ($kk) {
                Remove-ItemProperty -LiteralPath $k -Name 'Debugger', 'PocketCleanerBlock' -Force
                if (@($kk.GetValueNames() | Where-Object { $_ -notin @('Debugger', 'PocketCleanerBlock') }).Count -eq 0 -and $kk.SubKeyCount -eq 0) { Remove-Item -LiteralPath $k -Force }
            }
        }
        return $true
    } catch { return $false }
}

function Invoke-BrowserCure {
    Head 'ЛЕЧЕНИЕ БРАУЗЕРА — АВТОМАТИЧЕСКИ'
    $res = @{ Found = 0; Fixed = 0; Left = 0; Restored = $false }
    Say 'Шаг 1 из 5. Закрываю и блокирую браузеры, чтобы вирус не мог их открыть...' Cyan
    $before = Get-BrowserBlocks
    $mine = @()
    foreach ($exe in @($BlockList.Keys)) { if (-not $before[$exe]) { if (Set-BrowserBlock $exe $true) { $mine += $exe } } }
    foreach ($p in @(Get-CimInstance Win32_Process | Where-Object { $_.Name -match $BrowserProcRx })) { Stop-Process -Id $p.ProcessId -Force }
    Start-Sleep -Seconds 1
    Say 'Шаг 2 из 5. Ищу вирус...' Cyan
    $items = @(Find-KioskThreat | Where-Object { $_ -and $_.Score -ge 4 })
    $res.Found = $items.Count
    Say 'Шаг 3 из 5. Удаляю найденное (всё сохраняется в карантин)...' Cyan
    if ($items.Count) { Invoke-FixFindings $items; $res.Fixed = $items.Count } else { Say 'Удалять нечего.' Green }
    Say 'Шаг 4 из 5. Проверяю ещё раз...' Cyan
    $left = @(Find-KioskThreat | Where-Object { $_ -and $_.Score -ge 4 })
    if ($left.Count) {
        Invoke-FixFindings $left; $res.Fixed += $left.Count
        $left = @(Find-KioskThreat | Where-Object { $_ -and $_.Score -ge 4 })
    }
    $res.Left = $left.Count
    Say 'Шаг 5 из 5. Включаю защиту и возвращаю браузеры...' Cyan
    if ((Get-KioskGuardState) -eq 'off') { [void](Enable-KioskGuard) }
    if ($res.Left -eq 0) {
        foreach ($exe in $mine) { [void](Set-BrowserBlock $exe $false) }
        $res.Restored = $true
        Say 'Браузеры снова работают.' Green
        Say 'ОБЯЗАТЕЛЬНО: с телефона смените пароль Google и проверьте в аккаунте «Устройства».' Yellow
    } else {
        Say ("Вирус удалён не полностью (осталось: {0}). Браузеры оставлены заблокированными." -f $res.Left) Red
        Say 'Нажмите «Безопасный режим», после перезагрузки снова запустите PocketCleaner и нажмите «Вылечить».' Yellow
    }
    return $res
}

# ---------------------------------------------------------------- АВТОЛЕЧЕНИЕ: всё само, пока не добьётся результата
$AutoDir = Join-Path $env:ProgramData 'PocketCleaner'
$AutoState = Join-Path $AutoDir 'autocure.json'
$AutoCopy = Join-Path $AutoDir 'PocketCleaner.cmd'
$AutoTask = 'PocketCleaner_AutoCure'
$RunOnceKey = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce'
function Get-AutoState { try { return (Get-Content -LiteralPath $AutoState -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null } }
function Set-AutoState($h) {
    New-Item -ItemType Directory -Path $AutoDir -Force | Out-Null
    [IO.File]::WriteAllText($AutoState, ($h | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding $false))
}
function Clear-AutoState { Remove-Item -LiteralPath $AutoState -Force }
function Copy-SelfToAuto {
    New-Item -ItemType Directory -Path $AutoDir -Force | Out-Null
    if ($Self -and (Test-Path -LiteralPath $Self) -and $Self -ne $AutoCopy) { Copy-Item -LiteralPath $Self -Destination $AutoCopy -Force }
    try {
        $sc = [IO.File]::ReadAllText($AutoCopy, [Text.Encoding]::UTF8)
        $a = $sc.IndexOf('# ===BACKEND-' + 'START==='); $b = $sc.IndexOf('# ===BACKEND-' + 'END===')
        if ($a -ge 0 -and $b -gt $a) { [IO.File]::WriteAllText((Join-Path $AutoDir 'backend.ps1'), $sc.Substring($a, $b - $a), (New-Object Text.UTF8Encoding $true)) }
    } catch { }
    return (Test-Path -LiteralPath $AutoCopy)
}
function Set-AutoRunOnce([bool]$safe) {
    $cmd = 'cmd.exe /c start "" "' + $AutoCopy + '"'
    if ($safe) {
        New-ItemProperty -LiteralPath $RunOnceKey -Name '*PocketCleanerSafeExit' -Value 'bcdedit.exe /deletevalue {current} safeboot' -PropertyType String -Force | Out-Null
        New-ItemProperty -LiteralPath $RunOnceKey -Name '*PocketCleaner' -Value $cmd -PropertyType String -Force | Out-Null
    } else {
        New-ItemProperty -LiteralPath $RunOnceKey -Name 'PocketCleaner' -Value $cmd -PropertyType String -Force | Out-Null
    }
}
function Get-FindingKey($f) { return ('{0}|{1}|{2}' -f $f.Type, $f.Loc, $f.Name) }
function Find-AllThreats {
    $all = @{}
    foreach ($f in @(Invoke-Scan) + @(Find-KioskThreat) + @(Find-NetHijack)) {
        if (-not $f -or $f.Score -lt 4) { continue }
        $k = Get-FindingKey $f
        if (-not $all.ContainsKey($k)) { $all[$k] = $f }
    }
    return @($all.Values)
}
function Invoke-AutoCure([bool]$Silent = $false, [bool]$NoDefender = $false) {
    Head 'АВТОЛЕЧЕНИЕ — ПРОГРАММА ВСЁ ДЕЛАЕТ САМА'
    $rep = @{ Fixed = 0; Left = 0; Names = @(); Procs = 0; Notif = 0; Freed = 0; DefTh = 0; Passes = 0; DiskLevel = 0; DiskNames = ''; Guard = $false; Weekly = $false; BrowsersBlocked = $false }
    $mine = @()
    $kiosk = @(Get-CimInstance Win32_Process | Where-Object { $_.Name -match $BrowserProcRx -and ($_.CommandLine -match $KioskRx -or ($_.CommandLine -match '(?i)accounts\.google\.com' -and $_.CommandLine -notmatch '--type=')) })
    if (-not $Silent -or $kiosk.Count) {
        Say 'Закрываю и временно блокирую браузеры, чтобы вирус не мешал...' Cyan
        $before = Get-BrowserBlocks
        foreach ($exe in @($BlockList.Keys)) { if (-not $before[$exe]) { if (Set-BrowserBlock $exe $true) { $mine += $exe } } }
        foreach ($p in @(Get-CimInstance Win32_Process | Where-Object { $_.Name -match $BrowserProcRx })) { Stop-Process -Id $p.ProcessId -Force }
    }
    Say 'Останавливаю опасные процессы...' Cyan
    $pr = @(Get-ProcessReport | Where-Object { $_ -and $_.Score -ge 5 })
    if ($pr.Count) { Stop-Procs $pr $true; $rep.Procs = $pr.Count }
    $left = @()
    for ($pass = 1; $pass -le 3; $pass++) {
        $rep.Passes = $pass
        Say ("Проход {0} из 3: ищу угрозы..." -f $pass) Cyan
        $found = @(Find-AllThreats)
        if (-not $found.Count) { $left = @(); break }
        Say ("Найдено угроз: {0}. Удаляю..." -f $found.Count) Yellow
        Invoke-FixFindings $found
        $rep.Fixed += $found.Count
        $rep.Names += @($found | ForEach-Object { "$($_.Cat): $($_.Name)" })
        $left = $found
    }
    if ($left.Count) { Say 'Финальная проверка...' Cyan; $left = @(Find-AllThreats) }
    $rep.Left = $left.Count
    if (-not $Silent) {
        $nt = @(Get-SiteNotifications | Where-Object { $_ -and -not $_.Known })
        if ($nt.Count) { Block-SiteNotifications $nt; $rep.Notif = $nt.Count }
    }
    $f0 = Get-FreeC; Invoke-Clean $false $false; $rep.Freed = [math]::Max(0, (Get-FreeC) - $f0)
    if (-not $NoDefender -and -not $Silent) {
        $t0 = Get-Date
        Invoke-DefenderScan 1
        $rep.DefTh = @(Get-MpThreatDetection | Where-Object { $_.InitialDetectionTime -ge $t0 }).Count
    }
    $dh = Get-DiskHealth
    $dk = @($dh.Disks | Where-Object { $_ })
    if ($dk.Count) { $rep.DiskLevel = ($dk | Measure-Object Level -Maximum).Maximum; $rep.DiskNames = (@($dk | Where-Object { $_.Level -eq $rep.DiskLevel } | ForEach-Object { $_.Model }) -join ', ') }
    $rep.Guard = $false
    $rep.Weekly = $false
    if ($rep.Left -eq 0) { foreach ($exe in $mine) { [void](Set-BrowserBlock $exe $false) } }
    else { $rep.BrowsersBlocked = ($mine.Count -gt 0) }
    if ($rep.Left -eq 0) { Say ("ГОТОВО. Удалено угроз: {0}. Компьютер чист." -f $rep.Fixed) Green }
    else { Say ("Осталось угроз: {0} — нужен безопасный режим." -f $rep.Left) Red }
    return $rep
}
function Enable-WeeklyAutoCure {
    if (-not (Copy-SelfToAuto)) { return $false }
    $ps1 = Join-Path $AutoDir 'autocure.ps1'
    $body = @'
$env:PC_SELF = Join-Path $env:ProgramData 'PocketCleaner\PocketCleaner.cmd'
. (Join-Path $env:ProgramData 'PocketCleaner\backend.ps1')
$r = Invoke-AutoCure $true $true
if ($r.Fixed -gt 0) {
    $m = "PocketCleaner: найдено и удалено угроз: $($r.Fixed). Смените пароль Google с телефона."
    if ($r.Left -gt 0) { $m += " Осталось: $($r.Left) - откройте PocketCleaner и нажмите «Вылечить всё»." }
    & msg.exe * $m
}
'@
    [IO.File]::WriteAllText($ps1, $body, (New-Object Text.UTF8Encoding $true))
    try {
        $act = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ("-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"{0}`"" -f $ps1)
        $trg = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Wednesday -At '13:00'
        $prn = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
        $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Hours 2)
        Register-ScheduledTask -TaskName $AutoTask -Action $act -Trigger $trg -Principal $prn -Settings $set -Force -ErrorAction Stop | Out-Null
        Say 'Еженедельное автолечение включено (каждую среду в 13:00, в фоне).' DarkGray
        return $true
    } catch { return $false }
}

# ---------------------------------------------------------------- Telegram не работает — починка одной кнопкой
$TgDCs = @('149.154.175.50', '149.154.167.51', '149.154.175.100', '149.154.167.91', '91.108.56.130')
function Test-TcpPort([string]$ip, [int]$port, [int]$ms = 3000) {
    $c = New-Object Net.Sockets.TcpClient
    try { $ar = $c.BeginConnect($ip, $port, $null, $null); $ok = $ar.AsyncWaitHandle.WaitOne($ms) -and $c.Connected; return $ok } catch { return $false } finally { $c.Close() }
}
function Get-TelegramExe {
    $c = @()
    foreach ($u in $Profiles) { $c += Join-Path $u 'AppData\Roaming\Telegram Desktop\Telegram.exe' }
    $c += "$env:ProgramFiles\Telegram Desktop\Telegram.exe", "${env:ProgramFiles(x86)}\Telegram Desktop\Telegram.exe"
    foreach ($p in @(Get-Process -Name Telegram)) { if ($p.Path) { $c = @($p.Path) + $c } }
    foreach ($x in $c) { if ($x -and (Test-Path -LiteralPath $x)) { return $x } }
    return $null
}
function Get-TimeDrift {
    foreach ($url in 'https://www.google.com', 'https://www.microsoft.com', 'https://telegram.org') {
        try {
            $r = Invoke-WebRequest -Uri $url -Method Head -UseBasicParsing -TimeoutSec 8
            $d = [DateTime]::Parse($r.Headers['Date']).ToUniversalTime()
            return [math]::Round(([DateTime]::UtcNow - $d).TotalSeconds)
        } catch { }
    }
    return $null
}
function Test-TgConnected($exe) {
    $ids = @(Get-Process -Name Telegram | ForEach-Object { $_.Id })
    if (-not $ids.Count) { return $false }
    $con = @(Get-NetTCPConnection -State Established | Where-Object { $ids -contains $_.OwningProcess -and $_.RemotePort -in 443, 80, 5222 })
    return ($con.Count -gt 0)
}
function Repair-Telegram {
    Head 'TELEGRAM НЕ РАБОТАЕТ — ПОЧИНКА'
    $rep = [ordered]@{ Steps = New-Object System.Collections.ArrayList; Ok = $false; Cause = '' }
    function St([int]$lvl, [string]$t, [string]$x) { [void]$rep.Steps.Add(@($lvl, $t, $x)) }
    $exe = Get-TelegramExe
    if ($exe) { Say ("Telegram: {0}" -f $exe) DarkGray } else { Say 'Telegram Desktop не найден в обычных папках — проверю сеть и систему.' Yellow }
    Get-Process -Name Telegram | Stop-Process -Force
    # 1. время
    Say '1. Проверяю время на компьютере...' Cyan
    $tz = [TimeZoneInfo]::Local
    Set-Service -Name W32Time -StartupType Automatic; Start-Service W32Time
    & w32tm.exe /config /manualpeerlist:"time.windows.com,0x9 pool.ntp.org,0x9 time.google.com,0x9" /syncfromflags:manual /update 2>&1 | Out-Null
    $drift = Get-TimeDrift
    if ($null -ne $drift -and [math]::Abs($drift) -gt 60) {
        Say ("  часы отстают/спешат на {0} сек — синхронизирую" -f $drift) Yellow
        & w32tm.exe /resync /force 2>&1 | Out-Null
        Start-Sleep -Seconds 2
        $d2 = Get-TimeDrift
        if ($null -ne $d2 -and [math]::Abs($d2) -gt 60) {
            try { Set-Date -Date ((Get-Date).AddSeconds(-$d2)) | Out-Null; Say '  время выставлено по серверу в интернете' Green } catch { }
        }
        St 0 'Время на компьютере' ("Было сбито на {0} сек — исправлено. Если сбивается после каждого выключения, замените батарейку CR2032 на материнской плате." -f $drift)
        $rep.Cause = 'time'
    } else { St 0 'Время на компьютере' 'Верное, синхронизация с интернетом включена.' }
    if ($tz.BaseUtcOffset.TotalHours -ne 5) { St 1 'Часовой пояс' ("Сейчас: {0}. Для Узбекистана нужен UTC+5 (Ташкент) — проверьте в Параметры → Время." -f $tz.DisplayName) }
    # 2. брандмауэр
    Say '2. Проверяю брандмауэр...' Cyan
    $blocked = 0
    foreach ($r in @(Get-NetFirewallRule -Action Block -Enabled True)) {
        $af = $r | Get-NetFirewallApplicationFilter
        if ($af.Program -match '(?i)telegram' -or $r.DisplayName -match '(?i)telegram') { Remove-NetFirewallRule -Name $r.Name; $blocked++ }
    }
    foreach ($ip in $TgDCs) {
        foreach ($r in @(Get-NetFirewallRule -Action Block -Enabled True)) {
            $adf = $r | Get-NetFirewallAddressFilter
            if (@($adf.RemoteAddress) -match '^(149\.154\.|91\.108\.)') { Remove-NetFirewallRule -Name $r.Name; $blocked++ }
        }
        break
    }
    if ($exe) {
        foreach ($dir in 'Inbound', 'Outbound') {
            if (-not (Get-NetFirewallRule -DisplayName "PocketCleaner Telegram $dir")) {
                New-NetFirewallRule -DisplayName "PocketCleaner Telegram $dir" -Direction $dir -Program $exe -Action Allow -Profile Any | Out-Null
            }
        }
    }
    if ($blocked) { St 0 'Брандмауэр' ("Удалено правил, блокировавших Telegram: {0}." -f $blocked); $rep.Cause = 'firewall' } else { St 0 'Брандмауэр' 'Блокировок нет, Telegram разрешён.' }
    # 3. hosts и прокси
    Say '3. Проверяю hosts и прокси...' Cyan
    $script:Findings = New-Object System.Collections.ArrayList
    Scan-Hosts; Scan-Proxy
    $hf = @($script:Findings | Where-Object { ($_.Type -eq 'Hosts' -and "$($_.Name) $($_.Disp)" -match '(?i)telegram|t\.me|tdesktop') -or ($_.Type -ne 'Hosts' -and $_.Score -ge 3) })
    if ($hf.Count) { Invoke-FixFindings $hf; St 0 'hosts и прокси' ("Исправлено: {0}." -f $hf.Count); if (-not $rep.Cause) { $rep.Cause = 'hosts' } } else { St 0 'hosts и прокси' 'Чисто.' }
    & ipconfig.exe /flushdns | Out-Null
    # 4. связь с серверами Telegram
    Say '4. Проверяю связь с серверами Telegram...' Cyan
    $okDc = @($TgDCs | Where-Object { Test-TcpPort $_ 443 })
    $web = Test-TcpPort 'web.telegram.org' 443
    Say ("  серверов доступно: {0} из {1}" -f $okDc.Count, $TgDCs.Count) (@('Red', 'Green')[[int]($okDc.Count -gt 0)])
    if ($okDc.Count -eq 0) {
        Say '  серверы недоступны — сбрасываю сеть Windows...' Yellow
        & netsh.exe winsock reset 2>&1 | Out-Null; & netsh.exe int ip reset 2>&1 | Out-Null
        & ipconfig.exe /release 2>&1 | Out-Null; & ipconfig.exe /renew 2>&1 | Out-Null
        Start-Sleep -Seconds 5
        $okDc = @($TgDCs | Where-Object { Test-TcpPort $_ 443 })
    }
    $other = Test-TcpPort '8.8.8.8' 443
    if ($okDc.Count -gt 0) { St 0 'Серверы Telegram' ("Доступны: {0} из {1}." -f $okDc.Count, $TgDCs.Count) }
    elseif ($other) { St 2 'Серверы Telegram' 'Интернет работает, но серверы Telegram недоступны: их режет роутер или провайдер. Компьютер тут ни при чём — переустановка Windows не поможет.'; $rep.Cause = 'isp' }
    else { St 2 'Интернет' 'Интернета нет совсем. Проверьте кабель, Wi-Fi и роутер.'; $rep.Cause = 'nonet' }
    # 5. антивирусы
    $av = @(Get-CimInstance -Namespace root\SecurityCenter2 -ClassName AntiVirusProduct | Where-Object { $_.displayName -notmatch '(?i)defender' } | ForEach-Object { $_.displayName })
    if ($av.Count) { St 1 'Сторонний антивирус' ("Установлен: {0}. Если Telegram снова отвалится — добавьте Telegram в исключения его веб-защиты или файрвола." -f ($av -join ', ')) }
    # 6. версия
    if ($exe) {
        $v = (Get-Item -LiteralPath $exe).VersionInfo.FileVersion
        $major = 0; try { $major = [int](($v -split '\.')[0]) } catch { }
        if ($major -lt 5 -and $okDc.Count) {
            Say ("  версия Telegram {0} устарела — обновляю..." -f $v) Yellow
            $inst = Join-Path $env:TEMP 'tsetup-x64.exe'
            try {
                Invoke-WebRequest -Uri 'https://telegram.org/dl/desktop/win64' -OutFile $inst -UseBasicParsing -TimeoutSec 180
                if ((Get-Sig $inst) -eq 'Valid') { Start-Process -FilePath $inst -ArgumentList '/VERYSILENT', '/NORESTART' -Wait; St 0 'Версия Telegram' ("Была {0} — обновлена до последней." -f $v) }
                else { St 1 'Версия Telegram' ("Устарела ({0}). Скачайте новую с desktop.telegram.org." -f $v) }
            } catch { St 1 'Версия Telegram' ("Устарела ({0}). Скачайте новую с desktop.telegram.org." -f $v) }
        } else { St 0 'Версия Telegram' ("{0} — актуальная." -f $v) }
    }
    # 7. запуск и итоговая проверка
    if ($exe -and $okDc.Count) {
        Say '5. Запускаю Telegram и жду подключения...' Cyan
        $fe = $exe; if (-not (Test-Path -LiteralPath $fe)) { $fe = Get-TelegramExe }
        Start-Process explorer.exe "`"$fe`""
        $ok = $false
        for ($i = 0; $i -lt 12; $i++) { Start-Sleep -Seconds 2; if (Test-TgConnected $fe) { $ok = $true; break } }
        $rep.Ok = $ok
        if ($ok) { Say 'Telegram подключился!' Green } else { Say 'Telegram запущен, но подключение пока не подтвердилось.' Yellow }
    }
    if ($rep.Cause -eq 'isp') { Say 'Совет: в Telegram → Настройки → Продвинутые → Тип соединения включите прокси. Или раздайте интернет с телефона и проверьте.' Yellow }
    return $rep
}

# ---------------------------------------------------------------- ЧАСТЫЕ ПРОБЛЕМЫ — общий каркас
function New-FixRep { return @{ Steps = New-Object System.Collections.ArrayList; Lvl = 0; Head = ''; Sub = '' } }
function Add-FixStep($rep, [int]$lvl, [string]$t, [string]$x) {
    [void]$rep.Steps.Add(@($lvl, $t, $x))
    if ($lvl -gt $rep.Lvl) { $rep.Lvl = $lvl }
    Say ("  {0}: {1}" -f $t, $x) (@('Green', 'Yellow', 'Red')[$lvl])
}
function Sync-TimeNow {
    Set-Service -Name W32Time -StartupType Automatic; Start-Service W32Time
    & w32tm.exe /config /manualpeerlist:"time.windows.com,0x9 pool.ntp.org,0x9 time.google.com,0x9" /syncfromflags:manual /update 2>&1 | Out-Null
    $d = Get-TimeDrift
    if ($null -ne $d -and [math]::Abs($d) -gt 60) {
        & w32tm.exe /resync /force 2>&1 | Out-Null
        Start-Sleep -Seconds 2
        $d2 = Get-TimeDrift
        if ($null -ne $d2 -and [math]::Abs($d2) -gt 60) { try { Set-Date -Date ((Get-Date).AddSeconds(-$d2)) | Out-Null } catch { } }
    }
    return $d
}
function Restart-Explorer {
    Stop-Process -Name explorer -Force
    Start-Sleep -Seconds 3
    if (-not (Get-Process -Name explorer)) { Start-Process explorer.exe }
}

# ---------------------------------------------------------------- 1. Принтер
function Repair-Printer {
    Head 'ПРИНТЕР НЕ ПЕЧАТАЕТ — ПОЧИНКА'
    $r = New-FixRep
    Stop-Service -Name Spooler -Force; Start-Sleep -Seconds 2
    $sp = Join-Path $env:SystemRoot 'System32\spool\PRINTERS'
    $jobs = @(Get-ChildItem -LiteralPath $sp -File -Force)
    $jobs | Remove-Item -Force
    Set-Service -Name Spooler -StartupType Automatic; Start-Service -Name Spooler; Start-Sleep -Seconds 3
    if ((Get-Service -Name Spooler).Status -eq 'Running') { Add-FixStep $r 0 'Служба печати' ("Перезапущена, удалено зависших заданий: {0}." -f $jobs.Count) }
    else { Add-FixStep $r 2 'Служба печати' 'Не запускается. Запустите «Восстановление Windows» в разделе «Ремонт».'; $r.Head = 'Служба печати сломана'; $r.Sub = 'Без неё Windows не может печатать.'; return $r }
    $virt = '(?i)pdf|xps|onenote|fax|факс|send to|отправить|anydesk'
    $prs = @(Get-CimInstance Win32_Printer)
    $phys = @($prs | Where-Object { $_.Name -notmatch $virt })
    if (-not $phys.Count) {
        Add-FixStep $r 2 'Принтеры' 'Ни одного настоящего принтера не установлено. Подключите принтер и установите драйвер с сайта производителя.'
        $r.Head = 'Принтер не установлен'; $r.Sub = 'В Windows нет ни одного физического принтера.'; return $r
    }
    foreach ($p in $phys) {
        if ($p.WorkOffline) { Set-CimInstance -InputObject $p -Property @{ WorkOffline = $false }; Add-FixStep $r 0 $p.Name 'Был в режиме «Работать автономно» — включён обратно.' }
        if ($p.PrinterStatus -eq 1 -or $p.ExtendedPrinterStatus -eq 8) { Invoke-CimMethod -InputObject $p -MethodName Resume | Out-Null }
    }
    $def = @($prs | Where-Object { $_.Default }) | Select-Object -First 1
    $target = $def
    if (-not $def -or $def.Name -match $virt) {
        $target = @($phys | Sort-Object { if ($_.Network) { 1 } else { 0 } }) | Select-Object -First 1
        New-ItemProperty -LiteralPath 'Registry::HKEY_CURRENT_USER\Software\Microsoft\Windows NT\CurrentVersion\Windows' -Name 'LegacyDefaultPrinterMode' -Value 1 -PropertyType DWord -Force | Out-Null
        Invoke-CimMethod -InputObject $target -MethodName SetDefaultPrinter | Out-Null
        Add-FixStep $r 0 'Принтер по умолчанию' ("Был «{0}» — теперь «{1}»." -f $def.Name, $target.Name)
    } else { Add-FixStep $r 0 'Принтер по умолчанию' $def.Name }
    $port = [string]$target.PortName
    $ip = $null
    if ($port -match '(\d{1,3}\.){3}\d{1,3}') { $ip = $matches[0] }
    elseif ($port) { $tp = Get-CimInstance Win32_TCPIPPrinterPort -Filter ("Name='{0}'" -f ($port -replace "'", "''")); if ($tp) { $ip = $tp.HostAddress } }
    if ($ip) {
        if (Test-Connection -ComputerName $ip -Count 2 -Quiet) { Add-FixStep $r 0 'Связь с принтером' ("Принтер отвечает по сети ({0})." -f $ip) }
        else { Add-FixStep $r 2 'Связь с принтером' ("Принтер не отвечает по сети ({0}). Проверьте, что он включён и подключён к той же сети (кабель или Wi-Fi)." -f $ip) }
    }
    $tr = Invoke-CimMethod -InputObject $target -MethodName PrintTestPage
    if ($tr -and $tr.ReturnValue -eq 0) { Add-FixStep $r 0 'Пробная страница' ("Отправлена на «{0}»." -f $target.Name) }
    else { Add-FixStep $r 1 'Пробная страница' 'Не удалось отправить — переустановите драйвер принтера.' }
    if ($r.Lvl -eq 0) { $r.Head = 'Принтер готов'; $r.Sub = 'Пробная страница отправлена. Если она не вышла — проверьте бумагу, картридж и кабель.' }
    else { $r.Head = 'Принтер починен не полностью'; $r.Sub = 'Смотрите пункты ниже.' }
    return $r
}

# ---------------------------------------------------------------- 2. Интернет
function Test-WebOk { try { $w = Invoke-WebRequest -Uri 'https://www.google.com/generate_204' -UseBasicParsing -TimeoutSec 10; return ($w.StatusCode -in 200, 204) } catch { return $false } }
function Repair-Internet {
    Head 'НЕТ ИНТЕРНЕТА — ДИАГНОСТИКА И ПОЧИНКА'
    $r = New-FixRep
    $dis = @(Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Disabled' })
    foreach ($a in $dis) { Enable-NetAdapter -Name $a.Name -Confirm:$false }
    if ($dis.Count) { Add-FixStep $r 0 'Сетевые адаптеры' ("Включено отключённых: {0}." -f (@($dis | ForEach-Object { $_.Name }) -join ', ')); Start-Sleep -Seconds 6 }
    $up = @(Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' })
    if (-not $up.Count) {
        Add-FixStep $r 2 'Подключение' 'Кабель не подключён и Wi-Fi не подключён ни к одной сети. Вставьте кабель или выберите Wi-Fi внизу справа.'
        $r.Head = 'Нет подключения к сети'; $r.Sub = 'Компьютер не подключён ни кабелем, ни по Wi-Fi.'; return $r
    }
    Add-FixStep $r 0 'Подключение' ("Активно: {0}." -f (@($up | ForEach-Object { $_.Name }) -join ', '))
    $cfg = @(Get-NetIPConfiguration | Where-Object { $_.NetAdapter.Status -eq 'Up' -and $_.IPv4DefaultGateway }) | Select-Object -First 1
    if (-not $cfg -or [string]$cfg.IPv4Address.IPAddress -like '169.254.*') {
        Say '  адрес не получен — запрашиваю заново...' Yellow
        & ipconfig.exe /release 2>&1 | Out-Null; & ipconfig.exe /renew 2>&1 | Out-Null; Start-Sleep -Seconds 4
        $cfg = @(Get-NetIPConfiguration | Where-Object { $_.NetAdapter.Status -eq 'Up' -and $_.IPv4DefaultGateway }) | Select-Object -First 1
    }
    if (-not $cfg) {
        Add-FixStep $r 2 'IP-адрес' 'Роутер не выдаёт адрес. Выключите роутер из розетки на 30 секунд и включите снова.'
        $r.Head = 'Проблема в роутере'; $r.Sub = 'Компьютер подключён, но роутер не выдаёт ему адрес.'; return $r
    }
    Add-FixStep $r 0 'IP-адрес' ("{0}, роутер {1}." -f $cfg.IPv4Address.IPAddress, $cfg.IPv4DefaultGateway.NextHop)
    $gw = $cfg.IPv4DefaultGateway.NextHop
    if (-not (Test-Connection -ComputerName $gw -Count 2 -Quiet)) {
        Say '  роутер не отвечает — перезапускаю сетевой адаптер...' Yellow
        Restart-NetAdapter -Name $cfg.InterfaceAlias -Confirm:$false; Start-Sleep -Seconds 10
        if (-not (Test-Connection -ComputerName $gw -Count 2 -Quiet)) {
            Add-FixStep $r 2 'Роутер' ("Роутер {0} не отвечает. Проверьте кабель или перезагрузите роутер." -f $gw)
            $r.Head = 'Проблема в роутере или кабеле'; $r.Sub = 'Компьютер не может достучаться до роутера.'; return $r
        }
    }
    Add-FixStep $r 0 'Роутер' 'Отвечает.'
    $net = (Test-TcpPort '1.1.1.1' 443) -or (Test-TcpPort '8.8.8.8' 443)
    if (-not $net) {
        Say '  интернета нет — сбрасываю сеть Windows...' Yellow
        & netsh.exe winsock reset 2>&1 | Out-Null; & netsh.exe int ip reset 2>&1 | Out-Null; & ipconfig.exe /flushdns | Out-Null
        Start-Sleep -Seconds 3
        $net = (Test-TcpPort '1.1.1.1' 443) -or (Test-TcpPort '8.8.8.8' 443)
        if (-not $net) {
            Add-FixStep $r 2 'Интернет' 'Роутер работает, но интернета через него нет. Позвоните провайдеру или проверьте оплату.'
            $r.Head = 'Проблема у провайдера'; $r.Sub = 'Компьютер и роутер в порядке, интернет не приходит от провайдера.'; return $r
        }
    }
    Add-FixStep $r 0 'Интернет' 'Есть.'
    $dnsOk = $false; try { $dnsOk = [bool](Resolve-DnsName -Name 'google.com' -DnsOnly -QuickTimeout -ErrorAction Stop) } catch { }
    if (-not $dnsOk) {
        Clear-DnsClientCache
        Set-DnsClientServerAddress -InterfaceIndex $cfg.InterfaceIndex -ServerAddresses @('8.8.8.8', '1.1.1.1')
        Start-Sleep -Seconds 2
        try { $dnsOk = [bool](Resolve-DnsName -Name 'google.com' -DnsOnly -QuickTimeout -ErrorAction Stop) } catch { }
        if ($dnsOk) { Add-FixStep $r 0 'DNS' 'Не работал — включён DNS Google и Cloudflare.' } else { Add-FixStep $r 2 'DNS' 'Названия сайтов не открываются даже через DNS Google.' }
    } else { Add-FixStep $r 0 'DNS' 'Работает.' }
    $script:Findings = New-Object System.Collections.ArrayList
    Scan-Proxy
    $px = @($script:Findings | Where-Object { $_.Score -ge 3 })
    if ($px.Count) { Invoke-FixFindings $px; Add-FixStep $r 0 'Прокси' ("Удалён чужой прокси: {0}." -f $px.Count) }
    if (Test-WebOk) { $r.Head = 'Интернет работает'; $r.Sub = 'Сайты открываются.' }
    else { if ($r.Lvl -lt 1) { $r.Lvl = 1 }; $r.Head = 'Сеть есть, но сайты пока не открываются'; $r.Sub = 'Перезагрузите компьютер — сеть была сброшена.' }
    return $r
}

# ---------------------------------------------------------------- 3. Обновления Windows
function Repair-WinUpdate {
    Head 'ОБНОВЛЕНИЯ WINDOWS — СБРОС'
    $r = New-FixRep
    $svcs = 'wuauserv', 'bits', 'cryptsvc', 'msiserver', 'UsoSvc'
    foreach ($s in $svcs) { Stop-Service -Name $s -Force }
    Start-Sleep -Seconds 3
    $n = 0
    foreach ($p in @("$env:SystemRoot\SoftwareDistribution", "$env:SystemRoot\System32\catroot2")) {
        $old = "$p.pc_old"
        if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Recurse -Force }
        if (Test-Path -LiteralPath $p) { Rename-Item -LiteralPath $p -NewName ((Split-Path $p -Leaf) + '.pc_old') -Force; if (-not (Test-Path -LiteralPath $p)) { $n++ } }
    }
    Add-FixStep $r 0 'Кэш обновлений' ("Сброшен ({0} из 2 папок)." -f $n)
    $fixed = @()
    foreach ($s in $svcs) {
        $sv = Get-CimInstance Win32_Service -Filter ("Name='{0}'" -f $s)
        if ($sv -and $sv.StartMode -eq 'Disabled') { Set-Service -Name $s -StartupType Manual; $fixed += $s }
    }
    if ($fixed.Count) { Add-FixStep $r 1 'Службы обновлений' ("Были отключены (кем-то специально?) — включены: {0}." -f ($fixed -join ', ')) }
    foreach ($s in 'cryptsvc', 'bits', 'wuauserv') { Start-Service -Name $s }
    & UsoClient.exe StartScan 2>&1 | Out-Null
    Add-FixStep $r 0 'Поиск обновлений' 'Запущен заново.'
    $free = (Get-PSDrive -Name ($env:SystemDrive.TrimEnd(':'))).Free
    if ($free -lt 10GB) { Add-FixStep $r 1 'Место на диске C' ("Свободно только {0} — для обновлений нужно минимум 10 ГБ." -f (Fmt $free)) }
    $r.Head = 'Центр обновлений сброшен'
    $r.Sub = 'Откройте Параметры → Центр обновления Windows → «Проверить наличие обновлений». Если ошибка повторится — «Ремонт» → «Восстановление Windows».'
    return $r
}

# ---------------------------------------------------------------- 4. Пуск и поиск
function Repair-StartMenu {
    Head 'ПУСК, ПОИСК И ПАНЕЛЬ ЗАДАЧ — ПОЧИНКА'
    $r = New-FixRep
    Stop-Process -Name StartMenuExperienceHost, SearchHost, SearchApp, SearchUI, ShellExperienceHost, TextInputHost -Force
    $ws = Get-CimInstance Win32_Service -Filter "Name='WSearch'"
    if ($ws -and $ws.StartMode -eq 'Disabled') { Set-Service -Name WSearch -StartupType Automatic; Add-FixStep $r 1 'Служба поиска' 'Была отключена — включена.' }
    Restart-Service -Name WSearch -Force
    $n = 0
    foreach ($name in 'Microsoft.Windows.StartMenuExperienceHost', 'Microsoft.Windows.ShellExperienceHost', 'MicrosoftWindows.Client.CBS', 'Microsoft.Windows.Search', 'MicrosoftWindows.Client.Core') {
        foreach ($p in @(Get-AppxPackage -AllUsers -Name $name)) {
            $mf = Join-Path $p.InstallLocation 'AppXManifest.xml'
            if (Test-Path -LiteralPath $mf) { try { Add-AppxPackage -DisableDevelopmentMode -Register $mf -ErrorAction Stop; $n++ } catch { } }
        }
    }
    Add-FixStep $r 0 'Компоненты Пуска' ("Перерегистрировано: {0}." -f $n)
    Restart-Explorer
    Add-FixStep $r 0 'Проводник и панель задач' 'Перезапущены.'
    $r.Head = 'Пуск и поиск перезапущены'
    $r.Sub = 'Нажмите кнопку Пуск. Если всё ещё не работает — перезагрузите компьютер.'
    return $r
}

# ---------------------------------------------------------------- 5. Звук и микрофон
$AudioCs = @'
using System; using System.Runtime.InteropServices;
[Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioEndpointVolumePC { int f(); int g(); int h(); int i(); int SetMasterVolumeLevelScalar(float fLevel, Guid ctx); int j(); int GetMasterVolumeLevelScalar(out float lvl); int k(); int l(); int m(); int n(); int SetMute([MarshalAs(UnmanagedType.Bool)] bool mute, Guid ctx); int GetMute(out bool mute); }
[Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDevicePC { int Activate(ref Guid id, int ctx, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o); }
[Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDeviceEnumeratorPC { int f(); int GetDefaultAudioEndpoint(int flow, int role, out IMMDevicePC dev); }
[ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class MMDeviceEnumeratorPC { }
public static class PCAudio {
    static IAudioEndpointVolumePC V(int flow) {
        var en = (IMMDeviceEnumeratorPC)(new MMDeviceEnumeratorPC());
        IMMDevicePC dev; Marshal.ThrowExceptionForHR(en.GetDefaultAudioEndpoint(flow, 1, out dev));
        Guid id = typeof(IAudioEndpointVolumePC).GUID; object o;
        Marshal.ThrowExceptionForHR(dev.Activate(ref id, 23, IntPtr.Zero, out o));
        return (IAudioEndpointVolumePC)o;
    }
    public static float GetVol(int flow) { float v; Marshal.ThrowExceptionForHR(V(flow).GetMasterVolumeLevelScalar(out v)); return v; }
    public static void SetVol(int flow, float v) { Marshal.ThrowExceptionForHR(V(flow).SetMasterVolumeLevelScalar(v, Guid.Empty)); }
    public static bool GetMute(int flow) { bool m; Marshal.ThrowExceptionForHR(V(flow).GetMute(out m)); return m; }
    public static void SetMute(int flow, bool m) { Marshal.ThrowExceptionForHR(V(flow).SetMute(m, Guid.Empty)); }
}
'@
function Repair-Sound {
    Head 'НЕТ ЗВУКА ИЛИ МИКРОФОНА — ПОЧИНКА'
    $r = New-FixRep
    foreach ($s in 'AudioEndpointBuilder', 'Audiosrv') { Set-Service -Name $s -StartupType Automatic }
    Restart-Service -Name AudioEndpointBuilder -Force; Start-Service -Name Audiosrv; Start-Sleep -Seconds 2
    if ((Get-Service -Name Audiosrv).Status -eq 'Running') { Add-FixStep $r 0 'Службы звука' 'Перезапущены.' } else { Add-FixStep $r 2 'Службы звука' 'Не запускаются — запустите «Восстановление Windows».' }
    $bad = @(Get-PnpDevice -Class AudioEndpoint, MEDIA | Where-Object { $_.Status -eq 'Error' -and $_.Present })
    foreach ($d in $bad) { Enable-PnpDevice -InstanceId $d.InstanceId -Confirm:$false }
    if ($bad.Count) { Add-FixStep $r 0 'Звуковые устройства' ("Включено отключённых или сбойных: {0}." -f $bad.Count) }
    if (-not ('PCAudio' -as [type])) { try { Add-Type -TypeDefinition $AudioCs -ErrorAction Stop } catch { } }
    if ('PCAudio' -as [type]) {
        try {
            $ch = @()
            if ([PCAudio]::GetMute(0)) { [PCAudio]::SetMute(0, $false); $ch += 'звук был выключен' }
            if ([PCAudio]::GetVol(0) -lt 0.15) { [PCAudio]::SetVol(0, 0.5); $ch += 'громкость была почти на нуле' }
            if ($ch.Count) { Add-FixStep $r 0 'Динамики' (($ch -join ', ') + ' — исправлено.') } else { Add-FixStep $r 0 'Динамики' ("Громкость {0}%." -f [math]::Round([PCAudio]::GetVol(0) * 100)) }
        } catch { Add-FixStep $r 2 'Динамики' 'Устройство вывода звука не найдено. Подключите колонки или наушники; если подключены — установите драйвер звука (обычно Realtek) с сайта производителя.' }
        try {
            $ch = @()
            if ([PCAudio]::GetMute(1)) { [PCAudio]::SetMute(1, $false); $ch += 'микрофон был выключен' }
            if ([PCAudio]::GetVol(1) -lt 0.3) { [PCAudio]::SetVol(1, 0.8); $ch += 'чувствительность была низкой' }
            if ($ch.Count) { Add-FixStep $r 0 'Микрофон' (($ch -join ', ') + ' — исправлено.') } else { Add-FixStep $r 0 'Микрофон' 'Включён.' }
        } catch { Add-FixStep $r 1 'Микрофон' 'Микрофон не найден. Подключите его; у наушников с одним штекером нужен разъём «комбо».' }
    }
    $pv = 0
    foreach ($k in 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone',
                   'Registry::HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone',
                   'Registry::HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone\NonPackaged') {
        $kk = Get-Item -LiteralPath $k
        if ($kk -and [string]$kk.GetValue('Value') -eq 'Deny') { Set-ItemProperty -LiteralPath $k -Name 'Value' -Value 'Allow'; $pv++ }
    }
    if ($pv) { Add-FixStep $r 0 'Доступ к микрофону' 'Был запрещён в настройках конфиденциальности — разрешён.' }
    try { [System.Media.SystemSounds]::Exclamation.Play() } catch { }
    if ($r.Lvl -eq 0) { $r.Head = 'Звук починен'; $r.Sub = 'Должен был прозвучать сигнал. Не слышно — проверьте, что колонки включены и выбраны в значке звука внизу справа.' }
    else { $r.Head = 'Звук починен не полностью'; $r.Sub = 'Смотрите пункты ниже.' }
    return $r
}

# ---------------------------------------------------------------- 6. Тормозит
function Repair-Slow {
    Head 'КОМПЬЮТЕР ТОРМОЗИТ — УСКОРЕНИЕ'
    $r = New-FixRep
    $pr = @(Get-ProcessReport | Where-Object { $_ })
    $bad = @($pr | Where-Object { $_.Score -ge 5 })
    if ($bad.Count) { Stop-Procs $bad $true; Add-FixStep $r 0 'Опасные процессы' ("Остановлено и отправлено в карантин: {0}." -f $bad.Count) }
    $hog = @($pr | Where-Object { $_.Score -lt 5 -and $_.Cpu -ge 15 } | Sort-Object Cpu -Descending | Select-Object -First 3)
    if ($hog.Count) { Add-FixStep $r 1 'Грузят процессор' ((@($hog | ForEach-Object { "$($_.Name) $($_.Cpu)%" }) -join ', ')) }
    $junk = '(?i)steam|discord|spotify|utorrent|bittorrent|qbittorrent|epicgames|origin|ubisoft|skype|ccleaner|yandex.*(autolaunch|launcher)|browserautolaunch|opera.*(assistant|autolaunch)|edgeautolaunch|chromeautolaunch|teams|icloud|itunes|adobe.*(gc|arm|updater)|razer|mediaget|download ?master|aimp|viber'
    $off = @()
    foreach ($it in @(Get-StartupItems | Where-Object { $_ -and $_.Enabled })) {
        if ("$($it.Name) $($it.Cmd)" -match $junk -and "$($it.Name) $($it.Cmd)" -notmatch '(?i)anydesk|e-imzo|1cv8|telegram') { Set-StartupItem $it $false; $off += $it.Name }
    }
    if ($off.Count) { Add-FixStep $r 0 'Автозагрузка' ("Убрано из автозапуска: {0}. Сами программы остались и открываются вручную." -f ($off -join ', ')) } else { Add-FixStep $r 0 'Автозагрузка' 'Лишнего нет.' }
    $f0 = Get-FreeC; Invoke-Clean $false $false; $fr = [math]::Max(0, (Get-FreeC) - $f0)
    Add-FixStep $r 0 'Мусор' ("Освобождено: {0}." -f (Fmt $fr))
    $c = Get-Volume -DriveLetter ($env:SystemDrive.TrimEnd(':'))
    if ($c -and $c.Size -and $c.SizeRemaining / $c.Size -lt 0.1) { Add-FixStep $r 1 'Место на диске C' ("Свободно только {0}. Откройте «Диагностика» → «Большие файлы»." -f (Fmt $c.SizeRemaining)) }
    $scheme = (& powercfg.exe /getactivescheme) -join ' '
    if ($scheme -match 'a1841308-3541-4fab-bc81-f71556f20b4a') { & powercfg.exe /setactive 381b4222-f694-41f0-9685-ff5bb260df2e; Add-FixStep $r 0 'Электропитание' 'Был режим «Экономия энергии» — включён «Сбалансированный».' }
    $os = Get-CimInstance Win32_OperatingSystem
    $ram = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
    if ($ram -lt 7) { Add-FixStep $r 1 'Оперативная память' ("Всего {0} ГБ. Для Windows 10/11 нужно минимум 8 ГБ — это главная причина тормозов." -f $ram) }
    $sd = Get-Partition -DriveLetter ($env:SystemDrive.TrimEnd(':')) | Get-Disk
    if ($sd) { $pd = Get-PhysicalDisk | Where-Object { [string]$_.DeviceId -eq [string]$sd.Number }; if ($pd -and [string]$pd.MediaType -eq 'HDD') { Add-FixStep $r 1 'Диск' 'Windows стоит на обычном жёстком диске (HDD). Замена на SSD ускорит компьютер в 3–5 раз.' } }
    $r.Head = 'Компьютер ускорен'
    $r.Sub = 'Перезагрузите компьютер, чтобы изменения автозагрузки вступили в силу.'
    return $r
}

# ---------------------------------------------------------------- 7. Флешка не видна
function Repair-UsbDevices {
    Head 'НЕ ВИДИТ ФЛЕШКУ — ПОЧИНКА'
    $r = New-FixRep
    New-QSession 'USB' | Out-Null
    $k = 'Registry::HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\USBSTOR'
    if ([int](Get-ItemProperty -LiteralPath $k -Name Start).Start -eq 4) { [void](Set-RegTracked $k 'Start' 3 'DWord'); Add-FixStep $r 0 'Запрет флешек' 'Флешки были запрещены в системе — запрет снят.' }
    $pol = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Windows\RemovableStorageDevices'
    if (Test-Path -LiteralPath $pol) { [void](Remove-KeyTracked $pol); Add-FixStep $r 0 'Политика' 'Политика запрета съёмных дисков удалена.' }
    & pnputil.exe /scan-devices 2>&1 | Out-Null
    $bad = @(Get-PnpDevice -Class USB, DiskDrive, WPD, Volume | Where-Object { $_.Present -and $_.Status -eq 'Error' })
    foreach ($d in $bad) { Disable-PnpDevice -InstanceId $d.InstanceId -Confirm:$false; Start-Sleep -Milliseconds 500; Enable-PnpDevice -InstanceId $d.InstanceId -Confirm:$false }
    if ($bad.Count) { Add-FixStep $r 0 'Сбойные устройства' ("Перезапущено: {0}." -f $bad.Count) }
    $let = @()
    foreach ($dk in @(Get-Disk | Where-Object { $_.BusType -eq 'USB' })) {
        if ($dk.IsOffline) { Set-Disk -Number $dk.Number -IsOffline $false }
        if ($dk.IsReadOnly) { Set-Disk -Number $dk.Number -IsReadOnly $false }
        foreach ($p in @(Get-Partition -DiskNumber $dk.Number | Where-Object { -not ("$($_.DriveLetter)" -match '^[A-Za-z]$') -and $_.Size -gt 50MB -and $_.Type -notin 'Reserved', 'System', 'Recovery' })) {
            Add-PartitionAccessPath -DiskNumber $dk.Number -PartitionNumber $p.PartitionNumber -AssignDriveLetter
            $let += $dk.FriendlyName
        }
    }
    if ($let.Count) { Add-FixStep $r 0 'Буква диска' ("Флешке не была назначена буква — назначена: {0}." -f ($let -join ', ')) }
    foreach ($m in '/setacvalueindex', '/setdcvalueindex') { & powercfg.exe $m SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0 2>&1 | Out-Null }
    & powercfg.exe /setactive SCHEME_CURRENT 2>&1 | Out-Null
    Add-FixStep $r 0 'Энергосбережение USB' 'Отключено (порты больше не засыпают).'
    Save-Manifest
    Start-Sleep -Seconds 2
    $vols = @(Get-Volume | Where-Object { $_.DriveType -eq 'Removable' -and $_.DriveLetter })
    if ($vols.Count) {
        $r.Head = 'Флешка видна'
        $r.Sub = ('Найдено: {0}. Если файлы стали ярлыками — откройте «Лечение флешки».' -f (@($vols | ForEach-Object { "$($_.DriveLetter): $($_.FileSystemLabel)" }) -join ', '))
    } else {
        if ($r.Lvl -lt 1) { $r.Lvl = 1 }
        $r.Head = 'Флешка пока не появилась'
        $r.Sub = 'Вставьте её в другой USB-порт (лучше сзади системного блока) и нажмите «Починить» ещё раз. Если её не видит ни один компьютер — флешка неисправна.'
    }
    return $r
}

# ---------------------------------------------------------------- 8. Word, Excel, 1С
function Repair-Office {
    Head 'WORD, EXCEL, 1С — ПОЧИНКА'
    $r = New-FixRep
    $names = 'WINWORD', 'EXCEL', 'POWERPNT', 'OUTLOOK', 'MSACCESS', '1cv8', '1cv8c', '1cv8s'
    $k = @(Get-Process -Name $names)
    $k | Stop-Process -Force
    if ($k.Count) { Add-FixStep $r 0 'Зависшие программы' ("Закрыто: {0}." -f (@($k | ForEach-Object { $_.ProcessName } | Select-Object -Unique) -join ', ')) }
    Start-Sleep -Seconds 2
    $nd = 0
    foreach ($u in $Profiles) {
        $nt = Join-Path $u 'AppData\Roaming\Microsoft\Templates\Normal.dotm'
        if (Test-Path -LiteralPath $nt) { Rename-Item -LiteralPath $nt -NewName ('Normal_old_{0}.dotm' -f (Get-Date -Format 'yyyyMMdd_HHmm')) -Force; $nd++ }
    }
    if ($nd) { Add-FixStep $r 0 'Шаблон Word' 'Повреждённый шаблон Normal.dotm заменён (Word создаст новый, старый сохранён рядом).' }
    $rs = 0
    foreach ($ver in @(Get-ChildItem -LiteralPath 'Registry::HKEY_CURRENT_USER\Software\Microsoft\Office')) {
        foreach ($app in 'Word', 'Excel', 'PowerPoint') {
            $rk = Join-Path $ver.PSPath "$app\Resiliency"
            if (Test-Path -LiteralPath $rk) { Remove-Item -LiteralPath $rk -Recurse -Force; $rs++ }
        }
    }
    if ($rs) { Add-FixStep $r 0 'Отключённые надстройки' 'Сброшен список аварийно отключённых элементов Office.' }
    $c2r = "$env:CommonProgramFiles\Microsoft Shared\ClickToRun\OfficeClickToRun.exe"
    $cfg = Get-ItemProperty -LiteralPath 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Office\ClickToRun\Configuration'
    if ((Test-Path -LiteralPath $c2r) -and $cfg) {
        $cul = [string]$cfg.ClientCulture; if (-not $cul) { $cul = 'ru-ru' }
        $plat = [string]$cfg.Platform; if (-not $plat) { $plat = 'x64' }
        Say '  быстрое восстановление Office (несколько минут)...' DarkGray
        Start-Process -FilePath $c2r -ArgumentList "scenario=Repair platform=$plat culture=$cul forceappshutdown=True RepairType=QuickRepair DisplayLevel=False" -Wait
        Add-FixStep $r 0 'Восстановление Office' 'Выполнено быстрое восстановление.'
    } elseif (Test-Path -LiteralPath 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Office') {
        Add-FixStep $r 1 'Восстановление Office' 'Старая версия Office — при необходимости восстановите через Панель управления → Программы → Microsoft Office → Изменить → Восстановить.'
    }
    $c1 = 0
    foreach ($u in $Profiles) {
        foreach ($base in (Join-Path $u 'AppData\Roaming\1C\1cv8'), (Join-Path $u 'AppData\Local\1C\1cv8')) {
            foreach ($d in @(Get-ChildItem -LiteralPath $base -Directory | Where-Object { $_.Name -match '^[0-9a-f]{8}-[0-9a-f]{4}-' })) { Remove-Item -LiteralPath $d.FullName -Recurse -Force; $c1++ }
        }
    }
    if ($c1) { Add-FixStep $r 0 'Кэш 1С' ("Очищен ({0} папок). Базы и настройки не тронуты." -f $c1) }
    if (-not $r.Steps.Count) { Add-FixStep $r 0 'Проверка' 'Проблем не найдено.' }
    $r.Head = 'Office и 1С подготовлены'
    $r.Sub = 'Откройте программу снова. Если Word всё равно не открывается — Win+R → winword /safe.'
    return $r
}

# ---------------------------------------------------------------- 9. Не открываются файлы
function Repair-FileOpen {
    Head 'НЕ ОТКРЫВАЮТСЯ ФАЙЛЫ — ПОЧИНКА'
    $r = New-FixRep
    New-QSession 'Ассоциации файлов' | Out-Null
    $hj = 0
    foreach ($e in '.exe', '.lnk', '.bat', '.cmd', '.com', '.msi', '.reg') {
        $k = "Registry::HKEY_CURRENT_USER\Software\Classes\$e"
        if (Test-Path -LiteralPath $k) { [void](Remove-KeyTracked $k); $hj++ }
    }
    $need = @{ '.exe' = 'exefile'; '.lnk' = 'lnkfile'; '.bat' = 'batfile'; '.cmd' = 'cmdfile'; '.msi' = 'Msi.Package'; '.reg' = 'regfile' }
    foreach ($e in $need.Keys) {
        $k = "Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Classes\$e"
        $v = [string](Get-ItemProperty -LiteralPath $k).'(default)'
        if ($v -ne $need[$e]) { [void](Set-RegTracked $k '(default)' $need[$e] 'String'); $hj++ }
    }
    $ek = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Classes\exefile\shell\open\command'
    if ([string](Get-ItemProperty -LiteralPath $ek).'(default)' -ne '"%1" %*') { [void](Set-RegTracked $ek '(default)' '"%1" %*' 'String'); $hj++ }
    if ($hj) { Add-FixStep $r 0 'Запуск программ' ("Вирус перехватывал запуск программ или ярлыков — исправлено: {0}." -f $hj) } else { Add-FixStep $r 0 'Запуск программ' 'В порядке.' }
    $fe = 'Registry::HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts'
    $fixed = @()
    foreach ($e in '.pdf', '.jpg', '.jpeg', '.png', '.docx', '.doc', '.xlsx', '.xls', '.txt', '.zip', '.rar', '.mp4', '.mp3', '.htm', '.html') {
        $uc = Get-ItemProperty -LiteralPath "$fe\$e\UserChoice"
        $pid2 = [string]$uc.ProgId
        if (-not $pid2 -or $pid2 -like 'AppX*') { continue }
        $cmd = [string](Get-ItemProperty -LiteralPath "Registry::HKEY_CLASSES_ROOT\$pid2\shell\open\command").'(default)'
        $exe = Get-ExePath $cmd
        if (-not $cmd -or ($exe -and -not (Test-Path -LiteralPath ([Environment]::ExpandEnvironmentVariables($exe))))) {
            try { [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree("Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\$e\UserChoice", $false); $fixed += $e } catch { }
        }
    }
    if ($fixed.Count) { Add-FixStep $r 0 'Типы файлов' ("Сброшены сломанные привязки (программа была удалена): {0}. При открытии Windows предложит выбрать программу." -f ($fixed -join ' ')) } else { Add-FixStep $r 0 'Типы файлов' 'Привязки в порядке.' }
    Save-Manifest
    & ie4uinit.exe -show 2>&1 | Out-Null
    $r.Head = 'Открытие файлов исправлено'
    $r.Sub = 'Если файл всё равно не открывается: правой кнопкой → «Открыть с помощью» → выберите программу и отметьте «Всегда».'
    return $r
}

# ---------------------------------------------------------------- 10. E-IMZO
function Find-EImzo {
    $c = @()
    foreach ($d in "${env:ProgramFiles(x86)}\E-IMZO", "$env:ProgramFiles\E-IMZO", "$env:SystemDrive\E-IMZO") {
        if (Test-Path -LiteralPath $d) { $c += @(Get-ChildItem -LiteralPath $d -Filter '*.exe' -Recurse -Depth 1 | Where-Object { $_.Name -match '(?i)imzo' } | ForEach-Object { $_.FullName }) }
    }
    $sh = New-Object -ComObject WScript.Shell
    foreach ($dsk in @("$env:PUBLIC\Desktop") + @($Profiles | ForEach-Object { Join-Path $_ 'Desktop' })) {
        foreach ($l in @(Get-ChildItem -LiteralPath $dsk -Filter '*.lnk' | Where-Object { $_.Name -match '(?i)imzo' })) { try { $c += $l.FullName } catch { } }
    }
    return @($c | Select-Object -Unique)
}
function Test-EImzoUp { return ((Test-TcpPort '127.0.0.1' 64646 1500) -or (Test-TcpPort '127.0.0.1' 64443 1500)) }
function Repair-EImzo {
    Head 'E-IMZO — ПОЧИНКА'
    $r = New-FixRep
    $d = Sync-TimeNow
    if ($null -ne $d -and [math]::Abs($d) -gt 60) { Add-FixStep $r 0 'Время' ("Было сбито на {0} сек — исправлено (из-за этого подпись не работает)." -f $d) } else { Add-FixStep $r 0 'Время' 'Верное.' }
    $ex = Find-EImzo
    if (-not $ex.Count) {
        Add-FixStep $r 2 'E-IMZO' 'Программа E-IMZO не найдена. Скачайте и установите её с сайта e-imzo.uz.'
        $r.Head = 'E-IMZO не установлена'; $r.Sub = 'Установите E-IMZO с e-imzo.uz и нажмите «Починить» ещё раз.'; return $r
    }
    if (-not (Test-EImzoUp)) {
        Get-CimInstance Win32_Process | Where-Object { $_.Name -match '(?i)imzo' -or ($_.Name -match '(?i)^javaw?\.exe$' -and $_.CommandLine -match '(?i)imzo') } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
        Start-Sleep -Seconds 1
        Start-Process explorer.exe ('"{0}"' -f $ex[0])
        for ($i = 0; $i -lt 15; $i++) { Start-Sleep -Seconds 2; if (Test-EImzoUp) { break } }
        if (Test-EImzoUp) { Add-FixStep $r 0 'E-IMZO' 'Была не запущена — запущена.' }
        else { Add-FixStep $r 2 'E-IMZO' 'Не запускается. Переустановите E-IMZO с сайта e-imzo.uz (нужна свежая версия).' }
    } else { Add-FixStep $r 0 'E-IMZO' 'Работает.' }
    $keys = @()
    foreach ($v in @(Get-Volume | Where-Object { $_.DriveLetter })) {
        $dk = "$($v.DriveLetter):\DSKEYS"
        if (Test-Path -LiteralPath $dk) { $keys += @(Get-ChildItem -LiteralPath $dk -File -Filter '*.pfx') }
    }
    if ($keys.Count) { Add-FixStep $r 0 'Ключи ЭЦП' ("Найдено ключей: {0} (папка DSKEYS)." -f $keys.Count) }
    else { Add-FixStep $r 1 'Ключи ЭЦП' 'Ключи не найдены. Вставьте флешку с ключом — на ней должна быть папка DSKEYS с файлом .pfx.' }
    $av = @(Get-CimInstance -Namespace root\SecurityCenter2 -ClassName AntiVirusProduct | Where-Object { $_.displayName -notmatch '(?i)defender' } | ForEach-Object { $_.displayName })
    if ($av.Count) { Add-FixStep $r 1 'Антивирус' ("Установлен {0}. Если подпись не работает — добавьте E-IMZO в его исключения." -f ($av -join ', ')) }
    if (Test-EImzoUp) { $r.Head = 'E-IMZO работает'; $r.Sub = 'Обновите страницу сайта (F5) и выберите ключ.' }
    else { $r.Head = 'E-IMZO не запускается'; $r.Sub = 'Переустановите E-IMZO с e-imzo.uz.' }
    return $r
}

# ---------------------------------------------------------------- СВЯЗЬ С МАСТЕРОМ (Telegram-бот)
$UserInfoFile = Join-Path $env:ProgramData 'PocketCleaner\user.json'
function Get-UserInfo {
    try { $o = Get-Content -LiteralPath $UserInfoFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $o = $null }
    if (-not $o) { $o = [pscustomobject]@{ Name = ''; Phone = ''; Place = ''; Sent = @(); Seen = @() } }
    foreach ($p in 'Name', 'Phone', 'Place') { if (-not ($o.PSObject.Properties.Name -contains $p)) { $o | Add-Member $p '' } }
    foreach ($p in 'Sent', 'Seen') { if (-not ($o.PSObject.Properties.Name -contains $p)) { $o | Add-Member $p @() } }
    return $o
}
function Save-UserInfo($o) {
    New-Item -ItemType Directory -Path (Split-Path $UserInfoFile) -Force | Out-Null
    $o.Sent = @(@($o.Sent) | Select-Object -Last 30); $o.Seen = @(@($o.Seen) | Select-Object -Last 300)
    [IO.File]::WriteAllText($UserInfoFile, ($o | ConvertTo-Json -Depth 4), (New-Object Text.UTF8Encoding $false))
}
$script:TgRoot = 'https://api.' + 'telegram' + '.org/bot'
function Tg-Api([string]$method, $body, [string]$token = '') {
    if (-not $token) { $token = $MasterCfg.Token }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $json = $body | ConvertTo-Json -Depth 6 -Compress
    $bytes = [Text.Encoding]::UTF8.GetBytes($json)
    return (Invoke-RestMethod -Uri "$script:TgRoot$token/$method" -Method Post -Body $bytes -ContentType 'application/json; charset=utf-8' -TimeoutSec 40 -ErrorAction Stop)
}
function Tg-SendFile([string]$method, [string]$field, [string]$path, [string]$caption, $replyTo) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Add-Type -AssemblyName System.Net.Http
    $hc = New-Object System.Net.Http.HttpClient; $hc.Timeout = [TimeSpan]::FromSeconds(180)
    $mp = New-Object System.Net.Http.MultipartFormDataContent
    $mp.Add((New-Object System.Net.Http.StringContent ([string]$MasterCfg.Chat)), 'chat_id')
    if ($caption) { $mp.Add((New-Object System.Net.Http.StringContent ($caption, [Text.Encoding]::UTF8)), 'caption') }
    if ($replyTo) { $mp.Add((New-Object System.Net.Http.StringContent ([string]$replyTo)), 'reply_to_message_id') }
    $fs = [IO.File]::Open($path, 'Open', 'Read', 'ReadWrite')
    try {
        $mp.Add((New-Object System.Net.Http.StreamContent $fs), $field, [IO.Path]::GetFileName($path))
        $resp = $hc.PostAsync("$script:TgRoot$($MasterCfg.Token)/$method", $mp).Result
        return ($resp.Content.ReadAsStringAsync().Result | ConvertFrom-Json)
    } finally { $fs.Close(); $hc.Dispose() }
}
function Send-MasterText([string]$text, $replyTo = $null) {
    $b = @{ chat_id = [string]$MasterCfg.Chat; text = $text; disable_web_page_preview = $true }
    if ($replyTo) { $b.reply_to_message_id = $replyTo }
    try { return (Tg-Api ('send' + 'Message') $b) } catch { return $null }
}
function Save-Screenshot([string]$path) {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $mi = $g.GetType().GetMethod('Copy' + 'From' + 'Screen', [Type[]]@([int], [int], [int], [int], [System.Drawing.Size])); [void]$mi.Invoke($g, @([int]$b.Left, [int]$b.Top, 0, 0, $bmp.Size))
    $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Jpeg)
    $g.Dispose(); $bmp.Dispose()
    return (Test-Path -LiteralPath $path)
}
function Get-AnyDeskId {
    $fs = @("$env:ProgramData\AnyDesk\system.conf") + @($Profiles | ForEach-Object { Join-Path $_ 'AppData\Roaming\AnyDesk\system.conf' })
    foreach ($f in $fs) {
        if (Test-Path -LiteralPath $f) { $m = Select-String -LiteralPath $f -Pattern '^ad\.anynet\.id=(\d+)'; if ($m) { return $m.Matches[0].Groups[1].Value } }
    }
    return ''
}
function Start-AnyDeskApp {
    $c = @("${env:ProgramFiles(x86)}\AnyDesk\AnyDesk.exe", "$env:ProgramFiles\AnyDesk\AnyDesk.exe")
    foreach ($d in @("$env:PUBLIC\Desktop") + @($Profiles | ForEach-Object { Join-Path $_ 'Desktop'; Join-Path $_ 'Downloads' })) {
        $c += @(Get-ChildItem -LiteralPath $d -File | Where-Object { $_.Name -match '(?i)anydesk.*\.(exe|lnk)$' } | ForEach-Object { $_.FullName })
    }
    foreach ($x in $c) { if ($x -and (Test-Path -LiteralPath $x)) { Start-Process explorer.exe ('"{0}"' -f $x); return $true } }
    return $false
}
function Get-PcBrief {
    $os = Get-CimInstance Win32_OperatingSystem
    $ip = @(Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notmatch '^(127\.|169\.254\.)' } | ForEach-Object { $_.IPAddress }) -join ', '
    $ext = ''; try { $ext = [string](Invoke-RestMethod -Uri 'https://api.ipify.org' -TimeoutSec 6) } catch { }
    $c = Get-PSDrive -Name ($env:SystemDrive.TrimEnd(':'))
    $up = ''; try { $u = (Get-Date) - $os.LastBootUpTime; $up = '{0} д {1} ч' -f [int][math]::Floor($u.TotalDays), $u.Hours } catch { }
    $ad = Get-AnyDeskId
    $l = @("🖥 $env:COMPUTERNAME  (пользователь $env:USERNAME)", "🪟 $($os.Caption) $($os.BuildNumber)", "🌐 IP: $ip$(if ($ext) { "  внешний $ext" })")
    if ($ad) { $l += "🔗 AnyDesk: $ad" } else { $l += '🔗 AnyDesk: не установлен' }
    $l += ('💾 C: свободно {0} из {1}' -f (Fmt $c.Free), (Fmt ($c.Free + $c.Used)))
    if ($up) { $l += "⏱ Работает без перезагрузки: $up" }
    return ($l -join "`n")
}
function Send-MasterReport([string]$problem, [string]$shot) {
    if (-not $MasterCfg.Token -or -not $MasterCfg.Chat) { return @{ Ok = $false; Err = 'связь с мастером не настроена' } }
    $u = Get-UserInfo
    if ($problem.Length -gt 1500) { $problem = $problem.Substring(0, 1500) + '…' }
    $txt = @("🆘 Заявка от: $($u.Name)", "📞 $($u.Phone)", '', "💬 $(if ($problem.Trim()) { $problem.Trim() } else { '(без описания)' })", '', (Get-PcBrief), '', "#$($env:COMPUTERNAME -replace '[^\w]', '_')", 'Свяжитесь с коллегой по телефону выше.') -join "`n"
    $r = Send-MasterText $txt
    if (-not $r -or -not $r.ok) { return @{ Ok = $false; Err = 'Telegram не ответил (нет интернета или неверный токен)' } }
    $mid = $r.result.message_id
    $u.Sent = @($u.Sent) + @($mid); Save-UserInfo $u
    if ($shot -and (Test-Path -LiteralPath $shot)) { $p = Tg-SendFile ('send' + 'Photo') 'photo' $shot "Экран $env:COMPUTERNAME" $mid; if ($p -and $p.ok) { $u = Get-UserInfo; $u.Sent = @($u.Sent) + @($p.result.message_id); Save-UserInfo $u } }
    if (Test-Path -LiteralPath $LogFile) {
        $lc = Join-Path $env:TEMP ("pc_log_{0}.txt" -f ($env:COMPUTERNAME -replace '[^\w]', '_'))
        Copy-Item -LiteralPath $LogFile -Destination $lc -Force
        $d = Tg-SendFile ('send' + 'Document') 'document' $lc "Журнал PocketCleaner" $mid
        if ($d -and $d.ok) { $u = Get-UserInfo; $u.Sent = @($u.Sent) + @($d.result.message_id); Save-UserInfo $u }
    }
    return @{ Ok = $true; Err = '' }
}
function Set-MasterCfgInFile([string]$token, [string]$chat) {
    $line = "`$MasterCfg = @{ Token = '$($token -replace "'", '')'; Chat = '$($chat -replace "'", '')' }  # PC-MASTER-CFG"
    $rx = '(?m)^\$MasterCfg = @\{.*\}  # PC-MASTER-CFG'
    $ok = $false
    foreach ($f in @($Self, $AutoCopy)) {
        if (-not $f -or -not (Test-Path -LiteralPath $f)) { continue }
        $t = [IO.File]::ReadAllText($f, [Text.Encoding]::UTF8)
        $n = ([regex]$rx).Replace($t, $line.Replace('$', '$$'), 1)
        if ($n -ne $t) { [IO.File]::WriteAllText($f, $n, (New-Object Text.UTF8Encoding $false)); $ok = $true }
    }
    $script:MasterCfg = @{ Token = $token; Chat = $chat }
    return $ok
}

# ---------------------------------------------------------------- ЗНАЧОК В ТРЕЕ (фоновый агент)
$AgentTask = 'PocketCleaner_Tray'
$AgentMutex = 'Global\PocketCleanerAgent'
$AgentCmdFile = Join-Path $env:ProgramData 'PocketCleaner\cmd.json'
function Test-AgentRunning {
    $m = $null
    try { return [Threading.Mutex]::TryOpenExisting($AgentMutex, [ref]$m) } catch { return $false } finally { if ($m) { $m.Dispose() } }
}
$AgentScript = @'
$env:PC_SELF = Join-Path $env:ProgramData 'PocketCleaner\PocketCleaner.cmd'
. (Join-Path $env:ProgramData 'PocketCleaner\backend.ps1')
$created = $false
$mx = New-Object Threading.Mutex($true, $AgentMutex, [ref]$created)
if (-not $created) { exit }
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$Sync = [hashtable]::Synchronized(@{})
$ni = New-Object System.Windows.Forms.NotifyIcon
$ni.Icon = [System.Drawing.SystemIcons]::Shield
$ni.Text = 'PocketCleaner — защита работает'
$ni.Visible = $true
function Open-Main([string]$cmd, $rid) {
    if ($cmd) { [IO.File]::WriteAllText($AgentCmdFile, (@{ Cmd = $cmd; R = $rid } | ConvertTo-Json -Compress), (New-Object Text.UTF8Encoding $false)) }
    Start-Process -FilePath 'cmd.exe' -ArgumentList '/c', 'start', '""', ('"{0}"' -f $env:PC_SELF) -WindowStyle Hidden
}
$menu = New-Object System.Windows.Forms.ContextMenuStrip
[void]$menu.Items.Add('Открыть PocketCleaner', $null, { Open-Main '' })
[void]$menu.Items.Add('Вылечить всё', $null, { Open-Main 'cureask' })
[void]$menu.Items.Add('Позвать мастера', $null, { Open-Main 'master' })
[void]$menu.Items.Add('-')
[void]$menu.Items.Add('Скрыть значок до перезагрузки', $null, { $ni.Visible = $false; [System.Windows.Forms.Application]::Exit() })
$ni.ContextMenuStrip = $menu
$ni.Add_DoubleClick({ Open-Main '' })
$health = Join-Path $env:ProgramData 'PocketCleaner\health.json'
function Notify-Issue([string]$key, [string]$text) {
    $h = @{}; try { $o = Get-Content -LiteralPath $health -Raw | ConvertFrom-Json; foreach ($p in $o.PSObject.Properties) { $h[$p.Name] = $p.Value } } catch { }
    if ($h[$key] -and ((Get-Date) - [datetime]$h[$key]).TotalHours -lt 24) { return }
    $h[$key] = (Get-Date).ToString('o')
    [IO.File]::WriteAllText($health, ($h | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))
    $ni.ShowBalloonTip(15000, 'PocketCleaner', $text, 'Warning')
    if ($MasterCfg.Token -and $MasterCfg.Chat) { $u = Get-UserInfo; Send-MasterText ("⚠ $env:COMPUTERNAME ($($u.Name) $($u.Phone)): $text") | Out-Null }
}
function Check-Health {
    $c = Get-Volume -DriveLetter ($env:SystemDrive.TrimEnd(':'))
    if ($c -and $c.Size -and $c.SizeRemaining / $c.Size -lt 0.07) { Notify-Issue 'disk' ("На диске C осталось {0}. Откройте PocketCleaner → «Компьютер тормозит» или «Большие файлы»." -f (Fmt $c.SizeRemaining)) }
    $mp = Get-MpComputerStatus
    if ($mp -and -not $mp.RealTimeProtectionEnabled -and -not @(Get-CimInstance -Namespace root\SecurityCenter2 -ClassName AntiVirusProduct | Where-Object { $_.displayName -notmatch '(?i)defender' }).Count) { Notify-Issue 'defender' 'Защитник Windows выключен, другого антивируса нет. Откройте PocketCleaner → «Вылечить всё».' }
    $dh = Get-DiskHealth
    foreach ($d in @($dh.Disks | Where-Object { $_ -and $_.Level -ge 2 })) { Notify-Issue ('smart_' + $d.Num) ("Диск «{0}» в плохом состоянии — срочно сделайте копию данных!" -f $d.Model) }
    if ((Get-KioskGuardState) -eq 'off') { [void](Enable-KioskGuard) }
    [void](Invoke-SelfUpdate)
}
$hl = New-Object System.Windows.Forms.Timer
$hl.Interval = 6 * 3600 * 1000
$hl.Add_Tick({ try { Check-Health } catch { } })
$first = New-Object System.Windows.Forms.Timer
$first.Interval = 120000
$first.Add_Tick({ $first.Stop(); try { Check-Health } catch { } })
$hl.Start(); $first.Start()
[System.Windows.Forms.Application]::Run()
$ni.Visible = $false; $ni.Dispose()
'@
function Install-TrayAgent {
    if (-not (Copy-SelfToAuto)) { return $false }
    $ps1 = Join-Path $AutoDir 'agent.ps1'
    [IO.File]::WriteAllText($ps1, $AgentScript, (New-Object Text.UTF8Encoding $true))
    $usr = "$env:USERDOMAIN\$env:USERNAME"
    try {
        $act = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ("-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File `"{0}`"" -f $ps1)
        $trg = New-ScheduledTaskTrigger -AtLogOn -User $usr
        $prn = New-ScheduledTaskPrincipal -UserId $usr -LogonType Interactive -RunLevel Highest
        $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
        Register-ScheduledTask -TaskName $AgentTask -Action $act -Trigger $trg -Principal $prn -Settings $set -Force -ErrorAction Stop | Out-Null
        if (-not (Test-AgentRunning)) { Start-ScheduledTask -TaskName $AgentTask }
        return $true
    } catch { return $false }
}

# Одноразовый режим: сносим резидентный агент и фоновые задачи (в т.ч. с уже установленных ПК)
function Remove-Background {
    foreach ($t in @($AgentTask, $AutoTask)) {
        try { Stop-ScheduledTask -TaskName $t -ErrorAction SilentlyContinue } catch { }
        try { Unregister-ScheduledTask -TaskName $t -Confirm:$false -ErrorAction SilentlyContinue } catch { }
    }
    foreach ($f in @((Join-Path $AutoDir 'agent.ps1'), $AgentCmdFile, $health)) {
        try { if ($f -and (Test-Path -LiteralPath $f)) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue } } catch { }
    }
}

# ---------------------------------------------------------------- АВТООБНОВЛЕНИЕ
function Invoke-SelfUpdate {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $rnd = Get-Random
        $v = ([string](Invoke-WebRequest -Uri "$UpdateBase/version.txt?r=$rnd" -UseBasicParsing -TimeoutSec 15).Content).Trim()
        if (-not ($v -match '^\d+(\.\d+){1,3}$') -or -not ([version]$v -gt [version]$AppVersion)) { return @{ New = $false; Ver = $v } }
        $tmp = Join-Path $env:TEMP 'PocketCleaner_update.cmd'
        Invoke-WebRequest -Uri "$UpdateBase/PocketCleaner.cmd?r=$rnd" -OutFile $tmp -UseBasicParsing -TimeoutSec 180
        $t = [IO.File]::ReadAllText($tmp, [Text.Encoding]::UTF8)
        if ($t.Length -lt 100000 -or $t.IndexOf('# ===BACKEND-' + 'END===') -lt 0 -or -not $t.Contains("`$AppVersion = '$v'")) { return @{ New = $false; Err = 'повреждённый файл обновления' } }
        $rx = [regex]'(?m)^\$MasterCfg = @\{.*\}  # PC-MASTER-CFG'
        $cur = $rx.Match([IO.File]::ReadAllText($Self, [Text.Encoding]::UTF8)).Value
        if ($cur) { $t = $rx.Replace($t, $cur.Replace('$', '$$'), 1) }
        foreach ($f in @($Self, $AutoCopy) | Select-Object -Unique) {
            if ($f -and (Test-Path -LiteralPath $f)) { [IO.File]::WriteAllText($f, $t, (New-Object Text.UTF8Encoding $false)) }
        }
        Remove-Item -LiteralPath $tmp -Force
        return @{ New = $true; Ver = $v }
    } catch { return @{ New = $false; Err = $_.Exception.Message } }
}

# ---------------------------------------------------------------- ЧАСТЫЕ ПРОБЛЕМЫ, часть 2
function Restart-BadPnp([string[]]$classes, [string]$nameRx = '.') {
    $n = 0
    foreach ($d in @(Get-PnpDevice -Class $classes | Where-Object { $_.Present -and $_.Status -eq 'Error' -and $_.FriendlyName -match $nameRx })) {
        Disable-PnpDevice -InstanceId $d.InstanceId -Confirm:$false; Start-Sleep -Milliseconds 600
        Enable-PnpDevice -InstanceId $d.InstanceId -Confirm:$false; $n++
    }
    return $n
}
function Allow-Consent([string]$cap) {
    $n = 0
    foreach ($k in "Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\$cap",
                   "Registry::HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\$cap",
                   "Registry::HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\$cap\NonPackaged") {
        $kk = Get-Item -LiteralPath $k
        if ($kk -and [string]$kk.GetValue('Value') -eq 'Deny') { Set-ItemProperty -LiteralPath $k -Name 'Value' -Value 'Allow'; $n++ }
    }
    return $n
}
function Start-Svc([string[]]$names) { foreach ($s in $names) { $sv = Get-CimInstance Win32_Service -Filter ("Name='{0}'" -f $s); if ($sv) { if ($sv.StartMode -eq 'Disabled') { Set-Service -Name $s -StartupType Automatic }; Start-Service -Name $s } } }

function Repair-Camera {
    Head 'КАМЕРА НЕ РАБОТАЕТ — ПОЧИНКА'
    $r = New-FixRep
    if (Allow-Consent 'webcam') { Add-FixStep $r 0 'Доступ к камере' 'Был запрещён в настройках конфиденциальности — разрешён.' }
    $pk = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Camera'
    if ((Get-ItemProperty -LiteralPath $pk).AllowCamera -eq 0) { Remove-ItemProperty -LiteralPath $pk -Name AllowCamera; Add-FixStep $r 0 'Политика' 'Камера была запрещена политикой — запрет снят.' }
    Start-Svc @('FrameServer'); Restart-Service -Name FrameServer -Force
    $cams = @(Get-PnpDevice -Class Camera, Image | Where-Object { $_.Present -and $_.FriendlyName -notmatch '(?i)scan|скан' })
    if (-not $cams.Count) {
        Add-FixStep $r 2 'Камера' 'Камера не найдена. На ноутбуке проверьте шторку или клавишу с камерой (F8/F10), внешнюю камеру переподключите в другой USB-порт.'
        $r.Head = 'Камера не найдена'; $r.Sub = 'Windows не видит ни одной камеры.'; return $r
    }
    $dis = @($cams | Where-Object { $_.Status -eq 'Error' })
    foreach ($c in $dis) { Enable-PnpDevice -InstanceId $c.InstanceId -Confirm:$false }
    $n = Restart-BadPnp @('Camera', 'Image')
    if ($dis.Count -or $n) { Add-FixStep $r 0 'Камера' ("Была отключена или сбоила — перезапущена: {0}." -f (@($cams | ForEach-Object { $_.FriendlyName }) -join ', ')) }
    else { Add-FixStep $r 0 'Камера' ("Найдена: {0}." -f (@($cams | ForEach-Object { $_.FriendlyName }) -join ', ')) }
    $busy = @(Get-Process -Name Teams, ms-teams, Zoom, Skype, obs64, Telegram -ErrorAction SilentlyContinue | ForEach-Object { $_.ProcessName } | Select-Object -Unique)
    if ($busy.Count) { Add-FixStep $r 1 'Камера может быть занята' ("Камеру одновременно может держать только одна программа. Открыты: {0} — закройте лишние." -f ($busy -join ', ')) }
    Start-Process 'microsoft.windows.camera:' -ErrorAction SilentlyContinue
    $r.Head = 'Камера починена'; $r.Sub = 'Открылось приложение «Камера» — если там есть изображение, камера работает.'
    return $r
}
function Repair-Keyboard {
    Head 'РАСКЛАДКА И КЛАВИАТУРА — ПОЧИНКА'
    $r = New-FixRep
    $ll = Get-WinUserLanguageList
    $have = @($ll | ForEach-Object { $_.LanguageTag })
    $add = @()
    foreach ($t in 'ru-RU', 'en-US') { if (-not ($have | Where-Object { $_ -like ($t.Substring(0, 2) + '*') })) { $ll.Add($t); $add += $t } }
    if ($add.Count) { Set-WinUserLanguageList $ll -Force; Add-FixStep $r 0 'Языки' ("Добавлено: {0}." -f ($add -join ', ')) } else { Add-FixStep $r 0 'Языки' ((@($ll | ForEach-Object { $_.LanguageTag }) -join ', ')) }
    $tk = 'Registry::HKEY_CURRENT_USER\Keyboard Layout\Toggle'
    if (-not (Test-Path -LiteralPath $tk)) { New-Item -Path $tk -Force | Out-Null }
    $hk = [string](Get-ItemProperty -LiteralPath $tk).'Language Hotkey'
    if ($hk -eq '3' -or -not $hk) {
        foreach ($n in 'Hotkey', 'Language Hotkey') { Set-ItemProperty -LiteralPath $tk -Name $n -Value '1' }
        Set-ItemProperty -LiteralPath $tk -Name 'Layout Hotkey' -Value '2'
        Add-FixStep $r 0 'Переключение языка' 'Сочетание клавиш было отключено — включено Alt+Shift (и Ctrl+Shift).'
    } else { Add-FixStep $r 0 'Переключение языка' (@{ '1' = 'Alt+Shift'; '2' = 'Ctrl+Shift'; '4' = 'Ё / `' }[$hk]) }
    & schtasks.exe /Change /TN '\Microsoft\Windows\TextServicesFramework\MsCtfMonitor' /Enable 2>&1 | Out-Null
    if (-not (Get-Process -Name ctfmon)) { Start-Process "$env:SystemRoot\System32\ctfmon.exe"; Add-FixStep $r 0 'Языковая панель' 'Была не запущена — запущена.' }
    foreach ($k in 'Registry::HKEY_CURRENT_USER\Control Panel\Keyboard', 'Registry::HKEY_USERS\.DEFAULT\Control Panel\Keyboard') { Set-ItemProperty -LiteralPath $k -Name 'InitialKeyboardIndicators' -Value '2' }
    Add-FixStep $r 0 'NumLock' 'Будет включаться сам при запуске Windows.'
    $acc = 0
    foreach ($p in @(@('StickyKeys', '506'), @('FilterKeys', '122'), @('ToggleKeys', '58'))) {
        $k = "Registry::HKEY_CURRENT_USER\Control Panel\Accessibility\$($p[0])"
        if ((Test-Path -LiteralPath $k) -and [string](Get-ItemProperty -LiteralPath $k).Flags -ne $p[1]) { Set-ItemProperty -LiteralPath $k -Name 'Flags' -Value $p[1]; $acc++ }
    }
    if ($acc) { Add-FixStep $r 0 'Залипание клавиш' 'Отключены залипание и фильтрация клавиш (из-за них клавиши «тормозят» или не нажимаются).' }
    $bad = Restart-BadPnp @('Keyboard')
    if ($bad) { Add-FixStep $r 0 'Клавиатура' ("Сбойных устройств перезапущено: {0}." -f $bad) }
    $r.Head = 'Клавиатура и раскладка исправлены'; $r.Sub = 'Переключайте язык Alt+Shift или Win+Пробел. Часть настроек применится после выхода из системы.'
    return $r
}
function Repair-Display {
    Head 'МОНИТОР И ЭКРАН — ПОЧИНКА'
    $r = New-FixRep
    foreach ($v in @(Get-CimInstance Win32_VideoController)) {
        if ($v.Name -match '(?i)basic display|базовый видеоадаптер|standard vga') { Add-FixStep $r 2 'Видеокарта' 'Не установлен драйвер видеокарты — отсюда низкое разрешение и мерцание. Откройте «Обслуживание» → «Драйверы» или сайт производителя (Intel / AMD / NVIDIA).' }
        else { Add-FixStep $r 0 'Видеокарта' ("{0}, драйвер {1}." -f $v.Name, $v.DriverVersion) }
    }
    $n = Restart-BadPnp @('Display', 'Monitor')
    if ($n) { Add-FixStep $r 0 'Устройства экрана' ("Сбойных перезапущено: {0}." -f $n) }
    $con = @(Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorBasicDisplayParams | Where-Object { $_.Active }).Count
    Add-Type -AssemblyName System.Windows.Forms
    $act = [System.Windows.Forms.Screen]::AllScreens.Count
    if ($con -gt $act -or ($con -ge 2 -and $act -lt 2)) { & DisplaySwitch.exe /extend; Start-Sleep -Seconds 3; Add-FixStep $r 0 'Второй монитор' 'Был подключён, но не работал — включён режим «Расширить».' }
    else { Add-FixStep $r 0 'Мониторы' ("Подключено: {0}, работает: {1}." -f [math]::Max($con, $act), $act) }
    foreach ($s in [System.Windows.Forms.Screen]::AllScreens) { if ($s.Bounds.Width -lt 1280) { Add-FixStep $r 1 'Разрешение' ("Экран {0}×{1} — слишком мало. Параметры → Система → Дисплей → выберите «Рекомендуется»." -f $s.Bounds.Width, $s.Bounds.Height) } }
    $r.Head = 'Экран проверен'; $r.Sub = 'Если монитор чёрный — проверьте кабель и кнопку источника (Input/Source) на самом мониторе.'
    return $r
}
function Repair-NetShare {
    Head 'СЕТЕВЫЕ ПАПКИ И КОМПЬЮТЕРЫ — ПОЧИНКА'
    $r = New-FixRep
    foreach ($p in @(Get-NetConnectionProfile | Where-Object { $_.NetworkCategory -eq 'Public' })) { Set-NetConnectionProfile -InterfaceIndex $p.InterfaceIndex -NetworkCategory Private; Add-FixStep $r 0 'Тип сети' ("Сеть «{0}» была «Общественной» (всё скрыто) — сделана «Частной»." -f $p.Name) }
    Start-Svc @('LanmanServer', 'LanmanWorkstation', 'FDResPub', 'fdPHost', 'SSDPSRV', 'upnphost')
    Add-FixStep $r 0 'Службы' 'Сетевое обнаружение и общий доступ запущены.'
    foreach ($g in '@FirewallAPI.dll,-28502', '@FirewallAPI.dll,-32752') { Enable-NetFirewallRule -Group $g -ErrorAction SilentlyContinue }
    Add-FixStep $r 0 'Брандмауэр' 'Разрешены общий доступ к файлам и принтерам и сетевое обнаружение.'
    $lk = 'Registry::HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Services\LanmanWorkstation\Parameters'
    $ch = @()
    if ((Get-ItemProperty -LiteralPath $lk).AllowInsecureGuestAuth -ne 1) { Set-ItemProperty -LiteralPath $lk -Name AllowInsecureGuestAuth -Value 1 -Type DWord; $ch += 'гостевой доступ' }
    if ((Get-ItemProperty -LiteralPath $lk).RequireSecuritySignature -eq 1) { Set-ItemProperty -LiteralPath $lk -Name RequireSecuritySignature -Value 0 -Type DWord; $ch += 'обязательная подпись SMB' }
    if ($ch.Count) { Add-FixStep $r 0 'Совместимость' ("Для старых сетевых папок и хранилищ: {0}." -f ($ch -join ', ')) }
    $r.Head = 'Сетевой доступ включён'; $r.Sub = 'Откройте Проводник → «Сеть». Если нужный компьютер не виден — запустите эту же починку и на нём, или введите в Проводнике \\ИМЯ-ПК.'
    return $r
}
function Repair-Scanner {
    Head 'СКАНЕР — ПОЧИНКА'
    $r = New-FixRep
    Start-Svc @('stisvc', 'ShellHWDetection'); Restart-Service -Name stisvc -Force
    Add-FixStep $r 0 'Служба сканирования' 'Перезапущена.'
    $sc = @(Get-PnpDevice -Class Image | Where-Object { $_.Present })
    if (-not $sc.Count) {
        Add-FixStep $r 2 'Сканер' 'Сканер не найден. Подключите USB-кабель и установите ПОЛНЫЙ пакет драйверов МФУ с сайта производителя (не только драйвер принтера).'
        $r.Head = 'Сканер не найден'; $r.Sub = 'Windows не видит ни одного сканера.'; return $r
    }
    $n = Restart-BadPnp @('Image')
    Add-FixStep $r 0 'Сканер' ("{0}{1}" -f (@($sc | ForEach-Object { $_.FriendlyName }) -join ', '), $(if ($n) { ' — перезапущен' } else { '' }))
    Start-Process "$env:SystemRoot\System32\WFS.exe" -ErrorAction SilentlyContinue
    $r.Head = 'Сканер готов'; $r.Sub = 'Открылась программа «Факсы и сканирование» — нажмите «Новое сканирование».'
    return $r
}
function Repair-GovSites {
    Head 'ГОССАЙТЫ — ПОЧИНКА'
    $r = New-FixRep
    $d = Sync-TimeNow
    if ($null -ne $d -and [math]::Abs($d) -gt 60) { Add-FixStep $r 0 'Время' ("Было сбито на {0} сек — исправлено (из-за этого сайты пишут «соединение не защищено»)." -f $d) } else { Add-FixStep $r 0 'Время' 'Верное.' }
    foreach ($k in 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\.NETFramework\v4.0.30319', 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\.NETFramework\v4.0.30319') {
        if (Test-Path -LiteralPath $k) { Set-ItemProperty -LiteralPath $k -Name SchUseStrongCrypto -Value 1 -Type DWord; Set-ItemProperty -LiteralPath $k -Name SystemDefaultTlsVersions -Value 1 -Type DWord }
    }
    Add-FixStep $r 0 'Защищённое соединение' 'Включён TLS 1.2 для программ.'
    $script:Findings = New-Object System.Collections.ArrayList
    Scan-Hosts; Scan-Proxy
    $hf = @($script:Findings | Where-Object { $_.Score -ge 3 -or "$($_.Name) $($_.Disp)" -match '(?i)\.uz\b' })
    if ($hf.Count) { Invoke-FixFindings $hf; Add-FixStep $r 0 'hosts и прокси' ("Исправлено: {0}." -f $hf.Count) }
    & ipconfig.exe /flushdns | Out-Null
    Stop-Process -Name chrome, msedge, browser -Force
    Start-Sleep -Seconds 2
    $cl = 0
    foreach ($u in $Profiles) {
        foreach ($b in 'AppData\Local\Google\Chrome\User Data', 'AppData\Local\Microsoft\Edge\User Data', 'AppData\Local\Yandex\YandexBrowser\User Data') {
            foreach ($pd in @(Get-ChildItem -LiteralPath (Join-Path $u $b) -Directory | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' })) {
                foreach ($c in 'Cache', 'Code Cache', 'Service Worker\CacheStorage') { $cp = Join-Path $pd.FullName $c; if (Test-Path -LiteralPath $cp) { Remove-Item -LiteralPath $cp -Recurse -Force; $cl++ } }
            }
        }
    }
    Add-FixStep $r 0 'Кэш браузеров' 'Очищен (пароли, вкладки и входы на сайты сохранены).'
    $bad = @()
    foreach ($h in 'my.gov.uz', 'soliq.uz', 'didox.uz', 'e-imzo.uz') { if (Test-TcpPort $h 443 5000) { } else { $bad += $h } }
    if ($bad.Count) { Add-FixStep $r 2 'Доступность сайтов' ("Не отвечают: {0}. Если остальной интернет работает — сайт временно недоступен или его режет провайдер." -f ($bad -join ', ')) }
    else { Add-FixStep $r 0 'Доступность сайтов' 'my.gov.uz, soliq.uz, didox.uz, e-imzo.uz — открываются.' }
    if (-not (Test-EImzoUp)) { Add-FixStep $r 1 'E-IMZO' 'Не запущена — для подписи запустите «E-IMZO не работает».' }
    $r.Head = 'Госсайты подготовлены'; $r.Sub = 'Откройте сайт заново. Для подписи документов должна быть запущена E-IMZO.'
    return $r
}
function Repair-Bluetooth {
    Head 'BLUETOOTH, МЫШЬ, ТАЧПАД — ПОЧИНКА'
    $r = New-FixRep
    Start-Svc @('bthserv'); Get-Service -Name 'BluetoothUserService_*' | Start-Service
    $bt = @(Get-PnpDevice -Class Bluetooth | Where-Object { $_.Present })
    if ($bt.Count) {
        $off = @($bt | Where-Object { $_.Status -eq 'Error' })
        foreach ($d in $off) { Enable-PnpDevice -InstanceId $d.InstanceId -Confirm:$false }
        $n = Restart-BadPnp @('Bluetooth')
        Add-FixStep $r 0 'Bluetooth' $(if ($off.Count -or $n) { 'Был отключён или сбоил — перезапущен.' } else { 'Работает.' })
    } else { Add-FixStep $r 1 'Bluetooth' 'Bluetooth-адаптер не найден (на ПК без Bluetooth это нормально — нужен USB-адаптер).' }
    $m = Restart-BadPnp @('Mouse', 'HIDClass')
    if ($m) { Add-FixStep $r 0 'Мышь и тачпад' ("Сбойных устройств перезапущено: {0}." -f $m) } else { Add-FixStep $r 0 'Мышь и тачпад' 'Устройства в порядке.' }
    $tp = 'Registry::HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\PrecisionTouchPad\Status'
    if ((Test-Path -LiteralPath $tp) -and (Get-ItemProperty -LiteralPath $tp).Enabled -eq 0) { Set-ItemProperty -LiteralPath $tp -Name Enabled -Value 1 -Type DWord; Add-FixStep $r 0 'Тачпад' 'Был выключен в настройках — включён.' }
    foreach ($mm in '/setacvalueindex', '/setdcvalueindex') { & powercfg.exe $mm SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0 2>&1 | Out-Null }
    & powercfg.exe /setactive SCHEME_CURRENT 2>&1 | Out-Null
    Add-FixStep $r 0 'Энергосбережение USB' 'Отключено — беспроводная мышь не будет «засыпать».'
    $r.Head = 'Bluetooth и мышь проверены'; $r.Sub = 'Беспроводная мышь не работает — замените батарейку и переткните приёмник в другой порт.'
    return $r
}
function Repair-PosDevices {
    Head 'ЧЕКОВЫЙ ПРИНТЕР И СКАНЕР ШТРИХКОДОВ — ПОЧИНКА'
    $r = New-FixRep
    $ports = @(Get-PnpDevice -Class Ports | Where-Object { $_.Present })
    $n = Restart-BadPnp @('Ports')
    if ($ports.Count) { Add-FixStep $r 0 'COM-порты' ((@($ports | ForEach-Object { $_.FriendlyName }) -join ', ') + $(if ($n) { ' — сбойные перезапущены' } else { '' })) }
    $nodrv = @(Get-PnpDevice | Where-Object { $_.Present -and $_.Status -eq 'Error' -and ($_.InstanceId -match '(?i)VID_(1A86|067B|10C4|0403|0483|1FC9|0416|28E9|0525)' -or $_.FriendlyName -match '(?i)CH340|PL2303|CP210|FT232|USB-Serial|USB Serial') })
    foreach ($d in $nodrv) {
        $chip = switch -Regex ($d.InstanceId) { 'VID_1A86' { 'CH340' } 'VID_067B' { 'Prolific PL2303' } 'VID_10C4' { 'Silicon Labs CP210x' } 'VID_0403' { 'FTDI' } default { 'USB-Serial' } }
        Add-FixStep $r 2 'Нет драйвера' ("Устройство «{0}» без драйвера — установите драйвер {1} (обычно идёт с кассой или сканером)." -f $d.FriendlyName, $chip)
    }
    $posRx = '(?i)pos|xp-|xprinter|80mm|58mm|receipt|rongta|sam4s|tm-t|citizen|atol|shtrih|штрих|чек|bixolon|gprinter|hprt|sewoo'
    $pp = @(Get-CimInstance Win32_Printer | Where-Object { $_.Name -match $posRx -or $_.DriverName -match $posRx })
    foreach ($p in $pp) {
        Get-PrintJob -PrinterName $p.Name | Remove-PrintJob
        if ($p.WorkOffline) { Set-CimInstance -InputObject $p -Property @{ WorkOffline = $false } }
        Invoke-CimMethod -InputObject $p -MethodName Resume | Out-Null
        $t = Invoke-CimMethod -InputObject $p -MethodName PrintTestPage
        Add-FixStep $r 0 'Чековый принтер' ("«{0}»: очередь очищена, пробный чек {1}." -f $p.Name, $(if ($t.ReturnValue -eq 0) { 'отправлен' } else { 'не отправился' }))
    }
    if (-not $pp.Count) { Add-FixStep $r 1 'Чековый принтер' 'В Windows не найден. Если касса печатает чеки сама (через COM-порт) — это нормально.' }
    $sc = @(Get-PnpDevice | Where-Object { $_.Present -and $_.FriendlyName -match '(?i)barcode|honeywell|zebra|symbol|datalogic|newland|netum|eyoyo|сканер штрих|scanner' -and $_.Class -ne 'Image' })
    if ($sc.Count) { Add-FixStep $r 0 'Сканер штрихкодов' ((@($sc | ForEach-Object { $_.FriendlyName } | Select-Object -Unique) -join ', ')) }
    else { Add-FixStep $r 1 'Сканер штрихкодов' 'Отдельно не виден — большинство сканеров работают как клавиатура, это нормально.' }
    $sp = Get-CimInstance Win32_Service -Filter "Name='Spooler'"; if ($sp.State -ne 'Running') { Start-Service Spooler }
    Start-Process notepad.exe
    $r.Head = 'Касса проверена'; $r.Sub = 'Открылся Блокнот — отсканируйте любой штрихкод: должны появиться цифры. Если касса не видит сканер — в её настройках выберите правильный COM-порт.'
    return $r
}
# ===BACKEND-END===

# =====================================================================
#                              ИНТЕРФЕЙС
# =====================================================================
try {
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
if (-not ('PCRow2' -as [type])) {
    Add-Type -TypeDefinition @"
public class PCRow2 {
    public PCRow2() { Brush = "#1E293B"; Bg = "Transparent"; }
    public bool Sel { get; set; }
    public string A { get; set; }
    public string B { get; set; }
    public string C { get; set; }
    public string D { get; set; }
    public string E { get; set; }
    public string F { get; set; }
    public string Bg { get; set; }
    public string[] O { get; set; }
    public string Brush { get; set; }
    public object Tag { get; set; }
}
"@
}

$Sync = [hashtable]::Synchronized(@{})
$Sync.Queue = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]'
$Sync.Busy = $false

$src = [IO.File]::ReadAllText($env:PC_SELF, [Text.Encoding]::UTF8)
$i1 = $src.IndexOf('# ===BACKEND-START==='); $i2 = $src.IndexOf('# ===BACKEND-END===')
$BackendCode = $src.Substring($i1, $i2 - $i1)
$BackendFile = Join-Path $env:ProgramData 'PocketCleaner\backend.ps1'
try { New-Item -ItemType Directory -Path (Split-Path $BackendFile) -Force | Out-Null; [IO.File]::WriteAllText($BackendFile, $BackendCode, (New-Object Text.UTF8Encoding $true)) } catch { }

# --- иконки (векторные, сетка 24x24)
$Icons = @{
    home    = 'M3 11 L12 3 L21 11 M5 9.5 V21 H19 V9.5 M10 21 V14 H14 V21'
    clean   = 'M12 3 L13.8 10.2 L21 12 L13.8 13.8 L12 21 L10.2 13.8 L3 12 L10.2 10.2 Z M19 2.5 V6.5 M17 4.5 H21'
    scan    = 'M12 3 L20 6 V12 C20 16.5 16.5 20 12 21 C7.5 20 4 16.5 4 12 V6 Z M8.5 12 L11 14.5 L15.5 10'
    proc    = 'M3 12 H7 L10 5 L14 19 L17 12 H21'
    bug     = 'M8 9 A4 4 0 0 1 16 9 V15 A4 4 0 0 1 8 15 Z M12 9 V19 M8 12 H4 M16 12 H20 M8 16 L5 18.5 M16 16 L19 18.5 M9 6 L7 3.5 M15 6 L17 3.5'
    usb     = 'M9 3 H15 V8 H9 Z M7 8 H17 V17 A3 3 0 0 1 14 20 H10 A3 3 0 0 1 7 17 Z M11 5 V6 M13 5 V6'
    globe   = 'M3 12 A9 9 0 0 1 21 12 A9 9 0 0 1 3 12 Z M3 12 H21 M12 3 C15.5 6.5 15.5 17.5 12 21 C8.5 17.5 8.5 6.5 12 3'
    wrench  = 'M15 4 A5 5 0 0 0 10.6 10.6 L4 17.2 L6.8 20 L13.4 13.4 A5 5 0 0 0 20 9 L17 12 L14 11 L13 8 Z'
    unlock  = 'M5 11 H19 V21 H5 Z M8 11 V7 A4 4 0 0 1 15.9 6.2 M12 15 V17'
    wifi    = 'M2 9 A15 15 0 0 1 22 9 M5 12.5 A10 10 0 0 1 19 12.5 M8.5 16 A5 5 0 0 1 15.5 16 M12 19.5 V19.6'
    history = 'M3.5 12 A8.5 8.5 0 1 0 6 6 M3 3.5 V8 H7.5 M12 7.5 V12 L15 14'
    power   = 'M12 3 V12 M7 6 A8 8 0 1 0 17 6'
    zap     = 'M13 2 L4 14 H11 L10 22 L20 9 H13 Z'
    clip    = 'M8 3.5 H16 V6.5 H8 Z M6 5 H5 V21 H19 V5 H18 M8.5 11 H15.5 M8.5 15 H13.5'
    box     = 'M3 7 L12 3 L21 7 V17 L12 21 L3 17 Z M3 7 L12 11 L21 7 M12 11 V21'
    alert   = 'M12 3 L22 20 H2 Z M12 9.5 V14 M12 17 V17.1'
    chip    = 'M7 7 H17 V17 H7 Z M10 10 H14 V14 H10 Z M9.5 3 V7 M14.5 3 V7 M9.5 17 V21 M14.5 17 V21 M3 9.5 H7 M3 14.5 H7 M17 9.5 H21 M17 14.5 H21'
    key     = 'M4 15 A4 4 0 1 0 12 15 A4 4 0 1 0 4 15 Z M11 12 L20 3 M17 6 L20 9 M14.5 8.5 L16.5 10.5'
    pencil  = 'M4 20 H8 L19 9 L15 5 L4 16 Z M13 7 L17 11'
    undo    = 'M9 14 L4 9 L9 4 M4 9 H15 A5 5 0 0 1 15 19 H11'
    help    = 'M3 12 A9 9 0 0 1 21 12 A9 9 0 0 1 3 12 Z M9.5 9.5 A2.5 2.5 0 1 1 13 11.8 C12.3 12.2 12 12.8 12 13.5 M12 16.8 V16.9'
    search  = 'M4 10.5 A6.5 6.5 0 1 1 17 10.5 A6.5 6.5 0 1 1 4 10.5 Z M15.5 15.5 L20 20'
    play    = 'M7 4.5 L19 12 L7 19.5 Z'
    trash   = 'M4 7 H20 M9 7 V4 H15 V7 M6 7 L7 20 H17 L18 7 M10 11 V16 M14 11 V16'
    check   = 'M5 12.5 L10 17.5 L19 7'
    refresh = 'M20 12 A8 8 0 1 1 17.7 6.3 M20 3.5 V8.5 H15'
    folder  = 'M3 6 H9 L11 8 H21 V19 H3 Z'
    stop    = 'M3 12 A9 9 0 0 1 21 12 A9 9 0 0 1 3 12 Z M9 9 L15 15 M15 9 L9 15'
    down    = 'M12 4 V15 M7 10 L12 15 L17 10 M4 20 H20'
    up      = 'M12 20 V9 M7 14 L12 9 L17 14 M4 4 H20'
    eye     = 'M2 12 C5 6 19 6 22 12 C19 18 5 18 2 12 Z M9 12 A3 3 0 1 0 15 12 A3 3 0 1 0 9 12 Z'
    plus    = 'M12 5 V19 M5 12 H19'
    disk    = 'M4 6 A8 3 0 0 1 20 6 V18 A8 3 0 0 1 4 18 Z M4 6 A8 3 0 0 0 20 6 M4 12 A8 3 0 0 0 20 12'
    save    = 'M5 3 H16 L21 8 V21 H3 V3 Z M7 3 V8 H15 V3 M7 21 V14 H17 V21'
    chevup  = 'M6 15 L12 9 L18 15'
    lockscr = 'M3 4 H21 V16 H3 Z M8 20 H16 M12 16 V20 M10 10 V8.5 A2 2 0 0 1 14 8.5 V10 M9.5 10 H14.5 V13.5 H9.5 Z'
    chevdn  = 'M6 9 L12 15 L18 9'
    bell    = 'M6 16 V11 A6 6 0 0 1 18 11 V16 L20 18 H4 Z M10 21 H14'
    dns     = 'M4 4 H20 V10 H4 Z M4 14 H20 V20 H4 Z M8 7 H8.1 M8 17 H8.1 M12 7 H16 M12 17 H16'
    pulse   = 'M12 20.5 C6 16.5 3 13 3 9 A4.5 4.5 0 0 1 12 6.8 A4.5 4.5 0 0 1 21 9 C21 13 18 16.5 12 20.5 Z M6.5 12 H9.5 L11 9.5 L13 14 L14.5 12 H17.5'
    remote  = 'M3 4 H21 V15 H3 Z M8 20 H16 M12 15 V20 M7 11.5 L10 8.5 L12 10.5 L16 6.5 M13.5 6.5 H16 V9'
    back    = 'M15 5 L8 12 L15 19'
    chevr   = 'M9 6 L15 12 L9 18'
    medkit  = 'M4 7 H20 V20 H4 Z M9 7 V4 H15 V7 M12 10.5 V16.5 M9 13.5 H15'
    plane   = 'M21 3 L3 10.5 L10 13.5 L13.5 21 Z M10 13.5 L21 3'
    printer = 'M6 9 V3 H18 V9 M6 18 H4 V10 H20 V18 H18 M6 14 H18 V21 H6 Z'
    grid4   = 'M4 4 H10 V10 H4 Z M14 4 H20 V10 H14 Z M4 14 H10 V20 H4 Z M14 14 H20 V20 H14 Z'
    speaker = 'M4 9 H8 L13 5 V19 L8 15 H4 Z M16.5 8.5 A5 5 0 0 1 16.5 15.5 M19 6 A8.5 8.5 0 0 1 19 18'
    gauge   = 'M4 17 A8 8 0 1 1 20 17 M12 13 L16 9'
    doc     = 'M6 3 H14 L19 8 V21 H6 Z M14 3 V8 H19 M9 13 H16 M9 17 H16'
    user    = 'M12 3.5 A4 4 0 1 1 11.99 3.5 Z M4 21 C4 16.5 7.5 14 12 14 C16.5 14 20 16.5 20 21'
    chat    = 'M4 5 H20 V16 H9 L5 20 V16 H4 Z M8 9.5 H16 M8 12.5 H13'
    camera  = 'M3 7 H7 L9 5 H15 L17 7 H21 V19 H3 Z M12 9.5 A3.5 3.5 0 1 1 11.99 9.5 Z'
    keyboard = 'M3 6 H21 V18 H3 Z M7 10 H7.1 M11 10 H11.1 M15 10 H15.1 M8 14 H16'
    monitor = 'M3 4 H21 V16 H3 Z M8 20 H16 M12 16 V20'
    share   = 'M4 6 H10 L12 8 H20 V18 H4 Z M9 13 H15'
    scanner = 'M3 12 H21 V18 H3 Z M5 12 L17 5 M7 15 H11'
    bt      = 'M7 7 L17 17 L12 21 V3 L17 7 L7 17'
    receipt = 'M6 3 H18 V21 L15 19 L12 21 L9 19 L6 21 Z M9 8 H15 M9 12 H15'
}
function Ico([string]$n, [double]$s = 20, [string]$c = 'fg', [double]$t = 2) {
    $st = $c
    if ($c -eq 'fg') { $st = '{Binding Path=(TextElement.Foreground), RelativeSource={RelativeSource Self}}' }
    return "<Viewbox Width=`"$s`" Height=`"$s`" VerticalAlignment=`"Center`"><Canvas Width=`"24`" Height=`"24`"><Path Data=`"$($Icons[$n])`" Stroke=`"$st`" StrokeThickness=`"$t`" StrokeLineJoin=`"Round`" StrokeStartLineCap=`"Round`" StrokeEndLineCap=`"Round`"/></Canvas></Viewbox>"
}
function BtnC([string]$i, [string]$t) { return "<StackPanel Orientation=`"Horizontal`">$(Ico $i 17 'fg' 2.2)<TextBlock Text=`"$t`" Margin=`"9,0,0,0`" VerticalAlignment=`"Center`"/></StackPanel>" }
function NavI([string]$tag, [string]$icon, [string]$text) { return "<ListBoxItem Style=`"{StaticResource Nav}`" Tag=`"$tag`"><StackPanel Orientation=`"Horizontal`">$(Ico $icon 18 'fg' 1.9)<TextBlock Text=`"$text`" Margin=`"12,0,0,0`" VerticalAlignment=`"Center`"/></StackPanel></ListBoxItem>" }
function H2I([string]$i, [string]$t, [string]$c = '#2563EB') { return "<StackPanel Orientation=`"Horizontal`" Margin=`"0,0,0,8`">$(Ico $i 19 $c 2)<TextBlock Style=`"{StaticResource H2}`" Margin=`"10,0,0,0`" Text=`"$t`"/></StackPanel>" }
function Grad([string]$c1, [string]$c2) { return "<LinearGradientBrush StartPoint=`"0,0`" EndPoint=`"1,1`"><GradientStop Color=`"$c1`" Offset=`"0`"/><GradientStop Color=`"$c2`" Offset=`"1`"/></LinearGradientBrush>" }
function TileB([string]$name, [string]$icon, [string]$title, [string]$sub, [string]$c1, [string]$c2) {
    return "<Button x:Name=`"$name`" Style=`"{StaticResource Tile}`"><StackPanel Orientation=`"Horizontal`"><Border Width=`"46`" Height=`"46`" CornerRadius=`"13`" VerticalAlignment=`"Center`"><Border.Background>$(Grad $c1 $c2)</Border.Background>$(Ico $icon 22 'White' 2)</Border><StackPanel Margin=`"14,0,0,0`" VerticalAlignment=`"Center`" Width=`"185`"><TextBlock Text=`"$title`" FontSize=`"15.5`" FontWeight=`"SemiBold`" Foreground=`"#0F172A`"/><TextBlock Text=`"$sub`" FontSize=`"12.5`" Foreground=`"#64748B`" TextWrapping=`"Wrap`" Margin=`"0,3,0,0`"/></StackPanel></StackPanel></Button>"
}
function HubT([string]$key, [string]$icon, [string]$title, [string]$sub, [string]$c1, [string]$c2) {
    return "<Button x:Name=`"HT_$key`" Tag=`"$key`" Style=`"{StaticResource Tile}`"><StackPanel Orientation=`"Horizontal`"><Border Width=`"46`" Height=`"46`" CornerRadius=`"13`" VerticalAlignment=`"Center`"><Border.Background>$(Grad $c1 $c2)</Border.Background>$(Ico $icon 22 'White' 2)</Border><StackPanel Margin=`"14,0,0,0`" VerticalAlignment=`"Center`" Width=`"185`"><TextBlock Text=`"$title`" FontSize=`"15.5`" FontWeight=`"SemiBold`" Foreground=`"#0F172A`"/><TextBlock Text=`"$sub`" FontSize=`"12.5`" Foreground=`"#64748B`" TextWrapping=`"Wrap`" Margin=`"0,3,0,0`"/></StackPanel></StackPanel></Button>"
}
function SwitchCol([string]$h) { return "<DataGridTemplateColumn Header=`"$h`" Width=`"78`"><DataGridTemplateColumn.CellTemplate><DataTemplate><CheckBox Style=`"{StaticResource Switch}`" IsChecked=`"{Binding Sel, UpdateSourceTrigger=PropertyChanged}`" Margin=`"12,5,0,0`" VerticalAlignment=`"Top`"/></DataTemplate></DataGridTemplateColumn.CellTemplate></DataGridTemplateColumn>" }
function ChkCol([string]$h = '') { return "<DataGridTemplateColumn Header=`"$h`" Width=`"46`"><DataGridTemplateColumn.CellTemplate><DataTemplate><CheckBox IsChecked=`"{Binding Sel, UpdateSourceTrigger=PropertyChanged}`" HorizontalAlignment=`"Center`" VerticalAlignment=`"Center`" Margin=`"6,0,0,0`"/></DataTemplate></DataGridTemplateColumn.CellTemplate></DataGridTemplateColumn>" }
function TxtCol([string]$h, [string]$p, [string]$w) { return "<DataGridTextColumn Header=`"$h`" Binding=`"{Binding $p}`" Width=`"$w`" ElementStyle=`"{StaticResource Wrap}`"/>" }
function PillCol([string]$h, [string]$p, [string]$w) { return "<DataGridTemplateColumn Header=`"$h`" Width=`"$w`"><DataGridTemplateColumn.CellTemplate><DataTemplate><Border CornerRadius=`"10`" Padding=`"10,3`" Margin=`"4,6`" HorizontalAlignment=`"Left`" VerticalAlignment=`"Top`" Background=`"{Binding Bg}`"><TextBlock Text=`"{Binding $p}`" FontWeight=`"SemiBold`" FontSize=`"12`" Foreground=`"{Binding Brush}`"/></Border></DataTemplate></DataGridTemplateColumn.CellTemplate></DataGridTemplateColumn>" }

$Groups = @{
    home = @('#3B82F6', '#7C3AED'); prot = @('#3B82F6', '#4F46E5'); rep = @('#F59E0B', '#EA580C')
    spd = @('#10B981', '#059669'); diag = @('#A855F7', '#6D28D9'); svc = @('#06B6D4', '#0E7490'); fix = @('#EC4899', '#BE185D')
}
$PageMeta = @{
    home = @('home', 'home'); clean = @('clean', 'prot'); scan = @('scan', 'prot'); kiosk = @('lockscr', 'prot'); proc = @('proc', 'prot'); def = @('bug', 'prot'); usb = @('usb', 'prot'); br = @('globe', 'prot')
    repair = @('wrench', 'rep'); unblock = @('unlock', 'rep'); net = @('wifi', 'rep'); rp = @('history', 'rep')
    start = @('power', 'spd'); tweak = @('zap', 'spd')
    report = @('clip', 'diag'); big = @('box', 'diag'); bsod = @('alert', 'diag'); disk = @('pulse', 'diag')
    drv = @('chip', 'svc'); wifi = @('key', 'svc'); rename = @('pencil', 'svc'); remote = @('remote', 'svc'); quar = @('undo', 'svc'); help = @('help', 'svc')
    check = @('zap', 'prot'); notif = @('bell', 'prot'); dns = @('dns', 'prot')
    g_prot = @('scan', 'prot'); g_rep = @('wrench', 'rep'); g_spd = @('zap', 'spd'); g_diag = @('pulse', 'diag'); g_svc = @('chip', 'svc'); g_fix = @('medkit', 'fix'); tg = @('plane', 'fix'); search = @('search', 'home'); master = @('chat', 'svc'); mcfg = @('key', 'home')
    camera = @('camera', 'fix'); kbd = @('keyboard', 'fix'); display = @('monitor', 'fix'); netshare = @('share', 'fix'); scanner = @('scanner', 'fix'); gov = @('globe', 'fix'); bt = @('bt', 'fix'); pos = @('receipt', 'fix')
    printer = @('printer', 'fix'); inet = @('wifi', 'fix'); wu = @('refresh', 'fix'); startm = @('grid4', 'fix'); sound = @('speaker', 'fix'); slow = @('gauge', 'fix'); usbfix = @('usb', 'fix'); office = @('doc', 'fix'); assoc = @('folder', 'fix'); eimzo = @('key', 'fix')
}
$cP = '#2563EB'; $cR = '#EA580C'; $cS = '#059669'; $cD = '#7C3AED'; $cV = '#0E7490'

$Xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="PocketCleaner 2.0" Width="1220" Height="840" MinWidth="1020" MinHeight="680" WindowStartupLocation="CenterScreen"
        Background="#F1F5F9" FontFamily="Segoe UI" FontSize="14" UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
<Window.Resources>
  <Style x:Key="Btn" TargetType="Button">
    <Setter Property="Foreground" Value="White"/>
    <Setter Property="Background"><Setter.Value>$(Grad '#3B82F6' '#4F46E5')</Setter.Value></Setter>
    <Setter Property="BorderBrush" Value="Transparent"/><Setter Property="BorderThickness" Value="0"/>
    <Setter Property="FontSize" Value="14"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Padding" Value="18,10"/>
    <Setter Property="Margin" Value="0,0,10,10"/><Setter Property="Cursor" Value="Hand"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
      <Border x:Name="b" Background="{TemplateBinding Background}" CornerRadius="10" Padding="{TemplateBinding Padding}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" RenderTransformOrigin="0.5,0.5">
        <Border.RenderTransform><ScaleTransform x:Name="sc" ScaleX="1" ScaleY="1"/></Border.RenderTransform>
        <ContentPresenter HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/>
      </Border>
      <ControlTemplate.Triggers>
        <Trigger Property="IsMouseOver" Value="True">
          <Setter TargetName="b" Property="Opacity" Value="0.92"/>
          <Trigger.EnterActions><BeginStoryboard><Storyboard>
            <DoubleAnimation Storyboard.TargetName="sc" Storyboard.TargetProperty="ScaleX" To="1.04" Duration="0:0:0.14"/>
            <DoubleAnimation Storyboard.TargetName="sc" Storyboard.TargetProperty="ScaleY" To="1.04" Duration="0:0:0.14"/>
          </Storyboard></BeginStoryboard></Trigger.EnterActions>
          <Trigger.ExitActions><BeginStoryboard><Storyboard>
            <DoubleAnimation Storyboard.TargetName="sc" Storyboard.TargetProperty="ScaleX" To="1" Duration="0:0:0.18"/>
            <DoubleAnimation Storyboard.TargetName="sc" Storyboard.TargetProperty="ScaleY" To="1" Duration="0:0:0.18"/>
          </Storyboard></BeginStoryboard></Trigger.ExitActions>
        </Trigger>
        <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.75"/></Trigger>
        <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.4"/></Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style x:Key="Btn2" TargetType="Button" BasedOn="{StaticResource Btn}">
    <Setter Property="Background" Value="White"/><Setter Property="Foreground" Value="#1E293B"/><Setter Property="BorderBrush" Value="#CBD5E1"/><Setter Property="BorderThickness" Value="1"/><Setter Property="FontWeight" Value="Normal"/>
  </Style>
  <Style x:Key="BtnRed" TargetType="Button" BasedOn="{StaticResource Btn}"><Setter Property="Background"><Setter.Value>$(Grad '#F43F5E' '#DC2626')</Setter.Value></Setter></Style>
  <Style x:Key="Crumb" TargetType="Button"><Setter Property="Cursor" Value="Hand"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button"><Border Background="Transparent" Padding="0,2"><ContentPresenter/></Border></ControlTemplate></Setter.Value></Setter></Style>
  <Style x:Key="BtnGreen" TargetType="Button" BasedOn="{StaticResource Btn}"><Setter Property="Background"><Setter.Value>$(Grad '#22C55E' '#059669')</Setter.Value></Setter></Style>
  <Style x:Key="HeroBtn" TargetType="Button" BasedOn="{StaticResource Btn}">
    <Setter Property="Background" Value="White"/><Setter Property="Foreground" Value="#4F46E5"/><Setter Property="FontSize" Value="16"/><Setter Property="Padding" Value="24,14"/><Setter Property="Margin" Value="0"/>
  </Style>
  <Style x:Key="Tile" TargetType="Button">
    <Setter Property="Width" Value="290"/><Setter Property="Height" Value="86"/><Setter Property="Margin" Value="0,0,14,14"/><Setter Property="Cursor" Value="Hand"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
      <Border x:Name="b" Background="White" CornerRadius="14" Padding="16,0" BorderBrush="#E2E8F0" BorderThickness="1" RenderTransformOrigin="0.5,0.5">
        <Border.RenderTransform><TranslateTransform x:Name="tr" Y="0"/></Border.RenderTransform>
        <Border.Effect><DropShadowEffect x:Name="sh" BlurRadius="14" ShadowDepth="2" Direction="270" Opacity="0.06" Color="#0F172A"/></Border.Effect>
        <ContentPresenter VerticalAlignment="Center" HorizontalAlignment="Left"/>
      </Border>
      <ControlTemplate.Triggers>
        <Trigger Property="IsMouseOver" Value="True">
          <Setter TargetName="b" Property="BorderBrush" Value="#93C5FD"/>
          <Trigger.EnterActions><BeginStoryboard><Storyboard>
            <DoubleAnimation Storyboard.TargetName="tr" Storyboard.TargetProperty="Y" To="-4" Duration="0:0:0.16"/>
            <DoubleAnimation Storyboard.TargetName="sh" Storyboard.TargetProperty="Opacity" To="0.18" Duration="0:0:0.16"/>
            <DoubleAnimation Storyboard.TargetName="sh" Storyboard.TargetProperty="BlurRadius" To="26" Duration="0:0:0.16"/>
          </Storyboard></BeginStoryboard></Trigger.EnterActions>
          <Trigger.ExitActions><BeginStoryboard><Storyboard>
            <DoubleAnimation Storyboard.TargetName="tr" Storyboard.TargetProperty="Y" To="0" Duration="0:0:0.2"/>
            <DoubleAnimation Storyboard.TargetName="sh" Storyboard.TargetProperty="Opacity" To="0.06" Duration="0:0:0.2"/>
            <DoubleAnimation Storyboard.TargetName="sh" Storyboard.TargetProperty="BlurRadius" To="14" Duration="0:0:0.2"/>
          </Storyboard></BeginStoryboard></Trigger.ExitActions>
        </Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style x:Key="Card" TargetType="Border">
    <Setter Property="Background" Value="White"/><Setter Property="CornerRadius" Value="14"/><Setter Property="Padding" Value="22,18"/>
    <Setter Property="BorderBrush" Value="#E2E8F0"/><Setter Property="BorderThickness" Value="1"/><Setter Property="Margin" Value="0,0,0,14"/>
    <Setter Property="Effect"><Setter.Value><DropShadowEffect BlurRadius="16" ShadowDepth="2" Direction="270" Opacity="0.06" Color="#0F172A"/></Setter.Value></Setter>
  </Style>
  <Style x:Key="GridBox" TargetType="Border" BasedOn="{StaticResource Card}"><Setter Property="Padding" Value="2"/><Setter Property="Margin" Value="0,4,0,0"/></Style>
  <Style x:Key="Desc" TargetType="TextBlock"><Setter Property="TextWrapping" Value="Wrap"/><Setter Property="Foreground" Value="#475569"/><Setter Property="LineHeight" Value="22"/></Style>
  <Style x:Key="H2" TargetType="TextBlock"><Setter Property="FontSize" Value="16"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Foreground" Value="#0F172A"/><Setter Property="VerticalAlignment" Value="Center"/></Style>
  <Style x:Key="Hint" TargetType="TextBlock"><Setter Property="TextWrapping" Value="Wrap"/><Setter Property="Foreground" Value="#64748B"/><Setter Property="VerticalAlignment" Value="Center"/><Setter Property="Margin" Value="6,0,0,10"/><Setter Property="FontSize" Value="13"/></Style>
  <Style x:Key="Wrap" TargetType="TextBlock"><Setter Property="TextWrapping" Value="Wrap"/><Setter Property="Margin" Value="6,6"/></Style>
  <Style TargetType="CheckBox">
    <Setter Property="Cursor" Value="Hand"/><Setter Property="Foreground" Value="#1E293B"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
      <StackPanel Orientation="Horizontal" Background="Transparent">
        <Border x:Name="box" Width="19" Height="19" CornerRadius="6" BorderThickness="1.5" BorderBrush="#94A3B8" Background="White" VerticalAlignment="Center">
          <Path x:Name="chk" Data="M3.5 9 L7 12.5 L13.5 5" Stroke="White" StrokeThickness="2.2" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" Visibility="Collapsed"/>
        </Border>
        <ContentPresenter Margin="8,0,0,0" VerticalAlignment="Center"/>
      </StackPanel>
      <ControlTemplate.Triggers>
        <Trigger Property="IsChecked" Value="True"><Setter TargetName="box" Property="Background" Value="#2563EB"/><Setter TargetName="box" Property="BorderBrush" Value="#2563EB"/><Setter TargetName="chk" Property="Visibility" Value="Visible"/></Trigger>
        <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="box" Property="BorderBrush" Value="#2563EB"/></Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style x:Key="Switch" TargetType="CheckBox">
    <Setter Property="Cursor" Value="Hand"/><Setter Property="Foreground" Value="#1E293B"/><Setter Property="Margin" Value="0,12,0,0"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
      <StackPanel Orientation="Horizontal" Background="Transparent">
        <Border x:Name="track" Width="42" Height="24" CornerRadius="12" Background="#CBD5E1" VerticalAlignment="Center">
          <Border Width="18" Height="18" CornerRadius="9" Background="White" HorizontalAlignment="Left" Margin="3,0,0,0">
            <Border.RenderTransform><TranslateTransform x:Name="kt" X="0"/></Border.RenderTransform>
            <Border.Effect><DropShadowEffect BlurRadius="4" ShadowDepth="1" Direction="270" Opacity="0.3"/></Border.Effect>
          </Border>
        </Border>
        <ContentPresenter Margin="12,0,0,0" VerticalAlignment="Center"/>
      </StackPanel>
      <ControlTemplate.Triggers>
        <Trigger Property="IsChecked" Value="True">
          <Setter TargetName="track" Property="Background" Value="#2563EB"/>
          <Trigger.EnterActions><BeginStoryboard><Storyboard><DoubleAnimation Storyboard.TargetName="kt" Storyboard.TargetProperty="X" To="18" Duration="0:0:0.18"/></Storyboard></BeginStoryboard></Trigger.EnterActions>
          <Trigger.ExitActions><BeginStoryboard><Storyboard><DoubleAnimation Storyboard.TargetName="kt" Storyboard.TargetProperty="X" To="0" Duration="0:0:0.18"/></Storyboard></BeginStoryboard></Trigger.ExitActions>
        </Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style TargetType="TextBox"><Setter Property="Padding" Value="8,4"/><Setter Property="Height" Value="38"/><Setter Property="VerticalContentAlignment" Value="Center"/><Setter Property="BorderBrush" Value="#CBD5E1"/><Setter Property="Background" Value="White"/></Style>
  <Style TargetType="ComboBox"><Setter Property="Height" Value="38"/><Setter Property="VerticalContentAlignment" Value="Center"/><Setter Property="Padding" Value="10,4"/></Style>
  <Style x:Key="Bar" TargetType="ProgressBar">
    <Setter Property="Height" Value="8"/><Setter Property="Maximum" Value="100"/>
    <Setter Property="Foreground"><Setter.Value><LinearGradientBrush StartPoint="0,0" EndPoint="1,0"><GradientStop Color="#3B82F6" Offset="0"/><GradientStop Color="#8B5CF6" Offset="1"/></LinearGradientBrush></Setter.Value></Setter>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ProgressBar">
      <Grid><Border x:Name="PART_Track" CornerRadius="4" Background="#E2E8F0"/><Border x:Name="PART_Indicator" CornerRadius="4" HorizontalAlignment="Left" Background="{TemplateBinding Foreground}"/></Grid>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style x:Key="DG" TargetType="DataGrid">
    <Setter Property="AutoGenerateColumns" Value="False"/><Setter Property="CanUserAddRows" Value="False"/><Setter Property="CanUserDeleteRows" Value="False"/>
    <Setter Property="IsReadOnly" Value="True"/><Setter Property="HeadersVisibility" Value="Column"/><Setter Property="GridLinesVisibility" Value="Horizontal"/>
    <Setter Property="HorizontalGridLinesBrush" Value="#EEF2F7"/><Setter Property="Background" Value="White"/><Setter Property="BorderThickness" Value="0"/>
    <Setter Property="RowHeaderWidth" Value="0"/><Setter Property="FontSize" Value="13"/><Setter Property="SelectionMode" Value="Extended"/>
    <Setter Property="ScrollViewer.HorizontalScrollBarVisibility" Value="Disabled"/>
    <Setter Property="ColumnHeaderStyle"><Setter.Value><Style TargetType="DataGridColumnHeader">
      <Setter Property="Background" Value="#F8FAFC"/><Setter Property="Foreground" Value="#64748B"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="FontSize" Value="12"/>
      <Setter Property="Padding" Value="8,9"/><Setter Property="BorderBrush" Value="#E2E8F0"/><Setter Property="BorderThickness" Value="0,0,0,1"/>
    </Style></Setter.Value></Setter>
    <Setter Property="RowStyle"><Setter.Value><Style TargetType="DataGridRow">
      <Setter Property="Foreground" Value="{Binding Brush}"/><Setter Property="MinHeight" Value="34"/>
      <Style.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter Property="Background" Value="#F8FAFC"/></Trigger></Style.Triggers>
    </Style></Setter.Value></Setter>
    <Setter Property="CellStyle"><Setter.Value><Style TargetType="DataGridCell">
      <Setter Property="BorderThickness" Value="0"/>
      <Style.Triggers><Trigger Property="IsSelected" Value="True"><Setter Property="Background" Value="#EFF6FF"/><Setter Property="Foreground" Value="{Binding Brush}"/></Trigger></Style.Triggers>
    </Style></Setter.Value></Setter>
  </Style>
  <Style x:Key="Nav" TargetType="ListBoxItem">
    <Setter Property="Foreground" Value="#CBD5E1"/><Setter Property="FontSize" Value="13.5"/><Setter Property="Cursor" Value="Hand"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem">
      <Grid Margin="10,1">
        <Border x:Name="b" Background="Transparent" CornerRadius="9" Padding="12,4"><ContentPresenter/></Border>
        <Border x:Name="acc" Width="3" CornerRadius="2" Background="#A5B4FC" HorizontalAlignment="Left" Margin="0,7" Visibility="Collapsed"/>
      </Grid>
      <ControlTemplate.Triggers>
        <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#1E293B"/><Setter Property="Foreground" Value="White"/></Trigger>
        <Trigger Property="IsSelected" Value="True">
          <Setter TargetName="b" Property="Background"><Setter.Value>$(Grad '#2563EB' '#6D28D9')</Setter.Value></Setter>
          <Setter Property="Foreground" Value="White"/><Setter TargetName="acc" Property="Visibility" Value="Visible"/>
        </Trigger>
      </ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style x:Key="LangBtn" TargetType="Button">
    <Setter Property="Foreground" Value="#94A3B8"/><Setter Property="Background" Value="Transparent"/><Setter Property="FontSize" Value="12"/>
    <Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Height" Value="28"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
      <Border x:Name="b" Background="{TemplateBinding Background}" CornerRadius="7"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
      <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.8"/></Trigger></ControlTemplate.Triggers>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style x:Key="NavHead" TargetType="ListBoxItem">
    <Setter Property="IsEnabled" Value="False"/><Setter Property="Focusable" Value="False"/>
    <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem">
      <ContentPresenter Margin="24,10,0,3" TextElement.Foreground="#64748B" TextElement.FontSize="10.5" TextElement.FontWeight="Bold"/>
    </ControlTemplate></Setter.Value></Setter>
  </Style>
</Window.Resources>

<Grid>
  <Grid.ColumnDefinitions><ColumnDefinition Width="262"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>

  <DockPanel>
    <DockPanel.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#0B1220" Offset="0"/><GradientStop Color="#141B34" Offset="1"/></LinearGradientBrush></DockPanel.Background>
    <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="22,18,16,10">
      <Border Width="40" Height="40" CornerRadius="12"><Border.Background>$(Grad '#3B82F6' '#7C3AED')</Border.Background>
        <Border.Effect><DropShadowEffect BlurRadius="16" ShadowDepth="0" Opacity="0.6" Color="#6366F1"/></Border.Effect>
        $(Ico 'scan' 22 'White' 2.2)</Border>
      <StackPanel Margin="12,0,0,0" VerticalAlignment="Center">
        <TextBlock Text="PocketCleaner" Foreground="White" FontSize="19" FontWeight="Bold"/>
        <TextBlock Text="лечение и обслуживание ПК" Foreground="#94A3B8" FontSize="11.5"/>
      </StackPanel>
    </StackPanel>
    <Border DockPanel.Dock="Top" Margin="22,4,22,8" CornerRadius="10" Background="#1E293B" Padding="3" ToolTip="Язык интерфейса">
      <DockPanel>
        <Border Margin="7,0,6,0" VerticalAlignment="Center">$(Ico 'globe' 15 '#94A3B8' 1.8)</Border>
        <UniformGrid Columns="3">
          <Button x:Name="LangRU" Style="{StaticResource LangBtn}" Content="RU"/>
          <Button x:Name="LangUZ" Style="{StaticResource LangBtn}" Content="UZ"/>
          <Button x:Name="LangEN" Style="{StaticResource LangBtn}" Content="EN"/>
        </UniformGrid>
      </DockPanel>
    </Border>
    <Border DockPanel.Dock="Top" Margin="22,0,22,8" CornerRadius="10" Background="#1E293B" BorderBrush="#334155" BorderThickness="1">
      <Grid>
        <Border Margin="11,0,0,0" HorizontalAlignment="Left" VerticalAlignment="Center" IsHitTestVisible="False">$(Ico 'search' 15 '#94A3B8' 2.2)</Border>
        <TextBlock x:Name="SearchHint" Text="Поиск: браузер, пуск, ворд…" Foreground="#64748B" FontSize="13" Margin="34,0,8,0" VerticalAlignment="Center" IsHitTestVisible="False"/>
        <TextBox x:Name="SearchBox" Background="Transparent" BorderThickness="0" Foreground="White" CaretBrush="White" FontSize="13.5" Padding="30,0,8,0" Height="38"/>
      </Grid>
    </Border>
    <ListBox x:Name="Nav" Background="Transparent" BorderThickness="0" ScrollViewer.HorizontalScrollBarVisibility="Disabled" Margin="0,2,0,8">
      $(NavI 'home' 'home' 'Главная')
      <ListBoxItem Style="{StaticResource NavHead}" Content="РАЗДЕЛЫ"/>
      $(NavI 'g_prot' 'scan' 'Защита и чистка')
      $(NavI 'g_rep' 'wrench' 'Ремонт')
      $(NavI 'g_spd' 'zap' 'Скорость')
      $(NavI 'g_diag' 'pulse' 'Диагностика')
      $(NavI 'g_fix' 'medkit' 'Частые проблемы')
      $(NavI 'g_svc' 'chip' 'Обслуживание')
      <ListBoxItem Style="{StaticResource NavHead}" Content="ЕЩЁ"/>
      $(NavI 'quar' 'undo' 'Карантин и откат')
      $(NavI 'help' 'help' 'Справка')
    </ListBox>
  </DockPanel>

  <Grid Grid.Column="1" Margin="30,22,30,14">
    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>

    <Grid x:Name="HeadGrid" Margin="0,0,0,18">
      <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
      <Border x:Name="HeadIconBox" Width="54" Height="54" CornerRadius="16" VerticalAlignment="Top" Margin="0,0,16,0">
        <Border.Effect><DropShadowEffect x:Name="HeadShadow" BlurRadius="18" ShadowDepth="5" Direction="270" Opacity="0.35" Color="#2563EB"/></Border.Effect>
        <Viewbox Width="26" Height="26"><Canvas Width="24" Height="24"><Path x:Name="HeadIcon" Stroke="White" StrokeThickness="2" StrokeLineJoin="Round" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/></Canvas></Viewbox>
      </Border>
      <StackPanel Grid.Column="1" VerticalAlignment="Center">
        <Button x:Name="BtnBack" Style="{StaticResource Crumb}" Visibility="Collapsed" HorizontalAlignment="Left" Margin="0,0,0,1"><StackPanel Orientation="Horizontal">$(Ico 'back' 13 '#6366F1' 2.6)<TextBlock x:Name="CrumbText" Foreground="#6366F1" FontWeight="SemiBold" FontSize="13" Margin="5,0,0,0"/></StackPanel></Button>
        <TextBlock x:Name="TxtTitle" FontSize="25" FontWeight="Bold" Foreground="#0F172A"/>
        <TextBlock x:Name="TxtDesc" Style="{StaticResource Desc}" Margin="0,3,0,0"/>
      </StackPanel>
    </Grid>

    <Grid Grid.Row="1" x:Name="Pages">

      <ScrollViewer x:Name="P_g_prot" Visibility="Collapsed" VerticalScrollBarVisibility="Auto"><WrapPanel x:Name="Hub_prot" Margin="0,0,-14,0">
        $(HubT 'check' 'zap' 'Проверка в один клик' 'Всё сразу: угрозы, сеть, диски' '#3B82F6' '#4F46E5')
        $(HubT 'clean' 'clean' 'Очистка мусора' 'Кэш, временные файлы, обновления' '#3B82F6' '#4F46E5')
        $(HubT 'scan' 'scan' 'Поиск угроз' 'Вирусы в автозапуске, реклама' '#3B82F6' '#4F46E5')
        $(HubT 'kiosk' 'lockscr' 'Браузер-блокировщик' 'Браузер сам открывается на весь экран' '#3B82F6' '#4F46E5')
        $(HubT 'proc' 'proc' 'Процессы и майнеры' 'Что грузит процессор и память' '#3B82F6' '#4F46E5')
        $(HubT 'def' 'bug' 'Проверка Защитником' 'Встроенный антивирус Windows' '#3B82F6' '#4F46E5')
        $(HubT 'notif' 'bell' 'Уведомления сайтов' 'Реклама в углу экрана' '#3B82F6' '#4F46E5')
        $(HubT 'dns' 'dns' 'DNS и прокси' 'Подмена сайтов и перехват трафика' '#3B82F6' '#4F46E5')
        $(HubT 'usb' 'usb' 'Лечение флешки' 'Файлы стали ярлыками? Сюда' '#3B82F6' '#4F46E5')
        $(HubT 'br' 'globe' 'Расширения браузеров' 'Рекламные и шпионские дополнения' '#3B82F6' '#4F46E5')
      </WrapPanel></ScrollViewer>
      <ScrollViewer x:Name="P_g_rep" Visibility="Collapsed" VerticalScrollBarVisibility="Auto"><WrapPanel x:Name="Hub_rep" Margin="0,0,-14,0">
        $(HubT 'repair' 'wrench' 'Восстановление Windows' 'Системные файлы и проверка диска' '#F59E0B' '#EA580C')
        $(HubT 'unblock' 'unlock' 'Разблокировка' 'Диспетчер задач, реестр, Защитник' '#F59E0B' '#EA580C')
        $(HubT 'net' 'wifi' 'Сброс сети' 'Интернет есть, а сайты не открываются' '#F59E0B' '#EA580C')
        $(HubT 'rp' 'history' 'Точки восстановления' 'Снимок системы и откат' '#F59E0B' '#EA580C')
      </WrapPanel></ScrollViewer>
      <ScrollViewer x:Name="P_g_spd" Visibility="Collapsed" VerticalScrollBarVisibility="Auto"><WrapPanel x:Name="Hub_spd" Margin="0,0,-14,0">
        $(HubT 'start' 'power' 'Автозагрузка' 'Что тормозит при включении' '#10B981' '#059669')
        $(HubT 'tweak' 'zap' 'Ускорение Windows' 'Реклама, слежка, лишние функции' '#10B981' '#059669')
      </WrapPanel></ScrollViewer>
      <ScrollViewer x:Name="P_g_diag" Visibility="Collapsed" VerticalScrollBarVisibility="Auto"><WrapPanel x:Name="Hub_diag" Margin="0,0,-14,0">
        $(HubT 'report' 'clip' 'Отчёт о компьютере' 'Железо, диски, батарея' '#A855F7' '#6D28D9')
        $(HubT 'big' 'box' 'Большие файлы' 'Что съело место на диске' '#A855F7' '#6D28D9')
        $(HubT 'bsod' 'alert' 'Синие экраны' 'Причина и лечение' '#A855F7' '#6D28D9')
        $(HubT 'disk' 'pulse' 'Здоровье диска' 'Износ, температура, ошибки' '#A855F7' '#6D28D9')
      </WrapPanel></ScrollViewer>
      <ScrollViewer x:Name="P_g_fix" Visibility="Collapsed" VerticalScrollBarVisibility="Auto"><WrapPanel x:Name="Hub_fix" Margin="0,0,-14,0">
        $(HubT 'tg' 'plane' 'Telegram не работает' 'Крутится «Соединение»' '#EC4899' '#BE185D')
        $(HubT 'printer' 'printer' 'Принтер не печатает' 'Очередь, драйвер, принтер по умолчанию' '#EC4899' '#BE185D')
        $(HubT 'inet' 'wifi' 'Нет интернета' 'Сайты не открываются' '#EC4899' '#BE185D')
        $(HubT 'wu' 'refresh' 'Обновления не ставятся' 'Ошибки Центра обновления' '#EC4899' '#BE185D')
        $(HubT 'startm' 'grid4' 'Не работает Пуск или поиск' 'Пуск, поиск, панель задач' '#EC4899' '#BE185D')
        $(HubT 'sound' 'speaker' 'Нет звука или микрофона' 'Колонки, наушники, микрофон' '#EC4899' '#BE185D')
        $(HubT 'slow' 'gauge' 'Компьютер тормозит' 'Ускорить за одну кнопку' '#EC4899' '#BE185D')
        $(HubT 'usbfix' 'usb' 'Не видит флешку' 'USB, буква диска' '#EC4899' '#BE185D')
        $(HubT 'office' 'doc' 'Word, Excel или 1С не работают' 'Не открывается, зависает' '#EC4899' '#BE185D')
        $(HubT 'assoc' 'folder' 'Не открываются файлы' 'Программы, ярлыки, PDF, фото' '#EC4899' '#BE185D')
        $(HubT 'eimzo' 'key' 'E-IMZO не работает' 'Электронная подпись' '#EC4899' '#BE185D')
        $(HubT 'camera' 'camera' 'Не работает камера' 'Zoom, Telegram, Meet' '#EC4899' '#BE185D')
        $(HubT 'kbd' 'keyboard' 'Раскладка и клавиатура' 'Язык не переключается, NumLock' '#EC4899' '#BE185D')
        $(HubT 'display' 'monitor' 'Монитор и экран' 'Второй монитор, разрешение' '#EC4899' '#BE185D')
        $(HubT 'netshare' 'share' 'Не видно сетевых папок' 'Общие папки, компьютеры в офисе' '#EC4899' '#BE185D')
        $(HubT 'scanner' 'scanner' 'Не работает сканер' 'МФУ, сканирование' '#EC4899' '#BE185D')
        $(HubT 'gov' 'globe' 'Не открываются госсайты' 'soliq, didox, my.gov.uz' '#EC4899' '#BE185D')
        $(HubT 'bt' 'bt' 'Bluetooth, мышь, тачпад' 'Не подключается, не реагирует' '#EC4899' '#BE185D')
        $(HubT 'pos' 'receipt' 'Чековый принтер и сканер штрихкодов' 'Касса: COM-порты, чеки' '#EC4899' '#BE185D')
      </WrapPanel></ScrollViewer>
      <!-- ОБЩАЯ СТРАНИЦА ПОЧИНКИ -->
      <Grid x:Name="P_fix" Visibility="Collapsed">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
        <Border CornerRadius="16" Padding="20,16" Margin="0,0,0,12"><Border.Background>$(Grad '#EC4899' '#BE185D')</Border.Background><DockPanel>
          <Button x:Name="BtnFixRun" DockPanel.Dock="Right" Style="{StaticResource Btn2}" VerticalAlignment="Center" Margin="16,0,0,0">$(BtnC 'wrench' 'Починить')</Button>
          <Viewbox Width="34" Height="34" VerticalAlignment="Center"><Canvas Width="24" Height="24"><Path x:Name="FixCardIcon" Data="M4 7 H20 V20 H4 Z" Stroke="White" StrokeThickness="2" StrokeLineJoin="Round" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/></Canvas></Viewbox>
          <StackPanel Margin="16,0,0,0" VerticalAlignment="Center">
            <TextBlock x:Name="FixCardTitle" Foreground="White" FontSize="19" FontWeight="Bold"/>
            <TextBlock x:Name="FixCardDesc" Foreground="#FCE7F3" TextWrapping="Wrap" Margin="0,3,0,0"/>
          </StackPanel>
        </DockPanel></Border>
        <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="FixList" Margin="0,0,8,0"/></ScrollViewer>
      </Grid>
      <!-- ПОИСК -->
      <ScrollViewer x:Name="P_search" Visibility="Collapsed" VerticalScrollBarVisibility="Auto"><StackPanel>
        <TextBlock x:Name="SearchInfo" Foreground="#64748B" FontSize="13.5" Margin="0,0,0,12" TextWrapping="Wrap"/>
        <WrapPanel x:Name="SearchPanel" Margin="0,0,-14,0"/>
      </StackPanel></ScrollViewer>
      <!-- ПОЗВАТЬ МАСТЕРА -->
      <ScrollViewer x:Name="P_master" Visibility="Collapsed" VerticalScrollBarVisibility="Auto"><StackPanel Margin="0,0,8,0">
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'user' 'Кто вы — чтобы мастер знал, кому перезвонить' $cV)
          <Grid Margin="0,4,0,0">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
            <TextBlock Text="Имя" VerticalAlignment="Center" Foreground="#334155" Margin="0,0,14,8"/>
            <TextBox x:Name="MName" Grid.Column="1" Margin="0,0,0,8" MaxWidth="420" HorizontalAlignment="Left" Width="420"/>
            <TextBlock Grid.Row="1" Text="Телефон" VerticalAlignment="Center" Foreground="#334155" Margin="0,0,14,8"/>
            <TextBox x:Name="MPhone" Grid.Row="1" Grid.Column="1" Width="420" HorizontalAlignment="Left"/>
          </Grid>
        </StackPanel></Border>
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'chat' 'Что случилось?' '#0891B2')
          <TextBox x:Name="MProblem" Height="96" TextWrapping="Wrap" AcceptsReturn="True" VerticalContentAlignment="Top" Padding="10,8"/>
          <CheckBox x:Name="MShot" Style="{StaticResource Switch}" IsChecked="True" Margin="0,12,0,0" Content="Приложить скриншот экрана (окно утилиты на секунду свернётся)"/>
          <WrapPanel Margin="0,12,0,0">
            <Button x:Name="BtnMSend" Style="{StaticResource BtnGreen}">$(BtnC 'plane' 'Отправить мастеру')</Button>
            <TextBlock x:Name="MStatus" Style="{StaticResource Hint}" VerticalAlignment="Center" Margin="6,0,0,10"/>
          </WrapPanel>
        </StackPanel></Border>
      </StackPanel></ScrollViewer>
      <!-- НАСТРОЙКИ МАСТЕРА (Ctrl+Shift+M) -->
      <ScrollViewer x:Name="P_mcfg" Visibility="Collapsed" VerticalScrollBarVisibility="Auto"><StackPanel Margin="0,0,8,0">
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'key' 'Telegram-бот для заявок' $cV)
          <TextBlock Style="{StaticResource Desc}" Text="1) В Telegram откройте @BotFather → /newbot → получите токен.  2) Напишите своему боту /start.  3) Вставьте токен сюда и нажмите «Найти мой chat ID».  4) «Проверить» → «Сохранить в файл». После сохранения раздавайте коллегам этот файл — связь будет настроена."/>
          <Grid Margin="0,12,0,0">
            <Grid.ColumnDefinitions><ColumnDefinition Width="110"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
            <TextBlock Text="Токен бота" VerticalAlignment="Center" Foreground="#334155" Margin="0,0,0,8"/>
            <TextBox x:Name="TbToken" Grid.Column="1" Margin="0,0,0,8"/>
            <TextBlock Grid.Row="1" Text="Ваш chat ID" VerticalAlignment="Center" Foreground="#334155"/>
            <TextBox x:Name="TbChat" Grid.Row="1" Grid.Column="1" Width="260" HorizontalAlignment="Left"/>
          </Grid>
          <WrapPanel Margin="0,14,0,0">
            <Button x:Name="BtnMcFind" Style="{StaticResource Btn}">$(BtnC 'search' 'Найти мой chat ID')</Button>
            <Button x:Name="BtnMcTest" Style="{StaticResource Btn2}">$(BtnC 'plane' 'Проверить')</Button>
            <Button x:Name="BtnMcSave" Style="{StaticResource BtnGreen}">$(BtnC 'check' 'Сохранить в файл')</Button>
          </WrapPanel>
          <TextBlock Style="{StaticResource Hint}" Margin="0,6,0,0" Text="В заявке вам придут имя, телефон, описание проблемы, скриншот экрана и данные компьютера (включая ID AnyDesk). Свяжитесь с коллегой по телефону."/>
        </StackPanel></Border>
      </StackPanel></ScrollViewer>
      <!-- TELEGRAM -->
      <Grid x:Name="P_tg" Visibility="Collapsed">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
        <Border CornerRadius="16" Padding="20,16" Margin="0,0,0,12"><Border.Background>$(Grad '#38BDF8' '#0284C7')</Border.Background><DockPanel>
          <Button x:Name="BtnTgFix" DockPanel.Dock="Right" Style="{StaticResource Btn2}" VerticalAlignment="Center" Margin="16,0,0,0">$(BtnC 'wrench' 'Починить')</Button>
          $(Ico 'plane' 34 'White' 2)
          <StackPanel Margin="16,0,0,0" VerticalAlignment="Center">
            <TextBlock Foreground="White" FontSize="19" FontWeight="Bold" Text="Починить Telegram одной кнопкой"/>
            <TextBlock Foreground="#E0F2FE" TextWrapping="Wrap" Margin="0,3,0,0" Text="Синхронизирует время, уберёт блокировки в брандмауэре и hosts, сбросит прокси и сеть, обновит Telegram, запустит его и проверит, что он подключился. 1–3 минуты."/>
          </StackPanel>
        </DockPanel></Border>
        <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="TgList" Margin="0,0,8,0"/></ScrollViewer>
      </Grid>
      <ScrollViewer x:Name="P_g_svc" Visibility="Collapsed" VerticalScrollBarVisibility="Auto"><WrapPanel x:Name="Hub_svc" Margin="0,0,-14,0">
        $(HubT 'drv' 'chip' 'Драйверы' 'Бэкап и установка' '#06B6D4' '#0E7490')
        $(HubT 'wifi' 'key' 'Пароли Wi-Fi' 'Сохранённые сети' '#06B6D4' '#0E7490')
        $(HubT 'rename' 'pencil' 'Переименование ПК' 'Имя ПК и пользователя на латинице' '#06B6D4' '#0E7490')
        $(HubT 'master' 'chat' 'Позвать мастера' 'Заявка в Telegram со скриншотом' '#06B6D4' '#0E7490')
        $(HubT 'remote' 'remote' 'Удалённая помощь' 'Подключиться к коллеге по интернету' '#06B6D4' '#0E7490')
      </WrapPanel></ScrollViewer>

      <!-- ПРОВЕРКА В ОДИН КЛИК -->
      <Grid x:Name="P_check" Visibility="Collapsed">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
        <Border Style="{StaticResource Card}"><DockPanel>
          <StackPanel DockPanel.Dock="Right" VerticalAlignment="Center" Margin="16,0,0,0">
            <Button x:Name="BtnAutoCure" Style="{StaticResource BtnGreen}" HorizontalAlignment="Stretch">$(BtnC 'zap' 'Вылечить всё автоматически')</Button>
            <Button x:Name="BtnCheck" Style="{StaticResource Btn2}" HorizontalAlignment="Stretch">$(BtnC 'search' 'Только проверить')</Button>
          </StackPanel>
          <StackPanel>
            <TextBlock Style="{StaticResource Desc}" Text="«Вылечить всё» — программа сама найдёт и удалит угрозы, повторит, пока не станет чисто, при необходимости сама перезагрузится в безопасный режим и обратно, включит защиту и еженедельную фоновую проверку. «Только проверить» — ничего не удаляет, только показывает итог."/>
            <CheckBox x:Name="ChkQClean" Style="{StaticResource Switch}" IsChecked="True" Margin="0,12,0,0" Content="Заодно очистить мусор (безопасно)"/>
            <CheckBox x:Name="ChkQDef" Style="{StaticResource Switch}" Content="Быстрая проверка Защитником (ещё 5–15 минут)"/>
          </StackPanel>
        </DockPanel></Border>
        <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" Margin="0,2,0,0"><StackPanel x:Name="CheckList" Margin="0,0,8,0"/></ScrollViewer>
      </Grid>

      <!-- УВЕДОМЛЕНИЯ САЙТОВ -->
      <Grid x:Name="P_notif" Visibility="Collapsed">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
        <DockPanel><Button x:Name="BtnNotifScan" Style="{StaticResource Btn}">$(BtnC 'search' 'Найти')</Button><TextBlock Style="{StaticResource Hint}" Text="Реклама «в углу экрана» приходит от сайтов, которым когда-то нажали «Разрешить». Проверяются Chrome, Edge, Яндекс, Brave, Opera и Vivaldi во всех профилях."/></DockPanel>
        <Border Grid.Row="1" Style="{StaticResource GridBox}"><DataGrid x:Name="GridNotif" Style="{StaticResource DG}"><DataGrid.Columns>
          $(ChkCol) $(PillCol 'ОЦЕНКА' 'A' '170') $(TxtCol 'САЙТ' 'B' '*') $(TxtCol 'БРАУЗЕР' 'C' '230') $(TxtCol 'РАЗРЕШЕНО' 'D' '120')
        </DataGrid.Columns></DataGrid></Border>
        <DockPanel Grid.Row="2" Margin="0,12,0,0"><Button x:Name="BtnNotifFix" Style="{StaticResource BtnRed}">$(BtnC 'stop' 'Запретить отмеченные')</Button><TextBlock Style="{StaticResource Hint}" Text="Браузеры закроются на пару секунд (вкладки восстановятся). Отменить можно в «Карантине и откате»."/></DockPanel>
      </Grid>

      <!-- DNS И ПРОКСИ -->
      <Grid x:Name="P_dns" Visibility="Collapsed">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
        <DockPanel><Button x:Name="BtnDnsScan" Style="{StaticResource Btn}">$(BtnC 'search' 'Проверить')</Button><TextBlock Style="{StaticResource Hint}" Text="DNS-серверы, прокси Windows и браузеров, файл hosts и корневые сертификаты — через них вирусы подсовывают поддельные сайты банков и почты."/></DockPanel>
        <Border Grid.Row="1" Style="{StaticResource GridBox}"><DataGrid x:Name="GridDns" Style="{StaticResource DG}"><DataGrid.Columns>
          $(ChkCol) $(PillCol 'УРОВЕНЬ' 'A' '135') $(TxtCol 'ГДЕ' 'B' '230') $(TxtCol 'ЗНАЧЕНИЕ' 'C' '*') $(TxtCol 'ПОЧЕМУ ПОДОЗРИТЕЛЬНО' 'D' '260')
        </DataGrid.Columns></DataGrid></Border>
        <DockPanel Grid.Row="2" Margin="0,12,0,0"><Button x:Name="BtnDnsFix" Style="{StaticResource BtnRed}">$(BtnC 'scan' 'Исправить отмеченное')</Button><TextBlock Style="{StaticResource Hint}" Text="DNS вернётся к автоматическому, прокси выключится, сертификат уйдёт в карантин. Всё можно откатить."/></DockPanel>
      </Grid>

      <!-- ЗДОРОВЬЕ ДИСКА -->
      <Grid x:Name="P_disk" Visibility="Collapsed">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
        <DockPanel><Button x:Name="BtnDisk" Style="{StaticResource Btn}">$(BtnC 'pulse' 'Проверить диски')</Button><TextBlock Style="{StaticResource Hint}" Text="SMART, износ SSD, температура, часы работы и ошибки диска за 30 дней. Подскажет, что диск пора менять, пока он не унёс с собой данные."/></DockPanel>
        <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" Margin="0,6,0,0"><StackPanel x:Name="DiskList" Margin="0,0,8,0"/></ScrollViewer>
      </Grid>

      <!-- УДАЛЁННАЯ ПОМОЩЬ -->
      <ScrollViewer x:Name="P_remote" Visibility="Collapsed" VerticalScrollBarVisibility="Auto"><StackPanel Margin="0,0,8,0">
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'remote' 'Как подключиться к коллеге' $cV)
          <TextBlock Style="{StaticResource Desc}" Text="Встроенная в Windows 10 и 11 «Быстрая помощь»: работает через интернет, ничего ставить не нужно, подключение только по одноразовому коду и только с согласия человека."/>
          <Border CornerRadius="12" Background="#F0F9FF" BorderBrush="#BAE6FD" BorderThickness="1" Padding="16,12" Margin="0,14,0,0"><StackPanel>
            <TextBlock TextWrapping="Wrap" Foreground="#0C4A6E" LineHeight="21" Text="1. Вы (помогающий): «Открыть Быструю помощь» → «Помочь» (Help someone) → войдите в аккаунт Microsoft. Появится код из 6 символов."/>
            <TextBlock TextWrapping="Wrap" Foreground="#0C4A6E" LineHeight="21" Margin="0,4,0,0" Text="2. Продиктуйте код коллеге по телефону или отправьте в Telegram. Код действует 10 минут."/>
            <TextBlock TextWrapping="Wrap" Foreground="#0C4A6E" LineHeight="21" Margin="0,4,0,0" Text="3. Коллега: открывает утилиту → Обслуживание → Удалённая помощь → «Открыть Быструю помощь», вводит код в поле «Код безопасности» (Security code) → «Отправить»."/>
            <TextBlock TextWrapping="Wrap" Foreground="#0C4A6E" LineHeight="21" Margin="0,4,0,0" Text="4. Вы выбираете «Полный доступ» (Take full control), коллега нажимает «Разрешить» (Allow) — теперь вы видите его экран и управляете мышью и клавиатурой."/>
          </StackPanel></Border>
          <WrapPanel Margin="0,14,0,0">
            <Button x:Name="BtnQA" Style="{StaticResource BtnGreen}">$(BtnC 'remote' 'Открыть Быструю помощь')</Button>
            <Button x:Name="BtnPcInfo" Style="{StaticResource Btn2}">$(BtnC 'clip' 'Скопировать данные ПК')</Button>
            <Button x:Name="BtnQAStore" Style="{StaticResource Btn2}">$(BtnC 'down' 'Установить / обновить')</Button>
          </WrapPanel>
        </StackPanel></Border>
        <Border CornerRadius="14" Background="#FFF1F2" BorderBrush="#FECDD3" BorderThickness="1" Padding="16,12" Margin="0,0,0,14">
          <DockPanel>$(Ico 'alert' 22 '#E11D48')<TextBlock Margin="12,0,0,0" TextWrapping="Wrap" Foreground="#9F1239" LineHeight="20" Text="Никогда не вводите код, который продиктовал незнакомец «из банка» или «из Microsoft» — так воруют деньги. Подключение можно прервать в любой момент: кнопка «Завершить» в окне Быстрой помощи."/></DockPanel>
        </Border>
      </StackPanel></ScrollViewer>

      <!-- ГЛАВНАЯ -->
      <ScrollViewer x:Name="P_home" VerticalScrollBarVisibility="Auto">
        <StackPanel>
          <Border CornerRadius="20" Padding="30,26" Margin="0,0,0,16">
            <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="1,1"><GradientStop Color="#2563EB" Offset="0"/><GradientStop Color="#4F46E5" Offset="0.55"/><GradientStop Color="#7C3AED" Offset="1"/></LinearGradientBrush></Border.Background>
            <Border.Effect><DropShadowEffect BlurRadius="28" ShadowDepth="8" Direction="270" Opacity="0.28" Color="#4F46E5"/></Border.Effect>
            <Grid>
              <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
              <StackPanel VerticalAlignment="Center">
                <TextBlock Text="Добро пожаловать в PocketCleaner" Foreground="#C7D2FE" FontSize="13.5"/>
                <TextBlock x:Name="HeroPc" Foreground="White" FontSize="30" FontWeight="Bold" Margin="0,2,0,0"/>
                <TextBlock x:Name="HeroOs" Foreground="#E0E7FF" FontSize="13.5" Margin="0,4,0,0"/>
              </StackPanel>
              <Button x:Name="BtnQuick" Grid.Column="1" Style="{StaticResource HeroBtn}" VerticalAlignment="Center">$(BtnC 'zap' 'Вылечить всё')</Button>
            </Grid>
          </Border>
          <Border x:Name="WarnCard" Visibility="Collapsed" CornerRadius="14" Background="#FFF7ED" BorderBrush="#FED7AA" BorderThickness="1" Padding="16,12" Margin="0,0,0,14">
            <DockPanel>$(Ico 'alert' 22 '#EA580C')<TextBlock x:Name="WarnText" Margin="12,0,0,0" TextWrapping="Wrap" Foreground="#9A3412" VerticalAlignment="Center"/></DockPanel>
          </Border>
          <UniformGrid Columns="3" Margin="0,0,-14,0">
            <Border Style="{StaticResource Card}" Margin="0,0,14,14"><StackPanel>
              <StackPanel Orientation="Horizontal">$(Ico 'disk' 18 '#2563EB')<TextBlock x:Name="StDiskT" Text="Диск C:" Margin="8,0,0,0" FontWeight="SemiBold" Foreground="#475569"/></StackPanel>
              <TextBlock x:Name="StDisk" FontSize="22" FontWeight="Bold" Foreground="#0F172A" Margin="0,8,0,0"/>
              <ProgressBar x:Name="BarDisk" Style="{StaticResource Bar}" Margin="0,10,0,0"/>
              <TextBlock x:Name="StDiskSub" Foreground="#64748B" FontSize="12" Margin="0,7,0,0"/>
            </StackPanel></Border>
            <Border Style="{StaticResource Card}" Margin="0,0,14,14"><StackPanel>
              <StackPanel Orientation="Horizontal">$(Ico 'chip' 18 '#7C3AED')<TextBlock Text="Память" Margin="8,0,0,0" FontWeight="SemiBold" Foreground="#475569"/></StackPanel>
              <TextBlock x:Name="StRam" FontSize="22" FontWeight="Bold" Foreground="#0F172A" Margin="0,8,0,0"/>
              <ProgressBar x:Name="BarRam" Style="{StaticResource Bar}" Margin="0,10,0,0"/>
              <TextBlock x:Name="StRamSub" Foreground="#64748B" FontSize="12" Margin="0,7,0,0"/>
            </StackPanel></Border>
            <Border Style="{StaticResource Card}" Margin="0,0,14,14"><StackPanel>
              <StackPanel Orientation="Horizontal">$(Ico 'scan' 18 '#059669')<TextBlock Text="Защита" Margin="8,0,0,0" FontWeight="SemiBold" Foreground="#475569"/></StackPanel>
              <StackPanel Orientation="Horizontal" Margin="0,8,0,0">
                <Border x:Name="DefDot" Width="11" Height="11" CornerRadius="6" Background="#22C55E" VerticalAlignment="Center"/>
                <TextBlock x:Name="StDef" FontSize="22" FontWeight="Bold" Foreground="#0F172A" Margin="10,0,0,0"/>
              </StackPanel>
              <TextBlock x:Name="StDefSub" Foreground="#64748B" FontSize="12" Margin="0,19,0,0"/>
            </StackPanel></Border>
          </UniformGrid>
          <TextBlock Text="Частые задачи" Style="{StaticResource H2}" Margin="2,4,0,12"/>
          <WrapPanel x:Name="TilesPanel" Margin="0,0,-14,0">
            $(TileB 'TClean' 'clean' 'Очистка мусора' 'Кэш, временные файлы, обновления' '#3B82F6' '#4F46E5')
            $(TileB 'TScan' 'scan' 'Поиск угроз' 'Вирусы в автозапуске, реклама' '#6366F1' '#7C3AED')
            $(TileB 'TStart' 'power' 'Автозагрузка' 'Что тормозит при включении' '#10B981' '#059669')
            $(TileB 'TUsb' 'usb' 'Лечение флешки' 'Файлы стали ярлыками? Сюда' '#F59E0B' '#EA580C')
            $(TileB 'TMaster' 'chat' 'Позвать мастера' 'Проблема? Мастер получит её в Telegram' '#06B6D4' '#0E7490')
            $(TileB 'TKiosk' 'lockscr' 'Браузер сам открывается?' 'Вирус блокирует экран — сюда' '#F43F5E' '#BE123C')
          </WrapPanel>
        </StackPanel>
      </ScrollViewer>

      <!-- ОЧИСТКА -->
      <ScrollViewer x:Name="P_clean" Visibility="Collapsed" VerticalScrollBarVisibility="Auto"><StackPanel>
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'clean' 'Что будет удалено' $cP)
          <TextBlock Style="{StaticResource Desc}" Text="• Временные файлы Windows и всех пользователей&#10;• Кэш браузеров: Chrome, Edge, Яндекс, Opera, Firefox, Brave, Vivaldi&#10;• Кэш видеодрайверов, Discord, Teams, Slack, VS Code&#10;• Скачанные обновления Windows, дампы памяти, отчёты об ошибках"/>
          <Border CornerRadius="10" Background="#F0FDF4" Padding="12,8" Margin="0,12,0,0"><DockPanel>$(Ico 'check' 18 '#16A34A')<TextBlock Margin="10,0,0,0" Foreground="#166534" TextWrapping="Wrap" Text="Пароли, куки, история, закладки и ваши файлы НЕ удаляются."/></DockPanel></Border>
          <CheckBox x:Name="ChkCloseBr" Style="{StaticResource Switch}" IsChecked="True" Margin="0,16,0,0" Content="Закрыть браузеры, чтобы очистить их кэш полностью (вкладки восстановятся)"/>
          <CheckBox x:Name="ChkRecycle" Style="{StaticResource Switch}" Content="Также очистить корзину"/>
        </StackPanel></Border>
        <WrapPanel><Button x:Name="BtnClean" Style="{StaticResource Btn}">$(BtnC 'play' 'Начать очистку')</Button></WrapPanel>
      </StackPanel></ScrollViewer>

      <!-- УГРОЗЫ -->
      <Grid x:Name="P_scan" Visibility="Collapsed">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
        <DockPanel><Button x:Name="BtnScan" Style="{StaticResource Btn}">$(BtnC 'search' 'Начать поиск')</Button><TextBlock Style="{StaticResource Hint}" Text="Красные — угрозы (отмечены сразу). Оранжевые — подозрительные, проверьте сами: это может быть ваша программа."/></DockPanel>
        <Border Grid.Row="1" Style="{StaticResource GridBox}"><DataGrid x:Name="GridScan" Style="{StaticResource DG}"><DataGrid.Columns>
          $(ChkCol) $(PillCol 'УРОВЕНЬ' 'A' '135') $(TxtCol 'ГДЕ' 'B' '220') $(TxtCol 'ЧТО ЗАПУСКАЕТСЯ' 'C' '*') $(TxtCol 'ПОЧЕМУ ПОДОЗРИТЕЛЬНО' 'D' '250')
        </DataGrid.Columns></DataGrid></Border>
        <WrapPanel Grid.Row="2" Margin="0,12,0,0">
          <Button x:Name="BtnFix" Style="{StaticResource BtnRed}">$(BtnC 'scan' 'Обезвредить отмеченное')</Button>
          <Button x:Name="BtnScanAll" Style="{StaticResource Btn2}">$(BtnC 'check' 'Отметить всё')</Button>
          <Button x:Name="BtnScanNone" Style="{StaticResource Btn2}">$(BtnC 'stop' 'Снять отметки')</Button>
        </WrapPanel>
      </Grid>

      <!-- БРАУЗЕР-БЛОКИРОВЩИК -->
      <ScrollViewer x:Name="P_kiosk" Visibility="Collapsed" VerticalScrollBarVisibility="Auto"><Grid Margin="0,0,8,0">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
        <Border CornerRadius="14" Background="#FFF1F2" BorderBrush="#FECDD3" BorderThickness="1" Padding="16,12" Margin="0,0,0,12">
          <DockPanel>$(Ico 'alert' 24 '#E11D48')<StackPanel Margin="12,0,0,0">
            <TextBlock TextWrapping="Wrap" Foreground="#9F1239" FontWeight="SemiBold" Text="Не вводите пароль в окне браузера, которое открылось само на весь экран!"/>
            <TextBlock TextWrapping="Wrap" Foreground="#9F1239" Margin="0,3,0,0" LineHeight="20" Text="Это вирус Amadey + StealC: он открывает Chrome или Edge в «режиме киоска» на странице входа Google и ждёт, пока вы введёте пароль, чтобы украсть его. Как выйти прямо сейчас: Ctrl+Shift+Esc → Диспетчер задач → браузер → «Снять задачу»."/>
          </StackPanel></DockPanel>
        </Border>
        <StackPanel Grid.Row="1">
        <Border CornerRadius="16" Padding="20,16" Margin="0,0,0,12"><Border.Background>$(Grad '#16A34A' '#0D9488')</Border.Background><DockPanel>
          <Button x:Name="BtnCure" DockPanel.Dock="Right" Style="{StaticResource Btn2}" VerticalAlignment="Center" Margin="16,0,0,0">$(BtnC 'zap' 'Вылечить')</Button>
          $(Ico 'scan' 34 'White' 2)
          <StackPanel Margin="16,0,0,0" VerticalAlignment="Center">
            <TextBlock Foreground="White" FontSize="19" FontWeight="Bold" Text="Вылечить браузер одной кнопкой"/>
            <TextBlock Foreground="#ECFDF5" TextWrapping="Wrap" Margin="0,3,0,0" Text="Сама закроет и заблокирует браузеры, найдёт и удалит вирус, проверит ещё раз, включит защиту и вернёт браузеры. Больше ничего нажимать не нужно — 2–5 минут."/>
          </StackPanel>
        </DockPanel></Border>
        <WrapPanel>
          <Button x:Name="BtnKioskScan" Style="{StaticResource BtnRed}">$(BtnC 'search' 'Найти и удалить вирус')</Button>
          <Button x:Name="BtnGuardOn" Style="{StaticResource BtnGreen}">$(BtnC 'scan' 'Включить защиту')</Button>
          <Button x:Name="BtnGuardOff" Style="{StaticResource Btn2}">$(BtnC 'stop' 'Выключить защиту')</Button>
          <Button x:Name="BtnGuardLog" Style="{StaticResource Btn2}">$(BtnC 'clip' 'Журнал защиты')</Button>
          <Button x:Name="BtnSafeOn" Style="{StaticResource Btn2}">$(BtnC 'power' 'Безопасный режим')</Button>
          <Button x:Name="BtnSafeOff" Style="{StaticResource BtnGreen}" Visibility="Collapsed">$(BtnC 'power' 'Выйти из безопасного режима')</Button>
          <Border x:Name="GuardBadge" CornerRadius="10" Padding="12,6" Margin="0,0,0,10" VerticalAlignment="Center" Background="#F1F5F9"><TextBlock x:Name="GuardStatus" FontWeight="SemiBold" Foreground="#475569"/></Border>
        </WrapPanel></StackPanel>
        <Border Grid.Row="2" x:Name="BlockBox" CornerRadius="14" Background="White" BorderBrush="#E2E8F0" BorderThickness="1" Padding="16,10" Margin="0,0,0,12"><DockPanel>
          <StackPanel DockPanel.Dock="Left" Width="250" VerticalAlignment="Center" Margin="0,0,16,0">
            <StackPanel Orientation="Horizontal">$(Ico 'stop' 18 '#DC2626' 2.4)<TextBlock Margin="8,0,0,0" FontWeight="SemiBold" Foreground="#0F172A" FontSize="14.5" Text="Запретить запуск браузера"/></StackPanel>
            <TextBlock TextWrapping="Wrap" Foreground="#64748B" FontSize="12" Margin="0,3,0,0" Text="Если вирус открывает браузер без конца. Пока запрет включён, браузер не откроется вообще — выключите его после лечения."/>
          </StackPanel>
          <WrapPanel x:Name="BlockPanel" VerticalAlignment="Center">
            <CheckBox x:Name="SwB_msedge" Tag="msedge.exe" Style="{StaticResource Switch}" Margin="0,4,22,4" Content="Edge"/>
            <CheckBox x:Name="SwB_chrome" Tag="chrome.exe" Style="{StaticResource Switch}" Margin="0,4,22,4" Content="Chrome"/>
            <CheckBox x:Name="SwB_browser" Tag="browser.exe" Style="{StaticResource Switch}" Margin="0,4,22,4" Content="Яндекс"/>
            <CheckBox x:Name="SwB_brave" Tag="brave.exe" Style="{StaticResource Switch}" Margin="0,4,22,4" Content="Brave"/>
            <CheckBox x:Name="SwB_opera" Tag="opera.exe" Style="{StaticResource Switch}" Margin="0,4,22,4" Content="Opera"/>
            <CheckBox x:Name="SwB_firefox" Tag="firefox.exe" Style="{StaticResource Switch}" Margin="0,4,22,4" Content="Firefox"/>
          </WrapPanel>
        </DockPanel></Border>
        <Border Grid.Row="3" Style="{StaticResource GridBox}" MinHeight="170"><DataGrid x:Name="GridKiosk" Style="{StaticResource DG}"><DataGrid.Columns>
          $(ChkCol) $(PillCol 'УРОВЕНЬ' 'A' '135') $(TxtCol 'ГДЕ' 'B' '230') $(TxtCol 'ЧТО ЗАПУСКАЕТСЯ' 'C' '*') $(TxtCol 'ПОЧЕМУ ПОДОЗРИТЕЛЬНО' 'D' '250')
        </DataGrid.Columns></DataGrid></Border>
        <DockPanel Grid.Row="4" Margin="0,12,0,0"><Button x:Name="BtnKioskFix" Style="{StaticResource BtnRed}">$(BtnC 'scan' 'Обезвредить отмеченное')</Button><TextBlock Style="{StaticResource Hint}" Text="Защита работает в фоне даже без утилиты: если браузер снова откроется в режиме киоска, он закроется за 2 секунды, а запустивший его вирус будет остановлен."/></DockPanel>
      </Grid></ScrollViewer>

      <!-- ПРОЦЕССЫ -->
      <Grid x:Name="P_proc" Visibility="Collapsed">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
        <DockPanel><Button x:Name="BtnProcScan" Style="{StaticResource Btn}">$(BtnC 'proc' 'Проанализировать')</Button><TextBlock Style="{StaticResource Hint}" Text="Сверху — подозрительные, ниже — самые прожорливые."/></DockPanel>
        <Border Grid.Row="1" Style="{StaticResource GridBox}"><DataGrid x:Name="GridProc" Style="{StaticResource DG}"><DataGrid.Columns>
          $(ChkCol) $(TxtCol 'ПРОЦЕСС' 'A' '150') $(TxtCol 'ЦП, %' 'B' '62') $(TxtCol 'ПАМЯТЬ, МБ' 'C' '92') $(PillCol 'СТАТУС' 'F' '140') $(TxtCol 'ПОЧЕМУ' 'D' '*') $(TxtCol 'ПУТЬ К ФАЙЛУ' 'E' '1.4*')
        </DataGrid.Columns></DataGrid></Border>
        <WrapPanel Grid.Row="2" Margin="0,12,0,0">
          <Button x:Name="BtnProcKill" Style="{StaticResource Btn2}">$(BtnC 'stop' 'Завершить отмеченные')</Button>
          <Button x:Name="BtnProcKillQ" Style="{StaticResource BtnRed}">$(BtnC 'trash' 'Завершить и файл в карантин')</Button>
        </WrapPanel>
      </Grid>

      <!-- ЗАЩИТНИК -->
      <ScrollViewer x:Name="P_def" Visibility="Collapsed" VerticalScrollBarVisibility="Auto"><StackPanel>
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'bug' 'Встроенный антивирус Windows' $cP)
          <TextBlock Style="{StaticResource Desc}" Text="Сначала обновятся базы, потом начнётся проверка. Ход проверки — в журнале внизу.&#10;• Быстрая — 5–15 минут, проверяет места, где обычно живут вирусы.&#10;• Полная — весь компьютер, может идти час и больше.&#10;• Автономная — перезагрузка и проверка до запуска Windows. Против руткитов, которые прячутся от обычной проверки."/>
        </StackPanel></Border>
        <WrapPanel>
          <Button x:Name="BtnDefQuick" Style="{StaticResource Btn}">$(BtnC 'play' 'Быстрая проверка')</Button>
          <Button x:Name="BtnDefFull" Style="{StaticResource Btn2}">$(BtnC 'search' 'Полная проверка')</Button>
          <Button x:Name="BtnDefOffline" Style="{StaticResource Btn2}">$(BtnC 'power' 'Автономная (с перезагрузкой)')</Button>
        </WrapPanel>
      </StackPanel></ScrollViewer>

      <!-- ФЛЕШКА -->
      <ScrollViewer x:Name="P_usb" Visibility="Collapsed" VerticalScrollBarVisibility="Auto"><StackPanel>
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'usb' 'Файлы на флешке стали ярлыками или пропали?' $cP)
          <TextBlock Style="{StaticResource Desc}" Text="Утилита удалит ярлыки-вирусы, скрипты и autorun.inf, вернёт видимость спрятанным файлам и папкам и переименует «папку без имени», в которую вирус прячет ваши файлы. Ваши документы не удаляются."/>
          <StackPanel Orientation="Horizontal" Margin="0,16,0,0">
            <ComboBox x:Name="CmbUsb" Width="440"/>
            <Button x:Name="BtnUsbRefresh" Style="{StaticResource Btn2}" Margin="10,0,0,0" Padding="14,8">$(BtnC 'refresh' 'Обновить')</Button>
          </StackPanel>
          <CheckBox x:Name="ChkNoAutorun" Style="{StaticResource Switch}" IsChecked="True" Margin="0,14,0,0" Content="Отключить автозапуск с флешек на этом компьютере (рекомендуется)"/>
        </StackPanel></Border>
        <WrapPanel><Button x:Name="BtnUsbClean" Style="{StaticResource Btn}">$(BtnC 'scan' 'Вылечить накопитель')</Button></WrapPanel>
      </StackPanel></ScrollViewer>

      <!-- БРАУЗЕРЫ -->
      <Grid x:Name="P_br" Visibility="Collapsed">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
        <DockPanel><Button x:Name="BtnBrScan" Style="{StaticResource Btn}">$(BtnC 'search' 'Показать расширения')</Button><TextBlock Style="{StaticResource Hint}" Text="Красные — не из магазина и/или меняют поиск. Удаляйте то, что не ставили сами."/></DockPanel>
        <Border Grid.Row="1" Style="{StaticResource GridBox}"><DataGrid x:Name="GridBr" Style="{StaticResource DG}"><DataGrid.Columns>
          $(ChkCol) $(TxtCol 'БРАУЗЕР / ПРОФИЛЬ' 'A' '190') $(TxtCol 'РАСШИРЕНИЕ' 'B' '*') $(TxtCol 'ПРИЗНАКИ' 'C' '*') $(TxtCol 'ПОЛЬЗОВАТЕЛЬ' 'D' '120')
        </DataGrid.Columns></DataGrid></Border>
        <WrapPanel Grid.Row="2" Margin="0,12,0,0"><Button x:Name="BtnBrRemove" Style="{StaticResource BtnRed}">$(BtnC 'trash' 'Удалить отмеченные')</Button></WrapPanel>
        <Border Grid.Row="3" CornerRadius="12" Background="#EFF6FF" Padding="14,10" Margin="0,2,0,0"><DockPanel>$(Ico 'help' 18 '#2563EB')<TextBlock Margin="10,0,0,0" TextWrapping="Wrap" Foreground="#1E3A8A" FontSize="12.5" Text="Вернуть поиск и стартовую: Chrome / Edge / Brave — Настройки → Сброс настроек. Яндекс — Настройки → Системные → «Сбросить все настройки». Firefox — Справка → Информация для решения проблем → «Очистить Firefox»."/></DockPanel></Border>
      </Grid>

      <!-- ВОССТАНОВЛЕНИЕ WINDOWS -->
      <ScrollViewer x:Name="P_repair" Visibility="Collapsed" VerticalScrollBarVisibility="Auto"><StackPanel>
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'wrench' 'Починить системные файлы (DISM + SFC)' $cR)
          <TextBlock Style="{StaticResource Desc}" Text="Когда помогает: Windows глючит после вирусов или неудачных обновлений, не открывается «Пуск», синие экраны CRITICAL_PROCESS_DIED. Откроется отдельное окно, 15–40 минут, нужен интернет. Не закрывайте окно до надписи ГОТОВО."/>
          <WrapPanel Margin="0,14,0,0"><Button x:Name="BtnSfc" Style="{StaticResource Btn}">$(BtnC 'play' 'Запустить восстановление')</Button></WrapPanel>
        </StackPanel></Border>
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'disk' 'Проверить диск на ошибки' $cR)
          <TextBlock Style="{StaticResource Desc}" Text="Проверка файловой системы без перезагрузки (chkdsk /scan). Если найдутся ошибки — подскажет, как исправить."/>
          <WrapPanel Margin="0,14,0,0"><Button x:Name="BtnChk" Style="{StaticResource Btn2}">$(BtnC 'search' 'Проверить диск')</Button></WrapPanel>
        </StackPanel></Border>
      </StackPanel></ScrollViewer>

      <!-- РАЗБЛОКИРОВКА -->
      <ScrollViewer x:Name="P_unblock" Visibility="Collapsed" VerticalScrollBarVisibility="Auto"><StackPanel>
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'unlock' 'Вернуть то, что заблокировал вирус' $cR)
          <TextBlock Style="{StaticResource Desc}" Text="• Диспетчер задач, редактор реестра, командная строка, панель управления, окно «Выполнить»&#10;• Показ скрытых файлов и расширений (видно, что «фото.jpg.exe» — программа)&#10;• Запуск .exe / .bat / .cmd, если вирус их перехватил&#10;• Защитник Windows, если его отключили через реестр&#10;• Проверка, не сломан ли безопасный режим"/>
          <CheckBox x:Name="ChkGP" Style="{StaticResource Switch}" Margin="0,16,0,0" Content="Также сбросить локальные групповые политики (не на рабочих ПК организации)"/>
        </StackPanel></Border>
        <WrapPanel><Button x:Name="BtnUnblock" Style="{StaticResource Btn}">$(BtnC 'unlock' 'Разблокировать')</Button></WrapPanel>
      </StackPanel></ScrollViewer>

      <!-- СЕТЬ -->
      <ScrollViewer x:Name="P_net" Visibility="Collapsed" VerticalScrollBarVisibility="Auto"><StackPanel>
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'wifi' 'Интернет есть, а сайты не открываются?' $cR)
          <TextBlock Style="{StaticResource Desc}" Text="Отключит прокси (вирусы и реклама часто прописывают свой) и сбросит DNS-кэш. Если у вас VPN-прокси — его потом нужно будет включить заново."/>
          <CheckBox x:Name="ChkWinsock" Style="{StaticResource Switch}" Margin="0,16,0,0" Content="Также сбросить Winsock и TCP/IP (глубокий сброс, нужна перезагрузка)"/>
        </StackPanel></Border>
        <WrapPanel><Button x:Name="BtnNet" Style="{StaticResource Btn}">$(BtnC 'refresh' 'Сбросить сеть')</Button></WrapPanel>
      </StackPanel></ScrollViewer>

      <!-- ТОЧКИ ВОССТАНОВЛЕНИЯ -->
      <Grid x:Name="P_rp" Visibility="Collapsed">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
        <Border Style="{StaticResource Card}"><StackPanel>
          <TextBlock Style="{StaticResource Desc}" Text="Точка восстановления — «снимок» системы. Если после установки программы или драйвера что-то сломалось, Windows можно откатить к нему. Ваши файлы не меняются."/>
          <StackPanel Orientation="Horizontal" Margin="0,14,0,0">
            <TextBox x:Name="TxtRpDesc" Width="320" Text="Перед изменениями"/>
            <Button x:Name="BtnRpCreate" Style="{StaticResource Btn}" Margin="10,0,10,0">$(BtnC 'plus' 'Создать точку')</Button>
            <Button x:Name="BtnRpOpen" Style="{StaticResource Btn2}" Margin="0">$(BtnC 'history' 'Откатить систему...')</Button>
          </StackPanel>
        </StackPanel></Border>
        <Border Grid.Row="1" Style="{StaticResource GridBox}"><DataGrid x:Name="GridRp" Style="{StaticResource DG}"><DataGrid.Columns>
          $(TxtCol 'ДАТА' 'A' '170') $(TxtCol 'ОПИСАНИЕ' 'B' '*')
        </DataGrid.Columns></DataGrid></Border>
      </Grid>

      <!-- АВТОЗАГРУЗКА -->
      <Grid x:Name="P_start" Visibility="Collapsed">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
        <DockPanel><Button x:Name="BtnStRefresh" Style="{StaticResource Btn2}">$(BtnC 'refresh' 'Обновить список')</Button><TextBlock Style="{StaticResource Hint}" Text="Выключите переключатель — программа перестанет запускаться вместе с Windows. Применяется сразу, программа не удаляется, можно включить обратно."/></DockPanel>
        <Border Grid.Row="1" Style="{StaticResource GridBox}"><DataGrid x:Name="GridStart" Style="{StaticResource DG}"><DataGrid.Columns>
          $(SwitchCol 'ВКЛ') $(TxtCol 'ПРОГРАММА' 'A' '210') $(TxtCol 'ОТКУДА' 'B' '200') $(TxtCol 'КОМАНДА' 'C' '*')
        </DataGrid.Columns></DataGrid></Border>
      </Grid>

      <!-- УСКОРЕНИЕ -->
      <ScrollViewer x:Name="P_tweak" Visibility="Collapsed" VerticalScrollBarVisibility="Auto"><StackPanel>
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'zap' 'Что отключить' $cS)
          <CheckBox x:Name="TwTele" Style="{StaticResource Switch}" IsChecked="True" Content="Телеметрию и сбор данных Microsoft (службы DiagTrack и др.)"/>
          <CheckBox x:Name="TwAds" Style="{StaticResource Switch}" IsChecked="True" Content="Рекламу и «рекомендации» в Пуске, автоустановку Candy Crush и подобного"/>
          <CheckBox x:Name="TwBg" Style="{StaticResource Switch}" IsChecked="True" Content="Фоновые приложения из Microsoft Store"/>
          <CheckBox x:Name="TwCortana" Style="{StaticResource Switch}" IsChecked="True" Content="Cortana и интернет-поиск Bing в «Пуске»"/>
          <CheckBox x:Name="TwGame" Style="{StaticResource Switch}" IsChecked="True" Content="Игровую панель Xbox и фоновую запись видео"/>
          <CheckBox x:Name="TwVisual" Style="{StaticResource Switch}" Content="Анимации и прозрачность Windows (для слабых компьютеров)"/>
          <CheckBox x:Name="TwPower" Style="{StaticResource Switch}" Content="Электропитание «Максимальная производительность» (ноутбук сядет быстрее)"/>
          <TextBlock Style="{StaticResource Hint}" Margin="0,14,0,0" Text="Всё можно вернуть: «Карантин и откат» → «Ускорение Windows»."/>
        </StackPanel></Border>
        <WrapPanel><Button x:Name="BtnTweak" Style="{StaticResource BtnGreen}">$(BtnC 'zap' 'Применить')</Button></WrapPanel>
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'power' 'Питание и загрузка' $cP)
          <WrapPanel>
            <Button x:Name="BtnFastOn" Style="{StaticResource BtnGreen}">$(BtnC 'power' 'Включить быстрый запуск')</Button>
            <Button x:Name="BtnFastOff" Style="{StaticResource Btn2}">$(BtnC 'power' 'Выключить быстрый запуск')</Button>
            <Button x:Name="BtnBios" Style="{StaticResource Btn2}">$(BtnC 'power' 'Перезагрузить в BIOS')</Button>
            <Button x:Name="BtnBootMenu" Style="{StaticResource Btn2}">$(BtnC 'usb' 'Меню загрузки (выбор диска)')</Button>
          </WrapPanel>
          <StackPanel Orientation="Horizontal" Margin="0,12,0,0">
            <TextBlock Text="Выключить ПК через" VerticalAlignment="Center" Foreground="#475569"/>
            <TextBox x:Name="TxtShutMin" Width="64" Text="30" Margin="8,0,8,0"/>
            <TextBlock Text="мин" VerticalAlignment="Center" Foreground="#475569"/>
            <Button x:Name="BtnShutTimer" Style="{StaticResource Btn2}" Margin="12,0,0,0">$(BtnC 'power' 'Запустить таймер')</Button>
            <Button x:Name="BtnShutCancel" Style="{StaticResource Btn2}" Margin="8,0,0,0">$(BtnC 'stop' 'Отменить')</Button>
          </StackPanel>
        </StackPanel></Border>
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'clean' 'Обслуживание и место' $cS)
          <WrapPanel>
            <Button x:Name="BtnDefrag" Style="{StaticResource Btn2}">$(BtnC 'chip' 'Оптимизировать диски')</Button>
            <Button x:Name="BtnWinSxS" Style="{StaticResource Btn2}">$(BtnC 'clean' 'Очистить хранилище (WinSxS)')</Button>
            <Button x:Name="BtnPrintFix" Style="{StaticResource Btn2}">$(BtnC 'clean' 'Очистить очередь печати')</Button>
            <Button x:Name="BtnDebloat" Style="{StaticResource Btn2}">$(BtnC 'trash' 'Удалить лишние приложения')</Button>
            <Button x:Name="BtnHeavySvc" Style="{StaticResource Btn2}">$(BtnC 'stop' 'Завершить тяжёлую службу')</Button>
          </WrapPanel>
        </StackPanel></Border>
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'folder' 'Проводник и система' $cP)
          <WrapPanel>
            <Button x:Name="BtnExplorer" Style="{StaticResource Btn2}">$(BtnC 'folder' 'Перезапустить проводник')</Button>
            <Button x:Name="BtnIconCache" Style="{StaticResource Btn2}">$(BtnC 'zap' 'Пересобрать кэш значков')</Button>
            <Button x:Name="BtnOneDrive" Style="{StaticResource Btn2}">$(BtnC 'folder' 'Отключить OneDrive')</Button>
          </WrapPanel>
        </StackPanel></Border>
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'scan' 'Обновления Windows' $cR)
          <WrapPanel>
            <Button x:Name="BtnUninstUpd" Style="{StaticResource Btn2}">$(BtnC 'trash' 'Удалить обновление Windows')</Button>
            <Button x:Name="BtnNoForceUpd" Style="{StaticResource Btn2}">$(BtnC 'stop' 'Отключить принудительные обновления')</Button>
          </WrapPanel>
        </StackPanel></Border>
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'trash' 'Программы и файлы' $cR)
          <WrapPanel>
            <Button x:Name="BtnUninstall" Style="{StaticResource Btn2}">$(BtnC 'trash' 'Удалить программу начисто')</Button>
            <Button x:Name="BtnDelLocked" Style="{StaticResource Btn2}">$(BtnC 'trash' 'Удалить заблокированный файл')</Button>
            <Button x:Name="BtnTakeOwn" Style="{StaticResource Btn2}">$(BtnC 'scan' 'Стать владельцем файла/папки')</Button>
          </WrapPanel>
        </StackPanel></Border>
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'clip' 'Диагностика' $cD)
          <WrapPanel>
            <Button x:Name="BtnBattery" Style="{StaticResource Btn2}">$(BtnC 'chip' 'Отчёт о батарее')</Button>
            <Button x:Name="BtnDiag" Style="{StaticResource Btn2}">$(BtnC 'clip' 'Собрать диагностику в архив')</Button>
          </WrapPanel>
        </StackPanel></Border>
      </StackPanel></ScrollViewer>

      <!-- ОТЧЁТ -->
      <ScrollViewer x:Name="P_report" Visibility="Collapsed" VerticalScrollBarVisibility="Auto"><StackPanel>
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'clip' 'Всё о компьютере в одном файле' $cD)
          <TextBlock Style="{StaticResource Desc}" Text="Windows и активация, ключ из BIOS, модель, процессор, планки памяти и свободные слоты, видеокарта, здоровье и износ дисков (SMART), батарея ноутбука, сеть, антивирус, сбои и синие экраны, список установленных программ. Отчёт откроется в Блокноте и сохранится в папке с отчётами — удобно отправить клиенту."/>
        </StackPanel></Border>
        <WrapPanel><Button x:Name="BtnReport" Style="{StaticResource Btn}">$(BtnC 'clip' 'Сформировать отчёт')</Button></WrapPanel>
      </StackPanel></ScrollViewer>

      <!-- БОЛЬШИЕ ФАЙЛЫ -->
      <Grid x:Name="P_big" Visibility="Collapsed">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
        <StackPanel Orientation="Horizontal" Margin="0,0,0,8">
          <TextBox x:Name="TxtBigPath" Width="260" Text="C:\"/>
          <Button x:Name="BtnBigScan" Style="{StaticResource Btn}" Margin="10,0,0,0">$(BtnC 'search' 'Найти, что занимает место')</Button>
        </StackPanel>
        <Border Grid.Row="1" Style="{StaticResource GridBox}"><DataGrid x:Name="GridBig" Style="{StaticResource DG}"><DataGrid.Columns>
          $(ChkCol) $(TxtCol 'РАЗМЕР' 'A' '100') $(PillCol 'ТИП' 'B' '96') $(TxtCol 'ПУТЬ' 'C' '*')
        </DataGrid.Columns></DataGrid></Border>
        <WrapPanel Grid.Row="2" Margin="0,12,0,0">
          <Button x:Name="BtnBigOpen" Style="{StaticResource Btn2}">$(BtnC 'folder' 'Показать в проводнике')</Button>
          <Button x:Name="BtnBigDel" Style="{StaticResource BtnRed}">$(BtnC 'trash' 'Удалить отмеченное в корзину')</Button>
          <Button x:Name="BtnHiber" Style="{StaticResource Btn2}">$(BtnC 'power' 'Отключить гибернацию')</Button>
        </WrapPanel>
      </Grid>

      <!-- СИНИЕ ЭКРАНЫ -->
      <Grid x:Name="P_bsod" Visibility="Collapsed">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
        <DockPanel><Button x:Name="BtnBsod" Style="{StaticResource Btn}">$(BtnC 'search' 'Проанализировать')</Button><TextBlock Style="{StaticResource Hint}" Text="Найдёт синие экраны, внезапные выключения, аппаратные ошибки и ошибки диска, объяснит причину простыми словами и предложит лечение."/></DockPanel>
        <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" Margin="0,6,0,0"><StackPanel x:Name="BsodList" Margin="0,0,8,0"/></ScrollViewer>
      </Grid>

      <!-- ДРАЙВЕРЫ -->
      <ScrollViewer x:Name="P_drv" Visibility="Collapsed" VerticalScrollBarVisibility="Auto"><StackPanel>
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'down' 'Сохранить драйверы перед переустановкой Windows' $cV)
          <TextBlock Style="{StaticResource Desc}" Text="Скопирует все установленные сторонние драйверы (видео, звук, сеть, чипсет...) в выбранную папку. Сохраните её на флешку."/>
          <WrapPanel Margin="0,14,0,0"><Button x:Name="BtnDrvExport" Style="{StaticResource Btn}">$(BtnC 'save' 'Сохранить драйверы...')</Button></WrapPanel>
        </StackPanel></Border>
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'up' 'Установить драйверы из папки' $cV)
          <TextBlock Style="{StaticResource Desc}" Text="После переустановки Windows выберите папку с сохранёнными драйверами — всё установится автоматически."/>
          <WrapPanel Margin="0,14,0,0"><Button x:Name="BtnDrvInstall" Style="{StaticResource Btn2}">$(BtnC 'folder' 'Установить из папки...')</Button></WrapPanel>
        </StackPanel></Border>
      </StackPanel></ScrollViewer>

      <!-- WI-FI -->
      <Grid x:Name="P_wifi" Visibility="Collapsed">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
        <DockPanel><Button x:Name="BtnWifi" Style="{StaticResource Btn}">$(BtnC 'eye' 'Показать пароли')</Button><TextBlock Style="{StaticResource Hint}" Text="Сети, к которым этот компьютер когда-либо подключался. Выделите строку и нажмите Ctrl+C, чтобы скопировать."/></DockPanel>
        <Border Grid.Row="1" Style="{StaticResource GridBox}"><DataGrid x:Name="GridWifi" Style="{StaticResource DG}" FontSize="14"><DataGrid.Columns>
          $(TxtCol 'СЕТЬ' 'A' '*') $(TxtCol 'ПАРОЛЬ' 'B' '*') $(TxtCol 'ЗАЩИТА' 'C' '150')
        </DataGrid.Columns></DataGrid></Border>
        <WrapPanel Grid.Row="2" Margin="0,12,0,0"><Button x:Name="BtnWifiSave" Style="{StaticResource Btn2}">$(BtnC 'save' 'Сохранить в файл')</Button></WrapPanel>
      </Grid>

      <!-- ПЕРЕИМЕНОВАНИЕ -->
      <ScrollViewer x:Name="P_rename" Visibility="Collapsed" VerticalScrollBarVisibility="Auto"><StackPanel>
        <Border Style="{StaticResource Card}"><DockPanel>$(Ico 'chip' 22 $cV)<TextBlock x:Name="RenInfo" Style="{StaticResource Desc}" Foreground="#1E293B" Margin="12,0,0,0"/></DockPanel></Border>
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'pencil' 'Новые имена (только латиница)' $cV)
          <Grid Margin="0,6,0,0">
            <Grid.ColumnDefinitions><ColumnDefinition Width="230"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Grid.RowDefinitions><RowDefinition Height="48"/><RowDefinition Height="48"/><RowDefinition Height="48"/></Grid.RowDefinitions>
            <TextBlock Text="Новое имя компьютера:" VerticalAlignment="Center" Foreground="#475569"/>
            <TextBox x:Name="TxtNewPc" Grid.Column="1" Width="300" HorizontalAlignment="Left" ToolTip="Например HOME-PC. Пусто — не менять"/>
            <TextBlock Grid.Row="1" Text="Какого пользователя:" VerticalAlignment="Center" Foreground="#475569"/>
            <ComboBox x:Name="CmbRenUser" Grid.Row="1" Grid.Column="1" Width="520" HorizontalAlignment="Left"/>
            <TextBlock Grid.Row="2" Text="Новое имя пользователя:" VerticalAlignment="Center" Foreground="#475569"/>
            <TextBox x:Name="TxtNewUser" Grid.Row="2" Grid.Column="1" Width="300" HorizontalAlignment="Left" ToolTip="Например Ivan"/>
          </Grid>
          <WrapPanel Margin="0,16,0,0">
            <Button x:Name="BtnRename" Style="{StaticResource BtnRed}">$(BtnC 'pencil' 'Переименовать')</Button>
            <Button x:Name="BtnRenUndo" Style="{StaticResource Btn2}" Visibility="Collapsed">$(BtnC 'undo' 'Отменить незавершённое')</Button>
          </WrapPanel>
        </StackPanel></Border>
        <Border Style="{StaticResource Card}"><StackPanel>
          $(H2I 'help' 'Как это проходит' $cV)
          <TextBlock Style="{StaticResource Desc}" Text="1. Включается встроенный Администратор со случайным паролем и одноразовым автовходом.&#10;2. Перезагрузка — Windows сама входит под Администратором, переименовывает пользователя и папку профиля, исправляет пути в реестре (2–5 минут, окно не закрывать).&#10;3. Автовход и Администратор выключаются, ещё одна перезагрузка.&#10;4. Входите под своей учёткой как обычно — пароль и PIN прежние. Откроется блокнот с отчётом.&#10;Со старой папки остаётся скрытая ссылка, поэтому старые ярлыки продолжат работать."/>
        </StackPanel></Border>
      </StackPanel></ScrollViewer>

      <!-- КАРАНТИН -->
      <Grid x:Name="P_quar" Visibility="Collapsed">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
        <DockPanel><Button x:Name="BtnQRefresh" Style="{StaticResource Btn2}">$(BtnC 'refresh' 'Обновить')</Button><TextBlock Style="{StaticResource Hint}" Text="Каждая строка — одно действие утилиты. Откат вернёт удалённые файлы, записи реестра, задачи и настройки как было."/></DockPanel>
        <Border Grid.Row="1" Style="{StaticResource GridBox}"><DataGrid x:Name="GridQ" Style="{StaticResource DG}"><DataGrid.Columns>
          $(ChkCol) $(TxtCol 'КОГДА' 'A' '180') $(TxtCol 'ЧТО ДЕЛАЛИ' 'B' '*') $(TxtCol 'ИЗМЕНЕНИЙ' 'C' '110')
        </DataGrid.Columns></DataGrid></Border>
        <WrapPanel Grid.Row="2" Margin="0,12,0,0"><Button x:Name="BtnQRestore" Style="{StaticResource Btn}">$(BtnC 'undo' 'Откатить отмеченное')</Button></WrapPanel>
      </Grid>

      <!-- СПРАВКА -->
      <ScrollViewer x:Name="P_help" Visibility="Collapsed" VerticalScrollBarVisibility="Auto">
        <Border Style="{StaticResource Card}"><TextBlock x:Name="HelpText" Style="{StaticResource Desc}" Foreground="#1E293B"/></Border>
      </ScrollViewer>
    </Grid>

    <DockPanel Grid.Row="2" Margin="0,12,0,8" LastChildFill="True">
      <Button x:Name="BtnLogDown" DockPanel.Dock="Right" Style="{StaticResource Btn2}" Padding="10,5" Margin="8,0,0,0" FontSize="12">$(BtnC 'chevdn' 'Свернуть')</Button>
      <Button x:Name="BtnLogUp" DockPanel.Dock="Right" Style="{StaticResource Btn2}" Padding="10,5" Margin="8,0,0,0" FontSize="12">$(BtnC 'chevup' 'Развернуть')</Button>
      <Button x:Name="BtnLogFolder" DockPanel.Dock="Right" Style="{StaticResource Btn2}" Padding="12,5" Margin="8,0,0,0" FontSize="12">$(BtnC 'folder' 'Папка с отчётами')</Button>
      <Button x:Name="BtnLogClear" DockPanel.Dock="Right" Style="{StaticResource Btn2}" Padding="12,5" Margin="0" FontSize="12">$(BtnC 'trash' 'Очистить')</Button>
      <StackPanel Orientation="Horizontal" VerticalAlignment="Center">$(Ico 'clip' 16 '#475569')<TextBlock Text="Журнал" FontWeight="SemiBold" Foreground="#334155" Margin="8,0,0,0"/></StackPanel>
    </DockPanel>
    <Border x:Name="LogBorder" Grid.Row="3" CornerRadius="14" Padding="4" Height="190" ClipToBounds="True">
      <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="1,1"><GradientStop Color="#0F172A" Offset="0"/><GradientStop Color="#1E1B4B" Offset="1"/></LinearGradientBrush></Border.Background>
      <Border.Effect><DropShadowEffect BlurRadius="16" ShadowDepth="3" Direction="270" Opacity="0.18" Color="#0F172A"/></Border.Effect>
      <RichTextBox x:Name="LogBox" IsReadOnly="True" BorderThickness="0" Background="Transparent" Foreground="#E2E8F0" FontFamily="Consolas" FontSize="12.5" VerticalScrollBarVisibility="Auto" Padding="8,6"/>
    </Border>
    <DockPanel Grid.Row="4" Margin="2,10,0,0">
      <TextBlock x:Name="TxtVer" DockPanel.Dock="Right" Text="v2" Foreground="#94A3B8" FontSize="12"/>
      <Viewbox x:Name="Spin" Width="16" Height="16" Visibility="Collapsed" Margin="0,0,8,0" RenderTransformOrigin="0.5,0.5">
        <Viewbox.RenderTransform><RotateTransform x:Name="SpinRot"/></Viewbox.RenderTransform>
        <Canvas Width="24" Height="24"><Path Data="M12 3 A9 9 0 1 1 3 12" Stroke="#2563EB" StrokeThickness="3" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/></Canvas>
      </Viewbox>
      <TextBlock x:Name="TxtStatus" Text="Готово" Foreground="#64748B"/>
    </DockPanel>

    <Border x:Name="Toast" Grid.RowSpan="5" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,10,200" CornerRadius="14" Padding="18,14" Background="#0F172A" Opacity="0" IsHitTestVisible="False" MaxWidth="440">
      <Border.RenderTransform><TranslateTransform x:Name="ToastT" Y="24"/></Border.RenderTransform>
      <Border.Effect><DropShadowEffect BlurRadius="30" ShadowDepth="8" Direction="270" Opacity="0.35" Color="#0F172A"/></Border.Effect>
      <DockPanel>
        <Border x:Name="ToastDot" Width="28" Height="28" CornerRadius="14" Background="#22C55E" VerticalAlignment="Top" Margin="0,0,12,0">$(Ico 'check' 16 'White' 2.6)</Border>
        <TextBlock x:Name="ToastText" Foreground="White" TextWrapping="Wrap" VerticalAlignment="Center" LineHeight="20"/>
      </DockPanel>
    </Border>
  </Grid>
</Grid>
</Window>
"@


[xml]$xmlDoc = $Xaml
$win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xmlDoc))
foreach ($m in [regex]::Matches($Xaml, 'x:Name="([A-Za-z_][A-Za-z0-9_]*)"')) {
    $n = $m.Groups[1].Value
    if ($n -eq 'b') { continue }
    $c = $win.FindName($n)
    if ($c) { Set-Variable -Name $n -Value $c -Scope Script }
}

# прокрутка колёсиком над таблицей результатов (иначе колесо застревает в DataGrid)
function Add-WheelForward($inner, $scroller) {
    if (-not $inner -or -not $scroller) { return }
    $inner.Add_PreviewMouseWheel({
        param($s, $e)
        $scroller.ScrollToVerticalOffset($scroller.VerticalOffset - $e.Delta)
        $e.Handled = $true
    }.GetNewClosure())
}
Add-WheelForward $GridKiosk $P_kiosk

# ---------------------------------------------------------------- помощники интерфейса
$BrushConv = New-Object System.Windows.Media.BrushConverter
$LogColors = @{ Green = '#4ADE80'; Red = '#F87171'; Yellow = '#FBBF24'; DarkYellow = '#FBBF24'; Cyan = '#93C5FD'; DarkGray = '#94A3B8'; Gray = '#E2E8F0' }
$LogBox.Document.PagePadding = New-Object System.Windows.Thickness 0
function Append-Log([string]$entry) {
    $i = $entry.IndexOf('|')
    if ($i -lt 0) { $c = 'Gray'; $t = $entry } else { $c = $entry.Substring(0, $i); $t = $entry.Substring($i + 1) }
    $col = $LogColors[$c]; if (-not $col) { $col = '#E2E8F0' }
    $p = New-Object System.Windows.Documents.Paragraph
    $p.Margin = New-Object System.Windows.Thickness 0
    $r = New-Object System.Windows.Documents.Run
    $r.Text = $t
    $r.Foreground = $BrushConv.ConvertFromString($col)
    if ($c -eq 'Cyan') { $r.FontWeight = [System.Windows.FontWeights]::SemiBold }
    $p.Inlines.Add($r)
    $LogBox.Document.Blocks.Add($p)
    if ($LogBox.Document.Blocks.Count -gt 3000) { $LogBox.Document.Blocks.Remove($LogBox.Document.Blocks.FirstBlock) }
    $LogBox.ScrollToEnd()
}
function Ask([string]$t) { return ([System.Windows.MessageBox]::Show($win, (T $t), 'PocketCleaner', 'YesNo', 'Question') -eq 'Yes') }
function Anim($target, $prop, [double]$from, [double]$to, [int]$ms, [int]$delay = 0) {
    $a = New-Object System.Windows.Media.Animation.DoubleAnimation
    $a.From = $from; $a.To = $to
    $a.Duration = New-Object System.Windows.Duration ([TimeSpan]::FromMilliseconds($ms))
    $a.BeginTime = [TimeSpan]::FromMilliseconds($delay)
    $e = New-Object System.Windows.Media.Animation.CubicEase; $e.EasingMode = 'EaseOut'; $a.EasingFunction = $e
    $target.BeginAnimation($prop, $a)
}
$ToastTimer = New-Object System.Windows.Threading.DispatcherTimer
$ToastTimer.Interval = [TimeSpan]::FromSeconds(5)
$ToastTimer.Add_Tick({
    $ToastTimer.Stop()
    Anim $Toast ([System.Windows.UIElement]::OpacityProperty) 1 0 300
    Anim $ToastT ([System.Windows.Media.TranslateTransform]::YProperty) 0 24 300
})
function Info([string]$t, [string]$kind = 'ok') {
    $col = @{ ok = '#22C55E'; warn = '#F59E0B'; err = '#EF4444' }[$kind]
    $ToastDot.Background = $BrushConv.ConvertFromString($col)
    $t = T $t
    $ToastText.Text = $t
    $ToastTimer.Stop()
    $ToastTimer.Interval = [TimeSpan]::FromSeconds([math]::Min(12, 4 + $t.Length / 40))
    Anim $Toast ([System.Windows.UIElement]::OpacityProperty) 0 1 260
    Anim $ToastT ([System.Windows.Media.TranslateTransform]::YProperty) 24 0 320
    $ToastTimer.Start()
}
function Warn([string]$t) { Info $t 'warn' }
function Set-Busy([bool]$b, [string]$text) {
    if ($b) {
        $Spin.Visibility = 'Visible'
        $a = New-Object System.Windows.Media.Animation.DoubleAnimation 0, 360, (New-Object System.Windows.Duration ([TimeSpan]::FromMilliseconds(900)))
        $a.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
        $SpinRot.BeginAnimation([System.Windows.Media.RotateTransform]::AngleProperty, $a)
        $TxtStatus.Foreground = $BrushConv.ConvertFromString('#2563EB')
        $win.Cursor = [System.Windows.Input.Cursors]::AppStarting
    } else {
        $SpinRot.BeginAnimation([System.Windows.Media.RotateTransform]::AngleProperty, $null)
        $Spin.Visibility = 'Collapsed'
        $TxtStatus.Foreground = $BrushConv.ConvertFromString('#64748B')
        $win.Cursor = $null
    }
    $TxtStatus.Text = T $text
}
function New-Row($a, $b, $c, $d, $e, [string]$brush, $tag, [bool]$sel = $false) {
    $r = New-Object PCRow2
    $r.A = [string]$a; $r.B = [string]$b; $r.C = [string]$c; $r.D = [string]$d; $r.E = [string]$e
    if ($brush) { $r.Brush = $brush }
    $r.Tag = $tag; $r.Sel = $sel
    return $r
}
function Tr-Row($r) {
    if ($null -eq $r.O) { $r.O = [string[]]@($r.A, $r.B, $r.C, $r.D, $r.E, $r.F) }
    $r.A = T $r.O[0]; $r.B = T $r.O[1]; $r.C = T $r.O[2]; $r.D = T $r.O[3]; $r.E = T $r.O[4]; $r.F = T $r.O[5]
}
function Set-Rows($grid, $rows) {
    $list = New-Object System.Collections.Generic.List[object]
    foreach ($r in @($rows)) { if ($r) { Tr-Row $r; $list.Add($r) } }
    $grid.ItemsSource = $list
}
function Get-Checked($grid) { return @($grid.ItemsSource | Where-Object { $_.Sel }) }
function Remove-Rows($grid, $rows) { $keep = @($grid.ItemsSource | Where-Object { $rows -notcontains $_ }); Set-Rows $grid $keep }

$script:Job = $null
function Run-Task([string]$status, [scriptblock]$work, $argsHash, [scriptblock]$onDone) {
    if ($Sync.Busy) { Warn 'Подождите — ещё выполняется предыдущая операция (см. внизу окна).'; return }
    $Sync.Busy = $true; $Sync.Args = $argsHash; $Sync.Result = $null
    Set-Busy $true $status
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'
    $rs.Open()
    $rs.SessionStateProxy.SetVariable('Sync', $Sync)
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $code = $BackendCode + "`n" + 'try {' + "`n" + $work.ToString() + "`n" + '} catch { Say ("Ошибка: " + $_.Exception.Message) "Red" }'
    [void]$ps.AddScript($code)
    $script:Job = @{ PS = $ps; RS = $rs; H = $ps.BeginInvoke(); Done = $onDone; Status = $status }
}

$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(150)
$timer.Add_Tick({
    $m = $null
    $k = 0
    while ($k -lt 400 -and $Sync.Queue.TryDequeue([ref]$m)) { Append-Log $m; $k++ }
    if ($script:Job -and $script:Job.H.IsCompleted) {
        $j = $script:Job; $script:Job = $null
        try { [void]$j.PS.EndInvoke($j.H) } catch { Append-Log ('Red|Ошибка: ' + $_.Exception.Message) }
        try { $j.PS.Dispose(); $j.RS.Close() } catch {}
        while ($Sync.Queue.TryDequeue([ref]$m)) { Append-Log $m }
        $Sync.Busy = $false
        Set-Busy $false 'Готово'
        if ($j.Done) { try { & $j.Done $Sync.Result } catch { Append-Log ('Red|Ошибка интерфейса: ' + $_.Exception.Message) } }
    }
})

# ---------------------------------------------------------------- страницы
$PageInfo = [ordered]@{
    home    = @('Главная', 'Выберите задачу слева или нажмите «Быстрая проверка». Всё, что утилита удаляет или меняет, сохраняется — вернуть можно в разделе «Карантин и откат».')
    clean   = @('Очистка мусора', 'Удаляет временные файлы и кэш, которые копятся годами и занимают гигабайты. Безопасно: личные данные не трогаются.')
    g_prot  = @('Защита и чистка', 'Вирусы, реклама, майнеры, мусор — всё, что мешает работать.')
    g_rep   = @('Ремонт', 'Если Windows сломалась, что-то заблокировано или не работает интернет.')
    g_spd   = @('Скорость', 'Чтобы компьютер быстрее включался и меньше тормозил.')
    g_diag  = @('Диагностика', 'Что с компьютером: железо, диски, синие экраны, место на диске.')
    g_fix   = @('Частые проблемы', 'Что-то не работает? Выберите проблему — программа сама найдёт причину и починит.')
    tg      = @('Telegram не работает', 'Крутится «Соединение» и сообщения не приходят. Программа сама проверит время, брандмауэр, hosts, прокси, сеть и связь с серверами Telegram и всё починит.')
    printer = @('Принтер не печатает', 'Документы висят в очереди, принтер «автономно» или печатает не тот. Программа сама очистит очередь, перезапустит печать, выберет нужный принтер и отправит пробную страницу.')
    inet    = @('Нет интернета', 'Пошагово проверит кабель или Wi-Fi, адрес, роутер, провайдера, DNS и прокси — починит, что можно, и скажет, где обрыв.')
    wu      = @('Обновления не ставятся', 'Сбрасывает Центр обновления Windows: кэш, службы и поиск обновлений.')
    startm  = @('Не работает Пуск или поиск', 'Кнопка Пуск не нажимается, поиск пустой, панель задач зависла. Программа перезапустит и перерегистрирует компоненты.')
    sound   = @('Нет звука или микрофона', 'Перезапустит звук, включит отключённые устройства, уберёт «без звука», включит микрофон и доступ к нему.')
    slow    = @('Компьютер тормозит', 'Всё сразу: опасные процессы, лишняя автозагрузка, мусор, режим питания — и подскажет, если не хватает памяти или нужен SSD.')
    usbfix  = @('Не видит флешку', 'Компьютер не показывает флешку. Программа снимет запреты, перезапустит USB-устройства и назначит флешке букву.')
    office  = @('Word, Excel или 1С не работают', 'Закроет зависшие Word, Excel и 1С, заменит повреждённый шаблон, восстановит Office и очистит кэш 1С.')
    assoc   = @('Не открываются файлы', 'Не запускаются программы или ярлыки, файлы открываются не той программой. Программа уберёт перехват вирусом и сломанные привязки.')
    eimzo   = @('E-IMZO не работает', 'Сайт не видит ключ или подпись не проходит. Программа исправит время, запустит E-IMZO и найдёт ключи.')
    camera  = @('Не работает камера', 'Камера не включается в Zoom, Telegram или браузере. Программа разрешит доступ, снимет запреты и перезапустит камеру.')
    kbd     = @('Раскладка и клавиатура', 'Не переключается язык, пропала раскладка, NumLock выключается, клавиши залипают. Программа всё вернёт.')
    display = @('Монитор и экран', 'Не работает второй монитор, низкое разрешение или мерцание. Программа проверит драйвер видеокарты и включит мониторы.')
    netshare = @('Не видно сетевых папок', 'Не открываются общие папки, не видно других компьютеров в сети. Программа включит сетевое обнаружение и общий доступ.')
    scanner = @('Не работает сканер', 'Сканер или МФУ не сканирует. Программа перезапустит службу сканирования и устройство.')
    gov     = @('Не открываются госсайты', 'my.gov.uz, soliq.uz, didox.uz пишут ошибку или не открываются. Программа исправит время, защищённое соединение, hosts, прокси и кэш браузеров.')
    bt      = @('Bluetooth, мышь, тачпад', 'Bluetooth не включается, мышь или тачпад не реагируют. Программа перезапустит устройства и службы.')
    pos     = @('Чековый принтер и сканер штрихкодов', 'Не печатает чековый принтер, касса не видит сканер штрихкодов. Программа проверит COM-порты, драйверы и очереди.')
    master  = @('Позвать мастера', 'Опишите проблему — мастер получит её в Telegram со скриншотом и данными компьютера и свяжется с вами по телефону.')
    mcfg    = @('Настройки мастера', 'Скрытая страница (Ctrl+Shift+M): Telegram-бот, куда приходят заявки коллег.')
    search  = @('Поиск', 'Напишите, что не работает или что нужно сделать — например «браузер», «принтер», «ворд», «пуск».')
    g_svc   = @('Обслуживание', 'Драйверы, Wi-Fi, переименование и удалённая помощь коллегам.')
    check   = @('Проверка в один клик', 'Всё сразу за несколько минут: угрозы, вирус-блокировщик, процессы, сеть, уведомления, диски и Защитник. В конце — понятный итог.')
    notif   = @('Уведомления сайтов', 'Убирает рекламу, которая всплывает в углу экрана от сайтов, которым когда-то нажали «Разрешить уведомления».')
    dns     = @('DNS и прокси', 'Находит подмену DNS, прокси и поддельные сертификаты — так вирусы незаметно подсовывают фальшивые сайты банков и почты.')
    disk    = @('Здоровье диска', 'Показывает, не пора ли менять диск: SMART, износ SSD, температура и ошибки.')
    remote  = @('Удалённая помощь', 'Подключение к компьютеру коллеги через интернет встроенной «Быстрой помощью» Windows — без AnyDesk и установки.')
    kiosk   = @('Браузер-блокировщик', 'Лечит вирусы в браузерах: сам открывает Chrome или Edge на весь экран, открывает кучу вкладок, подменяет поиск и домашнюю страницу, подсовывает расширения.')
    scan    = @('Поиск угроз', 'Проверяет все места, откуда запускаются вирусы и рекламный мусор: автозапуск, задачи, службы, скрытые WMI-подписки, hosts, прокси, политики браузеров, ярлыки.')
    proc    = @('Процессы и майнеры', 'Показывает, что сейчас грузит процессор и память, и находит майнеры и программы, которые выдают себя за системные.')
    def     = @('Проверка Защитником', 'Запускает встроенный антивирус Windows с обновлением баз.')
    usb     = @('Лечение флешки', 'Убирает «ярлыковый вирус» и возвращает спрятанные файлы.')
    br      = @('Расширения браузеров', 'Список всех расширений во всех браузерах и профилях. Рекламные и шпионские можно удалить.')
    repair  = @('Восстановление Windows', 'Починка повреждённых системных файлов и проверка диска встроенными средствами Windows.')
    unblock = @('Разблокировка', 'Возвращает то, что вирусы блокируют, чтобы их не могли удалить.')
    net     = @('Сброс сети', 'Лечит ситуацию «интернет подключён, а сайты не открываются».')
    rp      = @('Точки восстановления', 'Создание «снимка» системы перед рискованными изменениями и откат к нему.')
    start   = @('Автозагрузка', 'Всё, что запускается вместе с Windows. Чем меньше — тем быстрее включается компьютер.')
    tweak   = @('Ускорение Windows', 'Отключает рекламу, слежку и лишние фоновые функции Windows. Всё обратимо.')
    report  = @('Отчёт о компьютере', 'Полная информация о железе и системе в одном текстовом файле.')
    big     = @('Большие файлы', 'Находит папки и файлы, которые занимают больше всего места.')
    bsod    = @('Синие экраны', 'Разбор синих экранов и внезапных выключений: что случилось, почему и как вылечить.')
    drv     = @('Драйверы', 'Бэкап драйверов перед переустановкой Windows и установка их обратно.')
    wifi    = @('Пароли Wi-Fi', 'Пароли всех сетей, к которым подключался этот компьютер.')
    rename  = @('Переименование ПК и пользователя', 'Меняет имя компьютера и имя пользователя с папкой профиля на латиницу — лечит программы, которые не работают из-за кириллицы в пути C:\Users\Иван.')
    quar    = @('Карантин и откат', 'История всех изменений утилиты. Любое действие можно отменить.')
    help    = @('Справка', 'Что делает каждый раздел.')
}
$HelpRu = @"
ЗАЩИТА И ЧИСТКА
• Проверка в один клик — процессы, автозапуск, вирус-блокировщик, DNS и прокси, уведомления, диски и Защитник за один раз, с итогом «светофором».
• Очистка мусора — временные файлы, кэш браузеров и видеодрайверов, скачанные обновления, дампы. Пароли, история, закладки и документы не удаляются.
• Поиск угроз — проверяет автозапуск в реестре, папки автозагрузки, планировщик, службы, скрытые WMI-подписки, подмену explorer.exe, перехват запуска программ, исключения и отключение Защитника, навязанные расширения и стартовые страницы, прокси, hosts, подменённые ярлыки браузеров. Красное — угроза, оранжевое — проверьте сами. Удалённое уходит в карантин.
• Браузер-блокировщик — находит и удаляет вирус (Amadey + AutoIt + StealC), который сам открывает Chrome или Edge на весь экран, чтобы выманить пароль Google. Фоновая защита закрывает такое окно за 2 секунды. Если вирус мешает работать — кнопка «Безопасный режим».
• Процессы и майнеры — что грузит ЦП и память, майнеры, процессы с системными именами не из папки Windows. Можно завершить и отправить файл в карантин.
• Проверка Защитником — быстрая, полная или автономная (до загрузки Windows) проверка встроенным антивирусом.
• Уведомления сайтов — находит сайты, которым разрешены уведомления (реклама в углу экрана), и запрещает их.
• DNS и прокси — подменённые DNS-серверы, прокси Windows и браузеров, hosts, поддельные корневые сертификаты.
• Лечение флешки — удаляет ярлыки-вирусы, скрипты и autorun.inf, показывает спрятанные файлы, переименовывает «папку без имени».
• Расширения браузеров — все расширения Chrome, Edge, Яндекс, Opera, Brave, Vivaldi, Firefox с пометками подозрительных.

РЕМОНТ
• Восстановление Windows — DISM + SFC (починка системных файлов) и проверка диска.
• Разблокировка — диспетчер задач, реестр, командная строка, показ скрытых файлов, запуск .exe, Защитник.
• Сброс сети — прокси, DNS, Winsock.
• Точки восстановления — создать снимок системы или откатиться к нему.

СКОРОСТЬ
• Автозагрузка — включение/выключение программ при старте Windows (не удаляя их).
• Ускорение Windows — телеметрия, реклама, фоновые приложения, Cortana, игровая панель, анимации, режим максимальной производительности.

ДИАГНОСТИКА
• Отчёт о компьютере — железо, ключ Windows, здоровье дисков, износ батареи, сбои, список программ.
• Большие файлы — что занимает место на диске; удаление в корзину, отключение гибернации.
• Синие экраны — расшифровка кодов, аппаратные ошибки и ошибки диска.
• Здоровье диска — SMART, износ SSD, температура, ошибки; подскажет, что диск пора менять.

ОБСЛУЖИВАНИЕ
• Драйверы — сохранить все драйверы в папку и поставить их обратно после переустановки.
• Пароли Wi-Fi — пароли всех сохранённых сетей.
• Переименование ПК — латинское имя компьютера, пользователя и папки профиля (через временный вход под Администратором, две перезагрузки).
• Удалённая помощь — встроенная «Быстрая помощь» Windows: подключение к коллеге по одноразовому коду.
• Telegram не работает (Частые проблемы) — одной кнопкой: время, брандмауэр, hosts, прокси, сброс сети, обновление Telegram и проверка подключения.
• Частые проблемы — каждая одной кнопкой: принтер, интернет, обновления Windows, Пуск и поиск, звук и микрофон, тормоза, флешка, Word/Excel/1С, открытие файлов, E-IMZO.
  Ещё: камера, раскладка и клавиатура, монитор, сетевые папки, сканер, госсайты, Bluetooth и мышь, чековый принтер и сканер штрихкодов.
• Поиск — поле над меню (или Ctrl+F): напишите «браузер», «принтер», «ворд», «пуск» — Enter откроет нужное.
• Позвать мастера — заявка мастеру в Telegram: ваше имя и телефон, описание, скриншот, данные компьютера и ID AnyDesk. Мастер свяжется с вами по телефону.
• Карантин и откат — отмена любого действия утилиты.

Логи, отчёты и карантин хранятся в папке PocketCleaner_Data рядом с утилитой.

Если нужна тяжёлая артиллерия (тоже без установки): Kaspersky Virus Removal Tool, Dr.Web CureIt!, Emsisoft Emergency Kit, Malwarebytes AdwCleaner, Sysinternals Autoruns.
"@

function Show-Page([string]$key) {
    foreach ($k in $PageInfo.Keys) { $p = $win.FindName("P_$k"); if ($p) { $p.Visibility = 'Collapsed' } }
    $script:CurPage = $key
    if ($ToolGroup.ContainsKey($key)) { $script:CurGroup = $ToolGroup[$key]; $CrumbText.Text = T $PageInfo['g_' + $script:CurGroup][0]; $BtnBack.Visibility = 'Visible' }
    else { $BtnBack.Visibility = 'Collapsed' }
    $win.FindName('P_fix').Visibility = 'Collapsed'
    if ($FixDefs.Contains($key)) { $pg = $win.FindName('P_fix'); Prepare-FixPage $key } else { $pg = $win.FindName("P_$key") }
    $TxtTitle.Text = T $PageInfo[$key][0]; $TxtDesc.Text = T $PageInfo[$key][1]
    $meta = $PageMeta[$key]; $g = $Groups[$meta[1]]
    $HeadIcon.Data = [System.Windows.Media.Geometry]::Parse($Icons[$meta[0]])
    $HeadIconBox.Background = New-Object System.Windows.Media.LinearGradientBrush ($BrushConv.ConvertFromString($g[0]).Color), ($BrushConv.ConvertFromString($g[1]).Color), 45
    $HeadShadow.Color = $BrushConv.ConvertFromString($g[1]).Color
    if ($key -eq 'home') { $HeadGrid.Visibility = 'Collapsed' } else { $HeadGrid.Visibility = 'Visible' }
    if ($pg) {
        $pg.Visibility = 'Visible'
        $tt = New-Object System.Windows.Media.TranslateTransform 0, 16
        $pg.RenderTransform = $tt
        Anim $pg ([System.Windows.UIElement]::OpacityProperty) 0 1 280
        Anim $tt ([System.Windows.Media.TranslateTransform]::YProperty) 16 0 360
    }
    $ht = New-Object System.Windows.Media.TranslateTransform (-10), 0
    $HeadGrid.RenderTransform = $ht
    Anim $HeadGrid ([System.Windows.UIElement]::OpacityProperty) 0 1 260
    Anim $ht ([System.Windows.Media.TranslateTransform]::XProperty) -10 0 320
    $st = New-Object System.Windows.Media.ScaleTransform 0.6, 0.6
    $HeadIconBox.RenderTransformOrigin = New-Object System.Windows.Point 0.5, 0.5
    $HeadIconBox.RenderTransform = $st
    $bk = New-Object System.Windows.Media.Animation.BackEase; $bk.EasingMode = 'EaseOut'; $bk.Amplitude = 0.5
    foreach ($pr in [System.Windows.Media.ScaleTransform]::ScaleXProperty, [System.Windows.Media.ScaleTransform]::ScaleYProperty) {
        $a = New-Object System.Windows.Media.Animation.DoubleAnimation 0.6, 1, (New-Object System.Windows.Duration ([TimeSpan]::FromMilliseconds(420)))
        $a.EasingFunction = $bk; $st.BeginAnimation($pr, $a)
    }
    switch ($key) {
        'usb' { Refresh-Usb }
        'rename' { Refresh-Rename }
        'quar' { Refresh-Quar }
        'rp' { Refresh-Rp }
        'start' { if (-not $GridStart.ItemsSource) { Refresh-Startup } }
        'kiosk' { Refresh-Guard }
        'master' { Refresh-Master }
        { $_ -like 'g_*' } { Animate-Tiles ($win.FindName('Hub_' + $key.Substring(2))) }
        'home' { Refresh-Home }
    }
}
$ToolGroup = @{}
foreach ($k in $PageMeta.Keys) { if ($k -notmatch '^(home|quar|help|search|mcfg|g_\w+)$') { $ToolGroup[$k] = $PageMeta[$k][1] } }
$script:GoTarget = $null; $script:CurPage = 'home'; $script:CurGroup = $null
function Go([string]$key) {
    $nk = $key; if ($ToolGroup.ContainsKey($key)) { $nk = 'g_' + $ToolGroup[$key] }
    $cur = $Nav.SelectedItem
    if ($cur -and [string]$cur.Tag -eq $nk) { Show-Page $key; return }
    $script:GoTarget = $key
    foreach ($it in $Nav.Items) { if ([string]$it.Tag -eq $nk) { $Nav.SelectedItem = $it; break } }
    $script:GoTarget = $null
}
$Nav.Add_SelectionChanged({ $it = $Nav.SelectedItem; if ($it -and $it.Tag) { $k = [string]$it.Tag; if ($script:GoTarget) { $k = $script:GoTarget }; Show-Page $k } })
$Nav.Add_PreviewMouseLeftButtonUp({
    param($s, $e)
    $c = [System.Windows.Controls.ItemsControl]::ContainerFromElement($Nav, $e.OriginalSource)
    if ($c -and $c.Tag -and $c -eq $Nav.SelectedItem -and $script:CurPage -ne [string]$c.Tag) { Show-Page ([string]$c.Tag) }
})
$BtnBack.Add_Click({ if ($script:CurGroup) { Show-Page ('g_' + $script:CurGroup) } })
foreach ($k in @($ToolGroup.Keys)) { $b = $win.FindName("HT_$k"); if ($b) { $b.Add_Click({ param($s, $e) Go ([string]$s.Tag) }) } }

function Refresh-Home {
    $os = Get-CimInstance Win32_OperatingSystem
    $HeroPc.Text = $env:COMPUTERNAME
    $HeroOs.Text = '{0}  •  сборка {1}  •  пользователь {2}' -f $os.Caption, $os.BuildNumber, $env:USERNAME
    $vol = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"
    $usedPct = 0; if ($vol.Size) { $usedPct = [math]::Round(($vol.Size - $vol.FreeSpace) / $vol.Size * 100) }
    $StDiskT.Text = "Диск $env:SystemDrive"
    $StDisk.Text = '{0} свободно' -f (Fmt $vol.FreeSpace)
    $StDiskSub.Text = 'занято {0}% из {1}' -f $usedPct, (Fmt $vol.Size)
    $ramPct = [math]::Round(($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / $os.TotalVisibleMemorySize * 100)
    $StRam.Text = '{0}% занято' -f $ramPct
    $StRamSub.Text = '{0:N1} из {1:N1} ГБ' -f (($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / 1MB), ($os.TotalVisibleMemorySize / 1MB)
    $red = New-Object System.Windows.Media.LinearGradientBrush ($BrushConv.ConvertFromString('#F59E0B').Color), ($BrushConv.ConvertFromString('#EF4444').Color), 0
    if ($usedPct -ge 85) { $BarDisk.Foreground = $red }
    if ($ramPct -ge 85) { $BarRam.Foreground = $red }
    Anim $BarDisk ([System.Windows.Controls.Primitives.RangeBase]::ValueProperty) 0 $usedPct 900 150
    Anim $BarRam ([System.Windows.Controls.Primitives.RangeBase]::ValueProperty) 0 $ramPct 900 250
    $mp = Get-MpComputerStatus
    if ($mp -and $mp.RealTimeProtectionEnabled) { $StDef.Text = 'Включена'; $DefDot.Background = $BrushConv.ConvertFromString('#22C55E'); $StDefSub.Text = 'Защитник, базы от {0:dd.MM.yyyy}' -f $mp.AntivirusSignatureLastUpdated }
    elseif ($mp) { $StDef.Text = 'Выключена'; $DefDot.Background = $BrushConv.ConvertFromString('#EF4444'); $StDefSub.Text = 'Защитник отключён — см. «Разблокировку»' }
    else { $StDef.Text = 'Сторонняя'; $DefDot.Background = $BrushConv.ConvertFromString('#F59E0B'); $StDefSub.Text = 'Защитник не используется' }
    if (-not (Test-Latin $env:USERPROFILE) -or -not (Test-Latin $env:COMPUTERNAME)) {
        $WarnText.Text = 'В имени компьютера или папке пользователя есть кириллица — из-за этого некоторые программы не запускаются. Исправить: раздел «Переименование ПК».'
        $WarnCard.Visibility = 'Visible'
    } else { $WarnCard.Visibility = 'Collapsed' }
    foreach ($c in @($HeroOs, $StDiskT, $StDisk, $StDiskSub, $StRam, $StRamSub, $StDef, $StDefSub, $WarnText)) { $c.Text = T $c.Text }
    Animate-Tiles $TilesPanel
}
function Animate-Tiles($panel) {
    $i = 0
    foreach ($t in $panel.Children) {
        $t.Opacity = 0
        $tt = New-Object System.Windows.Media.TranslateTransform 0, 18
        $t.RenderTransform = $tt
        Anim $t ([System.Windows.UIElement]::OpacityProperty) 0 1 320 (120 + $i * 60)
        Anim $tt ([System.Windows.Media.TranslateTransform]::YProperty) 18 0 420 (120 + $i * 60)
        $i++
    }
}
function Fill-Kiosk($items) {
    $rows = @()
    foreach ($it in @($items)) {
        if (-not $it) { continue }
        $lvl = 'Подозрительно'; $br = '#B45309'; $sel = $false
        if ($it.Score -ge 4) { $lvl = 'УГРОЗА'; $br = '#DC2626'; $sel = $true }
        $row = New-Row $lvl ("$($it.Cat)`n$($it.Name)") (Short $it.Disp 400) ($it.Reasons -join '; ') '' $br $it $sel
        if ($it.Score -ge 4) { $row.Bg = '#FEE2E2' } else { $row.Bg = '#FEF3C7' }
        $rows += $row
    }
    Set-Rows $GridKiosk $rows
}
function Refresh-Guard {
    $st = Get-KioskGuardState
    if ($st -eq 'running') { $GuardStatus.Text = T 'Защита: работает'; $GuardStatus.Foreground = $BrushConv.ConvertFromString('#15803D'); $GuardBadge.Background = $BrushConv.ConvertFromString('#DCFCE7') }
    elseif ($st -eq 'installed') { $GuardStatus.Text = T 'Защита: включена (запустится после перезагрузки)'; $GuardStatus.Foreground = $BrushConv.ConvertFromString('#B45309'); $GuardBadge.Background = $BrushConv.ConvertFromString('#FEF3C7') }
    else { $GuardStatus.Text = T 'Защита: выключена'; $GuardStatus.Foreground = $BrushConv.ConvertFromString('#475569'); $GuardBadge.Background = $BrushConv.ConvertFromString('#F1F5F9') }
    $BtnGuardOn.IsEnabled = ($st -ne 'running'); $BtnGuardOff.IsEnabled = ($st -ne 'off')
    $bl = Get-BrowserBlocks
    foreach ($cb in $BlockPanel.Children) { $cb.IsChecked = [bool]$bl[[string]$cb.Tag] }
    if (Test-SafeMode) { $BtnSafeOn.Visibility = 'Collapsed'; $BtnSafeOff.Visibility = 'Visible' } else { $BtnSafeOn.Visibility = 'Visible'; $BtnSafeOff.Visibility = 'Collapsed' }
}
function Fill-Scan($items) {
    $rows = @()
    foreach ($it in @($items)) {
        if (-not $it) { continue }
        $lvl = 'Подозрительно'; $br = '#B45309'; $sel = $false
        if ($it.Score -ge 4) { $lvl = 'УГРОЗА'; $br = '#DC2626'; $sel = $true }
        $row = New-Row $lvl ("$($it.Cat)`n$($it.Name)") (Short $it.Disp 400) ($it.Reasons -join '; ') '' $br $it $sel
        if ($it.Score -ge 4) { $row.Bg = '#FEE2E2' } else { $row.Bg = '#FEF3C7' }
        $rows += $row
    }
    Set-Rows $GridScan $rows
}
function Fill-Proc($list) {
    $rows = @()
    foreach ($p in @($list)) {
        if (-not $p) { continue }
        $row = New-Row $p.Name $p.Cpu $p.Ram '' $p.Path '' $p $false
        if ($p.Score -ge 3) { $row.F = 'Подозрительно'; $row.D = ($p.Reasons -join '; '); $row.Brush = '#DC2626'; $row.Bg = '#FEE2E2' }
        else { $row.F = 'Норма'; $row.Brush = '#1E293B'; $row.Bg = '#DCFCE7' }
        $rows += $row
    }
    Set-Rows $GridProc $rows
}
function Refresh-Usb {
    $CmbUsb.Items.Clear()
    $sel = $null
    foreach ($d in Get-DrivesForUsb) {
        $ci = New-Object System.Windows.Controls.ComboBoxItem
        $ci.Content = $d.Text; $ci.Tag = $d.Letter
        [void]$CmbUsb.Items.Add($ci)
        if ($d.Removable -and -not $sel) { $sel = $ci }
    }
    if ($sel) { $CmbUsb.SelectedItem = $sel } elseif ($CmbUsb.Items.Count) { $CmbUsb.SelectedIndex = 0 }
}
function Refresh-Rename {
    $script:RenData = Get-RenameInfo
    $d = $script:RenData
    $t = "Имя компьютера:  $($d.Pc)" + $(if ($d.PcBad) { '   ⚠ кириллица' } else { '' }) + "`n"
    foreach ($u in $d.Users) { $t += "Пользователь:  $($u.Name)   папка: $($u.Path)" + $(if ($u.Ms) { '   [учётка Microsoft]' } else { '' }) + $(if ($u.Bad) { '   ⚠ кириллица' } else { '' }) + "`n" }
    if ($d.Domain) { $t += "`nКомпьютер в домене — переименование отсюда недоступно." }
    if ($d.Pending) { $t += "`n⚠ Найдено незавершённое переименование. Если второй этап не прошёл — нажмите «Отменить незавершённое»." }
    $RenInfo.Text = T $t.TrimEnd()
    $CmbRenUser.Items.Clear()
    $ci = New-Object System.Windows.Controls.ComboBoxItem; $ci.Content = T '(не менять пользователя)'; $ci.Tag = $null; [void]$CmbRenUser.Items.Add($ci)
    $selIt = $ci
    foreach ($u in $d.Users) {
        $ci = New-Object System.Windows.Controls.ComboBoxItem
        $ci.Content = "$($u.Name)  —  $($u.Path)" + $(if ($u.Bad) { '  ⚠' } else { '' })
        $ci.Tag = $u
        [void]$CmbRenUser.Items.Add($ci)
        if ($u.Bad -and $selIt.Tag -eq $null) { $selIt = $ci }
    }
    $CmbRenUser.SelectedItem = $selIt
    $BtnRenUndo.Visibility = $(if ($d.Pending) { 'Visible' } else { 'Collapsed' })
    $BtnRename.IsEnabled = (-not $d.Domain)
}
function Refresh-Quar {
    $rows = @()
    foreach ($s in Get-QSessions) { $rows += New-Row $s.Date $s.Label $s.Count '' '' '' $s.Dir $false }
    Set-Rows $GridQ $rows
}
function Refresh-Rp {
    $rows = @()
    foreach ($p in Get-RestorePointsList) { $rows += New-Row $p.Date $p.Desc '' '' '' '' $p $false }
    Set-Rows $GridRp $rows
    if (-not $rows.Count) { Say 'Точек восстановления нет. Нажмите «Создать точку» — защита системы включится автоматически.' Yellow }
}
function Refresh-Startup {
    $rows = @()
    foreach ($it in Get-StartupItems) {
        $br = ''; if (-not $it.Enabled) { $br = '#94A3B8' }
        $rows += New-Row $it.Name $it.Where $it.Cmd '' '' $br $it ([bool]$it.Enabled)
    }
    Set-Rows $GridStart $rows
    $on = @($rows | Where-Object { $_.Sel }).Count
    Say ("Автозагрузка: найдено программ {0}, включено {1}." -f $rows.Count, $on) Cyan
}
function Pick-Folder([string]$desc, [string]$start) {
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = T $desc; $dlg.ShowNewFolderButton = $true
    if ($start -and (Test-Path -LiteralPath $start)) { $dlg.SelectedPath = $start }
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return $dlg.SelectedPath }
    return $null
}

$BsodKB = ConvertFrom-Json @'
{
"0x0000000a": {"n":"IRQL_NOT_LESS_OR_EQUAL","t":"Драйвер обратился к запретной области памяти","hw":false,
 "w":"Какой-то драйвер (реже — сама Windows) попытался прочитать память, к которой в этот момент обращаться нельзя. Windows остановилась, чтобы не испортить данные.",
 "c":"устаревший или кривой драйвер (сеть, Wi-Fi, видео, антивирус, VPN), недавно установленная программа, неисправная или разогнанная оперативная память.",
 "s":["Вспомните, что устанавливали перед появлением ошибки — удалите это или откатите систему на точку восстановления.","Узнайте драйвер-виновник кнопкой «Найти драйвер-виновник» и обновите именно его с сайта производителя ноутбука или платы.","Если стоит сторонний антивирус или VPN — временно удалите и проверьте, повторяется ли ошибка.","Проверьте оперативную память. Если найдены ошибки — меняйте планку.","Если в BIOS включён разгон или XMP — сбросьте настройки BIOS по умолчанию."],
 "f":["bsv","devmgr","mem","restore","wu"]},
"0x0000001a": {"n":"MEMORY_MANAGEMENT","t":"Сбой управления оперативной памятью","hw":true,
 "w":"Windows обнаружила, что данные в оперативной памяти повреждены.",
 "c":"чаще всего — неисправная или несовместимая оперативная память, разгон памяти (XMP), реже — драйвер или повреждённые системные файлы.",
 "s":["Проверьте оперативную память кнопкой ниже (компьютер перезагрузится, проверка ~15 минут).","Если планок несколько — оставьте одну, поработайте, потом другую: так найдёте неисправную.","Отключите XMP/разгон памяти в BIOS.","Почините системные файлы (DISM + SFC).","Обновите BIOS с сайта производителя платы или ноутбука."],
 "f":["mem","sfc","wu"]},
"0x0000001e": {"n":"KMODE_EXCEPTION_NOT_HANDLED","t":"Драйвер выполнил недопустимую операцию","hw":false,
 "w":"Программа, работающая в ядре Windows (обычно драйвер), выполнила ошибочную операцию, и система не смогла её обработать.",
 "c":"драйвер устройства, антивирус, повреждённые системные файлы, реже — оперативная память.",
 "s":["Найдите драйвер-виновник и обновите или удалите его.","Удалите программы и драйверы, установленные незадолго до ошибки, или откатите систему.","Почините системные файлы (DISM + SFC).","Проверьте оперативную память."],
 "f":["bsv","devmgr","sfc","restore","mem"]},
"0x00000019": {"n":"BAD_POOL_HEADER","t":"Повреждена служебная память ядра","hw":false,
 "w":"Драйвер испортил служебную область памяти Windows.",
 "c":"драйвер (часто антивирус, VPN, сеть), неисправная оперативная память.",
 "s":["Найдите драйвер-виновник и обновите его.","Временно удалите сторонний антивирус/VPN.","Проверьте оперативную память.","Почините системные файлы."],
 "f":["bsv","mem","devmgr","sfc"]},
"0x00000024": {"n":"NTFS_FILE_SYSTEM","t":"Ошибка файловой системы диска","hw":true,
 "w":"Windows не смогла корректно прочитать или записать данные на диск (файловая система NTFS).",
 "c":"ошибки файловой системы, умирающий диск или SSD, плохой кабель SATA, антивирус.",
 "s":["Проверьте здоровье диска в «Отчёте о компьютере». Если диск в статусе «предупреждение» — СРОЧНО сохраните данные.","Проверьте диск на ошибки.","Для ПК — переподключите или замените кабель SATA.","Почините системные файлы."],
 "f":["chk","report","sfc"]},
"0x0000003b": {"n":"SYSTEM_SERVICE_EXCEPTION","t":"Сбой при обращении программы к системе","hw":false,
 "w":"При переходе из обычной программы в системный режим произошла ошибка внутри драйвера или системного компонента.",
 "c":"видеодрайвер, антивирус, драйверы виртуальных устройств (VPN, эмуляторы Android, виртуальные диски), повреждённые системные файлы.",
 "s":["Переустановите драйвер видеокарты (с сайта NVIDIA/AMD/Intel).","Удалите недавно установленные VPN, эмуляторы, программы виртуальных дисков.","Найдите драйвер-виновник.","Почините системные файлы и установите обновления Windows."],
 "f":["gpu","bsv","devmgr","sfc","wu"]},
"0x0000004e": {"n":"PFN_LIST_CORRUPT","t":"Повреждён список страниц памяти","hw":true,
 "w":"Испорчена таблица, через которую Windows учитывает оперативную память.",
 "c":"неисправная оперативная память, реже — драйвер.",
 "s":["Проверьте оперативную память.","Отключите разгон/XMP.","Найдите драйвер-виновник.","Почините системные файлы."],
 "f":["mem","bsv","sfc"]},
"0x00000050": {"n":"PAGE_FAULT_IN_NONPAGED_AREA","t":"Обращение к несуществующей памяти","hw":false,
 "w":"Система или драйвер обратились к адресу памяти, которого нет.",
 "c":"неисправная ОЗУ, драйвер, антивирус, повреждённый файл подкачки или диск.",
 "s":["Проверьте оперативную память.","Найдите драйвер-виновник и обновите его.","Верните автоматический файл подкачки.","Проверьте диск на ошибки и почините системные файлы."],
 "f":["mem","bsv","pagefile","chk","sfc"]},
"0x00000077": {"n":"KERNEL_STACK_INPAGE_ERROR","t":"Не удалось прочитать системные данные с диска","hw":true,
 "w":"Windows не смогла загрузить с диска нужную ей часть данных (из файла подкачки).",
 "c":"повреждённые сектора на диске, плохой кабель SATA, проблемы питания диска, файл подкачки.",
 "s":["Проверьте здоровье диска в отчёте. При предупреждениях — сделайте копию данных.","Проверьте диск на ошибки.","Верните автоматический файл подкачки.","Для ПК — замените кабель SATA и попробуйте другой разъём."],
 "f":["chk","report","pagefile"]},
"0x0000007a": {"n":"KERNEL_DATA_INPAGE_ERROR","t":"Не удалось прочитать данные с диска в память","hw":true,
 "w":"Нужные системе данные не смогли подгрузиться с диска в оперативную память.",
 "c":"умирающий диск или SSD, плохой кабель, ошибки файловой системы, файл подкачки, реже — ОЗУ.",
 "s":["Проверьте здоровье диска в отчёте. При предупреждениях — СРОЧНО сохраните данные.","Проверьте диск на ошибки.","Верните автоматический файл подкачки.","Проверьте оперативную память."],
 "f":["chk","report","pagefile","mem"]},
"0x0000007e": {"n":"SYSTEM_THREAD_EXCEPTION_NOT_HANDLED","t":"Системный процесс вызвал ошибку","hw":false,
 "w":"Системный поток (обычно внутри драйвера) вызвал ошибку, которую никто не обработал.",
 "c":"драйвер — особенно видео и сети — после обновления Windows или драйвера; несовместимый старый драйвер.",
 "s":["Найдите драйвер-виновник и переустановите его с сайта производителя.","Переустановите драйвер видеокарты.","Если ошибка появилась после обновления — откатите систему.","Установите все обновления Windows."],
 "f":["bsv","gpu","devmgr","restore","wu"]},
"0x0000007f": {"n":"UNEXPECTED_KERNEL_MODE_TRAP","t":"Аппаратная ловушка процессора","hw":true,
 "w":"Процессор столкнулся с ситуацией, которую ядро Windows не смогло обработать.",
 "c":"разгон, перегрев, неисправная оперативная память, проблемы с железом.",
 "s":["Сбросьте разгон и настройки BIOS по умолчанию.","Проверьте температуру процессора (HWMonitor, AIDA64); почистите кулер, замените термопасту.","Проверьте оперативную память.","Обновите BIOS."],
 "f":["mem","wu"]},
"0x0000009c": {"n":"MACHINE_CHECK_EXCEPTION","t":"Процессор сообщил об аппаратной ошибке","hw":true,
 "w":"Сам процессор обнаружил неисправимую аппаратную ошибку.",
 "c":"перегрев, разгон, нестабильное питание, неисправный процессор или плата.",
 "s":["Сбросьте разгон в BIOS.","Проверьте температуры и охлаждение.","Проверьте блок питания (особенно если он дешёвый или старый).","Обновите BIOS."],
 "f":["mem","wu"]},
"0x0000009f": {"n":"DRIVER_POWER_STATE_FAILURE","t":"Драйвер не справился со сном или выходом из сна","hw":false,
 "w":"При переходе в сон, гибернацию или выходе из них какой-то драйвер не ответил вовремя.",
 "c":"драйвер видео, сети, Wi-Fi или USB; функция «Быстрый запуск»; энергосбережение PCI Express и USB.",
 "s":["Отключите «Быстрый запуск» (кнопка ниже).","Отключите энергосбережение PCIe и USB (кнопка ниже).","Обновите драйверы видео, Wi-Fi, сети и чипсета с сайта производителя ноутбука.","Обновите BIOS."],
 "f":["fast","pwr","gpu","devmgr","wu"]},
"0x000000c2": {"n":"BAD_POOL_CALLER","t":"Драйвер неправильно работает с памятью","hw":false,
 "w":"Драйвер выполнил неверную операцию с памятью ядра.",
 "c":"драйвер (антивирус, VPN, сеть), недавно установленная программа.",
 "s":["Найдите драйвер-виновник и обновите или удалите его.","Удалите недавно установленные программы или откатите систему.","Почините системные файлы."],
 "f":["bsv","devmgr","sfc","restore"]},
"0x000000c4": {"n":"DRIVER_VERIFIER_DETECTED_VIOLATION","t":"Сработала проверка драйверов (Driver Verifier)","hw":false,
 "w":"Включён режим проверки драйверов, и он поймал драйвер на ошибке. Обычно этот режим включают специально для диагностики.",
 "c":"кто-то включил Driver Verifier; проверяемый драйвер действительно с ошибкой.",
 "s":["Если вы не занимаетесь диагностикой — отключите проверку драйверов (кнопка ниже) и перезагрузите компьютер.","Найдите драйвер, на котором сработала проверка, и обновите его."],
 "f":["verif","bsv","devmgr"]},
"0x000000c5": {"n":"DRIVER_CORRUPTED_EXPOOL","t":"Драйвер испортил системную память","hw":false,
 "w":"Драйвер повредил область памяти ядра.",
 "c":"драйвер устройства, часто сетевой или старый.",
 "s":["Найдите драйвер-виновник и обновите его.","Откатите систему, если ошибка появилась недавно."],
 "f":["bsv","devmgr","restore"]},
"0x000000d1": {"n":"DRIVER_IRQL_NOT_LESS_OR_EQUAL","t":"Драйвер обратился к памяти в неподходящий момент","hw":false,
 "w":"Драйвер попытался прочитать память в момент, когда это запрещено.",
 "c":"чаще всего драйвер сетевой карты или Wi-Fi, также USB, видео, антивирус и VPN.",
 "s":["Обновите драйвер сетевой карты и Wi-Fi с сайта производителя ноутбука или платы.","Найдите драйвер-виновник (часто это файл вида rt640x64.sys, Netwtw*.sys, tcpip.sys).","Удалите сторонний антивирус/VPN для проверки.","Установите обновления Windows."],
 "f":["bsv","devmgr","wu","restore"]},
"0x000000ea": {"n":"THREAD_STUCK_IN_DEVICE_DRIVER","t":"Видеодрайвер завис","hw":false,
 "w":"Драйвер видеокарты завис в бесконечном ожидании.",
 "c":"видеодрайвер, перегрев или неисправность видеокарты, нехватка питания.",
 "s":["Переустановите драйвер видеокарты с официального сайта.","Проверьте температуру видеокарты под нагрузкой.","Увеличьте таймаут видеодрайвера (кнопка ниже)."],
 "f":["gpu","tdr"]},
"0x000000ef": {"n":"CRITICAL_PROCESS_DIED","t":"Аварийно завершился важный процесс Windows","hw":false,
 "w":"Процесс, без которого Windows работать не может, неожиданно завершился.",
 "c":"повреждённые системные файлы, ошибки диска, вирус, неудачное обновление.",
 "s":["Почините системные файлы (DISM + SFC).","Проверьте диск на ошибки и его здоровье.","Проверьте компьютер на вирусы.","Если не помогло — откатите систему на точку восстановления."],
 "f":["sfc","chk","scan","restore"]},
"0x000000f4": {"n":"CRITICAL_OBJECT_TERMINATION","t":"Аварийно завершился критичный компонент","hw":true,
 "w":"Важный системный процесс завершился — чаще всего потому, что не смог прочитать данные с диска.",
 "c":"неисправный диск или кабель, ошибки файловой системы, повреждённые системные файлы.",
 "s":["Проверьте здоровье диска в отчёте и сделайте копию данных.","Проверьте диск на ошибки.","Почините системные файлы."],
 "f":["chk","report","sfc"]},
"0x000000fc": {"n":"ATTEMPTED_EXECUTE_OF_NOEXECUTE_MEMORY","t":"Попытка выполнить код из запрещённой памяти","hw":false,
 "w":"Драйвер попытался выполнить код из области, предназначенной только для данных.",
 "c":"драйвер, неисправная оперативная память.",
 "s":["Найдите драйвер-виновник.","Проверьте оперативную память."],
 "f":["bsv","devmgr","mem"]},
"0x00000101": {"n":"CLOCK_WATCHDOG_TIMEOUT","t":"Одно из ядер процессора перестало отвечать","hw":true,
 "w":"Ядро процессора не ответило системе в течение отведённого времени.",
 "c":"разгон процессора, перегрев, устаревший BIOS, неисправный процессор.",
 "s":["Сбросьте разгон и настройки BIOS по умолчанию.","Проверьте температуры и охлаждение.","Обновите BIOS и драйвер чипсета."],
 "f":["wu"]},
"0x00000109": {"n":"CRITICAL_STRUCTURE_CORRUPTION","t":"Изменены защищённые структуры ядра","hw":false,
 "w":"Windows обнаружила, что кто-то изменил защищённые данные ядра.",
 "c":"старый драйвер или программа (античиты, защиты, «оптимизаторы»), руткит, неисправная ОЗУ.",
 "s":["Проверьте компьютер на вирусы (лучше автономной проверкой Защитника).","Удалите программы-«оптимизаторы», старые античиты и эмуляторы.","Проверьте оперативную память."],
 "f":["scan","mem","bsv"]},
"0x00000116": {"n":"VIDEO_TDR_FAILURE","t":"Видеокарта перестала отвечать","hw":false,
 "w":"Видеокарта зависла, Windows попыталась перезапустить её драйвер, но не смогла.",
 "c":"видеодрайвер, перегрев или разгон видеокарты, нехватка питания, неисправная видеокарта.",
 "s":["Чисто переустановите драйвер видеокарты: удалите старый (лучше утилитой DDU) и поставьте свежий с сайта NVIDIA/AMD/Intel.","Сбросьте разгон видеокарты (MSI Afterburner и т.п.).","Проверьте температуру видеокарты и почистите её от пыли.","Увеличьте таймаут видеодрайвера (кнопка ниже).","Для ПК — проверьте кабели питания видеокарты и мощность блока питания."],
 "f":["gpu","tdr","devmgr"]},
"0x00000117": {"n":"VIDEO_TDR_TIMEOUT_DETECTED","t":"Видеодрайвер не ответил вовремя","hw":false,
 "w":"Видеокарта не ответила в течение отведённого времени.",
 "c":"видеодрайвер, перегрев, разгон видеокарты.",
 "s":["Переустановите драйвер видеокарты.","Сбросьте разгон и проверьте температуру.","Увеличьте таймаут видеодрайвера (кнопка ниже)."],
 "f":["gpu","tdr"]},
"0x00000124": {"n":"WHEA_UNCORRECTABLE_ERROR","t":"Неисправимая аппаратная ошибка","hw":true,
 "w":"Железо (процессор, память, шина) сообщило о сбое, который нельзя исправить программно.",
 "c":"перегрев, разгон процессора или памяти (XMP), слабый или неисправный блок питания, устаревший BIOS, неисправный процессор.",
 "s":["Сбросьте все настройки BIOS по умолчанию (отключите разгон и XMP).","Проверьте температуры процессора и видеокарты под нагрузкой.","Обновите BIOS.","Проверьте оперативную память.","Если не помогло — проверьте или замените блок питания."],
 "f":["mem","wu"]},
"0x0000012b": {"n":"FAULTY_HARDWARE_CORRUPTED_PAGE","t":"Неисправная оперативная память","hw":true,
 "w":"Windows обнаружила повреждение данных, вызванное неисправным железом.",
 "c":"неисправная оперативная память.",
 "s":["Проверьте оперативную память.","Отключите XMP/разгон.","Найдите и замените неисправную планку."],
 "f":["mem"]},
"0x00000133": {"n":"DPC_WATCHDOG_VIOLATION","t":"Драйвер слишком долго занимал процессор","hw":false,
 "w":"Драйвер выполнялся дольше допустимого и «подвесил» систему.",
 "c":"драйвер контроллера дисков (SATA/AHCI, NVMe), старая прошивка SSD, драйвер чипсета, внешние USB-устройства.",
 "s":["Обновите прошивку SSD утилитой производителя (Samsung Magician, Crucial Storage Executive и т.п.).","Обновите драйверы чипсета и контроллера дисков с сайта производителя.","Отключите внешние USB-устройства и проверьте, повторяется ли ошибка.","Проверьте диск на ошибки."],
 "f":["devmgr","chk","wu"]},
"0x00000139": {"n":"KERNEL_SECURITY_CHECK_FAILURE","t":"Нарушена целостность данных ядра","hw":false,
 "w":"Windows обнаружила повреждение важной структуры данных.",
 "c":"несовместимый драйвер, неисправная оперативная память, повреждённые системные файлы.",
 "s":["Найдите драйвер-виновник и обновите его.","Проверьте оперативную память.","Почините системные файлы."],
 "f":["bsv","mem","sfc","devmgr"]},
"0x0000013a": {"n":"KERNEL_MODE_HEAP_CORRUPTION","t":"Повреждена память драйверов","hw":false,
 "w":"Драйвер повредил общую память ядра.",
 "c":"видеодрайвер, другой драйвер, системные файлы.",
 "s":["Переустановите драйвер видеокарты.","Найдите драйвер-виновник.","Почините системные файлы."],
 "f":["gpu","bsv","sfc"]},
"0x00000154": {"n":"UNEXPECTED_STORE_EXCEPTION","t":"Ошибка хранилища памяти","hw":true,
 "w":"Сбой в механизме сжатия и хранения памяти Windows — обычно из-за проблем с диском.",
 "c":"диск или SSD, антивирус, функция «Быстрый запуск».",
 "s":["Проверьте здоровье диска и диск на ошибки.","Отключите «Быстрый запуск».","Временно удалите сторонний антивирус."],
 "f":["chk","report","fast"]},
"0xc000021a": {"n":"WINLOGON_FATAL_ERROR","t":"Аварийно завершился процесс входа в систему","hw":false,
 "w":"Упал важный процесс, отвечающий за вход в Windows.",
 "c":"повреждённые системные файлы, неудачное обновление, вирус.",
 "s":["Почините системные файлы.","Откатите систему на точку восстановления.","Проверьте компьютер на вирусы."],
 "f":["sfc","restore","scan"]},
"_default": {"n":"","t":"Редкий код ошибки","hw":false,
 "w":"Для этого кода нет готового рецепта. Ниже — общий порядок действий, который решает большинство синих экранов. Точное описание кода — на сайте Microsoft.",
 "c":"обычно драйвер, повреждённые системные файлы или неисправное железо (память, диск, перегрев).",
 "s":["Найдите драйвер-виновник и обновите его с сайта производителя.","Вспомните, что устанавливали перед ошибкой, — удалите или откатите систему.","Почините системные файлы (DISM + SFC).","Проверьте оперативную память и здоровье диска.","Установите все обновления Windows и BIOS."],
 "f":["bsv","web","docs","sfc","mem","restore"]}
}
'@

$NSX = 'xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"'
function X([string]$t) { return ([Security.SecurityElement]::Escape((T ([string]$t)))) -replace "`r?`n", '&#10;' }
$FixInfo = @{
    bsv = @('search', 'Найти драйвер-виновник'); devmgr = @('chip', 'Диспетчер устройств'); mem = @('chip', 'Проверить память (ОЗУ)')
    restore = @('history', 'Откатить систему'); wu = @('down', 'Обновления Windows'); sfc = @('wrench', 'Починить системные файлы')
    chk = @('disk', 'Проверить диск'); report = @('clip', 'Здоровье диска (отчёт)'); gpu = @('down', 'Драйвер видеокарты')
    pagefile = @('disk', 'Файл подкачки — авто'); fast = @('power', 'Отключить быстрый запуск'); pwr = @('zap', 'Отключить энергосбережение PCIe/USB')
    verif = @('stop', 'Отключить проверку драйверов'); tdr = @('history', 'Увеличить таймаут видео'); scan = @('scan', 'Проверить на вирусы')
    web = @('globe', 'Найти код в интернете'); docs = @('help', 'Справка Microsoft'); dumps = @('folder', 'Папка с дампами'); events = @('clip', 'Журнал событий')
}
function Get-KB([string]$code) {
    $p = $BsodKB.PSObject.Properties[$code]
    if ($p) { return $p.Value }
    return $BsodKB.PSObject.Properties['_default'].Value
}
function New-FixButtons($ids, [string]$ctx) {
    $x = ''; $i = 0
    foreach ($id in @($ids)) {
        $fi = $FixInfo[[string]$id]; if (-not $fi) { continue }
        $st = 'Btn2'; if ($i -eq 0) { $st = 'Btn' }
        $x += "<Button Style=`"{DynamicResource $st}`" Tag=`"$id|$(X $ctx)`">$(BtnC $fi[0] (X $fi[1]))</Button>"
        $i++
    }
    return $x
}
function Wire-Buttons($root) {
    $q = New-Object System.Collections.Queue; $q.Enqueue($root)
    while ($q.Count) {
        $o = $q.Dequeue()
        if ($o -is [System.Windows.Controls.Button]) { $o.Add_Click({ param($sender, $e) Do-BsodFix ([string]$sender.Tag) }); continue }
        foreach ($c in [System.Windows.LogicalTreeHelper]::GetChildren($o)) { if ($c -is [System.Windows.DependencyObject]) { $q.Enqueue($c) } }
    }
}
function Add-BsodCard([string]$xaml) {
    $el = [Windows.Markup.XamlReader]::Parse($xaml)
    Wire-Buttons $el
    $n = $BsodList.Children.Count
    $el.Opacity = 0
    $tt = New-Object System.Windows.Media.TranslateTransform 0, 14
    $el.RenderTransform = $tt
    [void]$BsodList.Children.Add($el)
    Anim $el ([System.Windows.UIElement]::OpacityProperty) 0 1 300 ($n * 70)
    Anim $tt ([System.Windows.Media.TranslateTransform]::YProperty) 14 0 380 ($n * 70)
}
function New-InfoCard([string]$pill, [string]$pillBg, [string]$pillFg, [string]$title, [string]$right, [string]$sub, [string]$what, [string]$causes, $steps, $fixes, [string]$ctx, [string]$foot) {
    $st = ''; $k = 1
    foreach ($t in @($steps)) { $st += "<TextBlock TextWrapping=`"Wrap`" Foreground=`"#0C4A6E`" Margin=`"0,4,0,0`" LineHeight=`"21`" Text=`"$k. $(X $t)`"/>"; $k++ }
    $subX = ''; if ($sub) { $subX = "<TextBlock Text=`"$(X $sub)`" FontFamily=`"Consolas`" FontSize=`"12`" Foreground=`"#64748B`" Margin=`"0,6,0,0`"/>" }
    $footX = ''; if ($foot) { $footX = "<TextBlock Text=`"$(X $foot)`" FontFamily=`"Consolas`" FontSize=`"11`" Foreground=`"#94A3B8`" TextWrapping=`"Wrap`" Margin=`"0,2,0,0`"/>" }
    return @"
<Border $NSX Style="{DynamicResource Card}"><StackPanel>
  <DockPanel>
    <TextBlock DockPanel.Dock="Right" Foreground="#64748B" FontSize="12.5" VerticalAlignment="Center" Margin="12,0,0,0" Text="$(X $right)"/>
    <Border CornerRadius="8" Background="$pillBg" Padding="10,4" VerticalAlignment="Center"><TextBlock Text="$(X $pill)" FontFamily="Consolas" FontWeight="Bold" Foreground="$pillFg"/></Border>
    <TextBlock Text="$(X $title)" FontSize="17" FontWeight="SemiBold" Foreground="#0F172A" Margin="12,0,0,0" VerticalAlignment="Center" TextWrapping="Wrap"/>
  </DockPanel>
  $subX
  <TextBlock TextWrapping="Wrap" Foreground="#475569" LineHeight="22" Margin="0,12,0,0"><Run FontWeight="SemiBold" Foreground="#0F172A" Text="$(X 'Что случилось: ')"/><Run Text="$(X $what)"/></TextBlock>
  <TextBlock TextWrapping="Wrap" Foreground="#475569" LineHeight="22" Margin="0,6,0,0"><Run FontWeight="SemiBold" Foreground="#0F172A" Text="$(X 'Частые причины: ')"/><Run Text="$(X $causes)"/></TextBlock>
  <Border CornerRadius="12" Background="#F0F9FF" BorderBrush="#BAE6FD" BorderThickness="1" Padding="16,12" Margin="0,12,0,0"><StackPanel>
    <StackPanel Orientation="Horizontal">$(Ico 'wrench' 17 '#0369A1')<TextBlock Text="$(X 'Как вылечить')" FontWeight="SemiBold" Foreground="#075985" Margin="8,0,0,0"/></StackPanel>
    $st
  </StackPanel></Border>
  <WrapPanel Margin="0,14,0,0">$(New-FixButtons $fixes $ctx)</WrapPanel>
  $footX
</StackPanel></Border>
"@
}
function New-StatCell([string]$num, [string]$label, [bool]$bad) {
    $bg = '#F0FDF4'; $fg = '#16A34A'; if ($bad) { $bg = '#FEF2F2'; $fg = '#DC2626' }
    return "<Border CornerRadius=`"12`" Background=`"$bg`" Padding=`"14,10`" Margin=`"0,0,10,0`"><StackPanel><TextBlock Text=`"$num`" FontSize=`"26`" FontWeight=`"Bold`" Foreground=`"$fg`"/><TextBlock Text=`"$(X $label)`" FontSize=`"12`" Foreground=`"#64748B`" TextWrapping=`"Wrap`"/></StackPanel></Border>"
}
function Fill-Bsod($d) {
    $script:LastBsod = $d
    $BsodList.Children.Clear()
    if (-not $d) { return }
    $crashes = @($d.Crashes | Where-Object { $_ })
    $groups = @($crashes | Group-Object Code | Sort-Object { $_.Group[0].Time } -Descending)
    $total = $crashes.Count
    $allOk = ($total -eq 0 -and $d.KP -eq 0 -and $d.Whea -eq 0 -and $d.Disk -eq 0)
    if ($allOk) { $hc = '#16A34A'; $hi = 'check'; $ht = 'Всё спокойно'; $hs = 'Синих экранов, внезапных выключений, аппаратных ошибок и ошибок диска не найдено. Если компьютер всё равно сам перезагружается — проверьте температуру и блок питания.' }
    elseif ($total -gt 0) { $hc = '#DC2626'; $hi = 'alert'; $ht = "Найдено синих экранов: $total"; $hs = "Разных ошибок: $($groups.Count). Ниже по каждой — что случилось, почему и как вылечить. Начинайте с самой свежей." }
    else { $hc = '#F59E0B'; $hi = 'alert'; $ht = 'Синих экранов нет, но есть сбои'; $hs = 'Ниже — что найдено и что с этим делать.' }
    Add-BsodCard @"
<Border $NSX Style="{DynamicResource Card}"><StackPanel>
  <DockPanel><Border Width="46" Height="46" CornerRadius="13" Background="$hc" VerticalAlignment="Top">$(Ico $hi 24 'White')</Border>
    <StackPanel Margin="14,0,0,0" VerticalAlignment="Center"><TextBlock Text="$(X $ht)" FontSize="19" FontWeight="Bold" Foreground="#0F172A"/><TextBlock Text="$(X $hs)" Foreground="#64748B" TextWrapping="Wrap" Margin="0,3,0,0" LineHeight="20"/></StackPanel></DockPanel>
  <UniformGrid Columns="4" Margin="0,16,-10,0">
    $(New-StatCell $total 'синих экранов (всего в журнале)' ($total -gt 0))
    $(New-StatCell $d.KP 'внезапных выключений за 30 дней' ($d.KP -gt 0))
    $(New-StatCell $d.Whea 'аппаратных ошибок за 30 дней' ($d.Whea -gt 0))
    $(New-StatCell $d.Disk 'ошибок диска за 30 дней' ($d.Disk -gt 0))
  </UniformGrid>
</StackPanel></Border>
"@
    foreach ($g in $groups) {
        $kb = Get-KB $g.Name
        $last = $g.Group[0]
        $name = [string]$kb.n; if (-not $name) { $name = 'код ' + $g.Name }
        $n10 = $g.Count % 10; $n100 = $g.Count % 100; $w = 'раз'
        if ($n10 -ge 2 -and $n10 -le 4 -and ($n100 -lt 12 -or $n100 -gt 14)) { $w = 'раза' }
        $right = '{0} {1} · последний {2:dd.MM.yyyy HH:mm}' -f $g.Count, $w, $last.Time
        $pb = '#FEF3C7'; $pf = '#92400E'; if ($kb.hw) { $pb = '#FEE2E2'; $pf = '#B91C1C' }
        $foot = 'Параметры: ' + $last.Params; if ($last.Dump) { $foot += "   Дамп: $($last.Dump)" }
        Add-BsodCard (New-InfoCard $g.Name $pb $pf $kb.t $right $name $kb.w $kb.c $kb.s $kb.f "$($g.Name) $name" $foot)
    }
    if ($d.KP -gt 0) {
        Add-BsodCard (New-InfoCard 'Kernel-Power 41' '#FEF3C7' '#92400E' 'Внезапные выключения без синего экрана' "$($d.KP) за 30 дней" '' `
            'Компьютер выключился или перезагрузился без нормального завершения работы. Синего экрана либо не было, либо он не успел записаться.' `
            'пропадание питания или плохой контакт кабеля, перегрев, слабый или неисправный блок питания, изношенная батарея ноутбука, зависание и выключение кнопкой, функция «Быстрый запуск».' `
            @('Если выключали кнопкой из-за зависания — это нормально, ищите причину зависаний.', 'Проверьте температуру процессора и видеокарты под нагрузкой, почистите от пыли.', 'Для ноутбука — посмотрите износ батареи в «Отчёте о компьютере».', 'Для ПК — проверьте блок питания и розетку/удлинитель, при возможности подключите через ИБП.', 'Отключите «Быстрый запуск».') `
            @('fast', 'report', 'mem', 'events') 'Kernel-Power 41' '')
    }
    if ($d.Whea -gt 0) {
        Add-BsodCard (New-InfoCard 'WHEA' '#FEE2E2' '#B91C1C' 'Аппаратные ошибки' "$($d.Whea) за 30 дней" '' `
            'Железо компьютера (процессор, память, шина PCIe) сообщило об ошибках. Даже если синих экранов нет — это тревожный признак.' `
            'перегрев, разгон процессора или памяти (XMP), нестабильное питание, устаревший BIOS, начинающаяся неисправность.' `
            @('Сбросьте настройки BIOS по умолчанию (отключите разгон и XMP).', 'Проверьте температуры и охлаждение.', 'Обновите BIOS и драйвер чипсета с сайта производителя.', 'Проверьте оперативную память.') `
            @('mem', 'wu', 'events') 'WHEA hardware error' '')
    }
    if ($d.Disk -gt 0) {
        Add-BsodCard (New-InfoCard 'DISK' '#FEE2E2' '#B91C1C' 'Ошибки диска' "$($d.Disk) за 30 дней" '' `
            'Windows не смогла прочитать или записать данные на диск, либо нашла повреждения файловой системы.' `
            'изношенный или умирающий диск/SSD, плохой кабель SATA, внезапные выключения, ошибки файловой системы.' `
            @('СРОЧНО сделайте копию важных файлов — диск может отказать.', 'Посмотрите здоровье диска в «Отчёте о компьютере».', 'Проверьте диск на ошибки.', 'Для ПК — замените кабель SATA и попробуйте другой разъём.') `
            @('report', 'chk', 'sfc') 'disk errors' '')
    }
    $tools = New-FixButtons @('bsv', 'dumps', 'events', 'docs') 'tools'
    Add-BsodCard @"
<Border $NSX Style="{DynamicResource Card}"><StackPanel>
  <StackPanel Orientation="Horizontal">$(Ico 'help' 19 '#7C3AED')<TextBlock Text="$(X 'Инструменты для разбора')" FontSize="16" FontWeight="SemiBold" Foreground="#0F172A" Margin="10,0,0,0"/></StackPanel>
  <TextBlock TextWrapping="Wrap" Foreground="#475569" LineHeight="22" Margin="0,8,0,0" Text="$(X ('Точно узнать драйвер-виновник можно бесплатной программой BlueScreenView: она читает файлы дампов (папка Minidump, найдено: ' + $d.Dumps + ') и подсвечивает драйвер, на котором упала система.'))"/>
  <WrapPanel Margin="0,14,0,0">$tools</WrapPanel>
</StackPanel></Border>
"@
}
function Open-GpuDriverSite {
    $names = (@(Get-CimInstance Win32_VideoController) | ForEach-Object { $_.Name }) -join ', '
    $opened = $false
    if ($names -match 'NVIDIA') { Start-Process 'https://www.nvidia.com/Download/index.aspx?lang=ru'; $opened = $true }
    if ($names -match 'AMD|Radeon') { Start-Process 'https://www.amd.com/en/support/download/drivers.html'; $opened = $true }
    if ($names -match 'Intel') { Start-Process 'https://www.intel.com/content/www/us/en/support/detect.html'; $opened = $true }
    if (-not $opened) { Start-Process devmgmt.msc }
    Info "Видеокарта: $names. Скачайте свежий драйвер с открывшегося сайта и установите его."
}
function Do-BsodFix([string]$tag) {
    $parts = $tag -split '\|', 2; $id = $parts[0]; $ctx = ''; if ($parts.Count -gt 1) { $ctx = $parts[1] }
    switch ($id) {
        'bsv' { Start-Process 'https://www.nirsoft.net/utils/blue_screen_view.html'; Info 'Откроется сайт BlueScreenView (бесплатно, без установки). Скачайте, запустите — драйвер-виновник подсвечен красным в нижней части окна.' }
        'devmgr' { Start-Process devmgmt.msc; Info 'Найдите устройство из подсказки, правый клик → «Обновить драйвер» или «Свойства → Драйвер → Откатить».' }
        'mem' { Start-Process mdsched.exe; Info 'Выберите «Выполнить перезагрузку и проверку». Проверка идёт ~15 минут, результат покажется после входа в Windows.' }
        'restore' { Start-Process rstrui.exe }
        'wu' { Start-Process 'ms-settings:windowsupdate'; Info 'Установите все обновления, включая «Необязательные обновления» → драйверы.' }
        'sfc' { if (Ask "Запустить восстановление системных файлов?`nОткроется отдельное окно, 15–40 минут.") { Start-SysRepair } }
        'chk' { Start-DiskCheck }
        'report' { Go 'report' }
        'scan' { Go 'scan' }
        'gpu' { Open-GpuDriverSite }
        'pagefile' {
            if (Ask 'Включить автоматический выбор размера файла подкачки? Применится после перезагрузки.') {
                Get-CimInstance Win32_ComputerSystem | Set-CimInstance -Property @{ AutomaticManagedPagefile = $true }
                Info 'Готово. Перезагрузите компьютер.'
            }
        }
        'fast' {
            if (Ask "Отключить «Быстрый запуск»?`nКомпьютер будет включаться на пару секунд дольше, зато исчезнут сбои при выключении и выходе из сна.") {
                New-QSession 'Синие экраны' | Out-Null
                Set-RegTracked 'Registry::HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled' 0 | Out-Null
                Save-Manifest
                Info 'Быстрый запуск отключён. Вернуть — «Карантин и откат».'
            }
        }
        'pwr' {
            if (Ask "Отключить энергосбережение PCI Express и USB в текущей схеме питания?`nЧасто лечит DRIVER_POWER_STATE_FAILURE. Ноутбук от батареи проработает чуть меньше.") {
                foreach ($m in '/setacvalueindex', '/setdcvalueindex') {
                    & powercfg.exe $m SCHEME_CURRENT SUB_PCIEXPRESS ASPM 0 | Out-Null
                    & powercfg.exe $m SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0 | Out-Null
                }
                & powercfg.exe /setactive SCHEME_CURRENT | Out-Null
                Info 'Готово. Вернуть: Панель управления → Электропитание → «Восстановить параметры по умолчанию».'
            }
        }
        'verif' { if (Ask 'Отключить проверку драйверов (Driver Verifier)? Нужна перезагрузка.') { & verifier.exe /reset | Out-Null; Info 'Проверка драйверов отключена. Перезагрузите компьютер.' } }
        'tdr' {
            if (Ask "Увеличить время ожидания ответа видеокарты с 2 до 8 секунд?`nПомогает при VIDEO_TDR_FAILURE, если карта исправна, но иногда «задумывается».") {
                New-QSession 'Синие экраны' | Out-Null
                Set-RegTracked 'Registry::HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'TdrDelay' 8 | Out-Null
                Save-Manifest
                Info 'Готово, применится после перезагрузки. Вернуть — «Карантин и откат».'
            }
        }
        'web' { Start-Process ('https://www.google.com/search?q=' + [uri]::EscapeDataString("$ctx синий экран причина решение")) }
        'docs' { Start-Process 'https://learn.microsoft.com/ru-ru/windows-hardware/drivers/debugger/bug-check-code-reference2' }
        'dumps' { Start-Process explorer.exe -ArgumentList "`"$env:SystemRoot\Minidump`"" }
        'events' { Start-Process eventvwr.msc }
    }
}

# ---------------------------------------------------------------- кнопки
$BtnLogClear.Add_Click({ $LogBox.Document.Blocks.Clear() })
$BtnLogFolder.Add_Click({ Start-Process explorer.exe -ArgumentList "`"$QRoot`"" })

$BtnQuick.Add_Click({ Start-AutoCure })
$TClean.Add_Click({ Go 'clean' }); $TScan.Add_Click({ Go 'scan' }); $TStart.Add_Click({ Go 'start' }); $TUsb.Add_Click({ Go 'usb' }); $TMaster.Add_Click({ Go 'master' }); $TKiosk.Add_Click({ Go 'kiosk' })

$BtnClean.Add_Click({
    Run-Task 'Очистка...' { Invoke-Clean $Sync.Args.CB $Sync.Args.RB } @{ CB = [bool]$ChkCloseBr.IsChecked; RB = [bool]$ChkRecycle.IsChecked } { Refresh-Home; Info 'Очистка завершена. Результат — в журнале.' }
})

$BtnScan.Add_Click({ Run-Task 'Поиск угроз...' { $Sync.Result = Invoke-Scan } @{} { param($r) Fill-Scan $r } })
$BtnScanAll.Add_Click({ foreach ($r in @($GridScan.ItemsSource)) { $r.Sel = $true }; $GridScan.Items.Refresh() })
$BtnScanNone.Add_Click({ foreach ($r in @($GridScan.ItemsSource)) { $r.Sel = $false }; $GridScan.Items.Refresh() })
$BtnFix.Add_Click({
    $rows = Get-Checked $GridScan
    if (-not $rows.Count) { Warn 'Отметьте галочками, что обезвредить.'; return }
    if (-not (Ask "Обезвредить отмеченное ($($rows.Count))?`n`nВсё будет сохранено в карантин — вернуть можно в разделе «Карантин и откат».")) { return }
    $items = @($rows | ForEach-Object { $_.Tag })
    Run-Task 'Обезвреживание...' { Invoke-FixFindings $Sync.Args.Items } @{ Items = $items } ({
        Remove-Rows $GridScan $rows
        Info 'Готово. Рекомендуется перезагрузить компьютер.'
    }.GetNewClosure())
})

$BtnKioskScan.Add_Click({
    Run-Task 'Ищу вирус-блокировщик...' { $Sync.Result = Find-KioskThreat } @{} {
        param($r)
        Fill-Kiosk $r
        $n = @($r | Where-Object { $_ }).Count
        if ($n) { Warn "Найдено следов вируса: $n. Они уже отмечены — нажмите «Обезвредить отмеченное»." }
        else { Info "Следов вируса не найдено. Если браузер всё равно открывается сам — включите защиту и запустите полную проверку Защитником." }
    }
})

function Add-CardTo($panel, [string]$xaml) {
    $el = [Windows.Markup.XamlReader]::Parse($xaml)
    $n = $panel.Children.Count
    $el.Opacity = 0
    $tt = New-Object System.Windows.Media.TranslateTransform 0, 14
    $el.RenderTransform = $tt
    [void]$panel.Children.Add($el)
    Anim $el ([System.Windows.UIElement]::OpacityProperty) 0 1 300 ($n * 60)
    Anim $tt ([System.Windows.Media.TranslateTransform]::YProperty) 14 0 380 ($n * 60)
}
function Fill-Findings($grid, $items) {
    $rows = @()
    foreach ($it in @($items)) {
        if (-not $it) { continue }
        $lvl = 'Подозрительно'; $br = '#B45309'; $sel = $false
        if ($it.Score -ge 4) { $lvl = 'УГРОЗА'; $br = '#DC2626'; $sel = $true }
        $row = New-Row $lvl ("$($it.Cat)`n$($it.Name)") (Short $it.Disp 400) ($it.Reasons -join '; ') '' $br $it $sel
        if ($it.Score -ge 4) { $row.Bg = '#FEE2E2' } else { $row.Bg = '#FEF3C7' }
        $rows += $row
    }
    Set-Rows $grid $rows
}
function Fill-Net($items) { Fill-Findings $GridDns $items }
function Fill-Notif($list) {
    $rows = @()
    foreach ($n in @($list)) {
        if (-not $n) { continue }
        if ($n.Known) { $row = New-Row 'Известный сайт' $n.Site $n.Browser $n.When '' '#15803D' $n $false; $row.Bg = '#DCFCE7' }
        else { $row = New-Row 'Похоже на рекламу' $n.Site $n.Browser $n.When '' '#B45309' $n $true; $row.Bg = '#FEF3C7' }
        $rows += $row
    }
    Set-Rows $GridNotif $rows
}
function Fill-Disk($d) {
    $script:LastDisk = $d
    $DiskList.Children.Clear()
    if (-not $d) { return }
    $disks = @($d.Disks | Where-Object { $_ })
    if (-not $disks.Count) {
        Add-CardTo $DiskList "<Border $NSX Style=`"{DynamicResource Card}`"><TextBlock TextWrapping=`"Wrap`" Foreground=`"#475569`" Text=`"$(X 'Не удалось получить данные о дисках. Возможно, диск подключён через RAID-контроллер или USB-адаптер — посмотрите «Отчёт о компьютере».')`"/></Border>"
    }
    foreach ($k in $disks) {
        $pal = @(@('#DCFCE7', '#15803D', 'ХОРОШО', '#F0FDF4', '#166534'), @('#FEF3C7', '#B45309', 'ВНИМАНИЕ', '#FFFBEB', '#92400E'), @('#FEE2E2', '#B91C1C', 'ПЛОХО', '#FEF2F2', '#991B1B'))[[int]$k.Level]
        $tv = '—'; if ($null -ne $k.Temp -and $k.Temp -gt 0) { $tv = "$($k.Temp)°C" }
        $wv = '—'; if ($null -ne $k.Wear -and $k.Type -match 'SSD') { $wv = "$($k.Wear)%" }
        $hv = '—'; if ($null -ne $k.Hours -and $k.Hours -gt 0) { $hv = '{0:N0}' -f $k.Hours }
        $lim = 55; if ($k.Type -match 'SSD') { $lim = 70 }
        $cells = (New-StatCell $tv 'температура' ($null -ne $k.Temp -and $k.Temp -ge $lim)) + (New-StatCell $wv 'износ SSD' ($null -ne $k.Wear -and $k.Wear -ge 70)) + (New-StatCell $hv 'часов работы' $false) + (New-StatCell ([string]$k.Errors) 'ошибок за 30 дней' ($k.Errors -gt 0))
        $sub = T ('{0} · {1} · диск {2}' -f $k.Type, $k.Size, $k.Num)
        if (@($k.Vols).Count) { $sub += '  ·  ' + (@($k.Vols | ForEach-Object { T $_ }) -join '  ·  ') }
        $subX = [Security.SecurityElement]::Escape($sub)
        $nt = ''
        foreach ($n in @($k.Notes)) { $nt += "<TextBlock TextWrapping=`"Wrap`" Foreground=`"#475569`" Margin=`"0,4,0,0`" Text=`"• $(X $n)`"/>" }
        $xaml = @"
<Border $NSX Style="{DynamicResource Card}"><StackPanel>
  <DockPanel>
    <Border DockPanel.Dock="Right" CornerRadius="8" Background="$($pal[0])" Padding="12,5" VerticalAlignment="Center"><TextBlock Text="$(X $pal[2])" FontWeight="Bold" Foreground="$($pal[1])"/></Border>
    $(Ico 'disk' 24 '#2563EB')
    <StackPanel Margin="12,0,0,0" VerticalAlignment="Center"><TextBlock Text="$(X $k.Model)" FontSize="17" FontWeight="SemiBold" Foreground="#0F172A"/><TextBlock Text="$subX" Foreground="#64748B" FontSize="12.5" TextWrapping="Wrap" Margin="0,2,0,0"/></StackPanel>
  </DockPanel>
  <UniformGrid Columns="4" Margin="0,14,-10,0">$cells</UniformGrid>
  $nt
  <Border CornerRadius="12" Background="$($pal[3])" Padding="14,10" Margin="0,12,0,0"><TextBlock TextWrapping="Wrap" Foreground="$($pal[4])" FontWeight="SemiBold" Text="$(X $k.Advice)"/></Border>
</StackPanel></Border>
"@
        Add-CardTo $DiskList $xaml
    }
    if ($d.Fs) { Add-CardTo $DiskList "<Border $NSX CornerRadius=`"14`" Background=`"#FFFBEB`" BorderBrush=`"#FDE68A`" BorderThickness=`"1`" Padding=`"16,12`" Margin=`"0,0,0,14`"><TextBlock TextWrapping=`"Wrap`" Foreground=`"#92400E`" Text=`"$(X ('Ошибки файловой системы за 30 дней: {0}. Запустите проверку диска (Ремонт → Восстановление Windows).' -f $d.Fs))`"/></Border>" }
}
function New-CheckRow([int]$lvl, [string]$title, [string]$text, [string]$go) {
    $pal = @(@('#DCFCE7', '#16A34A', 'check'), @('#FEF3C7', '#D97706', 'alert'), @('#FEE2E2', '#DC2626', 'stop'))[$lvl]
    $btn = ''; if ($go) { $btn = "<Button DockPanel.Dock=`"Right`" Tag=`"$go`" Style=`"{DynamicResource Btn2}`" VerticalAlignment=`"Center`" Margin=`"12,0,0,0`">$(BtnC 'chevr' (X 'Открыть'))</Button>" }
    return @"
<Border $NSX CornerRadius="14" Background="White" BorderBrush="#E2E8F0" BorderThickness="1" Padding="16,12" Margin="0,0,0,10"><DockPanel>
  $btn
  <Border Width="38" Height="38" CornerRadius="19" Background="$($pal[0])" VerticalAlignment="Center">$(Ico $pal[2] 18 $pal[1] 2.6)</Border>
  <StackPanel Margin="14,0,0,0" VerticalAlignment="Center"><TextBlock Text="$(X $title)" FontWeight="SemiBold" FontSize="15" Foreground="#0F172A"/><TextBlock Text="$(X $text)" Foreground="#475569" TextWrapping="Wrap" Margin="0,2,0,0"/></StackPanel>
</DockPanel></Border>
"@
}
function Fill-Check($r) {
    $script:LastCheck = $r
    $CheckList.Children.Clear()
    if (-not $r) { return }
    $rows = New-Object System.Collections.ArrayList
    $sc = @($r.Scan | Where-Object { $_ }); $red = @($sc | Where-Object { $_.Score -ge 4 }).Count
    if ($red) { [void]$rows.Add(@(2, 'Автозапуск и скрытые угрозы', ("Угроз: {0}, подозрительных: {1}. Они уже отмечены — откройте и нажмите «Обезвредить отмеченное»." -f $red, ($sc.Count - $red)), 'scan')) }
    elseif ($sc.Count) { [void]$rows.Add(@(1, 'Автозапуск и скрытые угрозы', ("Подозрительных объектов: {0} — посмотрите сами, они не отмечены автоматически." -f $sc.Count), 'scan')) }
    else { [void]$rows.Add(@(0, 'Автозапуск и скрытые угрозы', 'Чисто: автозапуск, планировщик, службы, WMI, политики браузеров, ярлыки.', 'scan')) }
    $kk = @($r.Kiosk | Where-Object { $_ -and $_.Score -ge 4 }).Count
    if ($kk) { [void]$rows.Add(@(2, 'Браузер-блокировщик', ("Найдены следы вируса, который открывает браузер на весь экран: {0}." -f $kk), 'kiosk')) }
    elseif ($r.Guard -eq 'off') { [void]$rows.Add(@(0, 'Браузер-блокировщик', 'Вирус не найден. Совет: включите фоновую защиту от него.', 'kiosk')) }
    else { [void]$rows.Add(@(0, 'Браузер-блокировщик', 'Вирус не найден, фоновая защита включена.', 'kiosk')) }
    $sus = @($r.Proc | Where-Object { $_ -and $_.Score -ge 3 })
    $top = @($r.Proc | Where-Object { $_ } | Sort-Object Cpu -Descending | Select-Object -First 1)
    if ($sus.Count) { [void]$rows.Add(@(2, 'Процессы и майнеры', ("Подозрительных процессов: {0} ({1})." -f $sus.Count, (@($sus | Select-Object -First 3 | ForEach-Object { $_.Name }) -join ' ')), 'proc')) }
    elseif ($top.Count -and $top[0].Cpu -ge 50) { [void]$rows.Add(@(1, 'Процессы и майнеры', ("Процессор сильно загружен: {0} — {1}%." -f $top[0].Name, $top[0].Cpu), 'proc')) }
    else { [void]$rows.Add(@(0, 'Процессы и майнеры', 'Подозрительных процессов и майнеров нет.', 'proc')) }
    $nt = @($r.Net | Where-Object { $_ }); $nr = @($nt | Where-Object { $_.Score -ge 4 }).Count
    if ($nr) { [void]$rows.Add(@(2, 'DNS и прокси', ("Найдена подмена сети: {0}. Откройте и нажмите «Исправить отмеченное»." -f $nr), 'dns')) }
    elseif ($nt.Count) { [void]$rows.Add(@(1, 'DNS и прокси', ("Есть что проверить: {0}." -f $nt.Count), 'dns')) }
    else { [void]$rows.Add(@(0, 'DNS и прокси', 'DNS, прокси, hosts и сертификаты в порядке.', 'dns')) }
    $no = @($r.Notif | Where-Object { $_ }); $nu = @($no | Where-Object { -not $_.Known }).Count
    if ($nu) { [void]$rows.Add(@(1, 'Уведомления сайтов', ("Сайтов, которые могут показывать рекламу в уведомлениях: {0}." -f $nu), 'notif')) }
    elseif ($no.Count) { [void]$rows.Add(@(0, 'Уведомления сайтов', ("Уведомления разрешены только известным сайтам: {0}." -f $no.Count), 'notif')) }
    else { [void]$rows.Add(@(0, 'Уведомления сайтов', 'Ни одному сайту не разрешены уведомления.', 'notif')) }
    $dk = @($r.Disk.Disks | Where-Object { $_ })
    if ($dk.Count) {
        $w = ($dk | Measure-Object Level -Maximum).Maximum
        $names = @($dk | Where-Object { $_.Level -eq $w } | ForEach-Object { $_.Model }) -join ', '
        if ($w -ge 2) { [void]$rows.Add(@(2, 'Здоровье дисков', ("Диск в плохом состоянии: {0}. Срочно сделайте копию важных данных!" -f $names), 'disk')) }
        elseif ($w -eq 1) { [void]$rows.Add(@(1, 'Здоровье дисков', ("Есть замечания по диску: {0}." -f $names), 'disk')) }
        else { [void]$rows.Add(@(0, 'Здоровье дисков', ("Все диски в порядке: {0}." -f $dk.Count), 'disk')) }
    } else { [void]$rows.Add(@(1, 'Здоровье дисков', 'Не удалось получить данные о дисках.', 'disk')) }
    if ($r.DefOther) { [void]$rows.Add(@(0, 'Антивирус', 'Используется сторонний антивирус.', '')) }
    elseif (-not $r.DefOn) { [void]$rows.Add(@(2, 'Антивирус', 'Защитник выключен! Включите его в разделе «Разблокировка».', 'unblock')) }
    elseif ($r.DefRun -and $r.DefTh) { [void]$rows.Add(@(1, 'Антивирус', ("Защитник нашёл и удалил угроз: {0}." -f $r.DefTh), 'def')) }
    elseif ($r.DefRun) { [void]$rows.Add(@(0, 'Антивирус', 'Защитник включён, быстрая проверка ничего не нашла.', 'def')) }
    else { [void]$rows.Add(@(0, 'Антивирус', 'Защитник включён.', 'def')) }
    $blk = @((Get-BrowserBlocks).GetEnumerator() | Where-Object { $_.Value } | ForEach-Object { $BlockList[$_.Key] })
    if ($blk.Count) { [void]$rows.Add(@(1, 'Запрет запуска браузера', ("Запуск запрещён: {0}. Если вирус уже удалён — снимите запрет." -f ($blk -join ', ')), 'kiosk')) }
    if (-not $r.Latin) { [void]$rows.Add(@(1, 'Имя компьютера', 'В имени компьютера или папке пользователя есть кириллица — некоторые программы не запустятся.', 'rename')) }
    if ($r.Freed -ge 0) { [void]$rows.Add(@(0, 'Очистка мусора', ("Освобождено: {0}." -f (Fmt $r.Freed)), 'clean')) }
    $bad = @($rows | Where-Object { $_[0] -eq 2 }).Count; $warn = @($rows | Where-Object { $_[0] -eq 1 }).Count
    if ($bad) { $hp = @('#FEF2F2', '#FECACA', '#DC2626', '#991B1B', 'stop'); $ht = 'Найдены проблемы: {0}' -f $bad; $hs = 'Откройте красные пункты и исправьте. Всё, что удаляется, сохраняется в карантин — можно откатить.' }
    elseif ($warn) { $hp = @('#FFFBEB', '#FDE68A', '#D97706', '#92400E', 'alert'); $ht = 'Есть замечания: {0}' -f $warn; $hs = 'Опасного не найдено, но кое-что стоит посмотреть.' }
    else { $hp = @('#F0FDF4', '#BBF7D0', '#16A34A', '#166534', 'check'); $ht = 'Всё в порядке'; $hs = 'Компьютер чист. Повторяйте проверку раз в месяц или когда компьютер ведёт себя странно.' }
    Add-CardTo $CheckList @"
<Border $NSX CornerRadius="16" Background="$($hp[0])" BorderBrush="$($hp[1])" BorderThickness="1" Padding="20,16" Margin="0,0,0,14"><DockPanel>
  <Border Width="52" Height="52" CornerRadius="26" Background="$($hp[2])" VerticalAlignment="Center">$(Ico $hp[4] 26 'White' 2.6)</Border>
  <StackPanel Margin="16,0,0,0" VerticalAlignment="Center"><TextBlock Text="$(X $ht)" FontSize="21" FontWeight="Bold" Foreground="$($hp[3])"/><TextBlock Text="$(X $hs)" Foreground="$($hp[3])" TextWrapping="Wrap" Margin="0,3,0,0"/></StackPanel>
</DockPanel></Border>
"@
    foreach ($x in ($rows | Sort-Object { - $_[0] })) { Add-CardTo $CheckList (New-CheckRow $x[0] $x[1] $x[2] $x[3]) }
}
$CheckList.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler]{
    param($s, $e)
    $b = $e.OriginalSource
    if ($b -is [System.Windows.Controls.Button] -and $b.Tag) { Go ([string]$b.Tag) }
})
function Start-OneClick {
    if ($Sync.Busy) { Warn 'Подождите — ещё выполняется предыдущая операция (см. внизу окна).'; return }
    $CheckList.Children.Clear()
    Run-Task 'Проверка в один клик...' {
        $t0 = Get-Date
        $r = @{}
        $r.Proc = @(Get-ProcessReport)
        $r.Scan = @(Invoke-Scan)
        $r.Kiosk = @(Find-KioskThreat)
        $r.Net = @(Find-NetHijack)
        $r.Notif = @(Get-SiteNotifications)
        $r.Disk = Get-DiskHealth
        $r.Freed = -1
        if ($Sync.Args.Clean) { $f0 = Get-FreeC; Invoke-Clean $false $false; $r.Freed = [math]::Max(0, (Get-FreeC) - $f0) }
        $r.DefRun = $false; $r.DefTh = 0
        if ($Sync.Args.Def) { Invoke-DefenderScan 1; $r.DefRun = $true; $r.DefTh = @(Get-MpThreatDetection | Where-Object { $_.InitialDetectionTime -ge $t0 }).Count }
        $mp = Get-MpComputerStatus
        $r.DefOther = -not $mp; $r.DefOn = [bool]($mp -and $mp.RealTimeProtectionEnabled)
        $r.Latin = (Test-Latin $env:USERPROFILE) -and (Test-Latin $env:COMPUTERNAME)
        $r.Guard = Get-KioskGuardState
        Head 'ПРОВЕРКА ЗАВЕРШЕНА'
        $Sync.Result = $r
    } @{ Clean = [bool]$ChkQClean.IsChecked; Def = [bool]$ChkQDef.IsChecked } {
        param($r)
        if (-not $r) { return }
        Fill-Proc $r.Proc; Fill-Scan $r.Scan; Fill-Kiosk $r.Kiosk; Fill-Net $r.Net; Fill-Notif $r.Notif; Fill-Disk $r.Disk
        Fill-Check $r
        Info 'Проверка завершена — итог на экране.'
    }
}
$BtnCheck.Add_Click({ Start-OneClick })
function Fill-AutoReport($r) {
    $script:LastCheck = $null
    $CheckList.Children.Clear()
    if (-not $r) { return }
    if ($r.Left -gt 0) { $hp = @('#FEF2F2', '#FECACA', '#DC2626', '#991B1B', 'stop'); $ht = 'Вирус удалён не полностью'; $hs = ('Осталось угроз: {0}. Программа продолжит лечение в безопасном режиме.' -f $r.Left) }
    elseif ($r.Fixed -gt 0) { $hp = @('#F0FDF4', '#BBF7D0', '#16A34A', '#166534', 'check'); $ht = ('Вылечено! Удалено угроз: {0}' -f $r.Fixed); $hs = 'Компьютер чист. Обязательно смените пароль Google и пароли от почты и банков — с телефона.' }
    else { $hp = @('#F0FDF4', '#BBF7D0', '#16A34A', '#166534', 'check'); $ht = 'Всё в порядке'; $hs = 'Угроз не найдено. Защита включена, раз в неделю программа сама проверит компьютер.' }
    Add-CardTo $CheckList @"
<Border $NSX CornerRadius="16" Background="$($hp[0])" BorderBrush="$($hp[1])" BorderThickness="1" Padding="20,16" Margin="0,0,0,14"><DockPanel>
  <Border Width="52" Height="52" CornerRadius="26" Background="$($hp[2])" VerticalAlignment="Center">$(Ico $hp[4] 26 'White' 2.6)</Border>
  <StackPanel Margin="16,0,0,0" VerticalAlignment="Center"><TextBlock Text="$(X $ht)" FontSize="21" FontWeight="Bold" Foreground="$($hp[3])"/><TextBlock Text="$(X $hs)" Foreground="$($hp[3])" TextWrapping="Wrap" Margin="0,3,0,0"/></StackPanel>
</DockPanel></Border>
"@
    $rows = @()
    if ($r.Fixed -gt 0) { $rows += , @(0, 'Удалено угроз', ('{0} (проходов проверки: {1}). Всё сохранено в карантин — можно вернуть.' -f $r.Fixed, $r.Passes), 'quar') }
    if ($r.Left -gt 0) { $rows += , @(2, 'Осталось угроз', ('{0}. Нужна перезагрузка в безопасный режим.' -f $r.Left), 'scan') }
    if ($r.Procs -gt 0) { $rows += , @(0, 'Остановлено опасных процессов', ([string]$r.Procs), 'proc') }
    if ($r.Notif -gt 0) { $rows += , @(0, 'Запрещены рекламные уведомления', ('Сайтов: {0}.' -f $r.Notif), 'notif') }
    if ($r.DefTh -gt 0) { $rows += , @(1, 'Защитник нашёл и удалил', ([string]$r.DefTh), 'def') }
    $rows += , @(0, 'Очистка мусора', ('Освобождено: {0}.' -f (Fmt $r.Freed)), 'clean')
    if ($r.DiskLevel -ge 2) { $rows += , @(2, 'Здоровье дисков', ('Диск в плохом состоянии: {0}. Срочно сделайте копию важных данных!' -f $r.DiskNames), 'disk') }
    elseif ($r.DiskLevel -eq 1) { $rows += , @(1, 'Здоровье дисков', ('Есть замечания по диску: {0}.' -f $r.DiskNames), 'disk') }
    if ($r.Guard) { $rows += , @(0, 'Защита от браузер-блокировщика', 'Работает в фоне постоянно.', 'kiosk') }
    if ($r.Weekly) { $rows += , @(0, 'Еженедельное автолечение', 'Каждую среду в 13:00 программа сама проверит и вылечит компьютер в фоне.', '') }
    if ($r.Fixed -gt 0) { $rows += , @(1, 'Смените пароли', 'Вирус мог украсть пароли из браузера. С телефона смените пароль Google, почты и банков, проверьте «Устройства» в аккаунте Google.', '') }
    foreach ($x in $rows) { Add-CardTo $CheckList (New-CheckRow $x[0] $x[1] $x[2] $x[3]) }
}
function Start-AutoCure([bool]$NoAsk = $false) {
    if ($Sync.Busy) { Warn 'Подождите — ещё выполняется предыдущая операция (см. внизу окна).'; return }
    $safe = Test-SafeMode
    if (-not $NoAsk -and -not (Ask "Вылечить всё автоматически?`n`nПрограмма сама найдёт и удалит всё опасное (с сохранением в карантин), закроет браузеры на время лечения и, если понадобится, сама перезагрузит компьютер в безопасный режим и обратно.`n`nСохраните открытые документы. Займёт 10–30 минут.")) { return }
    Go 'check'
    $CheckList.Children.Clear()
    Run-Task 'Автолечение — программа всё делает сама...' { $Sync.Result = Invoke-AutoCure $false $Sync.Args.Safe } @{ Safe = $safe } ({
        param($r)
        Refresh-Guard
        Fill-AutoReport $r
        if (-not $r) { return }
        $st = Get-AutoState
        if ($safe) {
            [void](Set-SafeBoot $false)
            Set-AutoState @{ Stage = 'report'; Fixed = [int]$r.Fixed + [int]$st.Fixed; Left = [int]$r.Left }
            Set-AutoRunOnce $false
            Info 'Лечение в безопасном режиме закончено. Через 15 секунд компьютер перезагрузится в обычный режим.'
            & shutdown.exe /r /t 15 /c 'PocketCleaner'
        } elseif ($r.Left -gt 0 -and -not ($st -and $st.SafeDone)) {
            if ((Copy-SelfToAuto) -and (Set-SafeBoot $true)) {
                Set-AutoState @{ Stage = 'safe'; SafeDone = $true; Fixed = [int]$r.Fixed }
                Set-AutoRunOnce $true
                Warn 'Вирус сопротивляется. Через 30 секунд компьютер сам перезагрузится в безопасный режим, программа запустится сама и долечит. Если Windows спросит разрешение — нажмите «Да».'
                & shutdown.exe /r /t 30 /c 'PocketCleaner'
            } else { Warn 'Не удалось перейти в безопасный режим. Нажмите «Безопасный режим» в разделе «Браузер-блокировщик».' }
        } elseif ($r.Left -gt 0) {
            Clear-AutoState
            Warn 'Даже после безопасного режима часть угроз осталась. Скачайте бесплатный Kaspersky Virus Removal Tool (KVRT) и запустите полную проверку.'
        } else {
            Clear-AutoState
            if ($r.Fixed -gt 0) { Info 'Вылечено! Смените пароль Google с телефона.' } else { Info 'Угроз не найдено — компьютер чист.' }
        }
    }.GetNewClosure())
}
$BtnAutoCure.Add_Click({ Start-AutoCure })
function Fill-Tg($r) {
    $TgList.Children.Clear()
    if (-not $r) { return }
    if ($r.Ok) { $hp = @('#F0FDF4', '#BBF7D0', '#16A34A', '#166534', 'check'); $ht = 'Telegram работает!'; $hs = 'Подключение к серверам Telegram подтверждено.' }
    elseif ($r.Cause -eq 'isp') { $hp = @('#FEF2F2', '#FECACA', '#DC2626', '#991B1B', 'stop'); $ht = 'Telegram блокирует сеть, а не компьютер'; $hs = 'Серверы Telegram недоступны через этот интернет. Включите прокси в Telegram (Настройки → Продвинутые → Тип соединения) или проверьте роутер. Переустановка Windows не поможет.' }
    elseif ($r.Cause -eq 'nonet') { $hp = @('#FEF2F2', '#FECACA', '#DC2626', '#991B1B', 'stop'); $ht = 'Нет интернета'; $hs = 'Проверьте кабель, Wi-Fi и роутер, затем нажмите «Починить» ещё раз.' }
    else { $hp = @('#FFFBEB', '#FDE68A', '#D97706', '#92400E', 'alert'); $ht = 'Исправлено, но подключение не подтвердилось'; $hs = 'Перезагрузите компьютер (сеть была сброшена) и откройте Telegram. Если снова не работает — нажмите «Починить» ещё раз.' }
    Add-CardTo $TgList @"
<Border $NSX CornerRadius="16" Background="$($hp[0])" BorderBrush="$($hp[1])" BorderThickness="1" Padding="20,16" Margin="0,0,0,14"><DockPanel>
  <Border Width="52" Height="52" CornerRadius="26" Background="$($hp[2])" VerticalAlignment="Center">$(Ico $hp[4] 26 'White' 2.6)</Border>
  <StackPanel Margin="16,0,0,0" VerticalAlignment="Center"><TextBlock Text="$(X $ht)" FontSize="21" FontWeight="Bold" Foreground="$($hp[3])"/><TextBlock Text="$(X $hs)" Foreground="$($hp[3])" TextWrapping="Wrap" Margin="0,3,0,0"/></StackPanel>
</DockPanel></Border>
"@
    foreach ($x in @($r.Steps)) { Add-CardTo $TgList (New-CheckRow ([int]$x[0]) $x[1] $x[2] '') }
}

$FixDefs = [ordered]@{
    camera = @{ F = 'Repair-Camera'; Card = 'Разрешит доступ к камере, снимет запрет политикой, перезапустит камеру и службу видео, подскажет, какая программа её занимает, и откроет «Камеру» для проверки.'; Ask = "" }
    kbd = @{ F = 'Repair-Keyboard'; Card = 'Добавит русский и английский, включит Alt+Shift, запустит языковую панель, включит NumLock при старте и отключит залипание клавиш.'; Ask = "" }
    display = @{ F = 'Repair-Display'; Card = 'Проверит драйвер видеокарты, перезапустит сбойные устройства, включит подключённый второй монитор и проверит разрешение.'; Ask = "" }
    netshare = @{ F = 'Repair-NetShare'; Card = 'Сделает сеть «частной», запустит службы обнаружения и общего доступа, откроет их в брандмауэре и включит совместимость со старыми хранилищами.'; Ask = "" }
    scanner = @{ F = 'Repair-Scanner'; Card = 'Перезапустит службу сканирования (WIA), перезапустит сканер и откроет «Факсы и сканирование» для проверки.'; Ask = "" }
    gov = @{ F = 'Repair-GovSites'; Card = 'Исправит время, включит TLS 1.2, уберёт подмену в hosts и прокси, очистит кэш браузеров (пароли сохранятся) и проверит, отвечают ли сайты.'; Ask = "Браузеры будут закрыты на несколько секунд — сохраните то, что в них открыто.`n`nПродолжить?" }
    bt = @{ F = 'Repair-Bluetooth'; Card = 'Запустит службу Bluetooth, включит адаптер, перезапустит сбойные мыши и тачпад, включит тачпад в настройках и отключит засыпание USB.'; Ask = "" }
    pos = @{ F = 'Repair-PosDevices'; Card = 'Перезапустит COM-порты, найдёт устройства без драйвера (CH340, Prolific, CP210x), очистит очередь чекового принтера и напечатает пробный чек, откроет Блокнот для проверки сканера.'; Ask = "" }
    printer = @{ F = 'Repair-Printer'; Card = 'Очистит зависшую очередь, перезапустит службу печати, включит принтер из «автономного» режима, выберет принтер по умолчанию, проверит связь и напечатает пробную страницу.'; Ask = "" }
    inet = @{ F = 'Repair-Internet'; Card = 'Включит отключённые адаптеры, получит адрес заново, проверит роутер и провайдера, сбросит сеть и DNS, уберёт чужой прокси — и скажет, где именно проблема.'; Ask = "" }
    wu = @{ F = 'Repair-WinUpdate'; Card = 'Остановит службы обновлений, сбросит их кэш, включит службы, если их отключили, и запустит поиск обновлений заново.'; Ask = "" }
    startm = @{ F = 'Repair-StartMenu'; Card = 'Перезапустит поиск и Проводник, перерегистрирует компоненты Пуска и панели задач. Экран на пару секунд мигнёт — это нормально.'; Ask = "" }
    sound = @{ F = 'Repair-Sound'; Card = 'Перезапустит службы звука, включит выключенные устройства, снимет «без звука» и поднимет громкость, включит микрофон и разрешит к нему доступ.'; Ask = "" }
    slow = @{ F = 'Repair-Slow'; Card = 'Остановит опасные процессы, уберёт лишнее из автозагрузки (Steam, торренты и т.п.), почистит мусор, включит нормальный режим питания и найдёт «железные» причины.'; Ask = "" }
    usbfix = @{ F = 'Repair-UsbDevices'; Card = 'Снимет запрет флешек, перезапустит сбойные USB-устройства, назначит флешке букву диска и отключит засыпание USB-портов.'; Ask = "" }
    office = @{ F = 'Repair-Office'; Card = 'Закроет зависшие программы, заменит повреждённый шаблон Word, сбросит отключённые надстройки, запустит быстрое восстановление Office и очистит кэш 1С (базы не трогаются).'; Ask = "Word, Excel, PowerPoint и 1С будут закрыты. Сохраните документы!`n`nПродолжить?" }
    assoc = @{ F = 'Repair-FileOpen'; Card = 'Уберёт перехват запуска программ и ярлыков вирусом и сбросит привязки к удалённым программам (PDF, фото, документы).'; Ask = "" }
    eimzo = @{ F = 'Repair-EImzo'; Card = 'Исправит время (из-за него ломается подпись), запустит E-IMZO, проверит, что она отвечает браузеру, и найдёт ваши ключи DSKEYS.'; Ask = "" }
}
$SearchKw = @{
    camera = 'камера вебкамера веб-камера camera webcam kamera zoom зум видео'
    kbd = 'раскладка язык клавиатура keyboard numlock нумлок alt shift til klaviatura залипают клавиши'
    display = 'монитор экран дисплей разрешение мерцает второй монитор monitor display ekran'
    netshare = 'сетевые папки общая папка сеть компьютеры shared smb локальная сеть tarmoq papka'
    scanner = 'сканер сканировать мфу scanner skaner'
    gov = 'госсайты сайты soliq didox my.gov госуслуги налоговая gov uz сайт не открывается'
    bt = 'bluetooth блютуз мышь мышка тачпад touchpad mouse sichqoncha'
    pos = 'касса чек чековый принтер штрихкод штрих-код сканер штрихкодов com порт pos receipt barcode kassa'
    check = 'всё сразу проверка один клик вирусы лечение vylechit davolash hammasi cure all scan'
    clean = 'мусор кэш временные файлы место чистка очистка tozalash kesh junk cache temp space'
    scan = 'вирус угроза троян реклама автозапуск malware virus trojan adware tahdid'
    kiosk = 'браузер brauzer browser хром chrome гугл google эдж edge вкладки весь экран киоск блокировка пароль сам открывается яндекс yandex опера firefox расширение поиск домашняя страница'
    proc = 'процесс майнер miner процессор cpu память ram диспетчер задач грузит тормозит jarayon'
    def = 'защитник defender антивирус antivirus himoyachi'
    notif = 'уведомления реклама в углу всплывает push notification bildirishnoma'
    dns = 'днс dns прокси proxy hosts сертификат подмена сайтов банк фишинг'
    usb = 'флешка ярлыки ярлык shortcut virus fleshka usb скрытые файлы'
    br = 'расширение extension браузер плагин дополнение kengaytma'
    repair = 'восстановление windows sfc dism системные файлы сломалась tiklash'
    unblock = 'разблокировка диспетчер задач реестр regedit заблокировано taskmgr'
    net = 'сеть интернет сброс tarmoq network reset'
    rp = 'точка восстановления откат restore point'
    start = 'автозагрузка автозапуск startup avtoyuklash долго включается'
    tweak = 'ускорение твики слежка реклама windows tezlashtirish speed'
    report = 'отчёт информация железо характеристики компьютер hisobot specs'
    big = 'большие файлы место диск заполнен katta fayllar'
    bsod = 'синий экран bsod ошибка падает перезагружается kok ekran'
    disk = 'диск ssd hdd здоровье smart износ температура disk'
    drv = 'драйвер драйвера driver drayver'
    wifi = 'wifi вайфай wi-fi пароль сети parol'
    rename = 'имя компьютера переименовать кириллица латиница пользователь nom'
    remote = 'удалённая помощь удаленка anydesk quick assist быстрая помощь подключиться masofaviy'
    quar = 'карантин откат вернуть восстановить karantin undo'
    help = 'справка помощь инструкция yordam help'
    tg = 'телеграм телеграмм telegram tg тг соединение мессенджер'
    printer = 'принтер печать печатает printer print printer chop pechat очередь сканер'
    inet = 'интернет нет интернета сайты не открываются wi-fi вайфай кабель роутер internet'
    wu = 'обновления обновление windows update центр обновления yangilanish ошибка обновления'
    startm = 'пуск start меню поиск панель задач taskbar не нажимается'
    sound = 'звук нет звука колонки наушники микрофон динамики громкость ovoz sound mic audio'
    slow = 'тормозит медленно лагает виснет зависает ускорить sekin slow lag'
    usbfix = 'флешка не видит usb флеш накопитель fleshka disk korinmayapti'
    office = 'ворд word эксель excel офис office 1с 1c повер point outlook не открывается'
    assoc = 'файлы не открываются программы не запускаются ярлыки pdf пдф фото ассоциации'
    eimzo = 'e-imzo eimzo имзо imzo эцп подпись ключ dskeys soliq didox imzo'
}
$script:FixRes = @{}
function Prepare-FixPage([string]$key) {
    $script:FixKey = $key
    $FixCardTitle.Text = T $PageInfo[$key][0]
    $FixCardDesc.Text = T $FixDefs[$key].Card
    $FixCardIcon.Data = [System.Windows.Media.Geometry]::Parse($Icons[$PageMeta[$key][0]])
    Fill-Fix $script:FixRes[$key]
}
function Save-FixResult([string]$key, $r) {
    $script:FixRes[$key] = $r
    if ($script:CurPage -eq $key) { Fill-Fix $r }
    if ($r -and $r.Lvl -eq 0) { Info $r.Head } elseif ($r) { Warn $r.Head }
}
function Fill-Fix($r) {
    $FixList.Children.Clear()
    if (-not $r) { return }
    $hp = @(@('#F0FDF4', '#BBF7D0', '#16A34A', '#166534', 'check'), @('#FFFBEB', '#FDE68A', '#D97706', '#92400E', 'alert'), @('#FEF2F2', '#FECACA', '#DC2626', '#991B1B', 'stop'))[[int]$r.Lvl]
    Add-CardTo $FixList @"
<Border $NSX CornerRadius="16" Background="$($hp[0])" BorderBrush="$($hp[1])" BorderThickness="1" Padding="20,16" Margin="0,0,0,14"><DockPanel>
  <Border Width="52" Height="52" CornerRadius="26" Background="$($hp[2])" VerticalAlignment="Center">$(Ico $hp[4] 26 'White' 2.6)</Border>
  <StackPanel Margin="16,0,0,0" VerticalAlignment="Center"><TextBlock Text="$(X $r.Head)" FontSize="21" FontWeight="Bold" Foreground="$($hp[3])"/><TextBlock Text="$(X $r.Sub)" Foreground="$($hp[3])" TextWrapping="Wrap" Margin="0,3,0,0"/></StackPanel>
</DockPanel></Border>
"@
    foreach ($x in @($r.Steps)) { Add-CardTo $FixList (New-CheckRow ([int]$x[0]) $x[1] $x[2] '') }
}
$BtnFixRun.Add_Click({
    $key = $script:FixKey
    $d = $FixDefs[$key]
    if ($d.Ask -and -not (Ask $d.Ask)) { return }
    $FixList.Children.Clear()
    Run-Task ((T 'Чиню: {0}...') -f (T $PageInfo[$key][0])) { $Sync.Result = & $Sync.Args.F } @{ F = $d.F } ({
        param($r)
        Save-FixResult $key $r
    }.GetNewClosure())
})
# ---------------- поиск
function Get-SearchText([string]$k) {
    $t = "$($PageInfo[$k][0]) $($PageInfo[$k][1]) $(T $PageInfo[$k][0]) $(T $PageInfo[$k][1]) $($SearchKw[$k])"
    return $t.ToLower().Replace('ё', 'е')
}
function Do-Search([string]$q) {
    $q = $q.ToLower().Replace('ё', 'е').Trim()
    $words = @($q -split '\s+' | Where-Object { $_ })
    $res = @()
    foreach ($k in @($ToolGroup.Keys) + @('quar', 'help')) {
        if (-not $PageInfo.Contains($k)) { continue }
        $txt = Get-SearchText $k
        $ok = $true; $score = 0
        foreach ($w in $words) {
            $w2 = $w; if ($w2.Length -gt 4) { $w2 = $w2.Substring(0, $w2.Length - 1) }
            if ($txt.Contains($w2)) { $score++; if ((T $PageInfo[$k][0]).ToLower().Contains($w2) -or $PageInfo[$k][0].ToLower().Contains($w2)) { $score += 3 } } else { $ok = $false }
        }
        if ($ok) { $res += [pscustomobject]@{ K = $k; S = $score } }
    }
    $script:SearchRes = @($res | Sort-Object S -Descending | ForEach-Object { $_.K })
    $SearchPanel.Children.Clear()
    if (-not $script:SearchRes.Count) { $SearchInfo.Text = T 'Ничего не нашлось. Попробуйте другое слово — или откройте «Частые проблемы» и «Вылечить всё» на главной.'; return }
    $SearchInfo.Text = (T 'Найдено: {0}. Enter — открыть первое.') -f $script:SearchRes.Count
    foreach ($k in $script:SearchRes) {
        $g = $Groups[$PageMeta[$k][1]]
        $x = HubT $k $PageMeta[$k][0] ([Security.SecurityElement]::Escape((T $PageInfo[$k][0]))) ([Security.SecurityElement]::Escape((T (Get-Short $k)))) $g[0] $g[1]
        $x = $x -replace '^<Button x:Name="HT_\w+"', "<Button $NSX"
        $x = $x.Replace('{StaticResource ', '{DynamicResource ')
        [void]$SearchPanel.Children.Add([Windows.Markup.XamlReader]::Parse($x))
    }
}
function Get-Short([string]$k) {
    $b = $win.FindName("HT_$k")
    if ($b) { try { $t = [string]$b.Content.Children[1].Children[1].Text; if ($t) { return $t } } catch { } }
    $d = [string]$PageInfo[$k][1]
    $i = $d.IndexOfAny([char[]]'.:—')
    if ($i -gt 10 -and $i -lt 70) { return $d.Substring(0, $i) }
    if ($d.Length -gt 70) { return $d.Substring(0, 67) + '…' }
    return $d
}
$SearchPanel.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler]{
    param($s, $e)
    $b = $e.OriginalSource
    if ($b -is [System.Windows.Controls.Button] -and $b.Tag) { $k = [string]$b.Tag; $SearchBox.Text = ''; Go $k }
})
$SearchBox.Add_TextChanged({
    $q = $SearchBox.Text
    if ($q) { $SearchHint.Visibility = 'Collapsed' } else { $SearchHint.Visibility = 'Visible' }
    if ($q.Trim().Length -lt 2) { if ($script:CurPage -eq 'search' -and -not $q) { Go 'home' }; return }
    if ($script:CurPage -ne 'search') { Show-Page 'search' }
    Do-Search $q
})
$SearchBox.Add_KeyDown({
    param($s, $e)
    if ($e.Key -eq 'Return' -and $script:SearchRes.Count) { $k = $script:SearchRes[0]; $SearchBox.Text = ''; Go $k }
    elseif ($e.Key -eq 'Escape') { $SearchBox.Text = '' }
})
$win.Add_PreviewKeyDown({
    param($s, $e)
    if ($e.Key -eq 'F' -and [System.Windows.Input.Keyboard]::Modifiers -eq 'Control') { $SearchBox.Focus() | Out-Null; $e.Handled = $true }
})

function Refresh-Master {
    $u = Get-UserInfo
    if (-not $MName.Text) { $MName.Text = $u.Name }; if (-not $MPhone.Text) { $MPhone.Text = $u.Phone }
    if (-not $MasterCfg.Token -or -not $MasterCfg.Chat) { $MStatus.Text = T 'Связь с мастером ещё не настроена.' } else { $MStatus.Text = '' }
}
function Start-Bg([string]$code, $argsHash) {
    $rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.Open()
    $rs.SessionStateProxy.SetVariable('Sync', $Sync); $rs.SessionStateProxy.SetVariable('BgArgs', $argsHash)
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript(". '" + $BackendFile + "'`n" + $code)
    return @{ PS = $ps; RS = $rs; H = $ps.BeginInvoke() }
}
$BtnMSend.Add_Click({
    if (-not $MasterCfg.Token -or -not $MasterCfg.Chat) { Warn 'Связь с мастером ещё не настроена. Попросите мастера прислать настроенный файл утилиты.'; return }
    if (-not $MName.Text.Trim() -or -not $MPhone.Text.Trim()) { Warn 'Укажите имя и телефон — чтобы мастер знал, кому перезвонить.'; return }
    $u = Get-UserInfo; $u.Name = $MName.Text.Trim(); $u.Phone = $MPhone.Text.Trim(); Save-UserInfo $u
    $shot = ''
    if ($MShot.IsChecked) {
        $shot = Join-Path $env:TEMP 'pc_report.jpg'
        $win.WindowState = 'Minimized'
        Start-Sleep -Milliseconds 900
        try { [void](Save-Screenshot $shot) } catch { $shot = '' }
        $win.WindowState = 'Normal'; $win.Activate() | Out-Null
    }
    Run-Task 'Отправляю мастеру...' { $Sync.Result = Send-MasterReport $Sync.Args.P $Sync.Args.S } @{ P = $MProblem.Text; S = $shot } {
        param($r)
        if ($r -and $r.Ok) { $MProblem.Text = ''; $MStatus.Text = T 'Отправлено. Мастер свяжется с вами.'; Info 'Отправлено! Мастер получил заявку и скоро свяжется с вами.' }
        else { Warn ((T 'Не удалось отправить: {0}') -f (T $r.Err)) }
    }
})
$TxtVer.Text = "v$AppVersion"
$script:UpdJob = Start-Bg '$Sync.Upd = Invoke-SelfUpdate' @{}
$updTimer = New-Object System.Windows.Threading.DispatcherTimer
$updTimer.Interval = [TimeSpan]::FromSeconds(3)
$updTimer.Add_Tick({
    if (-not $script:UpdJob.H.IsCompleted) { return }
    $updTimer.Stop()
    try { $script:UpdJob.PS.Dispose(); $script:UpdJob.RS.Close() } catch { }
    $u = $Sync.Upd
    if ($u -and $u.New) {
        if (-not $Sync.Busy -and $script:CurPage -eq 'home') {
            Info ((T 'Найдена новая версия {0} — перезапускаю утилиту...') -f $u.Ver)
            Start-Process -FilePath 'cmd.exe' -ArgumentList '/c', 'timeout', '/t', '2', '>nul', '&', 'start', '""', ('"{0}"' -f $Self) -WindowStyle Hidden
            $win.Close()
        } else { Info ((T 'Утилита обновлена до версии {0}. Новая версия откроется при следующем запуске.') -f $u.Ver) }
    }
})
$updTimer.Start()
# ---------------- скрытые настройки мастера
$win.Add_PreviewKeyDown({
    param($s, $e)
    if ($e.Key -eq 'M' -and [System.Windows.Input.Keyboard]::Modifiers -eq ([System.Windows.Input.ModifierKeys]::Control -bor [System.Windows.Input.ModifierKeys]::Shift)) {
        $TbToken.Text = $MasterCfg.Token; $TbChat.Text = $MasterCfg.Chat
        Show-Page 'mcfg'; $e.Handled = $true
    }
})
$BtnMcFind.Add_Click({
    $tok = $TbToken.Text.Trim()
    if (-not $tok) { Warn 'Вставьте токен бота.'; return }
    try {
        $r = Tg-Api ('get' + 'Updates') @{ timeout = 0; limit = 100 } $tok
        $m = @($r.result | Where-Object { $_.message -and $_.message.chat.type -eq 'private' } | ForEach-Object { $_.message }) | Select-Object -Last 1
        if ($m) { $TbChat.Text = [string]$m.chat.id; Info ("Нашёл: {0} {1} (ID {2})." -f $m.chat.first_name, $m.chat.last_name, $m.chat.id) }
        else { Warn 'Сообщений нет. Напишите своему боту /start в Telegram и нажмите ещё раз.' }
    } catch { Warn ('Ошибка: ' + $_.Exception.Message) }
})
$BtnMcTest.Add_Click({
    $tok = $TbToken.Text.Trim(); $ch = $TbChat.Text.Trim()
    try { $r = Tg-Api ('send' + 'Message') @{ chat_id = $ch; text = "✅ PocketCleaner на связи ($env:COMPUTERNAME). Заявки коллег будут приходить сюда." } $tok; if ($r.ok) { Info 'Сообщение отправлено — проверьте Telegram.' } }
    catch { Warn ('Не отправилось: ' + $_.Exception.Message) }
})
$BtnMcSave.Add_Click({
    $tok = $TbToken.Text.Trim(); $ch = $TbChat.Text.Trim()
    if (-not $tok -or -not $ch) { Warn 'Нужны и токен, и chat ID.'; return }
    if (Set-MasterCfgInFile $tok $ch) {
        $script:BackendCode = [regex]::new('(?m)^\$MasterCfg = @\{.*\}  # PC-MASTER-CFG').Replace($BackendCode, ("`$MasterCfg = @{{ Token = '{0}'; Chat = '{1}' }}  # PC-MASTER-CFG" -f $tok, $ch).Replace('$', '$$'), 1)
        Info 'Сохранено в файл. Раздавайте коллегам этот файл — связь с вами уже настроена.'
    } else { Warn 'Не удалось записать в файл (он только для чтения?).' }
})
$BtnTgFix.Add_Click({
    $TgList.Children.Clear()
    Run-Task 'Чиню Telegram — 1–3 минуты...' { $Sync.Result = Repair-Telegram } @{} {
        param($r)
        $script:LastTg = $r
        Fill-Tg $r
        if ($r -and $r.Ok) { Info 'Telegram работает!' } elseif ($r) { Warn 'Подробности — на экране.' }
    }
})


$BtnNotifScan.Add_Click({
    Run-Task 'Ищу уведомления сайтов...' { $Sync.Result = Get-SiteNotifications } @{} {
        param($r)
        Fill-Notif $r
        if (-not @($r | Where-Object { $_ }).Count) { Info 'Ни одному сайту не разрешены уведомления.' }
    }
})
$BtnNotifFix.Add_Click({
    $rows = Get-Checked $GridNotif
    if (-not $rows.Count) { Warn 'Отметьте галочками, что запретить.'; return }
    if (-not (Ask "Запретить уведомления для отмеченных сайтов ($($rows.Count))?`n`nБраузеры закроются на пару секунд.")) { return }
    $items = @($rows | ForEach-Object { $_.Tag })
    Run-Task 'Запрещаю уведомления...' { Block-SiteNotifications $Sync.Args.Items } @{ Items = $items } ({
        Remove-Rows $GridNotif $rows
        Info 'Готово. Реклама от этих сайтов больше не появится.'
    }.GetNewClosure())
})
$BtnDnsScan.Add_Click({ Run-Task 'Проверяю DNS, прокси и сертификаты...' { $Sync.Result = Find-NetHijack } @{} { param($r) Fill-Net $r } })
$BtnDnsFix.Add_Click({
    $rows = Get-Checked $GridDns
    if (-not $rows.Count) { Warn 'Отметьте галочками, что исправить.'; return }
    if (-not (Ask "Исправить отмеченное ($($rows.Count))?`n`nВсё будет сохранено в карантин — вернуть можно в разделе «Карантин и откат».")) { return }
    $items = @($rows | ForEach-Object { $_.Tag })
    Run-Task 'Исправляю...' { Invoke-FixFindings $Sync.Args.Items } @{ Items = $items } ({
        Remove-Rows $GridDns $rows
        Info 'Готово. Перезагрузите компьютер, чтобы изменения сети вступили в силу.'
    }.GetNewClosure())
})
$BtnDisk.Add_Click({ Run-Task 'Проверяю диски...' { $Sync.Result = Get-DiskHealth } @{} { param($r) Fill-Disk $r } })
$QAStore = 'ms-windows-store://pdp/?productid=9P7BP5VNWKX5'
$BtnQA.Add_Click({
    $pkg = Get-AppxPackage -Name 'MicrosoftCorporationII.QuickAssist' | Select-Object -First 1
    if ($pkg) { Start-Process explorer.exe ('shell:AppsFolder\{0}!App' -f $pkg.PackageFamilyName) }
    elseif (Test-Path -LiteralPath "$env:SystemRoot\System32\quickassist.exe") { Start-Process "$env:SystemRoot\System32\quickassist.exe" }
    else { Warn 'Быстрая помощь не установлена — открываю Microsoft Store, нажмите «Получить».'; Start-Process $QAStore }
})
$BtnQAStore.Add_Click({ Start-Process $QAStore })
$BtnPcInfo.Add_Click({
    $os = Get-CimInstance Win32_OperatingSystem
    $ip = @(Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notmatch '^(127\.|169\.254\.)' } | ForEach-Object { $_.IPAddress }) -join ', '
    $txt = @((T ('Компьютер: {0}' -f $env:COMPUTERNAME)), (T ('Пользователь: {0}' -f $env:USERNAME)), (T ('IP-адрес: {0}' -f $ip)), ('Windows: {0} ({1})' -f $os.Caption, $os.BuildNumber)) -join "`r`n"
    [System.Windows.Clipboard]::SetText($txt)
    Info 'Данные скопированы — вставьте их в чат помощнику (Ctrl+V).'
})
$BtnKioskFix.Add_Click({
    $rows = Get-Checked $GridKiosk
    if (-not $rows.Count) { Warn 'Отметьте галочками, что обезвредить.'; return }
    if (-not (Ask "Обезвредить отмеченное ($($rows.Count))?`n`nВсё будет сохранено в карантин — вернуть можно в разделе «Карантин и откат».")) { return }
    $items = @($rows | ForEach-Object { $_.Tag })
    Run-Task 'Обезвреживание...' {
        Invoke-FixFindings $Sync.Args.Items
        Say 'ОБЯЗАТЕЛЬНО ПОСЛЕ ЛЕЧЕНИЯ:' Cyan
        Say '1. С телефона смените пароль Google и включите двухэтапную проверку.' Yellow
        Say '2. В аккаунте Google проверьте «Устройства» и выйдите на всех чужих.' Yellow
        Say '3. Смените пароли, сохранённые в браузере (почта, соцсети, банки).' Yellow
        Say '4. Включите защиту и запустите полную проверку Защитником.' Yellow
    } @{ Items = $items } ({
        Remove-Rows $GridKiosk $rows
        Info "Готово. Обязательно смените пароль Google с телефона — вирус мог его украсть. Затем перезагрузите компьютер и нажмите «Найти и удалить вирус» ещё раз."
    }.GetNewClosure())
})
foreach ($cb in $BlockPanel.Children) {
    $cb.Add_Click({
        param($s, $e)
        $exe = [string]$s.Tag; $on = [bool]$s.IsChecked; $nm = [string]$s.Content
        if ($on -and -not (Ask ("Запретить запуск браузера {0}?`n`nОн будет закрыт и не откроется, пока вы не выключите запрет здесь же. Включайте, только если вирус открывает его без конца." -f $nm))) { $s.IsChecked = $false; return }
        if (Set-BrowserBlock $exe $on) {
            if ($on) { Info ("{0}: запуск запрещён. После лечения не забудьте снять запрет." -f $nm) } else { Info ("{0}: запуск снова разрешён." -f $nm) }
        } else { $s.IsChecked = -not $on; Warn 'Не удалось изменить запрет. Запустите утилиту от имени администратора.' }
    })
}
$BtnCure.Add_Click({
    if (-not (Ask "Вылечить браузер автоматически?`n`nВсе браузеры будут закрыты на 2–5 минут — сохраните то, что открыто в браузере.")) { return }
    Run-Task 'Лечу браузер — подождите 2–5 минут...' { $Sync.Result = Invoke-BrowserCure } @{} {
        param($r)
        Refresh-Guard
        if (-not $r) { return }
        if ($r.Left -gt 0) { Warn ("Удалено: {0}, но вирус ещё остался ({1}). Браузеры пока заблокированы. Нажмите «Безопасный режим», после перезагрузки снова откройте PocketCleaner и нажмите «Вылечить»." -f $r.Fixed, $r.Left) }
        elseif ($r.Fixed -gt 0) { Info ("Готово! Удалено следов вируса: {0}. Браузеры снова работают, защита включена. Обязательно смените пароль Google с телефона." -f $r.Fixed) }
        else { Info 'Вирус не найден. Браузеры снова работают, защита включена.' }
    }
})
$BtnSafeOn.Add_Click({
    if (-not (Ask "Перезагрузить компьютер в безопасный режим (с интернетом)?`n`nТам вирус не запускается, и его можно спокойно удалить. После перезагрузки снова откройте этот файл PocketCleaner — он сам откроет нужный раздел.`n`nСохраните открытые документы!")) { return }
    if (Set-SafeBoot $true) { & shutdown.exe /r /t 5 /c 'PocketCleaner: safe mode' } else { Warn 'Не удалось включить безопасный режим.' }
})
$BtnSafeOff.Add_Click({
    if (-not (Ask 'Выйти из безопасного режима и перезагрузить компьютер в обычный режим?')) { return }
    if (Set-SafeBoot $false) { & shutdown.exe /r /t 5 } else { Warn 'Не удалось выключить безопасный режим. Вручную: Win+R → msconfig → Загрузка → снимите «Безопасный режим».' }
})
$BtnGuardOn.Add_Click({ if (Enable-KioskGuard) { Info 'Защита включена. Если браузер снова откроется в режиме киоска, он будет закрыт за 2 секунды.' }; Refresh-Guard })
$BtnGuardOff.Add_Click({ if (Ask 'Выключить защиту от вируса-блокировщика?') { Disable-KioskGuard; Refresh-Guard } })
$BtnGuardLog.Add_Click({ if (Test-Path -LiteralPath $GuardLog) { Start-Process notepad.exe -ArgumentList "`"$GuardLog`"" } else { Warn 'Журнал защиты пока пуст: защита ещё ни разу не срабатывала.' } })
$BtnProcScan.Add_Click({ Run-Task 'Анализ процессов...' { $Sync.Result = Get-ProcessReport } @{} { param($r) Fill-Proc $r } })
$ProcKill = {
    param([bool]$q)
    $rows = Get-Checked $GridProc
    if (-not $rows.Count) { Warn 'Отметьте процессы галочками.'; return }
    $names = ($rows | ForEach-Object { $_.A }) -join ', '
    $msg = "Завершить: $names?"
    if ($q) { $msg += "`n`nФайлы подозрительных программ из пользовательских папок уйдут в карантин." }
    if (-not (Ask $msg)) { return }
    $tags = @($rows | ForEach-Object { $_.Tag })
    Run-Task 'Завершение процессов...' { Stop-Procs $Sync.Args.R $Sync.Args.Q } @{ R = $tags; Q = $q } ({ Remove-Rows $GridProc $rows }.GetNewClosure())
}
$BtnProcKill.Add_Click({ & $ProcKill $false })
$BtnProcKillQ.Add_Click({ & $ProcKill $true })

$BtnDefQuick.Add_Click({ Run-Task 'Быстрая проверка Защитником...' { Invoke-DefenderScan 1 } @{} { Info 'Проверка Защитником завершена. Результат — в журнале.' } })
$BtnDefFull.Add_Click({ Run-Task 'Полная проверка Защитником (долго)...' { Invoke-DefenderScan 2 } @{} { Info 'Полная проверка завершена. Результат — в журнале.' } })
$BtnDefOffline.Add_Click({
    if (Ask "Компьютер перезагрузится примерно через минуту и проверится до запуска Windows (около 15 минут).`n`nСохраните открытые документы. Продолжить?") {
        Start-MpWDOScan; Say 'Автономная проверка запланирована, скоро перезагрузка.' Yellow
    }
})

$BtnUsbRefresh.Add_Click({ Refresh-Usb })
$BtnUsbClean.Add_Click({
    $it = $CmbUsb.SelectedItem
    if (-not $it) { Warn 'Вставьте флешку и нажмите «Обновить».'; return }
    Run-Task "Лечение $($it.Tag)..." { Invoke-UsbClean $Sync.Args.L $Sync.Args.NA } @{ L = [string]$it.Tag; NA = [bool]$ChkNoAutorun.IsChecked } { Info 'Готово. Подробности — в журнале. Откройте флешку и проверьте файлы.' }
})

$BtnBrScan.Add_Click({
    Run-Task 'Поиск расширений...' { $Sync.Result = Get-BrowserExtensions } @{} {
        param($r)
        $rows = @()
        foreach ($e in @($r)) {
            if (-not $e) { continue }
            $br = ''; if ($e.Score -ge 3) { $br = '#DC2626' } elseif ($e.Score -ge 2) { $br = '#B45309' }
            $rows += New-Row $e.Browser $e.Name $e.Flags $e.User '' $br $e $false
        }
        Set-Rows $GridBr $rows
    }
})
$BtnBrRemove.Add_Click({
    $rows = Get-Checked $GridBr
    if (-not $rows.Count) { Warn 'Отметьте расширения галочками.'; return }
    if (-not (Ask "Удалить расширения ($($rows.Count))? Браузеры будут закрыты.`nРасширения сохранятся в карантин.")) { return }
    $tags = @($rows | ForEach-Object { $_.Tag })
    Run-Task 'Удаление расширений...' { Remove-BrowserExtensions $Sync.Args.I } @{ I = $tags } ({ Remove-Rows $GridBr $rows }.GetNewClosure())
})

$BtnSfc.Add_Click({ if (Ask "Запустить восстановление системных файлов?`nОткроется отдельное окно, это займёт 15–40 минут.") { Start-SysRepair } })
$BtnChk.Add_Click({ Start-DiskCheck })

$BtnUnblock.Add_Click({ Run-Task 'Разблокировка...' { Invoke-Unblock $Sync.Args.GP } @{ GP = [bool]$ChkGP.IsChecked } { Info 'Готово. Изменения применятся после перезахода в систему или перезагрузки.' } })

$BtnNet.Add_Click({
    if (-not (Ask "Сбросить настройки сети?`nПрокси будет отключён (VPN-прокси потом включите заново).")) { return }
    Run-Task 'Сброс сети...' { Invoke-NetReset $Sync.Args.W } @{ W = [bool]$ChkWinsock.IsChecked } { if ($ChkWinsock.IsChecked) { Info 'Готово. Перезагрузите компьютер.' } else { Info 'Готово.' } }
})

$BtnRpCreate.Add_Click({ Run-Task 'Создание точки восстановления...' { New-RestorePointNow $Sync.Args.D } @{ D = $TxtRpDesc.Text } { Refresh-Rp } })
$BtnRpOpen.Add_Click({ Start-Process rstrui.exe })

$BtnStRefresh.Add_Click({ Refresh-Startup })
$GridStart.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler]{
    param($sender, $e)
    $cb = $e.OriginalSource
    if ($cb -isnot [System.Windows.Controls.CheckBox]) { return }
    $r = $cb.DataContext
    if (-not $r -or -not $r.Tag) { return }
    $en = [bool]$cb.IsChecked
    Set-StartupItem $r.Tag $en
    $r.Tag.Enabled = $en; $r.Sel = $en
    if ($en) { Info "«$($r.A)» снова будет запускаться вместе с Windows." } else { Info "«$($r.A)» больше не будет запускаться вместе с Windows." }
})

$BtnTweak.Add_Click({
    $k = @()
    if ($TwTele.IsChecked) { $k += 'tele' }; if ($TwAds.IsChecked) { $k += 'ads' }; if ($TwBg.IsChecked) { $k += 'bg' }
    if ($TwCortana.IsChecked) { $k += 'cortana' }; if ($TwGame.IsChecked) { $k += 'game' }; if ($TwVisual.IsChecked) { $k += 'visual' }; if ($TwPower.IsChecked) { $k += 'power' }
    if (-not $k.Count) { Warn 'Отметьте хотя бы один пункт.'; return }
    Run-Task 'Применяю настройки...' { Invoke-Tweaks $Sync.Args.K } @{ K = $k } { Info 'Готово. Перезагрузите компьютер, чтобы всё применилось.' }
})

$PowerKey = 'Registry::HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Session Manager\Power'
$BtnFastOn.Add_Click({
    try {
        & powercfg.exe /h on 2>&1 | Out-Null
        Set-RegTracked $PowerKey 'HiberbootEnabled' 1 | Out-Null
        Info 'Быстрый запуск включён. Вступит в силу после перезагрузки.'
    } catch { Warn 'Не удалось включить быстрый запуск.' }
})
$BtnFastOff.Add_Click({
    try {
        Set-RegTracked $PowerKey 'HiberbootEnabled' 0 | Out-Null
        Info 'Быстрый запуск выключен. Вступит в силу после перезагрузки.'
    } catch { Warn 'Не удалось выключить быстрый запуск.' }
})
$BtnPrintFix.Add_Click({
    Run-Task 'Чищу очередь печати...' {
        & net.exe stop spooler 2>&1 | Out-Null
        Remove-Item "$env:SystemRoot\System32\spool\PRINTERS\*" -Force -ErrorAction SilentlyContinue
        & net.exe start spooler 2>&1 | Out-Null
    } @{} { Info 'Очередь печати очищена.' }
})
$BtnExplorer.Add_Click({
    try {
        Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 400
        if (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }
        Info 'Проводник перезапущен.'
    } catch { Warn 'Не удалось перезапустить проводник.' }
})
$BtnIconCache.Add_Click({
    if (-not (Ask 'Пересобрать кэш значков?`nПроводник на секунду перезапустится.')) { return }
    Run-Task 'Пересобираю кэш значков...' {
        Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 500
        $base = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Explorer'
        Remove-Item (Join-Path $base 'iconcache*') -Force -ErrorAction SilentlyContinue
        Remove-Item (Join-Path $base 'thumbcache*') -Force -ErrorAction SilentlyContinue
        Remove-Item (Join-Path $env:LOCALAPPDATA 'IconCache.db') -Force -ErrorAction SilentlyContinue
    } @{} { Start-Process explorer.exe; Info 'Кэш значков пересобран.' }
})
$BtnBios.Add_Click({
    if (Ask "Перезагрузить сейчас в настройки BIOS/UEFI?`nСохраните открытые файлы — компьютер перезагрузится.") { & shutdown.exe /r /fw /t 0 2>&1 | Out-Null }
})
$BtnBootMenu.Add_Click({
    if (Ask "Перезагрузить в меню выбора загрузки?`nОткроется «Выбор действия» -> «Использовать устройство», там выберите флешку или диск.`nСохраните открытые файлы.") { & shutdown.exe /r /o /t 0 2>&1 | Out-Null }
})
$BtnOneDrive.Add_Click({
    if (-not (Ask "Отключить OneDrive?`nВаши файлы не удаляются, выключится только синхронизация и автозапуск. Вернуть можно через «Карантин и откат».")) { return }
    try {
        Get-Process -Name OneDrive -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Remove-RegTracked 'Registry::HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Run' 'OneDrive' | Out-Null
        Set-RegTracked 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Windows\OneDrive' 'DisableFileSyncNGSC' 1 | Out-Null
        Info 'OneDrive отключён. Перезайдите в систему, чтобы изменения вступили в силу.'
    } catch { Warn 'Не удалось отключить OneDrive.' }
})
$BtnShutTimer.Add_Click({
    $m = 0; [void][int]::TryParse(($TxtShutMin.Text -replace '\D', ''), [ref]$m)
    if ($m -lt 1) { Warn 'Укажите число минут (не меньше 1).'; return }
    & shutdown.exe /a 2>&1 | Out-Null
    & shutdown.exe /s /t ($m * 60) 2>&1 | Out-Null
    Info ("Компьютер выключится через {0} мин. Отменить — кнопкой «Отменить»." -f $m)
})
$BtnShutCancel.Add_Click({ & shutdown.exe /a 2>&1 | Out-Null; Info 'Таймер выключения отменён.' })
$BtnDefrag.Add_Click({
    if (-not (Ask "Оптимизировать диски?`nHDD — дефрагментация, SSD — TRIM. Может занять несколько минут.")) { return }
    Run-Task 'Оптимизирую диски...' {
        foreach ($v in @(Get-Volume | Where-Object { $_.DriveLetter -and $_.DriveType -eq 'Fixed' })) {
            try { Optimize-Volume -DriveLetter $v.DriveLetter -ErrorAction SilentlyContinue | Out-Null } catch { }
        }
    } @{} { Info 'Диски оптимизированы.' }
})
$BtnWinSxS.Add_Click({
    if (-not (Ask "Очистить хранилище компонентов (WinSxS)?`nУдалит старые версии обновлений и освободит место. Может занять 5–20 минут.")) { return }
    Run-Task 'Очищаю хранилище компонентов (это долго)...' {
        & DISM.exe /Online /Cleanup-Image /StartComponentCleanup 2>&1 | Out-Null
    } @{} { Info 'Хранилище компонентов очищено.' }
})
$BtnUninstUpd.Add_Click({
    $hf = $null
    try { $hf = Get-HotFix -ErrorAction SilentlyContinue | Where-Object { $_.HotFixID -match 'KB\d' } | Sort-Object InstalledOn -Descending | Select-Object -First 1 } catch { }
    if (-not $hf) { Warn 'Не удалось получить список установленных обновлений.'; return }
    $kb = ($hf.HotFixID -replace '\D', '')
    $dt = '—'; try { if ($hf.InstalledOn) { $dt = (Get-Date $hf.InstalledOn -Format 'dd.MM.yyyy') } } catch { }
    if (-not (Ask ("Удалить последнее обновление Windows?`n{0} (установлено {1})`n`nДелайте это, если проблемы начались после обновления. Нужна перезагрузка." -f $hf.HotFixID, $dt))) { return }
    Run-Task ("Удаляю обновление {0}..." -f $hf.HotFixID) {
        & wusa.exe '/uninstall' ('/kb:' + $Sync.Args.K) '/quiet' '/norestart' 2>&1 | Out-Null
    } @{ K = $kb } { Info 'Готово. Перезагрузите компьютер, чтобы завершить удаление.' }
})
$BtnBattery.Add_Click({
    $out = Join-Path $QRoot 'battery-report.html'
    Run-Task 'Формирую отчёт о батарее...' {
        & powercfg.exe /batteryreport /output $Sync.Args.O 2>&1 | Out-Null
        $Sync.Result = $(if (Test-Path $Sync.Args.O) { $Sync.Args.O } else { $null })
    } @{ O = $out } {
        param($r)
        if ($r) { Start-Process $r; Info 'Отчёт о батарее сохранён в папке с отчётами и открыт.' } else { Warn 'Не удалось создать отчёт — возможно, в этом ПК нет батареи.' }
    }
})
$DebloatApps = @('Microsoft.XboxApp', 'Microsoft.XboxGameOverlay', 'Microsoft.XboxGamingOverlay', 'Microsoft.XboxSpeechToTextOverlay', 'Microsoft.Xbox.TCUI', 'Microsoft.ZuneMusic', 'Microsoft.ZuneVideo', 'Microsoft.BingWeather', 'Microsoft.BingNews', 'Microsoft.GetHelp', 'Microsoft.Getstarted', 'Microsoft.Microsoft3DViewer', 'Microsoft.MixedReality.Portal', 'Microsoft.People', 'Microsoft.SkypeApp', 'Microsoft.WindowsFeedbackHub', 'Clipchamp.Clipchamp', 'Microsoft.WindowsMaps', 'Microsoft.MicrosoftSolitaireCollection')
$BtnDebloat.Add_Click({
    if (-not (Ask "Удалить лишние встроенные приложения?`nXbox, Skype, Карты, Погода, Новости, Clipchamp, Пасьянс и подобное.`nФото, Калькулятор, Камера, Магазин — НЕ трогаются. Вернуть можно из Microsoft Store.")) { return }
    Run-Task 'Удаляю лишние приложения...' {
        foreach ($n in $Sync.Args.L) {
            try { Get-AppxPackage -Name $n -ErrorAction SilentlyContinue | Remove-AppxPackage -ErrorAction SilentlyContinue } catch { }
        }
    } @{ L = $DebloatApps } { Info 'Лишние приложения удалены.' }
})
$BtnNoForceUpd.Add_Click({
    if (-not (Ask "Отключить принудительные обновления Windows?`nСистема перестанет сама скачивать, устанавливать обновления и перезагружаться. Проверять вручную останется можно. Вернуть — через «Карантин и откат».")) { return }
    $okAny = $false
    try { & sc.exe config wuauserv start= disabled 2>&1 | Out-Null; & net.exe stop wuauserv 2>&1 | Out-Null; $okAny = $true } catch { }
    try {
        $au = 'Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'
        Set-RegTracked $au 'NoAutoUpdate' 1 | Out-Null
        Set-RegTracked $au 'AUOptions' 2 | Out-Null
        $okAny = $true
    } catch { }
    if ($okAny) { Info 'Принудительные обновления отключены.' } else { Warn 'Не удалось изменить настройки обновлений.' }
})
$BtnUninstall.Add_Click({
    $keys = @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*')
    $apps = @()
    foreach ($k in $keys) {
        try {
            foreach ($i in @(Get-ItemProperty $k -ErrorAction SilentlyContinue)) {
                if ($i.DisplayName -and $i.UninstallString -and -not $i.SystemComponent) {
                    $apps += [pscustomobject]@{ Name = [string]$i.DisplayName; Uninstall = [string]$i.UninstallString; Loc = [string]$i.InstallLocation; Key = [string]$i.PSPath }
                }
            }
        } catch { }
    }
    $apps = @($apps | Sort-Object Name -Unique)
    if (-not $apps.Count) { Warn 'Не удалось получить список программ.'; return }
    Add-Type -AssemblyName System.Windows.Forms
    $frm = New-Object System.Windows.Forms.Form
    $frm.Text = 'Удалить программу начисто'; $frm.Width = 560; $frm.Height = 520; $frm.StartPosition = 'CenterScreen'
    $lst = New-Object System.Windows.Forms.ListBox
    $lst.Dock = 'Fill'; $lst.IntegralHeight = $false
    foreach ($a in $apps) { [void]$lst.Items.Add($a.Name) }
    $pnl = New-Object System.Windows.Forms.Panel; $pnl.Dock = 'Bottom'; $pnl.Height = 48
    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = 'Удалить начисто'; $ok.Width = 180; $ok.Height = 34; $ok.Left = 12; $ok.Top = 7
    $ok.Add_Click({ $frm.Tag = $lst.SelectedIndex; $frm.DialogResult = 'OK'; $frm.Close() })
    $pnl.Controls.Add($ok)
    $frm.Controls.Add($pnl); $frm.Controls.Add($lst)
    if ($frm.ShowDialog() -ne 'OK') { return }
    $idx = [int]$frm.Tag
    if ($idx -lt 0 -or $idx -ge $apps.Count) { return }
    $app = $apps[$idx]
    if (-not (Ask ("Удалить «{0}» и вычистить остатки?" -f $app.Name))) { return }
    Run-Task ("Удаляю {0}..." -f $app.Name) {
        $a = $Sync.Args.A
        try {
            if ($a.Uninstall -match '(?i)msiexec' -and $a.Uninstall -match '\{[0-9A-Fa-f\-]+\}') {
                Start-Process msiexec.exe -ArgumentList ('/x ' + $matches[0] + ' /quiet /norestart') -Wait -ErrorAction SilentlyContinue
            } else {
                $exe = $a.Uninstall; $ar = ''
                if ($a.Uninstall -match '^"([^"]+)"\s*(.*)$') { $exe = $matches[1]; $ar = $matches[2] }
                if ($ar) { Start-Process -FilePath $exe -ArgumentList $ar -Wait -ErrorAction SilentlyContinue } else { Start-Process -FilePath $exe -Wait -ErrorAction SilentlyContinue }
            }
        } catch { }
        try { if ($a.Loc -and (Test-Path -LiteralPath $a.Loc) -and $a.Loc -match '(?i)\\Program Files( \(x86\))?\\[^\\]+') { Remove-Item -LiteralPath $a.Loc -Recurse -Force -ErrorAction SilentlyContinue } } catch { }
        try { if ($a.Key) { Remove-Item -LiteralPath $a.Key -Recurse -Force -ErrorAction SilentlyContinue } } catch { }
    } @{ A = $app } { Info 'Программа удалена, остатки вычищены.' }
})
$BtnDelLocked.Add_Click({
    $path = $null
    if (Ask "Удаляем файл?`n«Да» — выбрать файл, «Нет» — выбрать папку целиком.") {
        Add-Type -AssemblyName System.Windows.Forms
        $d = New-Object System.Windows.Forms.OpenFileDialog; $d.Title = 'Выберите заблокированный файл'
        if ($d.ShowDialog() -eq 'OK') { $path = $d.FileName }
    } else {
        $path = Pick-Folder 'Выберите папку для удаления' $env:SystemDrive
    }
    if (-not $path) { return }
    if (-not (Ask ("Удалить без возможности восстановления?`n{0}" -f $path))) { return }
    Run-Task 'Удаляю...' {
        $p = $Sync.Args.P
        & takeown.exe /f $p /r /d y 2>&1 | Out-Null
        & icacls.exe $p /grant '*S-1-1-0:(F)' /t /c 2>&1 | Out-Null
        Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue
        $Sync.Result = @{ Still = (Test-Path -LiteralPath $p); Path = $p }
    } @{ P = $path } {
        param($r)
        if ($r.Still) {
            if (Ask 'Объект занят запущенной программой и не удалился. Запланировать удаление при следующей перезагрузке?') {
                try {
                    $sm = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager'
                    $cur = @((Get-ItemProperty -Path $sm -Name PendingFileRenameOperations -ErrorAction SilentlyContinue).PendingFileRenameOperations) | Where-Object { $_ }
                    Set-ItemProperty -Path $sm -Name PendingFileRenameOperations -Value (@($cur) + @(('\??\' + $r.Path), '')) -Type MultiString
                    Info 'Удаление запланировано на следующую перезагрузку.'
                } catch { Warn 'Не удалось запланировать удаление.' }
            }
        } else { Info 'Удалено.' }
    }
})
$BtnTakeOwn.Add_Click({
    $path = $null
    if (Ask "Исправляем доступ — файл?`n«Да» — файл, «Нет» — папка.") {
        Add-Type -AssemblyName System.Windows.Forms
        $d = New-Object System.Windows.Forms.OpenFileDialog; $d.Title = 'Выберите файл'
        if ($d.ShowDialog() -eq 'OK') { $path = $d.FileName }
    } else {
        $path = Pick-Folder 'Выберите папку' $env:SystemDrive
    }
    if (-not $path) { return }
    Run-Task 'Восстанавливаю доступ...' {
        $p = $Sync.Args.P
        & takeown.exe /f $p /r /d y 2>&1 | Out-Null
        & icacls.exe $p /grant ('{0}:(F)' -f $env:USERNAME) /t /c 2>&1 | Out-Null
    } @{ P = $path } { Info 'Доступ восстановлен — вы стали владельцем.' }
})
$BtnDiag.Add_Click({
    Run-Task 'Собираю диагностику (пара минут)...' {
        $stamp = Get-Date -Format 'yyyy-MM-dd_HHmm'
        $tmp = Join-Path $env:TEMP ('PC_diag_' + $stamp)
        New-Item -ItemType Directory -Path $tmp -Force -ErrorAction SilentlyContinue | Out-Null
        try { & systeminfo.exe 2>&1 | Out-File (Join-Path $tmp 'systeminfo.txt') } catch { }
        try { & ipconfig.exe /all 2>&1 | Out-File (Join-Path $tmp 'ipconfig.txt') } catch { }
        try { Get-CimInstance Win32_Process | Select-Object Name, ProcessId, CommandLine | Out-File (Join-Path $tmp 'processes.txt') } catch { }
        try { Get-HotFix | Sort-Object InstalledOn -Descending | Out-File (Join-Path $tmp 'updates.txt') } catch { }
        try { Get-CimInstance Win32_StartupCommand | Select-Object Name, Command, Location | Out-File (Join-Path $tmp 'startup.txt') } catch { }
        try { & powercfg.exe /batteryreport /output (Join-Path $tmp 'battery.html') 2>&1 | Out-Null } catch { }
        $zip = Join-Path $Sync.Args.Q ('Диагностика_{0}_{1}.zip' -f $env:COMPUTERNAME, $stamp)
        if (Test-Path $zip) { Remove-Item $zip -Force -ErrorAction SilentlyContinue }
        try { Compress-Archive -Path (Join-Path $tmp '*') -DestinationPath $zip -Force -ErrorAction SilentlyContinue } catch { }
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
        $Sync.Result = $(if (Test-Path $zip) { $zip } else { $null })
    } @{ Q = $QRoot } {
        param($zip)
        if ($zip) { Start-Process explorer.exe ('/select,' + $zip); Info 'Архив диагностики готов в папке с отчётами.' } else { Warn 'Не удалось собрать архив диагностики.' }
    }
})
$SvcProtected = @('rpcss', 'rpceptmapper', 'dcomlaunch', 'plugplay', 'power', 'brokerinfrastructure', 'lsm', 'samss', 'eventlog', 'eventsystem', 'schedule', 'profsvc', 'dhcp', 'dnscache', 'nsi', 'nlasvc', 'netprofm', 'winmgmt', 'gpsvc', 'usermanager', 'coremessagingregistrar', 'systemeventsbroker', 'timebrokersvc', 'mpssvc', 'windefend', 'securityhealthservice', 'wscsvc', 'sense', 'cryptsvc', 'trustedinstaller', 'msiserver', 'lanmanserver', 'lanmanworkstation', 'themes', 'audioendpointbuilder', 'audiosrv', 'bfe', 'wlansvc', 'wcmsvc', 'tcpip', 'ndu')
$SvcAllow = @('sysmain', 'wsearch', 'diagtrack', 'dmwappushservice', 'mapsbroker', 'retaildemo', 'fax', 'xblauthmanager', 'xblgamesave', 'xboxnetapisvc', 'xboxgipsvc')
$BtnHeavySvc.Add_Click({
    $busy = @()
    try { $busy = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -ExpandProperty Id) } catch { }
    $cands = @()
    try {
        foreach ($s in @(Get-CimInstance Win32_Service -ErrorAction SilentlyContinue | Where-Object { $_.State -eq 'Running' -and $_.ProcessId -gt 0 })) {
            $nm = $s.Name.ToLower()
            if ($SvcProtected -contains $nm) { continue }
            if ($busy -contains [int]$s.ProcessId) { continue }
            $thirdParty = ($s.PathName -and ($s.PathName -notmatch '(?i)\\windows\\'))
            if (-not ($thirdParty -or ($SvcAllow -contains $nm))) { continue }
            $ram = 0
            try { $p = Get-Process -Id $s.ProcessId -ErrorAction SilentlyContinue; if ($p) { $ram = [math]::Round($p.WorkingSet64 / 1MB) } } catch { }
            $cands += [pscustomobject]@{ Name = [string]$s.Name; Disp = [string]$s.DisplayName; Ram = [int]$ram }
        }
    } catch { }
    $cands = @($cands | Sort-Object Ram -Descending)
    if (-not $cands.Count) { Info 'Тяжёлых необязательных служб не найдено (критические и службы открытых программ не показываются).'; return }
    Add-Type -AssemblyName System.Windows.Forms
    $frm = New-Object System.Windows.Forms.Form
    $frm.Text = 'Завершить тяжёлую службу (безопасно)'; $frm.Width = 620; $frm.Height = 520; $frm.StartPosition = 'CenterScreen'
    $lst = New-Object System.Windows.Forms.ListBox; $lst.Dock = 'Fill'; $lst.IntegralHeight = $false
    foreach ($c in $cands) { [void]$lst.Items.Add(('{0}  —  {1} МБ  [{2}]' -f $c.Disp, $c.Ram, $c.Name)) }
    $pnl = New-Object System.Windows.Forms.Panel; $pnl.Dock = 'Bottom'; $pnl.Height = 48
    $ok = New-Object System.Windows.Forms.Button; $ok.Text = 'Завершить службу'; $ok.Width = 180; $ok.Height = 34; $ok.Left = 12; $ok.Top = 7
    $ok.Add_Click({ $frm.Tag = $lst.SelectedIndex; $frm.DialogResult = 'OK'; $frm.Close() })
    $pnl.Controls.Add($ok); $frm.Controls.Add($pnl); $frm.Controls.Add($lst)
    if ($frm.ShowDialog() -ne 'OK') { return }
    $idx = [int]$frm.Tag
    if ($idx -lt 0 -or $idx -ge $cands.Count) { return }
    $svc = $cands[$idx]
    if (-not (Ask ("Завершить службу «{0}»?`nЭто временно — после перезагрузки она запустится снова. Критические службы и службы открытых программ в списке не показаны." -f $svc.Disp))) { return }
    Run-Task ("Останавливаю службу {0}..." -f $svc.Disp) {
        try { Stop-Service -Name $Sync.Args.N -Force -ErrorAction SilentlyContinue } catch { }
    } @{ N = $svc.Name } { Info 'Служба остановлена (до следующей перезагрузки).' }
})
$BtnReport.Add_Click({ Run-Task 'Формирую отчёт...' { New-PCReport } @{} $null })

$BtnBigScan.Add_Click({
    $p = $TxtBigPath.Text.Trim(); if (-not $p) { $p = "$env:SystemDrive\" }
    Run-Task "Сканирую $p (может занять пару минут)..." { $Sync.Result = Find-BigFiles $Sync.Args.P } @{ P = $p } {
        param($r)
        $rows = @()
        foreach ($x in @($r)) {
            if (-not $x) { continue }
            $row = New-Row (Fmt $x.Size) $(if ($x.IsDir) { 'Папка' } else { 'Файл' }) $x.Path '' '' '' $x $false
            if ($x.IsDir) { $row.Bg = '#DBEAFE' } else { $row.Bg = '#F1F5F9' }
            $rows += $row
        }
        Set-Rows $GridBig $rows
    }
})
$BtnBigOpen.Add_Click({
    $r = @(Get-Checked $GridBig) + @($GridBig.SelectedItems) | Select-Object -First 1
    if (-not $r) { Warn 'Выделите строку или поставьте галочку.'; return }
    Start-Process explorer.exe -ArgumentList "/select,`"$($r.Tag.Path)`""
})
$BtnBigDel.Add_Click({
    $rows = Get-Checked $GridBig
    if (-not $rows.Count) { Warn 'Отметьте галочками, что удалить.'; return }
    $list = ($rows | ForEach-Object { $_.Tag.Path }) -join "`n"
    if (-not (Ask "Удалить в корзину:`n`n$list`n`nУбедитесь, что это не нужные вам файлы!")) { return }
    $paths = @($rows | ForEach-Object { $_.Tag.Path })
    Run-Task 'Удаление в корзину...' { foreach ($x in $Sync.Args.P) { Remove-ToRecycle $x } } @{ P = $paths } ({ Remove-Rows $GridBig $rows }.GetNewClosure())
})
$BtnHiber.Add_Click({ if (Ask "Отключить гибернацию?`nФайл hiberfil.sys (обычно несколько ГБ) удалится. Режим гибернации и «быстрый запуск» перестанут работать — компьютер будет включаться чуть дольше.") { Disable-Hibernation } })

$BtnBsod.Add_Click({ Run-Task 'Анализ сбоев...' { $Sync.Result = Get-BsodData } @{} { param($r) Fill-Bsod $r } })

$BtnDrvExport.Add_Click({
    $f = Pick-Folder 'Куда сохранить драйверы (лучше на флешку)' $QRoot
    if (-not $f) { return }
    $dst = Join-Path $f ('Drivers_{0}_{1}' -f $env:COMPUTERNAME, (Get-Date -Format 'yyyy-MM-dd'))
    Run-Task 'Сохранение драйверов...' { Export-Drivers $Sync.Args.D } @{ D = $dst } { Info 'Драйверы сохранены. Папка открыта в проводнике.' }
})
$BtnDrvInstall.Add_Click({
    $f = Pick-Folder 'Папка с сохранёнными драйверами' $QRoot
    if (-not $f) { return }
    Run-Task 'Установка драйверов...' { Install-Drivers $Sync.Args.S } @{ S = $f } { Info 'Установка завершена. Возможно, понадобится перезагрузка.' }
})

$BtnWifi.Add_Click({
    Run-Task 'Читаю сохранённые сети...' { $Sync.Result = Get-WifiPasswords } @{} {
        param($r)
        $rows = @(); foreach ($w in @($r)) { if ($w) { $rows += New-Row $w.Name $w.Key $w.Auth '' '' '' $w $false } }
        Set-Rows $GridWifi $rows
    }
})
$BtnWifiSave.Add_Click({
    $rows = @($GridWifi.ItemsSource)
    if (-not $rows.Count) { Warn 'Сначала нажмите «Показать пароли».'; return }
    $f = Join-Path $QRoot ("WiFi_{0}_{1}.txt" -f $env:COMPUTERNAME, (Get-Date -Format 'yyyy-MM-dd'))
    $lines = @("Пароли Wi-Fi — $env:COMPUTERNAME — $(Get-Date -Format 'dd.MM.yyyy')", '')
    foreach ($r in $rows) { $lines += ('{0,-32} {1}' -f $r.A, $r.B) }
    $lines | Set-Content -LiteralPath $f -Encoding UTF8
    Start-Process notepad.exe -ArgumentList "`"$f`""
    Say "Сохранено: $f (файл содержит пароли открытым текстом — не оставляйте его где попало)" Yellow
})

$BtnRename.Add_Click({
    $u = $null; if ($CmbRenUser.SelectedItem) { $u = $CmbRenUser.SelectedItem.Tag }
    $np = $TxtNewPc.Text.Trim(); $nu = $TxtNewUser.Text.Trim()
    $err = Test-RenameInput $np $u $nu
    if ($err) { Warn $err; return }
    if ($script:RenData.Pending) { Warn 'Есть незавершённое переименование — сначала нажмите «Отменить незавершённое».'; return }
    $plan = "ПЛАН:`n"
    if ($np) { $plan += "• Компьютер: $($script:RenData.Pc) → $np`n" }
    if ($u) {
        $newPath = Join-Path (Split-Path -Parent $u.Path) $nu
        if ($u.Ms) { $plan += "• Учётка Microsoft: имя для входа (почта) не меняется`n" } else { $plan += "• Пользователь: $($u.Name) → $nu`n" }
        $plan += "• Папка: $($u.Path) → $newPath`n`n"
        $plan += "Компьютер перезагрузится ДВА раза. Не трогайте клавиатуру 2–5 минут. Сохраните документы.`n"
        if ($script:RenData.AdminEnabled) { $plan += "`n⚠ Учётка «$($script:RenData.AdminName)» уже включена — её пароль будет заменён на случайный.`n" }
    } else { $plan += "`nИмя применится после перезагрузки.`n" }
    if (-not (Ask ($plan + "`nНачать?"))) { return }
    $r = Start-Rename $np $u $nu
    if ($r -eq 'PCONLY') { if (Ask 'Имя компьютера изменено. Перезагрузить сейчас?') { & shutdown.exe /r /t 5 } }
    elseif ($r) { Info $r 'err'; Refresh-Rename }
    else { Info 'Компьютер перезагрузится через 15 секунд. Дальше всё произойдёт само — после второй перезагрузки входите как обычно.' }
})
$BtnRenUndo.Add_Click({ if (Ask 'Отменить незавершённое переименование (выключить автовход и Администратора)?') { Undo-RenamePrep; Refresh-Rename } })

$BtnQRefresh.Add_Click({ Refresh-Quar })
$BtnQRestore.Add_Click({
    $rows = Get-Checked $GridQ
    if (-not $rows.Count) { Warn 'Отметьте, что откатить.'; return }
    if (-not (Ask "Откатить отмеченные действия ($($rows.Count))? Удалённые файлы и настройки вернутся.")) { return }
    $dirs = @($rows | ForEach-Object { $_.Tag })
    Run-Task 'Откат...' { foreach ($d in $Sync.Args.D) { Restore-QSession $d } } @{ D = $dirs } { Refresh-Quar; Info 'Откат завершён. Перезагрузите компьютер.' }
})

$win.Add_Closing({
    param($s, $e)
    if ($Sync.Busy -and -not (Ask 'Ещё выполняется операция. Всё равно закрыть?')) { $e.Cancel = $true }
})
$win.Dispatcher.Add_UnhandledException({ param($s, $e) Append-Log ('Red|Ошибка: ' + $e.Exception.Message); Log ('UI ERROR: ' + $e.Exception.ToString()); $e.Handled = $true })

$SettingsFile = Join-Path $QRoot 'settings.json'
function Save-Settings { try { ConvertTo-Json -InputObject @{ Lang = $script:Lang; Log = $script:LogState } | Set-Content -LiteralPath $SettingsFile -Encoding UTF8 } catch {} }
$cfgS = $null; try { $cfgS = Get-Content -LiteralPath $SettingsFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch {}
$startLang = 'ru'
$cul = [Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName
if ($cul -eq 'uz') { $startLang = 'uz' } elseif ($cul -eq 'en') { $startLang = 'en' }
if ($cfgS -and $cfgS.Lang -in @('ru', 'uz', 'en')) { $startLang = [string]$cfgS.Lang }
$script:LogState = 1
if ($cfgS -and $null -ne $cfgS.Log) { $script:LogState = [int]$cfgS.Log }

$script:I18nTargets = New-Object System.Collections.ArrayList
$DynNames = @('MStatus', 'FixList', 'FixCardTitle', 'FixCardDesc', 'SearchPanel', 'SearchInfo', 'SearchHint', 'TgList', 'CheckList', 'DiskList', 'CrumbText', 'GuardStatus', 'TxtTitle', 'TxtDesc', 'HeroPc', 'HeroOs', 'StDiskT', 'StDisk', 'StDiskSub', 'StRam', 'StRamSub', 'StDef', 'StDefSub', 'WarnText', 'RenInfo', 'HelpText', 'TxtStatus', 'ToastText', 'BsodList')
function Collect-I18n($root) {
    $q = New-Object System.Collections.Queue; $q.Enqueue($root)
    while ($q.Count) {
        $o = $q.Dequeue()
        if ($o -is [System.Windows.FrameworkElement] -and $DynNames -contains $o.Name) { continue }
        if ($o -is [System.Windows.Controls.TextBlock]) {
            if (-not [System.Windows.Data.BindingOperations]::IsDataBound($o, [System.Windows.Controls.TextBlock]::TextProperty) -and $o.Text -match '[А-Яа-яЁё]' -and $o.Inlines.Count -le 1) {
                [void]$script:I18nTargets.Add(@{ E = $o; P = 'Text'; O = $o.Text })
            }
        } elseif ($o -is [System.Windows.Controls.ContentControl] -and $o.Content -is [string] -and $o.Content -match '[А-Яа-яЁё]') {
            [void]$script:I18nTargets.Add(@{ E = $o; P = 'Content'; O = [string]$o.Content })
        } elseif ($o -is [System.Windows.Controls.TextBox] -and $o.Text -match '[А-Яа-яЁё]') {
            [void]$script:I18nTargets.Add(@{ E = $o; P = 'Text'; O = $o.Text })
        }
        if ($o -is [System.Windows.FrameworkElement] -and $o.ToolTip -is [string] -and $o.ToolTip -match '[А-Яа-яЁё]') { [void]$script:I18nTargets.Add(@{ E = $o; P = 'ToolTip'; O = [string]$o.ToolTip }) }
        if ($o -is [System.Windows.Controls.DataGrid]) {
            foreach ($col in $o.Columns) { if ($col.Header -is [string] -and $col.Header -match '[А-Яа-яЁё]') { [void]$script:I18nTargets.Add(@{ E = $col; P = 'Header'; O = [string]$col.Header }) } }
        }
        foreach ($c in [System.Windows.LogicalTreeHelper]::GetChildren($o)) { if ($c -is [System.Windows.DependencyObject]) { $q.Enqueue($c) } }
    }
}
Collect-I18n $win
$LangSel = New-Object System.Windows.Media.LinearGradientBrush ($BrushConv.ConvertFromString('#2563EB').Color), ($BrushConv.ConvertFromString('#6D28D9').Color), 0
function Apply-Lang([string]$lang) {
    $script:Lang = $lang; $Sync.Lang = $lang
    foreach ($t in $script:I18nTargets) {
        $v = T $t.O
        switch ($t.P) { 'Text' { $t.E.Text = $v } 'Content' { $t.E.Content = $v } 'ToolTip' { $t.E.ToolTip = $v } 'Header' { $t.E.Header = $v } }
    }
    $HelpText.Text = T $HelpRu
    if (-not $Sync.Busy) { $TxtStatus.Text = T 'Готово' }
    foreach ($b in @(@($LangRU, 'ru'), @($LangUZ, 'uz'), @($LangEN, 'en'))) {
        if ($b[1] -eq $lang) { $b[0].Background = $LangSel; $b[0].Foreground = [System.Windows.Media.Brushes]::White }
        else { $b[0].Background = [System.Windows.Media.Brushes]::Transparent; $b[0].Foreground = $BrushConv.ConvertFromString('#94A3B8') }
    }
    foreach ($g in @($GridNotif, $GridDns, $GridKiosk, $GridScan, $GridProc, $GridBr, $GridRp, $GridStart, $GridBig, $GridWifi, $GridQ)) {
        if ($g.ItemsSource) { foreach ($r in $g.ItemsSource) { Tr-Row $r }; $g.Items.Refresh() }
    }
    if ($script:LastBsod) { Fill-Bsod $script:LastBsod }
    if ($script:LastCheck) { Fill-Check $script:LastCheck }
    if ($script:LastDisk) { Fill-Disk $script:LastDisk }
    if ($script:LastTg) { Fill-Tg $script:LastTg }
    $SearchHint.Text = T 'Поиск: браузер, пуск, ворд…'
    if ($script:CurPage) { Show-Page $script:CurPage }
    Save-Settings
}
$LangRU.Add_Click({ Apply-Lang 'ru' }); $LangUZ.Add_Click({ Apply-Lang 'uz' }); $LangEN.Add_Click({ Apply-Lang 'en' })

function Set-LogState([int]$st, [bool]$anim = $true) {
    $script:LogState = [math]::Max(0, [math]::Min(2, $st))
    $target = 190
    if ($script:LogState -eq 0) { $target = 0 }
    elseif ($script:LogState -eq 2) {
        $h = $Pages.ActualHeight + $LogBorder.ActualHeight
        if ($h -lt 200) { $h = $win.ActualHeight - 260 }
        $target = [math]::Max(320, [math]::Round($h * 0.62))
    }
    if ($anim) { Anim $LogBorder ([System.Windows.FrameworkElement]::HeightProperty) $LogBorder.ActualHeight $target 320 }
    else { $LogBorder.BeginAnimation([System.Windows.FrameworkElement]::HeightProperty, $null); $LogBorder.Height = $target }
    $BtnLogUp.IsEnabled = ($script:LogState -lt 2); $BtnLogDown.IsEnabled = ($script:LogState -gt 0)
    Save-Settings
}
$BtnLogUp.Add_Click({ Set-LogState ($script:LogState + 1) })
$BtnLogDown.Add_Click({ Set-LogState ($script:LogState - 1) })
$win.Add_ContentRendered({ Set-LogState $script:LogState $false })

$script:Lang = $startLang; $Sync.Lang = $startLang
$timer.Start()
Apply-Lang $startLang
Go 'home'
$ast = Get-AutoState
try { Remove-Background } catch { }
if ($ast -and $ast.Stage -eq 'safe' -and (Test-SafeMode)) {
    Info 'Продолжаю автолечение в безопасном режиме — ничего нажимать не нужно.'
    Start-AutoCure $true
} elseif ($ast -and $ast.Stage -eq 'report' -and -not (Test-SafeMode)) {
    Clear-AutoState
    Go 'check'
    if ([int]$ast.Left -eq 0) { Info ("Автолечение завершено. Удалено угроз: {0}. Компьютер чист — смените пароль Google с телефона." -f $ast.Fixed) }
    else { Warn ("Автолечение завершено, но осталось угроз: {0}. Нажмите «Вылечить всё» ещё раз или проверьте компьютер KVRT." -f $ast.Left) }
} elseif (Test-Path -LiteralPath $AgentCmdFile) {
    $ac = $null; try { $ac = Get-Content -LiteralPath $AgentCmdFile -Raw | ConvertFrom-Json } catch { }
    Remove-Item -LiteralPath $AgentCmdFile -Force
    switch ([string]$ac.Cmd) {
        'cureask' { Start-AutoCure }
        'master' { Go 'master' }
    }
} elseif (Test-SafeMode) {
    Go 'kiosk'
    Warn 'Компьютер в безопасном режиме. Нажмите зелёную кнопку «Вылечить», дождитесь конца, затем нажмите «Выйти из безопасного режима».'
}

Say "PocketCleaner запущен. Данные и отчёты: $QRoot" DarkGray
[void]$win.ShowDialog()
$timer.Stop()
try { $updTimer.Stop() } catch { }
[Environment]::Exit(0)
} catch {
    Log ('FATAL: ' + $_.Exception.ToString())
    Add-Type -AssemblyName System.Windows.Forms
    [void][System.Windows.Forms.MessageBox]::Show("Не удалось запустить интерфейс:`n`n$($_.Exception.Message)`n`nПодробности в логе: $LogFile", 'PocketCleaner', 'OK', 'Error')
}
