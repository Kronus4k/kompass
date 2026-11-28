-- Kompass schemas. OPS (migrations, eval results) is created by the deploy runner itself.
-- REVIEWS: review rows joined to Slussen Gold, then AI enrichment. Raw Portuguese text stays here.
-- SERVE: what people and agents read: complaint marts, semantic view, search, agent, MCP server.
CREATE SCHEMA IF NOT EXISTS KOMPASS_DB.REVIEWS WITH MANAGED ACCESS
  COMMENT = 'Review rows from Slussen Bronze joined to Gold orders, and their AI enrichment';
CREATE SCHEMA IF NOT EXISTS KOMPASS_DB.SERVE WITH MANAGED ACCESS
  COMMENT = 'Complaint marts, semantic view, Cortex Search, Cortex Agent and MCP server';
