# Optimized IIS & .NET Installation Script
$ErrorActionPreference = 'Stop'

Write-Host "--- Iniciando Instalacion de IIS y Caracteristicas ---"
Install-WindowsFeature -Name Web-Server, 
    NET-Framework-Features, 
    Web-Asp-Net45, 
    NET-WCF-HTTP-Activation45, 
    MSMQ, 
    MSMQ-Server, 
    MSMQ-HTTP-Support, 
    NET-WCF-Pipe-Activation45, 
    NET-WCF-TCP-Activation45, 
    Web-Common-Http, 
    Web-Default-Doc, 
    Web-Dir-Browsing, 
    Web-Http-Errors, 
    Web-Static-Content, 
    Web-Http-Redirect, 
    Web-Http-Logging, 
    Web-Performance, 
    Web-Security, 
    Web-Filtering, 
    Web-ISAPI-Ext, 
    Web-ISAPI-Filter, 
    Web-Mgmt-Console -IncludeAllSubFeature -IncludeManagementTools

Write-Host "--- Descargando e Instalando .NET Hosting Bundles ---"
$urls = @(
    "https://download.visualstudio.microsoft.com/download/pr/cf7b17e3-ed6d-4ded-8ae6-9f83ffaaca98/9d2ca844baa4a4a9ed83861ffc8e293e/dotnet-hosting-2.1.30-win.exe",
    "https://download.visualstudio.microsoft.com/download/pr/6744eb9d-dcd4-4386-9d87-b03b70fc58ce/818fadf3f3d919c17ba845b2195bfd9b/dotnet-hosting-3.1.32-win.exe"
)

foreach ($url in $urls) {
    $fileName = [System.IO.Path]::GetFileName($url)
    $outputPath = "C:\Users\Public\$fileName"
    Write-Host "Descargando: $fileName"
    Invoke-WebRequest -Uri $url -OutFile $outputPath
    
    Write-Host "Instalando: $fileName"
    Start-Process -Wait -FilePath $outputPath -ArgumentList "/quiet", "/norestart"
    Remove-Item $outputPath
}

Write-Host "--- Limpieza de Imagen Final ---"
