# 1. Cria o File System EFS principal.
resource "aws_efs_file_system" "main" {
  creation_token = "efs-${var.tags.Project}"
  
  # Habilita o ciclo de vida para mover arquivos não acessados para uma classe
  # de armazenamento mais barata (Infrequent Access), otimizando custos.
  lifecycle_policy {
    transition_to_ia = "AFTER_30_DAYS"
  }

  tags = merge(var.tags, {
    Name = "efs-${var.tags.Project}-${var.tags.Environment}"
  })
}

# 2. Cria os "Mount Targets" - os pontos de acesso ao EFS, um em cada sub-rede privada.
resource "aws_efs_mount_target" "main" {
  count = length(var.private_subnet_ids)

  file_system_id  = aws_efs_file_system.main.id
  subnet_id       = var.private_subnet_ids[count.index]
  security_groups = [aws_security_group.efs_sg.id]
}

# 3. Security Group para o EFS, que permite que as tarefas ECS se conectem.
resource "aws_security_group" "efs_sg" {
  name        = "security-group-efs-${var.tags.Project}-${var.tags.Environment}"
  vpc_id      = var.vpc_id

  tags = merge(var.tags, { Name = "security-group-efs-${var.tags.Project}-${var.tags.Environment}" })
}

# 4. Regra de segurança que permite a conexão entre as tarefas ECS e o EFS.
resource "aws_security_group_rule" "allow_ecs_to_efs" {
  type                     = "ingress"
  from_port                = 2049 # Porta padrão do protocolo NFS, usado pelo EFS
  to_port                  = 2049
  protocol                 = "tcp"
  security_group_id        = aws_security_group.efs_sg.id
  source_security_group_id = var.ecs_task_sg_id # Permite tráfego vindo do SG das tarefas
  description              = "Allow ECS tasks to connect to EFS"
}

resource "aws_s3_bucket" "bucket_mercado_carbono" {
  bucket = var.s3_bucket
}
resource "aws_s3_object" "mercado_carbono_pdf" {
  bucket = aws_s3_bucket.bucket_mercado_carbono.id
  key    = "mercado_carbono_cvm.pdf"
  source = "${path.module}/../../../data/mercado_carbono_cvm.pdf"
  etag   = filemd5("${path.module}/../../../data/mercado_carbono_cvm.pdf")
}