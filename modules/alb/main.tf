locals {
  normalized_name = lower(replace(trimspace(var.name), "/[^a-zA-Z0-9-]/", "-"))
  alb_name        = trimsuffix(substr(format("%s-alb", local.normalized_name), 0, 32), "-")
  tg_name         = trimsuffix(substr(format("%s-tg", local.normalized_name), 0, 32), "-")
  sg_name         = trimsuffix(substr(format("%s-alb-sg", local.normalized_name), 0, 32), "-")
}

resource "aws_security_group" "alb" {
  name        = local.sg_name
  description = "HTTP entrante al ALB"
  vpc_id      = var.vpc_id
  tags        = var.tags
}

resource "aws_vpc_security_group_ingress_rule" "http" {
  for_each          = var.ingress_rules
  security_group_id = aws_security_group.alb.id
  description       = "Puerto ${each.value.port} desde ${each.value.cidr}"
  ip_protocol       = "tcp"
  from_port         = each.value.port
  to_port           = each.value.port
  cidr_ipv4         = each.value.cidr
}

resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.alb.id
  description       = "Salida hacia los destinos"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_lb" "this" {
  name               = local.alb_name
  load_balancer_type = "application"
  internal           = false
  security_groups    = [aws_security_group.alb.id]
  subnets            = var.subnet_ids

  # Decisión explícita: en un laboratorio el ALB debe poder destruirse
  enable_deletion_protection = false

  tags = var.tags
}

resource "aws_lb_target_group" "this" {
  name                 = local.tg_name
  port                 = var.target_port
  protocol             = "HTTP"
  target_type          = "instance"
  vpc_id               = var.vpc_id
  deregistration_delay = 30 # acelera el destroy (por defecto 300 s)

  health_check {
    path                = var.health_check_path
    matcher             = "200"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }

  tags = var.tags
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this.arn
  }
}

resource "aws_lb_target_group_attachment" "this" {
  for_each = var.targets

  target_group_arn = aws_lb_target_group.this.arn
  target_id        = each.value
  port             = var.target_port
}
