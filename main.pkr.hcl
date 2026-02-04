packer {
  required_plugins {
    amazon = {
      version = ">= 1.2.8"
      source  = "github.com/hashicorp/amazon"
    }
  }
}

source "amazon-ebs" "firstrun-windows" {
  ami_name        = var.ami_name
  communicator    = "winrm"
  instance_type   = var.instance_type
  region          = var.region
  source_ami      = var.source_ami
  ami_description = var.ami_description

  launch_block_device_mappings {
    device_name           = "/dev/sda1"
    volume_size           = 30
    volume_type           = "gp2"
    delete_on_termination = true
  }

  user_data_file = "./bootstrap_win.txt"
  winrm_password = "kjn3R75.m7QFws*"
  winrm_username = "Administrator"
}

build {
  name    = "learn-packer"
  sources = ["source.amazon-ebs.firstrun-windows"]

  provisioner "file" {
    source      = "install_all.ps1"
    destination = "C:\\Users\\Public\\"
  }

  provisioner "file" {
    source      = "deploy.ps1"
    destination = "C:\\Users\\Public\\"
  }


  provisioner "powershell" {
    inline = ["C:\\Users\\Public\\install_all.ps1"]
  }
}
