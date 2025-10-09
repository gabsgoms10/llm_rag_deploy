  # resource "aws_ecr_repository" "llm_rag_lambda" {
  #   name                 = "llm-rag-lambda-${var.tags.Project}"
  #   image_tag_mutability = "MUTABLE" # Permite reutilizar a tag 'latest'

  #   image_scanning_configuration {
  #     scan_on_push = true # Boa prática para segurança
  #   }
  # }

  # resource "null_resource" "build_and_push_image" {
  #   # Aciona a execução sempre que o URL do repo ECR mudar ou o conteúdo do código/Dockerfile for alterado
  #   triggers = {
  #     ecr_repository_url = aws_ecr_repository.llm_rag_lambda.repository_url
  #     dockerfile_hash    = filesha256("${path.module}/lambda_container/Dockerfile")
  #     app_code_hash      = filesha256("${path.module}/lambda_container/lambda_function.py")
  #   }

  # # Passo 1: Autenticar o Docker no ECR
  #   provisioner "local-exec" {
  #     command = "aws ecr get-login-password --region ${data.aws_region.current.id} | docker login --username AWS --password-stdin ${aws_ecr_repository.llm_rag_lambda.repository_url}"
  #   }

  #   # Passo 2: Construir a imagem Docker
  #   provisioner "local-exec" {
  #     working_dir = "${path.module}/lambda_container"
  #     command     = "docker build --platform linux/amd64 -t ${aws_ecr_repository.llm_rag_lambda.repository_url}:latest ."
  #   }

  #   # Passo 3: Enviar (push) a imagem para o ECR
  #   provisioner "local-exec" {
  #     command = "docker push ${aws_ecr_repository.llm_rag_lambda.repository_url}:latest"
  #   }

  #   # Garante que o repositório ECR existe antes de tentar fazer o push
  #   depends_on = [aws_ecr_repository.llm_rag_lambda]
  # }
  # ### ### 

  # # --- Função Lambda (usando a imagem do ECR) ---



resource "aws_lambda_function" "lambda_index_pdf" {
  function_name = "llm-rag-index-pdf-${var.tags.Project}"
  role          = var.aws_iam_role_lambda_exec_role_arn
  package_type  = "Zip"
  filename      = "${path.module}/../../../app/lambda_index_pdf/lambda_function.zip"
  handler       = "lambda_function.handler"
  runtime       = "python3.12"

  source_code_hash = filebase64sha256("${path.module}/../../../app/lambda_index_pdf/lambda_function.zip")

  timeout     = 900
  memory_size = 1024

  vpc_config {
    subnet_ids         = var.public_subnet_ids
    security_group_ids = [var.lambda_security_group_id]
  }

  environment {
    variables = {
      CHROMA_URL        = var.nlb_dns_name
      CHROMA_TENANT     = var.chroma_tenant
      CHROMA_DATABASE   = var.chroma_database
      CHROMA_COLLECTION = var.chroma_collection
      BEDROCK_MODEL     = var.bedrock_model_load
      S3_BUCKET         = var.s3_bucket
    }
  }

  tags = merge(var.tags, { Name = "lambda-index-pdf" })
}

resource "aws_lambda_function" "lambda_inferencia" {
  function_name = "llm-rag-inferencia-${var.tags.Project}"
  role          = var.aws_iam_role_lambda_exec_role_arn
  package_type  = "Zip"
  filename      = "${path.module}/../../../app/lambda_query_search/lambda_function.zip"
  handler       = "lambda_function.handler"
  runtime       = "python3.12"

  source_code_hash = filebase64sha256("${path.module}/../../../app/lambda_query_search/lambda_function.zip")

  timeout     = 90
  memory_size = 1024

  vpc_config {
    subnet_ids         = var.public_subnet_ids
    security_group_ids = [var.lambda_security_group_id]
  }

  environment {
    variables = {
      CHROMA_URL        = var.nlb_dns_name
      CHROMA_TENANT     = var.chroma_tenant
      CHROMA_DATABASE   = var.chroma_database
      CHROMA_COLLECTION = var.chroma_collection
      BEDROCK_MODEL     = var.bedrock_model_run
    }
  }

  tags = merge(var.tags, { Name = "lambda-inferencia" })
}