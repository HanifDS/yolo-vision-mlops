variable "name" {
  type = string
}

variable "repositories" {
  description = "Short names; each becomes <name>-<repo>"
  type        = list(string)
}
