#' @title Verificação dos servidores Quack do DuckDB no HPC (bases qk e im)
#'
#' @description
#' Verifica se os dois servidores Quack estão de fato ativos: conecta como cliente à base
#' nativa (`qk`, porta 9494) e à base em memória (`im`, porta 9696), executa uma consulta em
#' cada uma e mostra `ATIVO` ou `INATIVO`. Executado linha a linha no terminal bash, sem
#' `sudo`.
#'
#' @details
#' ### Funcionamento
#'
#' 1. Cada verificação abre um processo `duckdb` cliente, cria um segredo temporário com o
#'    token de `DUCKDB_QUACK_TOKEN` (lido por `getenv`), anexa a base e consulta
#'    no servidor, por meio de `query`, as bases abertas (`analytics` no `qk`,
#'    `memory` no `im`).
#' 1. A resposta confirma que o processo está vivo, que a porta aceita conexões e que o
#'    token é aceito; a simples existência de um processo ou de uma porta não confirma isso.
#' 1. Em caso de falha, mostra o início da mensagem de erro e o caminho do log do servidor.
#' 1. Somente leitura: nada é gravado nas bases (o Quack não aceita `READ_ONLY` no `ATTACH`).
#'
#' @references
#' - DuckDB, Quack Remote Protocol: https://duckdb.org/docs/2.0/quack/overview
#' - DuckDB, CLI Arguments: https://duckdb.org/docs/2.0/clients/cli/arguments
#'
#' @md
#'
#' @author
#' {{< include /docs/authors.qmd >}}

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# SETUP
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Carrega as variaveis de ambiente do DuckDB HPC
source "/opt/hpc/scripts/duckdb/duckdb_config.sh"

# Confere se cada caminho informado existe
for v_path_check in "${HPC_DUCKDB_BIN}" "${HPC_DUCKDB_SECRET}"; do [ -e "${v_path_check}" ] && echo "OK: ${v_path_check}" || echo "ERRO: ${v_path_check}"; done

# Carrega o token e o exporta para o processo duckdb cliente
source "${HPC_DUCKDB_SECRET}" && export DUCKDB_QUACK_TOKEN && echo "Token: ${DUCKDB_QUACK_TOKEN:+definido}"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# VERIFICACAO
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Consulta a base nativa (qk) no servidor e mostra ATIVO ou INATIVO
"${HPC_DUCKDB_BIN}" -noheader -list -c " \
  CREATE TEMPORARY SECRET quack_check (TYPE quack, TOKEN getenv('DUCKDB_QUACK_TOKEN'), SCOPE 'quack:localhost'); \
  ATTACH 'quack:localhost:${HPC_DUCKDB_QK_PORT}' AS qk (TYPE quack); \
  SELECT 'qk ATIVO (porta ${HPC_DUCKDB_QK_PORT}): ' || db \
  FROM qk.query('SELECT string_agg(database_name, '','') AS db FROM duckdb_databases() WHERE NOT internal');" \
  2> "${TMPDIR}/duckdb_check_qk.txt" \
  || echo "qk INATIVO (porta ${HPC_DUCKDB_QK_PORT}): $(head -c 200 "${TMPDIR}/duckdb_check_qk.txt"); ver ${HPC_DUCKDB_LOG}/qk.log"

# Consulta a base em memoria (im) no servidor e mostra ATIVO ou INATIVO
"${HPC_DUCKDB_BIN}" -noheader -list -c " \
  CREATE TEMPORARY SECRET quack_check (TYPE quack, TOKEN getenv('DUCKDB_QUACK_TOKEN'), SCOPE 'quack:localhost'); \
  ATTACH 'quack:localhost:${HPC_DUCKDB_IM_PORT}' AS im (TYPE quack); \
  SELECT 'im ATIVO (porta ${HPC_DUCKDB_IM_PORT}): ' || db \
  FROM im.query('SELECT string_agg(database_name, '','') AS db FROM duckdb_databases() WHERE NOT internal');" \
  2> "${TMPDIR}/duckdb_check_im.txt" \
  || echo "im INATIVO (porta ${HPC_DUCKDB_IM_PORT}): $(head -c 200 "${TMPDIR}/duckdb_check_im.txt"); ver ${HPC_DUCKDB_LOG}/im.log"

# Remove os arquivos auxiliares da verificacao
rm -f "${TMPDIR}/duckdb_check_qk.txt" "${TMPDIR}/duckdb_check_im.txt"

## end
