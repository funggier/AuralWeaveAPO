#Requires -Version 5.1
# AuralWeaveAPO per-endpoint settings window.
# This is a SEPARATE Windows dialog, NOT the built-in Advanced tab.
[CmdletBinding()]
param(
    [string]$DeviceId,
    [ValidateSet('','On','Off')][string]$SetEnabled='',
    [switch]$GetStatus,
    [switch]$ListDevices
)
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$manager=Join-Path $PSScriptRoot 'manage-apo.ps1'
$base='HKLM:\SOFTWARE\AuralWeaveAPO\Endpoints'
function Is-Elevated {
    $who=[Security.Principal.WindowsIdentity]::GetCurrent()
    return ([Security.Principal.WindowsPrincipal]$who).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
function Get-Devices {
    $data=(& $manager -Action List -AsJson | ConvertFrom-Json)
    return @($data | Where-Object {
        $_.Direction -in @('Capture','Render') -and
        $_.InstanceId -match '(?i)^SWD\\MMDEVAPI\\\{0\.0\.[01]\.00000000\}\.(\{[0-9a-f-]{36}\})$'
    })
}
function Select-Device([string]$id) {
    $devices=Get-Devices
    $selected=@($devices | Where-Object {$_.InstanceId -ieq $id})
    if($selected.Count -ne 1){throw 'Selected endpoint ID was not found.'}
    return $selected[0]
}
function Get-PreferencePath($device) {
    $match=[regex]::Match([string]$device.InstanceId,'(?i)\.(\{[0-9a-f-]{36}\})$')
    if(!$match.Success){throw 'Invalid endpoint ID.'}
    return Join-Path $base $match.Groups[1].Value.ToUpperInvariant()
}
function Get-Preference($device) {
    $keyPath=Get-PreferencePath $device
    $enabled=$false
    if(Test-Path -LiteralPath $keyPath){
        $key=Get-Item -LiteralPath $keyPath
        $storedId=[string]$key.GetValue('EndpointId','')
        $value=$key.GetValue('Enabled',$null)
        if($storedId -ieq $device.InstanceId -and $value -is [int] -and $value -eq 1){
            $enabled=$true
        }
    }
    return [pscustomobject]@{
        EndpointName=$device.Name
        EndpointId=$device.InstanceId
        Direction=$device.Direction
        EnabledPreference=$enabled
        DeviceState=$device.Status
        VendorCompositeEffects=$device.CompositeEffects
        DeviceAudioEngineAssociation='NOT_CONFIGURED'
        ProcessingActive='NOT_VERIFIED'
    }
}
function Save-Preference($device,[bool]$enabled) {
    if(!(Is-Elevated)){throw 'Administrator elevation is required for device settings.'}
    $path=Get-PreferencePath $device
    if(!(Test-Path -LiteralPath $path)){
        New-Item -Path $path -Force -ErrorAction Stop | Out-Null
    }
    $key=Get-Item -LiteralPath $path
    $previousId=[string]$key.GetValue('EndpointId','')
    if($previousId -and $previousId -ine $device.InstanceId){
        throw 'Endpoint state is owned by another device; change refused.'
    }
    New-ItemProperty -LiteralPath $path -Name 'EndpointId' -PropertyType String -Value $device.InstanceId -Force -ErrorAction Stop | Out-Null
    New-ItemProperty -LiteralPath $path -Name 'Enabled' -PropertyType DWord -Value ([int]$enabled) -Force -ErrorAction Stop | Out-Null
}
if($ListDevices){
    Get-Devices | Select-Object Name,Direction,Status,InstanceId | ConvertTo-Json -Depth 4
    return
}
if($GetStatus -or $SetEnabled){
    if(!$DeviceId){throw 'Use -DeviceId for GetStatus or SetEnabled.'}
    $selected=Select-Device $DeviceId
    if($SetEnabled){Save-Preference $selected ($SetEnabled -eq 'On')}
    Get-Preference $selected | ConvertTo-Json -Depth 5
    return
}
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
$form=New-Object System.Windows.Forms.Form
$form.Text='AuralWeaveAPO - Device Properties'
$form.ClientSize=New-Object System.Drawing.Size(600,360)
$form.FormBorderStyle='FixedDialog'
$form.StartPosition='CenterScreen'
$form.MaximizeBox=$false
$form.MinimizeBox=$false
$form.Font=New-Object System.Drawing.Font('Segoe UI',9)
function Add-Label([string]$text,[int]$x,[int]$y,[int]$w,[int]$h){
    $label=New-Object System.Windows.Forms.Label
    $label.Text=$text
    $label.Location=New-Object System.Drawing.Point($x,$y)
    $label.Size=New-Object System.Drawing.Size($w,$h)
    $form.Controls.Add($label)
    return $label
}
$heading=Add-Label 'Audio endpoint' 18 16 555 23
$heading.Font=New-Object System.Drawing.Font('Segoe UI',11,[System.Drawing.FontStyle]::Bold)
$selector=New-Object System.Windows.Forms.ComboBox
$selector.Location=New-Object System.Drawing.Point(18,46)
$selector.Size=New-Object System.Drawing.Size(560,24)
$selector.DropDownStyle='DropDownList'
$form.Controls.Add($selector)
$details=Add-Label '' 18 82 555 39
$group=New-Object System.Windows.Forms.GroupBox
$group.Text='AuralWeaveAPO'
$group.Location=New-Object System.Drawing.Point(18,127)
$group.Size=New-Object System.Drawing.Size(560,133)
$form.Controls.Add($group)
$toggle=New-Object System.Windows.Forms.CheckBox
$toggle.Text='Enable AuralWeaveAPO'
$toggle.Location=New-Object System.Drawing.Point(15,24)
$toggle.Size=New-Object System.Drawing.Size(450,24)
$group.Controls.Add($toggle)
$note=New-Object System.Windows.Forms.Label
$note.Text='Per-device preference. Audio is unchanged until a signed driver package attaches this APO. The separate Windows "Enable audio enhancements" master checkbox must also be enabled.'
$note.Location=New-Object System.Drawing.Point(15,57)
$note.Size=New-Object System.Drawing.Size(530,66)
$note.ForeColor=[System.Drawing.Color]::FromArgb(115,70,20)
$group.Controls.Add($note)
$status=Add-Label 'Audio Engine: not attached. Windows audio unchanged.' 18 270 560 31
$status.ForeColor=[System.Drawing.Color]::FromArgb(136,62,28)
$apply=New-Object System.Windows.Forms.Button
$apply.Text='Apply'
$apply.Location=New-Object System.Drawing.Point(492,317)
$apply.Size=New-Object System.Drawing.Size(86,27)
$form.Controls.Add($apply)
$close=New-Object System.Windows.Forms.Button
$close.Text='Close'
$close.Location=New-Object System.Drawing.Point(402,317)
$close.Size=New-Object System.Drawing.Size(84,27)
$close.Add_Click({$form.Close()})
$form.Controls.Add($close)
$windows=New-Object System.Windows.Forms.Button
$windows.Text='Windows Sound Properties'
$windows.Location=New-Object System.Drawing.Point(18,317)
$windows.Size=New-Object System.Drawing.Size(210,27)
$windows.Add_Click({Start-Process 'control.exe' -ArgumentList 'mmsys.cpl,,1'})
$form.Controls.Add($windows)
$script:deviceChoices=@(Get-Devices | Sort-Object Direction,Name)
foreach($item in $script:deviceChoices){
    [void]$selector.Items.Add(('{0} [{1}]' -f $item.Name,$item.Direction))
}
function Refresh-Selection {
    $i=$selector.SelectedIndex
    if($i -lt 0 -or $i -ge $script:deviceChoices.Count){
        $toggle.Enabled=$false
        $apply.Enabled=$false
        return
    }
    $device=$script:deviceChoices[$i]
    $current=Get-Preference $device
    $toggle.Enabled=$true
    $toggle.Checked=$current.EnabledPreference
    $vendor=if(@($device.CompositeEffects).Count){'Present'}else{'None detected'}
    $details.Text="Device status: $($device.Status) | $($device.Direction) | Vendor composite effects: $vendor"
    $status.Text='Audio Engine: no confirmed APO association. This checkbox stores a preference only.'
    $apply.Enabled=$true
}
$selector.Add_SelectedIndexChanged({Refresh-Selection})
$apply.Add_Click({
    $i=$selector.SelectedIndex
    if($i -lt 0){return}
    $dev=$script:deviceChoices[$i]
    try {
        if(Is-Elevated){
            Save-Preference $dev $toggle.Checked
        }else{
            $value=if($toggle.Checked){'On'}else{'Off'}
            $parameters='-NoProfile -ExecutionPolicy Bypass -File "'+$PSCommandPath+'" -DeviceId "'+$dev.InstanceId+'" -SetEnabled '+$value
            $proc=Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $parameters -Verb RunAs -Wait -PassThru -ErrorAction Stop
            if($proc.ExitCode -ne 0){throw "Elevated settings action exited $($proc.ExitCode)"}
        }
        Refresh-Selection
        $message='Preference saved for '+$dev.Name+'.'+[Environment]::NewLine+[Environment]::NewLine+
                 'Audio is not affected until a compatible signed APO package is installed for this device.'
        [System.Windows.Forms.MessageBox]::Show($message,'AuralWeaveAPO Settings','OK','Information')|Out-Null
    }catch{
        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'AuralWeaveAPO Settings','OK','Error')|Out-Null
    }
})
$first=0
for($i=0;$i -lt $script:deviceChoices.Count;$i++){
    if($script:deviceChoices[$i].Name -eq 'Line In (Realtek(R) Audio)'){
        $first=$i
        break
    }
}
if($selector.Items.Count){$selector.SelectedIndex=$first}
else{$toggle.Enabled=$false;$apply.Enabled=$false;$status.Text='No endpoints found.'}
[void]$form.ShowDialog()
$form.Dispose()