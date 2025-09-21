resource "aws_vpc" "vpc_llm_rag_deploy" {
  cidr_block = "10.0.0.0/16"
  tags = merge(var.tags, {
        Name = "vpc-${var.tags["Project"]}-${var.tags["Environment"]}"
    })
}

resource "aws_subnet" "private_subnet" {
  count = 2

  vpc_id = aws_vpc.vpc_llm_rag_deploy.id
  cidr_block = cidrsubnet(aws_vpc.vpc_llm_rag_deploy.cidr_block, 8, count.index) 
  availability_zone = element(["sa-east-1a", "sa-east-1b"], count.index)

  map_public_ip_on_launch = false

  tags = merge(var.tags, {
    Name = "private-subnet-${var.tags["Project"]}-${var.tags["Environment"]}-${element(["a","b"],count.index)}"
    })
}