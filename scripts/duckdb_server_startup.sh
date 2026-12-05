#' @title Inicialização dos servidores Quack do DuckDB no HPC (base nativa e em memória)
#'
#' @description
#' Encerra os servidores Quack ativos e inicia de novo os dois servidores usados pelos
#' projetos: a base nativa do DuckDB na porta 9494 (prefixo `qk`) e uma base em memória na
#' porta 9696 (prefixo `im`). Executado linha a linha no terminal bash, sem `sudo`.
#'
#' @details
#' ### Funcionamento
#'
#' 1. Cada servidor é um processo `duckdb` que lê `duckdb_server_startup.sql` (`-init`),
#'    com threads e memória em `DUCKDB_THREADS_LIMIT` e `DUCKDB_MEMORY_LIMIT`, e recebe o
#'    segredo e o `quack_serve` por `-cmd`.
#' 1. O token é lido de `DUCKDB_QUACK_TOKEN`, definido em `/opt/hpc/oracle/secrets.env`, pela
#'    função `getenv` do executável `duckdb`; o valor não aparece na lista de processos nem
#'    nos logs.
#' 1. O processo `duckdb` lê comandos da entrada padrão; um `sleep infinity` renomeado
#'    (`duckdb_qk_keepalive`, `duckdb_im_keepalive`) mantém essa entrada aberta.
#'    O encerramento finaliza o `sleep` (`pkill -f duckdb_qk_keepalive`): o `duckdb` recebe
#'    fim de entrada e fecha o banco de forma limpa (checkpoint); o script aguarda esse fim,
#'    até 120 s, antes de reabrir a base.
#'    Os dados da base em memória (`im`) são perdidos a cada reinício.
#' 1. Os servidores escutam somente em `localhost` (HTTP sem TLS).
#'
#' ### Pastas e arquivos
#'
#' | Item | Caminho |
#' | :--- | :--- |
#' | Base nativa (`qk`) | `/soft/bdq/data/ufrgs/gpc.duckdb/analytics.duckdb` |
#' | Logs | `/soft/bdq/log/ufrgs/gpc.duckdb/qk.log` e `im.log` |
#' | Temporários | `$TMPDIR/duckdb_spill_<uuid>`, um por processo (até 45 GB cada) |
#' | Token | `DUCKDB_QUACK_TOKEN` em `/opt/hpc/oracle/secrets.env` |
#'
#' ### Memória (1,6 TB)
#'
#' | Processo | `memory_limit` |
#' | :--- | :--- |
#' | servidor `qk` | 512 GB |
#' | servidor `im` | 1024 GB |
#' | sessões R (`duckdb_client_startup.sql`) | 256 GB |
#'
#' @references
#' - DuckDB, Quack Remote Protocol: https://duckdb.org/docs/2.0/quack/overview
#' - DuckDB, CLI Arguments: https://duckdb.org/docs/2.0/clients/cli/arguments
#' - DuckDB, Configuration: https://duckdb.org/docs/2.0/configuration/overview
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

# Configuracao de inicializacao dos servidores
v_path_sql_server="${HPC_DUCKDB_SQL_STARTUP}"

# Base nativa do DuckDB servida pelo servidor qk
v_path_db_qk="${HPC_DUCKDB_QK_DATABASE}"

# Pasta dos logs dos servidores
v_path_log="${HPC_DUCKDB_LOG}"

# Arquivo com a variavel DUCKDB_QUACK_TOKEN
v_path_secrets="${HPC_DUCKDB_SECRET}"

# Porta do servidor da base nativa (prefixo qk)
v_id_port_qk="${HPC_DUCKDB_QK_PORT}"

# Porta do servidor da base em memoria (prefixo im)
v_id_port_im="${HPC_DUCKDB_IM_PORT}"

# Limite de memoria do servidor qk
v_text_memory_qk="${HPC_DUCKDB_QK_MEMORY_LIMIT}"

# Limite de memoria do servidor im
v_text_memory_im="${HPC_DUCKDB_IM_MEMORY_LIMIT}"

# Threads de cada servidor
v_n_threads="${HPC_DUCKDB_THREADS_LIMIT}"

# Confere se cada caminho informado existe
for v_path_check in "${v_path_duckdb}" "${v_path_sql_server:?v_path_sql_server vazio}" "$(dirname "${v_path_db_qk}")" "${v_path_secrets}"; do [ -e "${v_path_check}" ] && echo "OK: ${v_path_check}" || echo "ERRO: ${v_path_check}"; done

# Carrega o token e o exporta para os processos duckdb
source "${v_path_secrets}" && export DUCKDB_QUACK_TOKEN && echo "Token: ${DUCKDB_QUACK_TOKEN:+definido}"

# Confere a pasta temporaria do ambiente
echo "TMPDIR: ${TMPDIR:?TMPDIR nao definido}"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# PREPARACAO
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Cria a pasta de logs com as mesmas permissoes para o grupo
mkdir -p "${v_path_log}" && chmod g=u "${v_path_log}" && echo "Logs em ${v_path_log}"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# ENCERRAMENTO DOS SERVIDORES ATIVOS
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Encerra os processos de manutencao (keepalive); o duckdb recebe fim de entrada e fecha a base de forma limpa
pkill -f duckdb_qk_keepalive; pkill -f duckdb_im_keepalive; echo "Servidores ativos encerrados"

# Aguarda ate 120 s o fim dos processos duckdb (checkpoint) antes de reabrir a base
timeout 120 bash -c "while pgrep -f \"[u]nsigned -init ${v_path_sql_server}\" > /dev/null; do sleep 1; done" && echo "Processos duckdb finalizados" || echo "ERRO: processo duckdb ainda ativo; ver pgrep -af duckdb. PARE AQUI"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# INICIO
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Inicia o servidor da base nativa (qk)
nohup bash -c "exec -a duckdb_qk_keepalive sleep infinity | DUCKDB_THREADS_LIMIT='${v_n_threads}' DUCKDB_MEMORY_LIMIT='${v_text_memory_qk}' '${v_path_duckdb}' -unsigned -init '${v_path_sql_server}' -cmd \"CREATE SECRET quack_hpc (TYPE quack, TOKEN getenv('DUCKDB_QUACK_TOKEN'))\" -cmd \"SELECT listen_url FROM quack_serve('quack:localhost:${v_id_port_qk}', secret = 'quack_hpc')\" '${v_path_db_qk}'" > "${v_path_log}/qk.log" 2>&1 & echo "qk iniciado (porta ${v_id_port_qk})"

# Inicia o servidor da base em memoria (im)
nohup bash -c "exec -a duckdb_im_keepalive sleep infinity | DUCKDB_THREADS_LIMIT='${v_n_threads}' DUCKDB_MEMORY_LIMIT='${v_text_memory_im}' '${v_path_duckdb}' -unsigned -init '${v_path_sql_server}' -cmd \"CREATE SECRET quack_hpc (TYPE quack, TOKEN getenv('DUCKDB_QUACK_TOKEN'))\" -cmd \"SELECT listen_url FROM quack_serve('quack:localhost:${v_id_port_im}', secret = 'quack_hpc')\"" > "${v_path_log}/im.log" 2>&1 & echo "im iniciado (porta ${v_id_port_im})"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# STATUS
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Aguarda a abertura das portas
sleep 5

# Lista as portas em escuta dos servidores
ss -ltn | grep -E ":(${v_id_port_qk}|${v_id_port_im})\b" || echo "ERRO: nenhum servidor em escuta; ver ${v_path_log}/qk.log e ${v_path_log}/im.log"

# Mostra o final dos logs dos servidores
tail -5 "${v_path_log}/qk.log" "${v_path_log}/im.log"

## end
