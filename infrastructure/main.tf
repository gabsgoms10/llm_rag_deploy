terraform {
  required_providers {
    aws = {
        source = "hashicorp/aws"
        version = "~> 6.0"
    }
  }
}

provider "aws" {
    region = "sa-east-1"
}

module "network" {
    source = "../infrastructure/modules/network"
    tags = merge(local.common_tags, {Component = "network"})
}