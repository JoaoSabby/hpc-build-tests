/*
#' @title Configuração da sessão OLAP do DuckDB (cliente R, Python, Julia ou Mojo)
#'
#' @description
#' Configura a sessão DuckDB aberta pela linguagem cliente, carrega as extensões
#' compiladas no HPC e anexa as quatro bases dos projetos: `qk` (base nativa no servidor
#' Quack da porta 9494), `im` (base em memória no servidor Quack da porta 9696), `ora`
#' (Oracle pela extensão `oracle`) e `ora_bulk` (Oracle pela extensão `oraduck`, leitura
#' paralela e carga em direct path).
#'
#' @details
#' ### Uso
#'
#' Três itens vêm do processo cliente, pois o SQL não lê variáveis de ambiente: a aceitação
#' de extensões não assinadas e a pasta temporária (só aceitas na criação da base) e o
#' token Quack (`DUCKDB_QUACK_TOKEN`), passado em uma variável DuckDB que o script apaga
#' depois de criar o segredo. `tempdir()` do R fica dentro de `$TMPDIR` e é exclusivo da
#' sessão:
#'
#' ```r
#' con <- DBI::dbConnect(duckdb::duckdb(config = list(
#'   allow_unsigned_extensions = "true",
#'   temp_directory = file.path(tempdir(), "duckdb")
#' )))
#' DBI::dbExecute(con, paste0("SET VARIABLE quack_token = ",
#'   DBI::dbQuoteString(con, Sys.getenv("DUCKDB_QUACK_TOKEN"))))
#' DBI::dbExecute(con, paste(readLines(sql_file), collapse = "\n"))
#' ```
#'
#' ### Requisitos do processo cliente
#'
#' 1. Pacote `duckdb` da linguagem na mesma versão do motor em `/opt/hpc/duckdb/latest`
#'    (`SELECT version()`); extensões C++ só carregam na versão exata.
#' 1. `TNS_ADMIN=/opt/hpc/oracle` e o Oracle Instant Client (19 ou superior) em
#'    `LD_LIBRARY_PATH`, definidos antes de iniciar o processo.
#' 1. `DUCKDB_QUACK_TOKEN` definida (a partir de `/opt/hpc/oracle/secrets.env`).
#' 1. Servidores Quack ativos (`duckdb_server_startup.sh`).
#' 1. Segredos Oracle persistentes criados uma vez por usuário (ver abaixo).
#'
#' ### Segredos Oracle persistentes (uma vez por usuário)
#'
#' Credenciais não ficam neste arquivo. Cada usuário cria, uma única vez, em uma sessão já
#' configurada por este script, os dois segredos abaixo. O DuckDB os grava em
#' `~/.duckdb/stored_secrets`, sem criptografia, legíveis somente pelo usuário.
#'
#' ```sql
#' CREATE PERSISTENT SECRET ora_secret (TYPE oracle, user '<usuario>', password '<senha>',
#'     connectString 'BDQDBD');
#' CREATE PERSISTENT SECRET ora_bulk_secret (TYPE oraduck, USER '<usuario>',
#'     PASSWORD '<senha>', DSN 'BDQDBD');
#' ```
#'
#' O alias `BDQDBD` é resolvido pelo `tnsnames.ora` de `TNS_ADMIN`; o `sqlnet.ora` atual
#' usa `NAMES.DIRECTORY_PATH = (TNSNAMES)`, que não aceita Easy Connect (`host:porta/serviço`).
#'
#' ### Decisões
#'
#' 1. Extensões carregadas pelo caminho em `/opt/hpc/duckdb/latest/extensions`, na ordem
#'    de prioridade: `quack`, `oracle`, `oraduck`, `parquet`, `json` e `excel`. `fts` e
#'    `encodings` estão instaladas e ficam comentadas.
#' 1. `pin_threads = 'off'`: servidores Quack e sessões R dividem a mesma máquina.
#' 1. `memory_limit = '256GB'`: fatia das sessões R no orçamento de 1,6 TB (ver
#'    `duckdb_server_startup.sh`).
#' 1. `SESSIONS 16` em `ora_bulk` e `ora_connection_limit = 16`: limita as sessões Oracle
#'    abertas por consulta; o OraDuck abriria uma sessão por thread (48). A gravação com
#'    `COPY ... (FORMAT ORADUCK)` segue `SET threads`.
#' 1. As demais extensões oficiais (`httpfs`, `lance`, `vortex`, `zipfs`, `pdf`, `ml` etc.),
#'    instaladas por `install_duckdb_extensions_hpc.sh`, ficam no mesmo padrão e carregam
#'    pelo caminho, como as compiladas.
#' 1. `ATTACH IF NOT EXISTS`: o script pode ser executado de novo na mesma conexão.
#' 1. Consultas pesadas em uma única base remota rendem mais quando executadas no
#'    servidor, por exemplo `FROM qk.query('SELECT ...')`; junções entre `qk`, `im` e
#'    `ora` são executadas no processo cliente.
#'
#' @references
#' - DuckDB, Configuration: https://duckdb.org/docs/2.0/configuration/overview
#' - DuckDB, Quack Remote Protocol: https://duckdb.org/docs/2.0/quack/overview
#' - DuckDB, Secrets Manager: https://duckdb.org/docs/2.0/configuration/secrets_manager
#' - OraDuck: https://github.com/hugues31/oraduck
#' - duckdb-oracle: https://github.com/rinie/duckdb-oracle
#' - Oracle Database 19c, Parameters for sqlnet.ora:
#'   https://docs.oracle.com/en/database/oracle/oracle-database/19/netrf/parameters-for-the-sqlnet.ora.html
#'
#' @md
#'
#' @author
#' {{< include /docs/authors.qmd >}}
*/

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- SESSAO
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Usa somente os nucleos fisicos
SET threads = 48;

-- Fatia de memoria das sessoes cliente
SET memory_limit = '256GB';

-- Desativa a fixacao de threads em nucleos (varios processos DuckDB na mesma maquina)
SET pin_threads = 'off';

-- Libera paralelismo sem preservar a ordem de insercao
SET preserve_insertion_order = false;

-- Impede tentativas de download de extensoes (servidor sem acesso a internet)
SET autoinstall_known_extensions = false;

-- Desativa a barra de progresso no console do cliente
SET enable_progress_bar = false;

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- EXTENSOES
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Protocolo cliente-servidor Quack
LOAD '/opt/hpc/duckdb/latest/extensions/quack/quack.duckdb_extension';

-- Oracle por ODPI-C (ATTACH com catalogo completo)
LOAD '/opt/hpc/duckdb/latest/extensions/oracle/oracle.duckdb_extension';

-- Oracle por OCI com leitura paralela e carga direct path
LOAD '/opt/hpc/duckdb/latest/extensions/oraduck/oraduck.duckdb_extension';

-- Parquet (embutida no pacote cliente)
LOAD parquet;

-- JSON
LOAD '/opt/hpc/duckdb/latest/extensions/json/json.duckdb_extension';

-- Excel (leitura e escrita de xlsx)
LOAD '/opt/hpc/duckdb/latest/extensions/excel/excel.duckdb_extension';

-- Busca textual (opcional)
-- LOAD '/opt/hpc/duckdb/latest/extensions/fts/fts.duckdb_extension';

-- Codificacoes de texto legadas (opcional)
-- LOAD '/opt/hpc/duckdb/latest/extensions/encodings/encodings.duckdb_extension';

-- Demais extensoes oficiais: mesmo padrao de caminho (exemplo)
-- LOAD '/opt/hpc/duckdb/latest/extensions/httpfs/httpfs.duckdb_extension';

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- ORACLE
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Limita o pool de conexoes da extensao oracle
SET ora_connection_limit = 16;

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- BASES ANEXADAS
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Segredo Quack com o token recebido do processo cliente (escopo dos dois servidores)
CREATE OR REPLACE SECRET quack_hpc (TYPE quack, TOKEN getvariable('quack_token'), SCOPE 'quack:localhost');

-- Apaga a variavel com o token
RESET VARIABLE quack_token;

-- Base nativa do DuckDB no servidor Quack
ATTACH IF NOT EXISTS 'quack:localhost:9494' AS qk (TYPE quack);

-- Base em memoria no servidor Quack
ATTACH IF NOT EXISTS 'quack:localhost:9696' AS im (TYPE quack);

-- Oracle pela extensao oracle, com todos os esquemas visiveis ao usuario
ATTACH IF NOT EXISTS '' AS ora (TYPE oracle, SECRET ora_secret, PRIVILEGE_LEVEL 'all');

-- Oracle pela extensao oraduck (somente leitura no ATTACH; carga por COPY)
ATTACH IF NOT EXISTS '' AS ora_bulk (TYPE oraduck, SECRET ora_bulk_secret, SESSIONS 16);
