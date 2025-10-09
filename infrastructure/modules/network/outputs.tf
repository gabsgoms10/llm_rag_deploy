output "private_subnet_ids" {
    value = aws_subnet.private_subnet[*].id
  }

  output "public_subnet_ids" {
    value = aws_subnet.public_subnet[*].id
  }

  output "db_subnet_ids" {
    value = aws_subnet.db_subnet[*].id
  }
 
  output "vpc_id" {
    value = aws_vpc.vpc_llm_rag_deploy.id
  }

  output "vpc_cidr_block" {
    value = aws_vpc.vpc_llm_rag_deploy.cidr_block
  }

  output "lambda_security_group_id" {
    value = aws_security_group.lambda_sg.id
  }