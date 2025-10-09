variable "tags" {
  type = map(string)
}

variable "private_subnet_ids" {
  type = list(string)
}

variable "vpc_id" {
  type = string
}

variable "vpc_cidr_block" {
  type = string
}
variable "ecs_task_execution_role_arn" {
   type = string 
}

variable "efs_file_system_id" {
  type        = string
}