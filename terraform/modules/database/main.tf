resource "snowflake_database" "this" { name = var.database_name; comment = "${var.environment} database" }

resource "snowflake_schema" "raw"     { database = snowflake_database.this.name; name = "RAW"     }
resource "snowflake_schema" "staging" { database = snowflake_database.this.name; name = "STAGING" }
resource "snowflake_schema" "itg"     { database = snowflake_database.this.name; name = "ITG"     }
resource "snowflake_schema" "edw"     { database = snowflake_database.this.name; name = "EDW"     }
resource "snowflake_schema" "cns"     { database = snowflake_database.this.name; name = "CNS"     }
