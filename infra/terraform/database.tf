# KOMPASS_DB and its schemas, imported as they are (K1.20). Objects inside the schemas stay in
# the numbered SQL migrations: the provider has no resource for agents, semantic views or the MCP
# server, and one tool per object type keeps drift visible.
resource "snowflake_database" "kompass" {
  name    = "KOMPASS_DB"
  comment = "Kompass: agentic AI over Slussen data (review enrichment, Cortex Search, agent, MCP, evals)"
}

locals {
  schemas = {
    REVIEWS = "Review rows from Slussen Bronze joined to Gold orders, and their AI enrichment"
    SERVE   = "Complaint marts, semantic view, Cortex Search, Cortex Agent and MCP server"
    DOCS    = "Slussen documentation (data contracts, README, docs/*.md) as chunks for Cortex Search"
    OPS     = "Kompass operations: migrations, eval results, monitoring views"
  }
}

resource "snowflake_schema" "this" {
  for_each            = local.schemas
  database            = snowflake_database.kompass.name
  name                = each.key
  with_managed_access = "true"
  is_transient        = "false" # must be explicit: "default" forces replacement
  comment             = each.value
}

import {
  to = snowflake_database.kompass
  id = "\"KOMPASS_DB\""
}

import {
  for_each = local.schemas
  to       = snowflake_schema.this[each.key]
  id       = "\"KOMPASS_DB\".\"${each.key}\""
}
