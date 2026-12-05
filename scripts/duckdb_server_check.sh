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

# Executavel do DuckDB
v_path_duckdb="${HPC_DUCKDB_BIN}"

# Pasta dos logs dos servidores
v_path_log="${HPC_DUCKDB_LOG}"

# Arquivo com a variavel DUCKDB_QUACK_TOKEN
v_path_secrets="${HPC_DUCKDB_SECRET}"

# Porta do servidor da base nativa (prefixo qk)
v_id_port_qk="${HPC_DUCKDB_QK_PORT}"

# Porta do servidor da base em memoria (prefixo im)
v_id_port_im="${HPC_DUCKDB_IM_PORT}"

# Confere se cada caminho informado existe
for v_path_check in "${v_path_duckdb}" "${v_path_secrets}"; do [ -e "${v_path_check}" ] && echo "OK: ${v_path_check}" || echo "ERRO: ${v_path_check}"; done

# Carrega o token e o exporta para o processo duckdb cliente
source "${v_path_secrets}" && export DUCKDB_QUACK_TOKEN && echo "Token: ${DUCKDB_QUACK_TOKEN:+definido}"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# VERIFICACAO
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Consulta a base nativa (qk) no servidor e mostra ATIVO ou INATIVO
"${v_path_duckdb}" -noheader -list -c "CREATE TEMPORARY SECRET quack_check (TYPE quack, TOKEN getenv('DUCKDB_QUACK_TOKEN'), SCOPE 'quack:localhost'); ATTACH 'quack:localhost:${v_id_port_qk}' AS qk (TYPE quack); SELECT 'qk ATIVO (porta ${v_id_port_qk}): ' || db FROM qk.query('SELECT string_agg(database_name, '','') AS db FROM duckdb_databases() WHERE NOT internal');" 2> ${TMPDIR}/duckdb_check_qk.txt || echo "qk INATIVO (porta ${v_id_port_qk}): $(head -c 200 ${TMPDIR}/duckdb_check_qk.txt); ver ${v_path_log}/qk.log"

# Consulta a base em memoria (im) no servidor e mostra ATIVO ou INATIVO
"${v_path_duckdb}" -noheader -list -c "CREATE TEMPORARY SECRET quack_check (TYPE quack, TOKEN getenv('DUCKDB_QUACK_TOKEN'), SCOPE 'quack:localhost'); ATTACH 'quack:localhost:${v_id_port_im}' AS im (TYPE quack); SELECT 'im ATIVO (porta ${v_id_port_im}): ' || db FROM im.query('SELECT string_agg(database_name, '','') AS db FROM duckdb_databases() WHERE NOT internal');" 2> ${TMPDIR}/duckdb_check_im.txt || echo "im INATIVO (porta ${v_id_port_im}): $(head -c 200 ${TMPDIR}/duckdb_check_im.txt); ver ${v_path_log}/im.log"

# Remove os arquivos auxiliares da verificacao
rm -f ${TMPDIR}/duckdb_check_qk.txt ${TMPDIR}/duckdb_check_im.txt

## end
