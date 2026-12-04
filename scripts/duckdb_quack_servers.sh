#' @title Servidores Quack do DuckDB no HPC (base nativa e base em memória)
#'
#' @description
#' Inicia, consulta e encerra os dois servidores Quack usados pelos projetos: a base nativa
#' do DuckDB na porta 9494 (prefixo `qk`) e uma base em memória na porta 9696 (prefixo
#' `im`). Executado linha a linha no terminal bash, sem `sudo`.
#'
#' @details
#' ### Funcionamento
#'
#' 1. Cada servidor é um processo `duckdb` que lê `duckdb_config_server_quack.sql` (`-init`)
#'    e, em seguida, recebe limite de memória, pasta temporária, segredo e `quack_serve` por
#'    `-cmd`.
#' 1. O token é lido de `DUCKDB_QUACK_TOKEN`, definido em `/opt/hpc/oracle/secrets.env`, pela
#'    função `getenv` do executável `duckdb`; o valor não aparece na lista de processos nem
#'    nos logs.
#' 1. O processo `duckdb` lê comandos da entrada padrão; um `sleep infinity` renomeado
#'    (`duckdb_qk_keepalive`, `duckdb_im_keepalive`) mantém essa entrada aberta. Para
#'    encerrar, basta finalizar o `sleep`: o `duckdb` recebe fim de entrada e fecha o banco
#'    de forma limpa (checkpoint).
#' 1. Os servidores escutam somente em `localhost` (HTTP sem TLS).
#'
#' ### Pastas e arquivos
#'
#' | Item | Caminho |
#' | :--- | :--- |
#' | Base nativa (`qk`) | `/soft/bdq/data/ufrgs/gpc.duckdb/analytics.duckdb` |
#' | Logs | `/soft/bdq/log/ufrgs/gpc.duckdb/qk.log` e `im.log` |
#' | Temporários | `$TMPDIR/duckdb_qk` e `$TMPDIR/duckdb_im` |
#' | Token | `DUCKDB_QUACK_TOKEN` em `/opt/hpc/oracle/secrets.env` |
#'
#' ### Memória (1,6 TB)
#'
#' | Processo | `memory_limit` |
#' | :--- | :--- |
#' | servidor `qk` | 512 GB |
#' | servidor `im` | 1024 GB |
#' | sessões R (`duckdb_config_session_olap.sql`) | 256 GB |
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

# Executavel do DuckDB (sempre a versao latest)
duckdb_bin="/opt/hpc/duckdb/latest/bin/duckdb"

# Configuracao comum dos servidores (PREENCHER com o caminho escolhido)
server_sql=""

# Base nativa do DuckDB servida pelo servidor qk
qk_db="/soft/bdq/data/ufrgs/gpc.duckdb/analytics.duckdb"

# Pasta dos logs dos servidores
log_dir="/soft/bdq/log/ufrgs/gpc.duckdb"

# Arquivo com a variavel DUCKDB_QUACK_TOKEN
secrets_env="/opt/hpc/oracle/secrets.env"

# Porta do servidor da base nativa (prefixo qk)
qk_port="9494"

# Porta do servidor da base em memoria (prefixo im)
im_port="9696"

# Limite de memoria do servidor qk
qk_memory="512GB"

# Limite de memoria do servidor im
im_memory="1024GB"

# Confere se cada caminho informado existe
for path in "${duckdb_bin}" "${server_sql:?server_sql vazio}" "$(dirname "${qk_db}")" "${secrets_env}"; do [ -e "${path}" ] && echo "OK: ${path}" || echo "ERRO: ${path}"; done

# Carrega o token e o exporta para os processos duckdb
source "${secrets_env}" && export DUCKDB_QUACK_TOKEN && echo "Token: ${DUCKDB_QUACK_TOKEN:+definido}"

# Confere a pasta temporaria do ambiente
echo "TMPDIR: ${TMPDIR:?TMPDIR nao definido}"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# LIMPEZA DA MONTAGEM ANTERIOR (UMA VEZ)
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Encerra servidores da montagem anterior, se ativos
pkill -f duckdb_qk_keepalive; pkill -f duckdb_im_keepalive; echo "Servidores anteriores encerrados"

# Remove a pasta criada pela montagem anterior (temporarios, logs e quack_token.sql)
rm -rf /opt/hpc/duckdb/data && echo "Removido: /opt/hpc/duckdb/data"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# PREPARACAO
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Cria a pasta de logs com as mesmas permissoes para o grupo
mkdir -p "${log_dir}" && chmod g=u "${log_dir}" && echo "Logs em ${log_dir}"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# INICIO
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Inicia o servidor da base nativa (qk) em segundo plano
nohup bash -c "exec -a duckdb_qk_keepalive sleep infinity | '${duckdb_bin}' -unsigned -init '${server_sql}' -cmd \"SET memory_limit = '${qk_memory}'\" -cmd \"SET temp_directory = '${TMPDIR}/duckdb_qk'\" -cmd \"CREATE SECRET quack_hpc (TYPE quack, TOKEN getenv('DUCKDB_QUACK_TOKEN'))\" -cmd \"SELECT listen_url FROM quack_serve('quack:localhost:${qk_port}', secret = 'quack_hpc')\" '${qk_db}'" > "${log_dir}/qk.log" 2>&1 &

# Inicia o servidor da base em memoria (im) em segundo plano
nohup bash -c "exec -a duckdb_im_keepalive sleep infinity | '${duckdb_bin}' -unsigned -init '${server_sql}' -cmd \"SET memory_limit = '${im_memory}'\" -cmd \"SET temp_directory = '${TMPDIR}/duckdb_im'\" -cmd \"CREATE SECRET quack_hpc (TYPE quack, TOKEN getenv('DUCKDB_QUACK_TOKEN'))\" -cmd \"SELECT listen_url FROM quack_serve('quack:localhost:${im_port}', secret = 'quack_hpc')\"" > "${log_dir}/im.log" 2>&1 &

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# STATUS
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Lista as portas em escuta dos servidores
ss -ltn | grep -E ":(${qk_port}|${im_port})\b" || echo "ERRO: nenhum servidor em escuta; ver ${log_dir}/qk.log e ${log_dir}/im.log"

# Mostra o final dos logs dos servidores
tail -5 "${log_dir}/qk.log" "${log_dir}/im.log"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# PARADA
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Encerra o servidor qk de forma limpa (fim da entrada padrao)
pkill -f duckdb_qk_keepalive && echo "qk encerrado" || echo "qk nao estava ativo"

# Encerra o servidor im (os dados em memoria sao perdidos)
pkill -f duckdb_im_keepalive && echo "im encerrado" || echo "im nao estava ativo"

## end
