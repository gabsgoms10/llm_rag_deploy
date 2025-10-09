# llm_rag_deploy
This project implements a Retrieval-Augmented Generation system deployed on AWS, following best practices and industry standards. It integrates a vector database for semantic search with an LLM to provide accurate and context-aware responses.

## Architecture

![Architecture](\img\llm_rag_deploy_architecture.svg)
## Infrastructure

The project infrastructure is deployed using Infrastructure as Code (IaC) with Terraform, following AWS best practices for security, scalability, and maintainability. The infrastructure consists of multiple modular components that work together to provide a complete RAG (Retrieval-Augmented Generation) system.

### Prerequisites

Before deploying the infrastructure, ensure you have the following:

1. **AWS CLI** configured with appropriate credentials
2. **Terraform** >= 1.0 installed
3. **Docker** installed (for Lambda container builds)
4. **AWS Account** with necessary permissions for:
   - VPC and networking resources
   - ECS Fargate
   - Lambda functions
   - IAM roles and policies
   - EFS file systems
   - ECR repositories
   - API Gateway

### Configuration

1. Navigate to the infrastructure directory:
```bash
cd infrastructure
```

2. Create a `terraform.tfvars` file with your specific values:
```hcl
environment = "prd"
project = "llm-rag-deploy"
owner = "machine-learning-squad"
ssm_parameter_name = "/llm-rag/api-key"
```

3. Initialize Terraform:
```bash
terraform init
```

4. Plan the deployment:
```bash
terraform plan
```

5. Deploy the infrastructure:
```bash
terraform apply
```

### Infrastructure Monitoring

To understand the current deployment status and track resources:
```bash
aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=llm-rag-deploy --region sa-east-1 --output text > infrastructure.txt
```

### Tagging
The tagging strategy is based in relevant categories to track resources and costs without effort.

```terraform
locals {
  common_tags = {
    Environment = var.environment
    Owner = var.owner
    Project = var.project
    Terraform = var.isterraform
  }
}
```
All modules will have the same tags for general purpose classification, such as the project name, terraform control,  owner and deployed environment. Besides these four, we'll have a specific tag so we can even track costs/resources per module, like the following:

```terraform
module "network" {
    source = "../infrastructure/modules/network"
    tags = merge(local.common_tags, {Component = "network"})
}
```
With the example above in mind, we'll also track every module resources, such as network, compute and storage.

## Terraform Modules

The infrastructure is organized into five main modules, each responsible for specific aspects of the system:

### 1. Network Module (`modules/network`)

The network module creates the foundation for all other resources, implementing a secure and scalable VPC architecture.

#### Components:

**VPC (Virtual Private Cloud)**
- CIDR Block: `10.0.0.0/16`
- DNS Support: Enabled
- DNS Hostnames: Enabled
- Provides isolated network environment for all resources

**Subnets**
- **Private Subnets**: 2 subnets across different AZs (`sa-east-1a`, `sa-east-1b`)
  - CIDR: `10.0.0.0/24` and `10.0.1.0/24`
  - No public IP assignment
  - Host ECS tasks and EFS mount targets
- **Public Subnets**: 2 subnets across different AZs
  - CIDR: `10.0.2.0/24` and `10.0.3.0/24`
  - Auto-assign public IPs
  - Host NAT Gateway and Lambda functions

**Internet Gateway**
- Provides internet access to public subnets
- Required for NAT Gateway functionality

**NAT Gateway**
- Deployed in public subnet (AZ-a)
- Enables outbound internet access for private subnets
- Uses Elastic IP for consistent external IP address

**Route Tables**
- **Public Route Table**: Routes traffic to Internet Gateway
- **Private Route Table**: Routes traffic to NAT Gateway for internet access

**Security Groups**
- **Lambda Security Group**: Allows outbound traffic for Lambda functions in VPC

#### Key Features:
- Multi-AZ deployment for high availability
- Separation of public and private subnets
- Secure outbound internet access via NAT Gateway
- Proper DNS resolution within VPC

### 2. IAM Module (`modules/iam`)

The IAM module manages all Identity and Access Management resources, following the principle of least privilege.

#### Components:

**ECS Task Execution Role**
- Purpose: Allows ECS to pull container images and write logs
- Managed Policy: `AmazonECSTaskExecutionRolePolicy`
- Used by: ECS Fargate tasks

**ECS Task Role**
- Purpose: Runtime permissions for applications within containers
- Currently minimal permissions (can be extended as needed)
- Used by: Application code running in containers

**Lambda Execution Role**
- Purpose: Allows Lambda to execute within VPC and access SSM
- Managed Policy: `AWSLambdaVPCAccessExecutionRole`
- Custom Policy: SSM Parameter access for API keys
- Permissions:
  - VPC network interface management
  - CloudWatch Logs access
  - SSM Parameter Store read access

#### Security Considerations:
- Each role has minimal required permissions
- Cross-service access is explicitly defined
- SSM Parameter access is scoped to specific parameters

### 3. ECS Module (`modules/ecs`)

The ECS module manages the containerized ChromaDB vector database using AWS Fargate.

#### Components:

**ECS Cluster**
- Serverless compute platform using Fargate
- No EC2 instances to manage
- Automatic scaling and patching

**Task Definition**
- **Container**: ChromaDB (chromadb/chroma:latest)
- **Resources**: 0.25 vCPU, 0.5 GB RAM
- **Network Mode**: awsvpc (dedicated ENI per task)
- **Storage**: EFS volume mounted at `/data`
- **Logging**: CloudWatch Logs integration

**ECS Service**
- **Desired Count**: 2 (high availability)
- **Launch Type**: Fargate
- **Network**: Private subnets with security groups
- **Load Balancer**: Integrated with Network Load Balancer

**Network Load Balancer (NLB)**
- **Type**: Internal (private)
- **Protocol**: TCP on port 8000
- **Target Type**: IP (for Fargate compatibility)
- **Health Checks**: TCP-based

**Security Groups**
- **ECS Task Security Group**: 
  - Ingress: Port 8000 from NLB
  - Egress: All traffic (for container pulls and updates)
- **NLB Security Group**:
  - Ingress: Port 8000 from VPC CIDR
  - Egress: Port 8000 to ECS tasks

#### Key Features:
- Serverless container orchestration
- Persistent storage via EFS
- High availability across multiple AZs
- Internal load balancing for service discovery
- Comprehensive logging and monitoring

### 4. Storage Module (`modules/storage`)

The storage module provides persistent, shared storage for the ChromaDB vector database.

#### Components:

**EFS File System**
- **Purpose**: Persistent storage for ChromaDB data
- **Performance Mode**: General Purpose (default)
- **Lifecycle Policy**: Transition to IA after 30 days (cost optimization)
- **Encryption**: At rest and in transit (AWS managed keys)

**Mount Targets**
- One mount target per private subnet (multi-AZ availability)
- Enables ECS tasks to access EFS from any AZ
- Provides network path to EFS file system

**Security Group**
- **EFS Security Group**: Controls access to EFS
  - Ingress: Port 2049 (NFS) from ECS task security group
  - Ensures only authorized ECS tasks can access storage

#### Key Features:
- Fully managed, serverless file system
- Automatic scaling (no capacity planning needed)
- Multi-AZ durability and availability
- Cost optimization through lifecycle policies
- Secure access control via security groups

### 5. Lambda API Module (`modules/lambda_api`)

The Lambda API module handles the LLM processing and provides the external API endpoint.

#### Components:

**Lambda Function**
- **Runtime**: Container-based (Python with custom dependencies)
- **Memory**: 1024 MB (adjustable based on LLM requirements)
- **Timeout**: 90 seconds
- **VPC Configuration**: Deployed in public subnets
- **Environment Variables**:
  - `NLB_DNS_NAME`: ChromaDB service endpoint
  - `SSM_PARAM_NAME`: API key parameter path

**API Gateway (HTTP API)**
- **Type**: HTTP API (lower latency, lower cost than REST API)
- **Stage**: $default with auto-deployment
- **Integration**: AWS_PROXY with Lambda function
- **Endpoint**: `POST /prompt`
- **Authentication**: Currently open (can be extended)

#### Key Features:
- Containerized Lambda for complex dependencies
- Automatic container builds and deployments
- VPC integration for secure communication with ChromaDB
- HTTP API for external access
- Environment-based configuration management

### Networking
Project Connectivity Foundation is based in two private subnets inside a vpc, each private subnet have an EC2 instance inside it so our ECS task definition can have high availability if one az is down.

**VPC**
After running the deploy and the audit command, we have the following result:
- RESOURCETAGMAPPINGLIST	arn:aws:ec2:sa-east-1:<account_id>:vpc/vpc-099edb5d976c765f4
    - TAGS	Project	llm-rag-deploy
    - TAGS	Owner	machine-learning-squad
    - TAGS	Terraform	true
    - TAGS	Environment	prd
    - TAGS	Component	network
    - TAGS	Name	vpc-llm-rag-deploy-prd

**Subnets**
After running the deploy and the audit command, we have the following result:
- RESOURCETAGMAPPINGLIST	arn:aws:ec2:sa-east-1:<account_id>:subnet/subnet-0892d651176fd9b7d
    - TAGS	Project	llm-rag-deploy
    - TAGS	Owner	machine-learning-squad
    - TAGS	Terraform	true
    - TAGS	Environment	prd
    - TAGS	Component	network
    - TAGS	Name	private-subnet-llm-rag-deploy-prd-a

- RESOURCETAGMAPPINGLIST	arn:aws:ec2:sa-east-1:<account_id>:subnet/subnet-0f6ccf7d7df3f63fa
    - TAGS	Project	llm-rag-deploy
    - TAGS	Owner	machine-learning-squad
    - TAGS	Terraform	true
    - TAGS	Environment	prd
    - TAGS	Component	network
    - TAGS	Name	private-subnet-llm-rag-deploy-prd-b


## Deployed Resources
![inference](\img\lambda_inference.png)
![Lambdas](\img\deployed lambdas.png)
![VPCS](\img\vpcs.png)
![SUBNETS](\img\subnets.png)
![ECS](\img\ecs.png)
![TAGS](\img\tags.png)
![efs](\img\efs.png)
