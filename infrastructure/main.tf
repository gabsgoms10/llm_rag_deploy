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

module "iam" {
    source = "../infrastructure/modules/iam"
    tags = merge(local.common_tags, {Component = "iam"})
}

module "ecs" {
    source = "../infrastructure/modules/ecs"
    tags = merge(local.common_tags, {Component = "container"})
    private_subnet_ids = module.network.private_subnet_ids
    vpc_id =  module.network.vpc_id
    vpc_cidr_block = module.network.vpc_cidr_block
    ecs_task_execution_role_arn = module.iam.ecs_task_execution_role_arn
    efs_file_system_id = module.storage.file_system_id
}


module "storage" {
    source = "../infrastructure/modules/storage"
    tags = merge(local.common_tags, {Component = "storage"})

    vpc_id             = module.network.vpc_id
    private_subnet_ids = module.network.private_subnet_ids
    ecs_task_sg_id     = module.ecs.ecs_task_sg_id
    s3_bucket = var.s3_bucket
}

module "lambda_api" {
    source = "../infrastructure/modules/lambda_api"
    tags = merge(local.common_tags, {Component = "lambda_api"})


    aws_iam_role_lambda_exec_role_arn = module.iam.aws_iam_role_lambda_exec_role_arn
    lambda_security_group_id = module.network.lambda_security_group_id
    public_subnet_ids = module.network.private_subnet_ids
    nlb_dns_name = module.ecs.nlb_dns_name
    chroma_tenant = "tenant"
    chroma_database = "database"
    chroma_collection = "collection"
    bedrock_model_run = "anthropic.claude-3-haiku-20240307-v1"
    bedrock_model_load = "amazon.titan-embed-text-v2:0"
    s3_bucket = var.s3_bucket

}