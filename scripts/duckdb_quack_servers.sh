#' @title Servidores Quack do DuckDB no HPC (base nativa e base em memória)
#'
#' @description
#' Prepara, inicia, consulta e encerra os dois servidores Quack usados pelos projetos: a
#' base nativa do DuckDB na porta 9494 (prefixo `qk`) e uma base em memória na porta 9496
#' (prefixo `im`). Executado linha a linha no terminal bash, sem `sudo`.
#'
#' @details
#' ### Funcionamento
#'
#' 1. Cada servidor é um processo `duckdb` que lê `duckdb_config_server_quack.sql` (`-init`)
#'    e, em seguida, recebe limite de memória, pasta temporária, token e `quack_serve` por
#'    `-cmd`.
#' 1. O processo `duckdb` lê comandos da entrada padrão; um `sleep infinity` renomeado
#'    (`duckdb_qk_keepalive`, `duckdb_im_keepalive`) mantém essa entrada aberta. Para
#'    encerrar, basta finalizar o `sleep`: o `duckdb` recebe fim de entrada e fecha o banco
#'    de forma limpa (checkpoint), sem `kill` no motor.
#' 1. O token fica em `quack_token.sql` (permissão 600), lido com `.read`, para não aparecer
#'    na lista de processos (`ps`).
#' 1. Os servidores escutam somente em `localhost` (HTTP sem TLS), pois os clientes rodam no
#'    próprio servidor.
#' 1. A base nativa fica em `/soft/bdq/data/ufrgs/gpc.duckdb/analytics.duckdb`; temporários,
#'    logs e token ficam em `/opt/hpc/duckdb/data`, fora da pasta da versão.
#'    O formato de armazenamento do DuckDB 2.0 não é lido por versões 1.x.
#'
#' ### Orçamento de memória (1,4 TB)
#'
#' | Processo | `memory_limit` |
#' | :--- | :--- |
#' | servidor `qk` | 384 GB |
#' | servidor `im` | 640 GB |
#' | sessões R (`duckdb_config_session_olap.sql`) | 192 GB |
#'
#' O restante fica para o sistema, o cache de páginas e os buffers do OraDuck, que não
#' entram no `memory_limit`.
#'
#' @references
#' - DuckDB, Quack Remote Protocol: https://duckdb.org/docs/2.0/quack/overview
#' - DuckDB, CLI Arguments: https://duckdb.org/docs/2.0/clients/cli/arguments
#' - DuckDB, Memory Management: https://duckdb.org/docs/2.0/operations_manual/limits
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

# Configuracao comum dos servidores
server_sql="/opt/hpc/duckdb/config/duckdb_config_server_quack.sql"

# Pasta de temporarios, logs e token dos servidores
data_dir="/opt/hpc/duckdb/data"

# Base nativa do DuckDB servida pelo servidor qk
qk_db="/soft/bdq/data/ufrgs/gpc.duckdb/analytics.duckdb"

# Porta do servidor da base nativa (prefixo qk)
qk_port="9494"

# Porta do servidor da base em memoria (prefixo im)
im_port="9496"

# Limite de memoria do servidor qk
qk_memory="384GB"

# Limite de memoria do servidor im
im_memory="640GB"

# Confere se cada caminho informado existe
for path in "${duckdb_bin}" "${server_sql}"; do [ -e "${path}" ] && echo "OK: ${path}" || echo "ERRO: ${path}"; done

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# PREPARACAO (UMA VEZ)
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Cria as pastas de dados e temporarios dos dois servidores
mkdir -p "${data_dir}/tmp_qk" "${data_dir}/tmp_im" && chmod 2770 "${data_dir}" && echo "Pastas OK"

# Gera o token e grava o comando de criacao do segredo (somente se ainda nao existir)
[ -e "${data_dir}/quack_token.sql" ] && echo "Token ja existe" || { quack_token=$(head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n'); printf "CREATE OR REPLACE SECRET quack_hpc (TYPE quack, TOKEN '%s');\n" "${quack_token}" > "${data_dir}/quack_token.sql" && chmod 600 "${data_dir}/quack_token.sql" && echo "Token gerado em ${data_dir}/quack_token.sql"; }

# Mostra o token, para criar o segredo persistente nos clientes (ver duckdb_config_session_olap.sql)
grep -o "TOKEN '[0-9a-f]*'" "${data_dir}/quack_token.sql"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# INICIO
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Inicia o servidor da base nativa (qk) em segundo plano
nohup bash -c "exec -a duckdb_qk_keepalive sleep infinity | '${duckdb_bin}' -unsigned -init '${server_sql}' -cmd \"SET memory_limit = '${qk_memory}'\" -cmd \"SET temp_directory = '${data_dir}/tmp_qk'\" -cmd \".read ${data_dir}/quack_token.sql\" -cmd \"CALL quack_serve('quack:localhost:${qk_port}', secret = 'quack_hpc')\" '${qk_db}'" > "${data_dir}/qk.log" 2>&1 &

# Inicia o servidor da base em memoria (im) em segundo plano
nohup bash -c "exec -a duckdb_im_keepalive sleep infinity | '${duckdb_bin}' -unsigned -init '${server_sql}' -cmd \"SET memory_limit = '${im_memory}'\" -cmd \"SET temp_directory = '${data_dir}/tmp_im'\" -cmd \".read ${data_dir}/quack_token.sql\" -cmd \"CALL quack_serve('quack:localhost:${im_port}', secret = 'quack_hpc')\"" > "${data_dir}/im.log" 2>&1 &

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# STATUS
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Lista as portas em escuta dos servidores
ss -ltnp | grep -E ":(${qk_port}|${im_port})\b" || echo "ERRO: nenhum servidor em escuta; ver ${data_dir}/qk.log e ${data_dir}/im.log"

# Mostra o final dos logs dos servidores
tail -5 "${data_dir}/qk.log" "${data_dir}/im.log"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# PARADA
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Encerra o servidor qk de forma limpa (fim da entrada padrao)
pkill -f duckdb_qk_keepalive && echo "qk encerrado" || echo "qk nao estava ativo"

# Encerra o servidor im (os dados em memoria sao perdidos)
pkill -f duckdb_im_keepalive && echo "im encerrado" || echo "im nao estava ativo"

## end
