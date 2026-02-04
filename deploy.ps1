Start-Transcript -Path C:\user-data.log -Append

Write-Host "=== USER DATA: Instalando AWS Tools ==="

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

Start-Sleep -Seconds 30

if (-not (Get-PackageProvider -Name NuGet -ErrorAction SilentlyContinue)) {
    Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -Confirm:$false
}

if (-not (Get-PSRepository -Name PSGallery -ErrorAction SilentlyContinue)) {
    Register-PSRepository -Default
}

Set-PSRepository -Name PSGallery -InstallationPolicy Trusted

$modules = @("AWS.Tools.Common","AWS.Tools.S3")

foreach ($m in $modules) {
    if (-not (Get-Module -ListAvailable $m)) {
        Install-Module $m -Force -Confirm:$false -SkipPublisherCheck -AllowClobber -Scope AllUsers
    }
}

Import-Module AWS.Tools.Common
Import-Module AWS.Tools.S3

Write-Host "=== AWS Tools listos ==="

Stop-Transcript

$ErrorActionPreference = "Stop"

Write-Host "=== Inicio despliegue WS IIS + SSL ==="

# ===============================
# VARIABLES
# ===============================
$BucketName      = "elasticbeanstalk-us-east-2-008971671150"
$ZipKey          = "aws_deployment_ws.zip"
$CertKey         = "Facturaenlinea2026.pfx"
$CertPassword    = "Micaro.01"
$SiteName        = "WS"
$HostName        = "ebilltest.facturaenlinea.co"

$DeployDir       = "C:\deploy"
$TempDir         = "C:\temp"
$ZipPath         = "$DeployDir\aws_deployment_ws.zip"
$ExtractPath     = "C:\inetpub\wwwroot\WS"
$CertPath        = "$TempDir\Facturaenlinea2026.pfx"

# ===============================
# PREPARACIÓN
# ===============================
Write-Host "Preparando carpetas..."
New-Item -ItemType Directory -Path $DeployDir -Force | Out-Null
New-Item -ItemType Directory -Path $TempDir -Force | Out-Null
New-Item -ItemType Directory -Path $ExtractPath -Force | Out-Null

Import-Module AWS.Tools.Common
Import-Module AWS.Tools.S3
Import-Module WebAdministration

# ===============================
# DESCARGA DESDE S3
# ===============================
Write-Host "Descargando ZIP desde S3..."
Read-S3Object `
  -BucketName $BucketName `
  -Key $ZipKey `
  -File $ZipPath

Write-Host "Descargando certificado desde S3..."
Read-S3Object `
  -BucketName $BucketName `
  -Key $CertKey `
  -File $CertPath

# ===============================
# DESCOMPRIMIR ZIP
# ===============================
Write-Host "Descomprimiendo aplicación..."
if (Test-Path $ExtractPath) {
    Remove-Item "$ExtractPath\*" -Recurse -Force
}

Expand-Archive `
  -Path $ZipPath `
  -DestinationPath $ExtractPath `
  -Force

# ===============================
# IMPORTAR CERTIFICADO
# ===============================
Write-Host "Importando certificado SSL..."
$securePass = ConvertTo-SecureString $CertPassword -AsPlainText -Force

Get-ChildItem Cert:\LocalMachine\My |
  Where-Object { $_.Subject -like "*facturaenlinea*" } |
  Remove-Item -Force -ErrorAction SilentlyContinue

$cert = Import-PfxCertificate `
  -FilePath $CertPath `
  -CertStoreLocation Cert:\LocalMachine\My `
  -Password $securePass `
  -Exportable

if (-not $cert.HasPrivateKey) {
    throw "Certificado sin clave privada"
}

# ===============================
# PERMISOS CLAVE PRIVADA
# ===============================
Write-Host "Asignando permisos a la clave privada..."
$rsaKey = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey($cert)

if ($rsaKey -is [System.Security.Cryptography.RSACng]) {
    $keyPath = "C:\ProgramData\Microsoft\Crypto\Keys\$($rsaKey.Key.UniqueName)"
} else {
    $keyPath = "C:\ProgramData\Microsoft\Crypto\RSA\MachineKeys\$($rsaKey.Key.UniqueName)"
}

if (Test-Path $keyPath) {
    $acl = Get-Acl $keyPath
    $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule("IIS_IUSRS","Read","Allow")))
    $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule("NETWORK SERVICE","Read","Allow")))
    Set-Acl $keyPath $acl
}

# ===============================
# IIS – APP POOL
# ===============================
Write-Host "Configurando Application Pool..."
if (-not (Test-Path "IIS:\AppPools\$SiteName")) {
    New-WebAppPool -Name $SiteName
}

Set-ItemProperty IIS:\AppPools\$SiteName `
  -Name processModel.identityType `
  -Value ApplicationPoolIdentity

# ===============================
# IIS – SITE
# ===============================
Write-Host "Configurando sitio IIS WS..."
if (Test-Path "IIS:\Sites\$SiteName") {
    Remove-WebSite -Name $SiteName
}

New-WebSite `
  -Name $SiteName `
  -Port 443 `
  -PhysicalPath $ExtractPath `
  -ApplicationPool $SiteName `
  -Ssl

# Binding HTTPS con hostname
Get-WebBinding -Name $SiteName -Protocol https | Remove-WebBinding
New-WebBinding `
  -Name $SiteName `
  -Protocol https `
  -Port 443 `
  -HostHeader $HostName `
  -SslFlags 1

(Get-WebBinding -Name $SiteName -Protocol https).
  AddSslCertificate($cert.Thumbprint, "My")

# ===============================
# FINAL
# ===============================
iisreset /restart | Out-Null

Write-Host "=== DESPLIEGUE COMPLETADO CORRECTAMENTE ==="
