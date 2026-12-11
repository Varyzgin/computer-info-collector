param([string]$ComputerId, [string]$Destination)
$ErrorActionPreference = 'Stop'
if (-not $ComputerId) { $ComputerId = Read-Host 'Computer ID' }
$ComputerId = $ComputerId.Trim()
if (-not $ComputerId -or $ComputerId -match '[\\/:*?"<>|\x00-\x1f]' -or $ComputerId -match '[. ]$' -or $ComputerId -match '^(?i:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\..*)?$') {
    Write-Error 'Invalid computer ID. Use a valid Windows file name.'
    exit 1
}
if (-not $Destination) { $Destination = Read-Host 'Destination folder (Enter for current folder)' }
if (-not $Destination) { $Destination = (Get-Location).Path }
$reportName = $ComputerId + '_' + (Get-Date -Format yyyyMMdd_HHmmss) + '.txt'
$OutputPath = Join-Path $env:TEMP ('inventory_' + [guid]::NewGuid().ToString() + '.txt')
$script:sectionNumber = 0
$script:sectionTotal = 33
function Section($name) {
    $script:sectionNumber++
    Write-Host ("[{0}/{1}] {2}" -f $script:sectionNumber, $script:sectionTotal, $name)
    "`r`n========== $name ==========" | Out-File $OutputPath -Append -Encoding UTF8
}
function Collect($name,[scriptblock]$action) {
    Section $name
    try { & $action | Out-String -Width 240 | Out-File $OutputPath -Append -Encoding UTF8 }
    catch { ('Unavailable: ' + $_.Exception.Message) | Out-File $OutputPath -Append -Encoding UTF8; Write-Warning ("{0}: {1}" -f $name, $_.Exception.Message) }
}
function W($class,$props='*',$ns='root\cimv2') {
    try {
        if(Get-Command Get-CimInstance -ErrorAction SilentlyContinue){ Get-CimInstance -Namespace $ns -ClassName $class | Select-Object -Property $props | Format-List }
        else { Get-WmiObject -Namespace $ns -Class $class | Select-Object -Property $props | Format-List }
    } catch { "Unavailable ${ns}:${class}: $($_.Exception.Message)" }
}
'Local inventory report' | Out-File $OutputPath -Encoding UTF8
Collect '01 SYSTEM' { Get-Date; W Win32_ComputerSystem @('Name','Manufacturer','Model','Domain','PartOfDomain','Workgroup','UserName','SystemType','TotalPhysicalMemory'); W Win32_ComputerSystemProduct @('Name','Vendor','IdentifyingNumber','UUID'); W Win32_SystemEnclosure @('Manufacturer','SerialNumber','ChassisTypes','SMBIOSAssetTag'); W Win32_BIOS @('Manufacturer','SerialNumber','SMBIOSBIOSVersion','ReleaseDate'); try { Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control' -Name PEFirmwareType -ErrorAction Stop | Select-Object PEFirmwareType } catch { 'Firmware type unavailable on this system' } }
Collect '02 CPU' { W Win32_Processor }
Collect '03 BOARD' { W Win32_BaseBoard; W Win32_SystemSlot }
Collect '04 RAM' { W Win32_PhysicalMemory; W Win32_PhysicalMemoryArray }
Collect '05 DISKS' { W Win32_DiskDrive; W Win32_DiskPartition; W Win32_LogicalDisk; W Win32_Volume }
Collect '05 STORAGE HEALTH' { Get-PhysicalDisk | Format-List FriendlyName,SerialNumber,MediaType,BusType,Size,HealthStatus,FirmwareVersion; Get-PhysicalDisk | Get-StorageReliabilityCounter | Format-List }
Collect '05 ENCRYPTION' { manage-bde -status }
Collect '06 GPU' { W Win32_VideoController }
Collect '06 MONITORS' { W Win32_DesktopMonitor; W WmiMonitorID '*' 'root\wmi'; W WmiMonitorBasicDisplayParams '*' 'root\wmi'; W WmiMonitorConnectionParams '*' 'root\wmi'; W WmiMonitorListedSupportedSourceModes '*' 'root\wmi' }
Collect '06 MONITOR DECODED' { if(Get-Command Get-CimInstance -ErrorAction SilentlyContinue){$m=Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID}else{$m=Get-WmiObject -Namespace root\wmi -Class WmiMonitorID}; foreach($x in $m){ $o=@{Instance=$x.InstanceName;Active=$x.Active}; foreach($p in @('ManufacturerName','UserFriendlyName','SerialNumberID','ProductCodeID')){$o[$p]=-join ($x.$p | Where-Object {$_ -ne 0} | ForEach-Object {[char]$_})}; New-Object PSObject -Property $o | Format-List } }
Collect '07 NETWORK' { ipconfig /all; route print; arp -a; netstat -ano; W Win32_NetworkAdapter; W Win32_NetworkAdapterConfiguration }
Collect '07 WIFI' { netsh wlan show interfaces }
Collect '07 PROXY' { netsh winhttp show proxy }
Collect '08 OS' { W Win32_OperatingSystem; Get-Culture; Get-UICulture; systeminfo }
Collect '08 UPDATES' { W Win32_QuickFixEngineering }
Collect '08 ACTIVATION' { W SoftwareLicensingProduct @('Name','Description','LicenseStatus') }
Collect '09 USERS' { W Win32_UserAccount @('Name','Domain','LocalAccount','Disabled','Lockout','SID'); W Win32_Group @('Name','Domain','LocalAccount','SID'); W Win32_GroupUser; query user; whoami /all }
Collect '10 PRINTERS' { W Win32_Printer @('Name','DriverName','PortName','Default','Local','Network','Shared','PrinterStatus'); W Win32_TCPIPPrinterPort; W Win32_PrinterDriver @('Name','Version','SupportedPlatform') }
Collect '10 DEVICES' { W Win32_PnPEntity @('Name','Manufacturer','PNPDeviceID','ClassGuid','Status'); W Win32_SoundDevice; W Win32_Keyboard; W Win32_PointingDevice; W Win32_Battery }
Collect '10 BATTERY HEALTH' { W BatteryFullChargedCapacity '*' 'root\wmi'; W BatteryStaticData '*' 'root\wmi' }
Collect '11 INSTALLED SOFTWARE' { foreach($p in @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*','HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*','HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*')){ Get-ItemProperty $p -ErrorAction SilentlyContinue | Where-Object {$_.DisplayName} | Select-Object DisplayName,DisplayVersion,Publisher,InstallDate | Format-Table -AutoSize } }
Collect '11 PROCESSES' { Get-Process | Select-Object Id,ProcessName | Format-Table }
Collect '11 SERVICES' { Get-Service | Format-Table -AutoSize }
Collect '11 STARTUP' { W Win32_StartupCommand @('Name','Location','User') }
Collect '11 TASKS' { schtasks /query /fo LIST }
Collect '11 DRIVERS' { W Win32_PnPSignedDriver @('DeviceName','DriverVersion','DriverDate','Manufacturer','InfName','IsSigned') }
Collect '11 ANTIVIRUS' { W AntiVirusProduct @('displayName','productState') 'root\SecurityCenter2' }
Collect '11 FIREWALL' { netsh advfirewall show allprofiles }
Collect '11 TPM' { W Win32_Tpm @('ManufacturerId','ManufacturerVersion','SpecVersion','IsEnabled_InitialValue') 'root\CIMV2\Security\MicrosoftTpm' }
Collect '11 SECURE BOOT' { Confirm-SecureBootUEFI }
Collect '11 SHARES' { W Win32_Share; net use }
Collect '11 CERTIFICATES' { Get-ChildItem Cert:\LocalMachine\Root | Select-Object Subject,Issuer,Thumbprint,NotAfter | Format-List }
Collect '11 EVENT LOG METADATA' { Get-EventLog -List | Select-Object Log,Entries,MaximumKilobytes | Format-Table }
try {
    $target = Join-Path $Destination $reportName
    Copy-Item -LiteralPath $OutputPath -Destination $target -ErrorAction Stop
    Remove-Item -LiteralPath $OutputPath -ErrorAction SilentlyContinue
    Write-Host "Report saved: $target"
} catch {
    Write-Warning ("Could not save report to destination: " + $_.Exception.Message)
    Write-Host "Report retained locally: $OutputPath"
    exit 1
}
