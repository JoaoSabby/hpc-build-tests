#' @title Encerramento dos servidores Quack do DuckDB no HPC (bases qk e im)
#'
#' @description
#' Encerra de forma limpa os dois servidores Quack iniciados por `duckdb_server_startup.sh`:
#' a base nativa (`qk`, porta 9494) e a base em memória (`im`, porta 9696). Executado linha
#' a linha no terminal bash, sem `sudo`.
#'
#' @details
#' ### Funcionamento
#'
#' 1. Cada servidor é um processo `duckdb` cuja entrada padrão é mantida aberta por um
#'    `sleep infinity` renomeado (`duckdb_qk_keepalive`, `duckdb_im_keepalive`).
#' 1. O script finaliza esses `sleep`; o `duckdb` recebe fim de entrada e fecha a base de
#'    forma limpa (checkpoint), sem sinal de término no motor.
#' 1. Aguarda até 120 s o fim dos processos `duckdb` e confere que as portas foram
#'    liberadas.
#' 1. Os dados da base em memória (`im`) são perdidos no encerramento.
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

# Porta do servidor da base nativa (prefixo qk)
v_id_port_qk="${HPC_DUCKDB_QK_PORT}"

# Porta do servidor da base em memoria (prefixo im)
v_id_port_im="${HPC_DUCKDB_IM_PORT}"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# ENCERRAMENTO
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Encerra o servidor qk (fim da entrada padrao fecha a base de forma limpa)
pkill -f duckdb_qk_keepalive && echo "qk: encerramento solicitado" || echo "qk nao estava ativo"

# Encerra o servidor im (os dados em memoria sao perdidos)
pkill -f duckdb_im_keepalive && echo "im: encerramento solicitado" || echo "im nao estava ativo"

# Aguarda ate 120 s o fim dos processos duckdb dos servidores (checkpoint)
timeout 120 bash -c "while pgrep -f '[u]nsigned -init' > /dev/null; do sleep 1; done" && echo "Processos duckdb finalizados" || echo "ERRO: processo duckdb ainda ativo; ver pgrep -af duckdb"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# VERIFICACAO
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Confere que as portas foram liberadas
ss -ltn | grep -E ":(${v_id_port_qk}|${v_id_port_im})\b" && echo "ERRO: porta ainda em escuta" || echo "Portas ${v_id_port_qk} e ${v_id_port_im} liberadas"

## end
