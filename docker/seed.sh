#!/bin/bash
set -euo pipefail

run() {
  /opt/mssql-tools18/bin/sqlcmd -C -b -S sqlserver -U sa -P "$MSSQL_SA_PASSWORD" "$@"
}

run -i /sql/00_database.sql

for file in /sql/01_types.sql /sql/naive/*.sql /sql/fixed/*.sql; do
  echo "running $file"
  run -d ConcurrencyLab -i "$file"
done

echo "seed done"
