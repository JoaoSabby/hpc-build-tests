/*
#' @title Configuração comum dos servidores Quack do DuckDB
#'
#' @description
#' Configura a sessão de um processo `duckdb` que atua como servidor Quack no HPC. É lido
#' pelo executável com `-init` antes dos comandos específicos de cada servidor, enviados
#' por `duckdb_quack_servers.sh` (limite de memória, pasta temporária, token e porta).
#'
#' @details
#' ### Servidores que usam este arquivo
#'
#' | Prefixo no cliente | Porta | Banco servido |
#' | :--- | :--- | :--- |
#' | `qk` | 9494 | arquivo nativo `qk.duckdb` |
#' | `im` | 9496 | banco em memória (`:memory:`) |
#'
#' ### Decisões
#'
#' 1. `threads = 48`: somente núcleos físicos dos dois soquetes Xeon Platinum 8260.
#' 1. `pin_threads = 'off'`: com 96 threads lógicas, o padrão `auto` fixaria as threads em
#'    núcleos; com dois servidores e as sessões R na mesma máquina, todos disputariam os
#'    mesmos núcleos.
#' 1. `preserve_insertion_order = false`: libera paralelismo e reduz memória em cargas
#'    OLAP; use `ORDER BY` quando a ordem importar.
#' 1. `autoinstall_known_extensions = false`: o servidor não tenta baixar extensões da
#'    internet; `quack`, `parquet`, `json`, `excel`, `fts` e `encodings` já estão ligadas
#'    ao executável; as demais extensões oficiais assinadas ficam em `extension_directory`
#'    (`/opt/hpc/duckdb/latest/extensions/community`) e carregam com `LOAD <nome>`.
#'
#' @references
#' - DuckDB, Configuration: https://duckdb.org/docs/2.0/configuration/overview
#' - DuckDB, Quack Remote Protocol: https://duckdb.org/docs/2.0/quack/overview
#' - DuckDB, Performance Guide: https://duckdb.org/docs/2.0/guides/performance/overview
#'
#' @md
#'
#' @author
#' {{< include /docs/authors.qmd >}}
*/

-- Usa somente os nucleos fisicos
SET threads = 48;

-- Desativa a fixacao de threads em nucleos (varios processos DuckDB na mesma maquina)
SET pin_threads = 'off';

-- Libera paralelismo sem preservar a ordem de insercao
SET preserve_insertion_order = false;

-- Impede tentativas de download de extensoes
SET autoinstall_known_extensions = false;

-- Pasta das extensoes oficiais assinadas (demais extensoes carregadas com LOAD <nome>)
SET extension_directory = '/opt/hpc/duckdb/latest/extensions/community';

-- Desativa a barra de progresso (processo sem terminal)
SET enable_progress_bar = false;

-- Carrega a extensao quack (ligada ao executavel)
LOAD quack;
