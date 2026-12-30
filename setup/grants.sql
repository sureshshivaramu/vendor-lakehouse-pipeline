GRANT USE CATALOG ON CATALOG ingestion TO `analysts`;
GRANT USE SCHEMA ON SCHEMA ingestion.gold TO `analysts`;
GRANT SELECT ON SCHEMA ingestion.gold TO `analysts`;

GRANT USE CATALOG ON CATALOG ingestion TO `data_engineers`;
GRANT ALL PRIVILEGES ON SCHEMA ingestion.bronze TO `data_engineers`;
GRANT ALL PRIVILEGES ON SCHEMA ingestion.silver TO `data_engineers`;
GRANT ALL PRIVILEGES ON SCHEMA ingestion.gold TO `data_engineers`;


