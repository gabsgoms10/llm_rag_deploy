variable "tags" {
  type = map(string)
}

variable  "aws_iam_role_lambda_exec_role_arn" {
  type = string
}

variable  "lambda_security_group_id" {
  type = string
}

variable "public_subnet_ids" {
  type = list(string)
}

variable  "nlb_dns_name" {
  type = string
}
variable  "chroma_tenant" {
  type = string
}
variable  "chroma_database" {
  type = string
}
variable  "chroma_collection" {
  type = string
}
variable  "bedrock_model_load" {
  type = string
}
variable  "bedrock_model_run" {
  type = string
}

variable  "s3_bucket" {
  type = string
}
