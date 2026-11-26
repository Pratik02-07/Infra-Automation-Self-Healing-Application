output "control_sg_id" {
  value = aws_security_group.control.id
}

output "app_sg_id" {
  value = aws_security_group.app.id
}
