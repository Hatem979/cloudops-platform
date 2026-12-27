terraform {
  backend "s3" {
    bucket       = "cloudops-platform-tfstate-hatem99"
    key          = "environments/dev/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}
