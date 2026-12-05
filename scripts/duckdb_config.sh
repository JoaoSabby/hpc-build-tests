#' @title Variáveis de ambiente do DuckDB no HPC
#'
#' @description
#' Define as variáveis de ambiente usadas pelos scripts dos servidores Quack do DuckDB
#' (`duckdb_server_startup.sh`, `duckdb_server_shutdown.sh` e `duckdb_server_check.sh`):
#' executável, logs, arquivo de segredos, scripts SQL, bases nativas, portas, threads e
#' memória. Carregado com `source` no início de cada script.
#'
#' @details
#' ### Padrão de nomes
#'
#' Nomes hierárquicos no formato `HPC_DUCKDB_<grupo>_<item>`: `QK` (servidor da base
#' nativa, porta 9494), `IM` (servidor da base em memória, porta 9696) e `SQL` (scripts
#' SQL). Itens comuns aos dois servidores ficam sem grupo.
#'
#' ### Observações
#'
#' 1. O motor DuckDB não lê estas variáveis diretamente. Os scripts bash as repassam ao
#'    executável, e `duckdb_server_startup.sql` lê threads e memória por `getenv`.
#' 1. `HPC_DUCKDB_SQL_SHUTDOWN` e `HPC_DUCKDB_SQL_CHECK` apontam para arquivos ainda não
#'    criados; o encerramento e a verificação usam hoje apenas comandos bash e SQL embutido.
#' 1. `HPC_DUCKDB_QK_DATABASE_LOB` fica vazia: base nativa para objetos LOB, em definição.
#'
#' @references
#' - DuckDB, Quack Remote Protocol: https://duckdb.org/docs/2.0/quack/overview
#' - DuckDB, Configuration: https://duckdb.org/docs/2.0/configuration/overview
#'
#' @md
#'
#' @author
#' {{< include /docs/authors.qmd >}}

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# COMUNS
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Executavel do DuckDB (sempre a versao latest)
export HPC_DUCKDB_BIN="/opt/hpc/duckdb/latest/bin/duckdb"

# Pasta dos logs dos servidores
export HPC_DUCKDB_LOG="/soft/bdq/log/ufrgs/gpc.duckdb"

# Arquivo com a variavel DUCKDB_QUACK_TOKEN
export HPC_DUCKDB_SECRET="/opt/hpc/oracle/secrets.env"

# Threads de cada servidor
export HPC_DUCKDB_THREADS_LIMIT="32"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# SCRIPTS SQL
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Configuracao de inicializacao dos servidores qk e im
export HPC_DUCKDB_SQL_STARTUP="/opt/hpc/scripts/duckdb/duckdb_server_startup.sql"

# Configuracao de inicializacao das sessoes cliente (R, Python, DBeaver)
export HPC_DUCKDB_SQL_CLIENT="/opt/hpc/scripts/duckdb/duckdb_client_startup.sql"

# Comandos SQL de encerramento dos servidores (arquivo ainda nao criado)
export HPC_DUCKDB_SQL_SHUTDOWN="/opt/hpc/scripts/duckdb/duckdb_server_shutdown.sql"

# Consultas SQL de verificacao dos servidores (arquivo ainda nao criado)
export HPC_DUCKDB_SQL_CHECK="/opt/hpc/scripts/duckdb/duckdb_server_check.sql"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# SERVIDOR QK (BASE NATIVA)
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Base nativa do DuckDB servida pelo servidor qk
export HPC_DUCKDB_QK_DATABASE="/soft/bdq/data/ufrgs/gpc.duckdb/analytics.duckdb"

# Base nativa para objetos LOB (em definicao)
export HPC_DUCKDB_QK_DATABASE_LOB=""

# Porta do servidor qk
export HPC_DUCKDB_QK_PORT="9494"

# Limite de memoria do servidor qk (percentual da RAM)
export HPC_DUCKDB_QK_MEMORY_LIMIT="32%"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# SERVIDOR IM (BASE EM MEMORIA)
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Porta do servidor im
export HPC_DUCKDB_IM_PORT="9696"

# Limite de memoria do servidor im (percentual da RAM)
export HPC_DUCKDB_IM_MEMORY_LIMIT="64%"

## end
