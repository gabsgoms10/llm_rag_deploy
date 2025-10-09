## Vamos criar a VPC para alocar nossos recursos

resource "aws_vpc" "vpc_llm_rag_deploy" {
  cidr_block = "10.0.0.0/16"
  enable_dns_support = true
  # O que será que acontece sem suporte DNS?
  enable_dns_hostnames = true
  # O que será que acontece sem hostnames DNS?
  tags = merge(var.tags, {
        Name = "vpc-${var.tags["Project"]}-${var.tags["Environment"]}"
    })
}

# Agora, com a nossa VPC criada conseguimos alocar um internet gateway para dar conexão a internet
resource "aws_internet_gateway" "igw_llm_rag_deploy" {
  vpc_id = aws_vpc.vpc_llm_rag_deploy.id
    tags = merge(var.tags, {
        Name = "igw-${var.tags["Project"]}-${var.tags["Environment"]}"
    })
}

# Vamos criar subnets privadas em Duas Az's diferentes, local onde teremos nossos servidores de banco de dados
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



# Vamos criar subnets privadas em Duas Az's diferentes, local onde teremos nossos servidores de banco de dados
# map_public_ip_on_launch -> Nossa subnet vai ter um ip publico? Consigo me comunicar com ela pelo meu computador?
resource "aws_subnet" "public_subnet" {
  count = 2

  vpc_id = aws_vpc.vpc_llm_rag_deploy.id
  cidr_block = cidrsubnet(aws_vpc.vpc_llm_rag_deploy.cidr_block, 8, count.index + 2) 
  availability_zone = element(["sa-east-1a", "sa-east-1b"], count.index)

  map_public_ip_on_launch = true

  tags = merge(var.tags, {
    Name = "public-subnet-${var.tags["Project"]}-${var.tags["Environment"]}-${element(["a","b"],count.index)}"
    })
}


## Para que nosso fargate possa operar e fazer as requisições necessarias de configuração, vamos ter um NAT Gateway
resource "aws_nat_gateway" "nat" {
  allocation_id = aws_eip.nat_eip.id
  ## O que acontece se colocar outra subnet aqui? Esse nat nao deveria servir para as subnets nas duas AZ's ja que temos container em duas azs?
  subnet_id = aws_subnet.public_subnet[0].id
    tags = merge(var.tags, {
    Name = "nat-gateway-${var.tags["Project"]}-${var.tags["Environment"]}"
    })
    ## Só pode ser alocado depois que o internet gateway estiver no ar?
  depends_on = [ aws_internet_gateway.igw_llm_rag_deploy]
}

## IP estatico para NAT
resource "aws_eip" "nat_eip" {
  
  domain = "vpc"
    tags = merge(var.tags, {
    Name = "nat-eip-${var.tags["Project"]}-${var.tags["Environment"]}"
    })
  }

## Vamos criar uma route table para conseguir alocar na subnet o que fazer quando tiver uma chamada da internet
## Tambem pegamos a route table base da VPC para nao dar erro ao tentar criar uma nova
resource "aws_default_route_table" "public_rt" {
  default_route_table_id =  aws_vpc.vpc_llm_rag_deploy.main_route_table_id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw_llm_rag_deploy.id 
  }
    tags = merge(var.tags, {
    Name = "public-rt-${var.tags["Project"]}-${var.tags["Environment"]}"
    })
}

resource "aws_route_table" "private_rt" {
  vpc_id = aws_vpc.vpc_llm_rag_deploy.id

    tags = merge(var.tags, {
    Name = "private-rt-${var.tags["Project"]}-${var.tags["Environment"]}"
    })
}

resource "aws_route" "private_nat_route" {
  route_table_id = aws_route_table.private_rt.id
  destination_cidr_block = "0.0.0.0/0"

  nat_gateway_id = aws_nat_gateway.nat.id 

}

resource "aws_route_table_association" "private_association" {
  count = 2
  subnet_id = aws_subnet.private_subnet[count.index].id 
  route_table_id = aws_route_table.private_rt.id
}

## Subnets privadas dedicadas a banco de dados (isoladas da internet pública, com egress via NAT)
resource "aws_subnet" "db_subnet" {
  count = 2

  vpc_id            = aws_vpc.vpc_llm_rag_deploy.id
  cidr_block        = cidrsubnet(aws_vpc.vpc_llm_rag_deploy.cidr_block, 8, count.index + 4)
  availability_zone = element(["sa-east-1a", "sa-east-1b"], count.index)

  map_public_ip_on_launch = false

  tags = merge(var.tags, {
    Name = "db-subnet-${var.tags["Project"]}-${var.tags["Environment"]}-${element(["a","b"],count.index)}"
  })
}

resource "aws_route_table" "db_rt" {
  vpc_id = aws_vpc.vpc_llm_rag_deploy.id

  tags = merge(var.tags, {
    Name = "db-rt-${var.tags["Project"]}-${var.tags["Environment"]}"
  })
}

resource "aws_route" "db_nat_route" {
  route_table_id         = aws_route_table.db_rt.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.nat.id
}

resource "aws_route_table_association" "db_association" {
  count          = 2
  subnet_id      = aws_subnet.db_subnet[count.index].id
  route_table_id = aws_route_table.db_rt.id
}

resource "aws_security_group" "lambda_sg" {
  name        = "security-group-lambda-vpc"
  description = "SG para Lambda na VPC"
  vpc_id      = aws_vpc.vpc_llm_rag_deploy.id

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.tags, {
    Name = "sg-lambda-vpc"
  })
}
