resource "aws_cloudwatch_log_group" "ecs_log_group" {
  name = "/ecs/${var.tags.Project}"

  retention_in_days = 1

  tags = merge(var.tags, {
    Name = "log-group-${var.tags.Project}-${var.tags.Environment}"
  })
}


resource "aws_ecs_cluster" "main" {
  name = "cluster-${var.tags.Project}-${var.tags.Environment}"
  tags = merge(var.tags, { Name = "cluster-${var.tags.Project}-${var.tags.Environment}" })
}

resource "aws_ecs_task_definition" "main" {
  family                   = "vector-db-task"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  execution_role_arn       = var.ecs_task_execution_role_arn
  cpu                      = "256"  # 0.25 vCPU
  memory                   = "512" # 0.5 GB
  depends_on = [aws_cloudwatch_log_group.ecs_log_group]
  volume {
    name = "chroma-data"
    efs_volume_configuration {
      file_system_id = var.efs_file_system_id 
    }
  }
  volume {
    name = "chroma-data-volume"
    efs_volume_configuration {
      file_system_id = var.efs_file_system_id
    }
  }
   container_definitions = jsonencode([
    {
      name      = "vector-db-container"
      image     = "chromadb/chroma:latest"
      cpu       = 256
      memory    = 512
      essential = true
      portMappings = [
        { containerPort = 8000, hostPort = 8000, protocol = "tcp" }
      ]
      # Monta o volume EFS no caminho /data dentro do container
      mountPoints = [
        {
          sourceVolume  = "chroma-data-volume" # Referencia o 'name' do volume acima
          containerPath = "/data"
        }
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.ecs_log_group.name
          "awslogs-region"        = data.aws_region.current.id
          "awslogs-stream-prefix" = "ecs"
        }
      }
    }
  ])
  tags = merge(var.tags, { Name = "task-def-vector-db" })
}

resource "aws_ecs_service" "main" {
  name            = "service-vector-db-${var.tags.Project}-${var.tags.Environment}"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.main.arn
  desired_count   = 2
  launch_type     = "FARGATE"
  
  load_balancer {
    target_group_arn = aws_lb_target_group.main.arn
    container_name   = "vector-db-container"
    container_port   = 8000
  }

  network_configuration {
    subnets         = var.private_subnet_ids
    security_groups = [aws_security_group.ecs_task_sg.id]
  }

  depends_on = [aws_lb_listener.main]
  tags = merge(var.tags, { Name = "service-vector-db" })
}
resource "aws_appautoscaling_target" "ecs_target" {
  max_capacity       = 10  # Máximo de containers
  min_capacity       = 2   # Mínimo de containers  
  resource_id        = "service/${aws_ecs_cluster.main.name}/${aws_ecs_service.main.name}"
  scalable_dimension = "ecs:service:DesiredCount"
  service_namespace  = "ecs"
}

# Auto Scaling baseado em CPU
resource "aws_appautoscaling_policy" "cpu_scaling" {
  name               = "cpu-auto-scaling"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.ecs_target.resource_id
  scalable_dimension = aws_appautoscaling_target.ecs_target.scalable_dimension
  service_namespace  = aws_appautoscaling_target.ecs_target.service_namespace

  target_tracking_scaling_policy_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageCPUUtilization"
    }
    target_value       = 70.0  # Scale quando CPU > 70%
    scale_in_cooldown  = 300   # 5 minutos para scale in
    scale_out_cooldown = 60    # 1 minuto para scale out
  }
}

# Auto Scaling baseado em Memory  
resource "aws_appautoscaling_policy" "memory_scaling" {
  name               = "memory-auto-scaling"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.ecs_target.resource_id
  scalable_dimension = aws_appautoscaling_target.ecs_target.scalable_dimension
  service_namespace  = aws_appautoscaling_target.ecs_target.service_namespace

  target_tracking_scaling_policy_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageMemoryUtilization"
    }
    target_value       = 70.0  # Scale quando Memory > 70%
    scale_in_cooldown  = 300
    scale_out_cooldown = 60
  }
}

# 🔥 AUTO SCALING BASEADO EM REQUESTS DO NLB (MAIS IMPORTANTE)
resource "aws_appautoscaling_policy" "request_scaling" {
  name               = "request-count-scaling"
  policy_type        = "StepScaling"
  resource_id        = aws_appautoscaling_target.ecs_target.resource_id
  scalable_dimension = aws_appautoscaling_target.ecs_target.scalable_dimension
  service_namespace  = aws_appautoscaling_target.ecs_target.service_namespace

  step_scaling_policy_configuration {
    adjustment_type         = "ChangeInCapacity"
    cooldown               = 60
    metric_aggregation_type = "Average"

    step_adjustment {
      metric_interval_lower_bound = 0
      metric_interval_upper_bound = 10
      scaling_adjustment          = 1  # +1 container para 0-10 requests
    }

    step_adjustment {
      metric_interval_lower_bound = 10
      metric_interval_upper_bound = 20  
      scaling_adjustment          = 2  # +2 containers para 10-20 requests
    }

    step_adjustment {
      metric_interval_lower_bound = 20
      scaling_adjustment          = 3  # +3 containers para >20 requests
    }
  }
}

# CloudWatch Alarm para métrica customizada de requests
resource "aws_cloudwatch_metric_alarm" "high_requests" {
  alarm_name          = "ecs-high-requests-${var.tags.Project}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "RequestCount"
  namespace           = "AWS/ApplicationELB"
  period              = "60"
  statistic           = "Sum"
  threshold           = "50"  # 50 requests por minuto
  alarm_description   = "This metric monitors ECS high requests"
  alarm_actions       = [aws_appautoscaling_policy.request_scaling.arn]

  dimensions = {
    LoadBalancer = aws_lb.main.arn_suffix
  }
}

# --- RECURSOS DO NETWORK LOAD BALANCER ---

resource "aws_lb" "main" {
  name               = "nlb-vector-db-${var.tags.Project}-${var.tags.Environment}"
  internal           = true
  load_balancer_type = "network"
  subnets            = var.private_subnet_ids
  security_groups    = [aws_security_group.nlb_sg.id]
  tags = merge(var.tags, { Name = "nlb-vector-db-${var.tags.Project}-${var.tags.Environment}" })
}

resource "aws_lb_target_group" "main" {
  name        = "tg-vector-db-${var.tags.Project}-${var.tags.Environment}"
  port        = 8000
  protocol    = "TCP"
  vpc_id      = var.vpc_id
  target_type = "ip"
  health_check { protocol = "TCP" }
  tags = merge(var.tags, { Name = "tg-vector-db-${var.tags.Project}-${var.tags.Environment}" })
}

resource "aws_lb_listener" "main" {
  load_balancer_arn = aws_lb.main.arn
  port              = 8000
  protocol          = "TCP"
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.main.arn
  }
}

# --- SECURITY GROUPS E REGRAS (Com a solução para o ciclo) ---

resource "aws_security_group" "ecs_task_sg" {
  name        = "security-group-ecs-task-${var.tags.Project}-${var.tags.Environment}"
  vpc_id      = var.vpc_id
  description = "Allow NLB to connect and egress to internet"
  egress { 
    from_port = 0
    to_port = 0
    protocol = "-1"
    cidr_blocks = ["0.0.0.0/0"] 
    }

  tags = merge(var.tags, { Name = "sg-ecs-task" })
}

resource "aws_security_group" "nlb_sg" {
  name        = "security-group-nlb-${var.tags.Project}-${var.tags.Environment}"
  vpc_id      = var.vpc_id
  description = "Allow traffic from within the VPC"
  ingress {
    from_port   = 8000
    to_port     = 8000
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr_block]
  }
  tags = merge(var.tags, { Name = "sg-nlb" })
}

resource "aws_security_group_rule" "ecs_ingress_from_nlb" {
  type                     = "ingress"
  from_port                = 8000
  to_port                  = 8000
  protocol                 = "tcp"
  security_group_id        = aws_security_group.ecs_task_sg.id
  source_security_group_id = aws_security_group.nlb_sg.id
}

resource "aws_security_group_rule" "nlb_egress_to_ecs" {
  type                          = "egress"
  from_port                     = 8000
  to_port                       = 8000
  protocol                      = "tcp"
  security_group_id             = aws_security_group.nlb_sg.id
  source_security_group_id = aws_security_group.ecs_task_sg.id
}