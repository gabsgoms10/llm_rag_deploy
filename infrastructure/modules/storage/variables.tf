variable "tags" {
  description = "Tags a serem aplicadas aos recursos."
  type        = map(string)
}

variable "vpc_id" {
  description = "ID da VPC onde o EFS será criado."
  type        = string
}

variable "private_subnet_ids" {
  description = "Lista de IDs das sub-redes privadas onde os Mount Targets serão criados."
  type        = list(string)
}

variable "ecs_task_sg_id" {
  description = "ID do Security Group das tarefas ECS para permitir a conexão."
  type        = string
}

variable  "s3_bucket" {
  type = string
}
