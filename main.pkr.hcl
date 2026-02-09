packer {
  required_plugins {
    amazon = {
      source  = "github.com/hashicorp/amazon"
      version = ">= 1.3.0"
    }
  }
}

source "amazon-ebs" "windows" {
  region           = var.region
  instance_type    = var.instance_type
  source_ami       = var.source_ami
  ami_name         = var.ami_name
  ami_description  = var.ami_description

  communicator     = "winrm"
  winrm_username   = "Administrator"
  winrm_use_ssl    = false
  winrm_timeout    = "30m"

  user_data_file   = "${path.root}/bootstrap_win.ps1"

  tags = {
    Name = var.ami_name
  }
}

build {
  sources = ["source.amazon-ebs.windows"]

    
  provisioner "file" {
    source      = "${path.root}/install_all.ps1"
    destination = "C:/Users/Public/install.ps1"
  }

  provisioner "file" {
    source      = "${path.root}/deploy.ps1"
    destination = "C:/Users/Public/deploy.ps1"
  }

    provisioner "powershell" {
    inline = [
      "Write-Host 'Ejecutando install.ps1 en VM temporal'",
      "Set-ExecutionPolicy Bypass -Scope Process -Force",
      "C:\\Users\\Public\\install.ps1"
    ]
  }

  provisioner "powershell" {
    inline = [
      "Write-Host 'Packer provisioner OK'"
    ]
  }

  provisioner "file" {
    source      = "${path.root}/agent-config.yml"
    destination = "C:/ProgramData/Amazon/EC2Launch/config/agent-config.yml"
  }

 
  provisioner "powershell" {
    inline = [
      "Write-Host 'Definiendo password fijo para Administrator'",
      "net user Administrator \"PasswordTemporal123!\"",
      "wmic useraccount where \"name='Administrator'\" set PasswordExpires=FALSE",
      "Write-Host 'Deteniendo WinRM para evitar errores de cleanup'",
      "Stop-Service WinRM -Force"
    ]
  }
}
