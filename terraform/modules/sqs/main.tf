# Parametros iguais aos de local/elasticmq.conf.
resource "aws_sqs_queue" "dlq" {
  name                       = "${var.queue_name}-dlq"
  visibility_timeout_seconds = 60
  receive_wait_time_seconds  = 20
}

resource "aws_sqs_queue" "events" {
  name                       = var.queue_name
  visibility_timeout_seconds = 60
  receive_wait_time_seconds  = 20

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = 5
  })
}
