<powershell>

Write-Host "BOOTSTRAP: Configurando WinRM"

net user Administrator /active:yes

winrm quickconfig -force

winrm set winrm/config/service '@{AllowUnencrypted="true"}'
winrm set winrm/config/service/auth '@{Basic="true"}'
winrm set winrm/config/client/auth '@{Basic="true"}'

Set-ItemProperty `
  -Path HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System `
  -Name LocalAccountTokenFilterPolicy `
  -Value 1 `
  -Type DWord

New-NetFirewallRule `
  -Name "WinRM_HTTP" `
  -DisplayName "WinRM HTTP" `
  -Protocol TCP `
  -LocalPort 5985 `
  -Action Allow `
  -Direction Inbound `
  -Profile Any

Restart-Service WinRM

Write-Host "BOOTSTRAP: WinRM listo"

</powershell>
