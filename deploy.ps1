# =========================================================
# DEPLOY.PS1 - Despliegue Idempotente con Validación
# =========================================================

$DeployLogDir = "C:\ProgramData\Amazon\Deploy"
$DeployLogFile = "$DeployLogDir\deploy.log"
$DeployStateFile = "$DeployLogDir\deploy.state"

# Crear directorio de logs
if (-not (Test-Path $DeployLogDir)) {
    New-Item -ItemType Directory -Path $DeployLogDir -Force | Out-Null
}

Start-Transcript -Path $DeployLogFile -Append
Write-Host "=== DEPLOY.PS1 INICIADO $(Get-Date) ==="

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

try {
    # =====================================================
    # VALIDACIÓN: ¿Ya está desplegado?
    # =====================================================
    $SiteName = "WS"
    $HostName = "ebilltest.facturaenlinea.co"
    $ExtractPath = "C:\inetpub\wwwroot\WS"
    
    Import-Module WebAdministration -ErrorAction Stop
    
    $siteExists = Test-Path "IIS:\Sites\$SiteName"
    $appPoolExists = Test-Path "IIS:\AppPools\$SiteName"
    $filesExist = Test-Path "$ExtractPath\web.config"
    
    # Si ya existe estado de despliegue exitoso y todo está configurado, saltar
    if ((Test-Path $DeployStateFile) -and $siteExists -and $appPoolExists -and $filesExist) {
        $stateContent = Get-Content $DeployStateFile -Raw | ConvertFrom-Json
        
        if ($stateContent.Status -eq "Success") {
            Write-Host "=== DESPLIEGUE YA COMPLETADO ANTERIORMENTE ==="
            Write-Host "Fecha del último despliegue: $($stateContent.DeployDate)"
            Write-Host "Sitio: $SiteName ya existe y está configurado"
            Write-Host "Saltando re-despliegue..."
            
            # Verificar que el sitio esté en ejecución
            $siteState = (Get-WebSite -Name $SiteName).State
            if ($siteState -ne "Started") {
                Write-Host "Sitio detenido, reiniciando..."
                Start-WebSite -Name $SiteName
            }
            
            Stop-Transcript
            exit 0
        }
    }
    
    Write-Host "=== INICIANDO DESPLIEGUE COMPLETO ==="
    
    # =====================================================
    # INSTALACIÓN DE AWS TOOLS
    # =====================================================
    Write-Host "=== USER DATA: Instalando AWS Tools ==="
    
    # Forzar TLS 1.2 para descargas seguras
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    
    # 1. INSTALAR NUGET SIN PREGUNTAR
    Write-Host "Configurando NuGet Provider..."
    Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -Confirm:$false
    
    # 2. CONFIGURAR REPOSITORIO COMO CONFIABLE
    Write-Host "Configurando PSGallery..."
    if (-not (Get-PSRepository -Name PSGallery -ErrorAction SilentlyContinue)) {
        Register-PSRepository -Default -ErrorAction SilentlyContinue
    }
    Set-PSRepository -Name PSGallery -InstallationPolicy Trusted
    
    # 3. INSTALAR MÓDULOS DE AWS
    $modules = @("AWS.Tools.Common","AWS.Tools.S3")
    foreach ($m in $modules) {
        if (-not (Get-Module -ListAvailable $m)) {
            Write-Host "Instalando módulo $m..."
            Install-Module $m -Force -Confirm:$false -SkipPublisherCheck -AllowClobber -Scope AllUsers
        }
    }
    
    # Forzar la carga de los módulos recién instalados
    Import-Module AWS.Tools.Common -Force
    Import-Module AWS.Tools.S3 -Force
    
    Write-Host "=== AWS Tools listos ==="
    
    # =====================================================
    # CONFIGURACIÓN DE VARIABLES
    # =====================================================
    $BucketName    = "elasticbeanstalk-us-east-2-008971671150"
    $ZipKey        = "aws_deployment_ws.zip"
    $CertKey       = "Facturaenlinea2026.pfx"
    $CertPassword  = "Micaro.01"
    
    $DeployDir     = "C:\deploy"
    $TempDir       = "C:\temp"
    $ZipPath       = "$DeployDir\aws_deployment_ws.zip"
    $CertPath      = "$TempDir\Facturaenlinea2026.pfx"
    
    # =====================================================
    # PREPARACIÓN DE CARPETAS
    # =====================================================
    Write-Host "Preparando carpetas..."
    foreach ($dir in @($DeployDir, $TempDir, $ExtractPath)) {
        if (!(Test-Path $dir)) { 
            New-Item -ItemType Directory -Path $dir -Force | Out-Null 
        }
    }
    
    # =====================================================
    # DESCARGA DESDE S3
    # =====================================================
    Write-Host "Descargando objetos desde S3..."
    Read-S3Object -BucketName $BucketName -Key $ZipKey -File $ZipPath
    Read-S3Object -BucketName $BucketName -Key $CertKey -File $CertPath
    
    # =====================================================
    # DESCOMPRIMIR APLICACIÓN
    # =====================================================
    Write-Host "Descomprimiendo aplicación..."
    if (Test-Path $ExtractPath) {
        # Detener sitio si existe antes de limpiar
        if (Test-Path "IIS:\Sites\$SiteName") {
            Stop-WebSite -Name $SiteName -ErrorAction SilentlyContinue
        }
        Start-Sleep -Seconds 2
        Get-ChildItem -Path $ExtractPath -Recurse | Remove-Item -Force -Recurse -ErrorAction SilentlyContinue
    }
    Expand-Archive -Path $ZipPath -DestinationPath $ExtractPath -Force
    
    # =====================================================
    # IMPORTAR CERTIFICADO SSL
    # =====================================================
    Write-Host "Importando certificado SSL..."
    $securePass = ConvertTo-SecureString $CertPassword -AsPlainText -Force
    
    # Limpiar certificados viejos del mismo sitio para evitar duplicados
    Get-ChildItem Cert:\LocalMachine\My | 
        Where-Object { $_.Subject -like "*facturaenlinea*" } | 
        Remove-Item -Force -ErrorAction SilentlyContinue
    
    $cert = Import-PfxCertificate `
        -FilePath $CertPath `
        -CertStoreLocation Cert:\LocalMachine\My `
        -Password $securePass `
        -Exportable
    
    # =====================================================
    # PERMISOS CLAVE PRIVADA
    # =====================================================
    Write-Host "Asignando permisos a la clave privada..."
    $rsaKey = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey($cert)
    $keyPath = if ($rsaKey -is [System.Security.Cryptography.RSACng]) {
        "C:\ProgramData\Microsoft\Crypto\Keys\$($rsaKey.Key.UniqueName)"
    } else {
        "C:\ProgramData\Microsoft\Crypto\RSA\MachineKeys\$($rsaKey.Key.UniqueName)"
    }
    
    if (Test-Path $keyPath) {
        $acl = Get-Acl $keyPath
        $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule("IIS_IUSRS","Read","Allow")))
        $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule("NETWORK SERVICE","Read","Allow")))
        Set-Acl $keyPath $acl
    }
    
    # =====================================================
    # CONFIGURAR IIS - APP POOL
    # =====================================================
    Write-Host "Configurando Application Pool..."
    if (-not (Test-Path "IIS:\AppPools\$SiteName")) {
        New-WebAppPool -Name $SiteName
    }
    Set-ItemProperty "IIS:\AppPools\$SiteName" -Name processModel.identityType -Value ApplicationPoolIdentity
    
    # =====================================================
    # CONFIGURAR IIS - SITE
    # =====================================================
    Write-Host "Configurando sitio IIS..."
    if (Test-Path "IIS:\Sites\$SiteName") {
        Remove-WebSite -Name $SiteName
    }
    
    New-WebSite -Name $SiteName -Port 443 -PhysicalPath $ExtractPath -ApplicationPool $SiteName -Ssl
    
    # Configurar Bindings y Certificado
    Get-WebBinding -Name $SiteName -Protocol https | Remove-WebBinding
    New-WebBinding -Name $SiteName -Protocol https -Port 443 -HostHeader $HostName -SslFlags 1
    (Get-WebBinding -Name $SiteName -Protocol https).AddSslCertificate($cert.Thumbprint, "My")
    
    # =====================================================
    # REINICIAR IIS
    # =====================================================
    Write-Host "Reiniciando IIS..."
    iisreset /restart | Out-Null
    
    # =====================================================
    # GUARDAR ESTADO DE DESPLIEGUE EXITOSO
    # =====================================================
    $deployState = @{
        Status = "Success"
        DeployDate = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
        SiteName = $SiteName
        HostName = $HostName
        CertThumbprint = $cert.Thumbprint
    }
    
    $deployState | ConvertTo-Json | Set-Content $DeployStateFile -Force
    
    Write-Host "=== DESPLIEGUE COMPLETADO CORRECTAMENTE ==="
    
    Stop-Transcript
    exit 0
}
catch {
    Write-Error "ERROR EN DEPLOY: $($_.Exception.Message)"
    Write-Error $_.Exception.StackTrace
    
    # Guardar estado de error
    $errorState = @{
        Status = "Failed"
        DeployDate = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
        Error = $_.Exception.Message
    }
    $errorState | ConvertTo-Json | Set-Content $DeployStateFile -Force
    
    Stop-Transcript
    exit 1
}