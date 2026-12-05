--' @title Configuração da sessão cliente do DuckDB (R, Python, DBeaver e outros)
--'
--' @description
--' Configura a sessão DuckDB aberta por um cliente no HPC (R, Python, Julia, DBeaver),
--' carrega as extensões do cliente e anexa as quatro bases dos projetos: `qk` (base nativa
--' no servidor Quack da porta 9494), `im` (base em memória no servidor Quack da porta
--' 9696), `ora` (Oracle pela extensão `oracle`) e `ora_bulk` (Oracle pela extensão
--' `oraduck`, com leitura paralela e carga em direct path).
--'
--' @details
--' ### Uso
--'
--' Duas opções só são aceitas na criação da base e ficam na conexão, não neste arquivo:
--' `allow_unsigned_extensions = true` (extensões compiladas no HPC) e `temp_directory`
--' (dentro de `$TMPDIR`). No R:
--'
--' ```r
--' con <- DBI::dbConnect(duckdb::duckdb(config = list(
--'   allow_unsigned_extensions = "true",
--'   temp_directory = file.path(tempdir(), "duckdb")
--' )))
--' DBI::dbExecute(con, paste(readLines(sql_file), collapse = "\n"))
--' ```
--'
--' No DBeaver, as mesmas opções entram como propriedades do driver.
--'
--' ### Segredos persistentes (uma vez por usuário)
--'
--' O SQL dos clientes (R, Python, DBeaver) não lê variáveis de ambiente; por isso o token
--' Quack e as credenciais Oracle ficam em segredos persistentes, criados uma vez por
--' usuário em uma sessão já configurada por este script (as extensões precisam estar
--' carregadas). O DuckDB os grava em `~/.duckdb/stored_secrets`, legíveis só pelo usuário.
--'
--' ```sql
--' CREATE PERSISTENT SECRET quack_hpc (TYPE quack, TOKEN '<DUCKDB_QUACK_TOKEN>',
--'     SCOPE 'quack:localhost');
--' CREATE PERSISTENT SECRET ora_secret (TYPE oracle, user '<usuario>',
--'     password '<senha>', connectString 'BDQDBD');
--' CREATE PERSISTENT SECRET ora_bulk_secret (TYPE oraduck, USER '<usuario>',
--'     PASSWORD '<senha>', DSN 'BDQDBD');
--' ```
--'
--' ### Requisitos do processo cliente
--'
--' 1. Pacote `duckdb` da linguagem na mesma versão do motor em `/opt/hpc/duckdb/latest`
--'    (`SELECT version()`); extensões C++ só carregam na versão exata.
--' 1. `TNS_ADMIN=/opt/hpc/oracle` e Oracle Instant Client em `LD_LIBRARY_PATH`. O alias
--'    `BDQDBD` vem do `tnsnames.ora`; o `sqlnet.ora` só resolve nomes pelo `tnsnames.ora`.
--' 1. Servidores Quack ativos (`duckdb_server_startup.sh`).
--'
--' ### Base padrão
--'
--' Um nome sem prefixo usa a base em memória local do próprio cliente (`memory`), não `qk`
--' nem `im`. Tabelas temporárias e resultados intermediários ficam nela. Para trabalhar
--' sem prefixo na base nativa, executar `USE qk;` (linha comentada no fim do arquivo).
--'
--' ### Decisões de desempenho
--'
--' 1. As demais extensões ficam carregadas nos servidores (`duckdb_server_startup.sql`),
--'    onde rodam as consultas enviadas a `qk` e `im`; o cliente carrega só o necessário.
--' 1. `ora_bulk` com `SESSIONS 16`: leitura paralela por ROWID; o padrão abriria uma sessão
--'    Oracle por thread (48). `SPLIT` e `SNAPSHOT` em `auto` (extents com SCN único).
--' 1. `ora`: até 16 conexões em cache, com envio de filtros `WHERE` ao Oracle.
--' 1. Carga no Oracle por `COPY ... (FORMAT oraduck, CONNECTION 'ora_bulk_secret')`; os
--'    escritores seguem `SET threads` e `STREAM_SIZE` (padrão 4 MiB por sessão).
--' 1. Consultas pesadas em uma única base remota rendem mais executadas no servidor:
--'    `FROM qk.query('SELECT ...')`; junções entre `qk`, `im` e `ora` rodam no cliente.
--'
--' @references
--' - DuckDB, Configuration: https://duckdb.org/docs/2.0/configuration/overview
--' - DuckDB, Quack Remote Protocol: https://duckdb.org/docs/2.0/quack/overview
--' - DuckDB, Secrets Manager: https://duckdb.org/docs/2.0/configuration/secrets_manager
--' - OraDuck: https://github.com/hugues31/oraduck
--' - duckdb-oracle: https://github.com/rinie/duckdb-oracle
--'
--' @md
--'
--' @author
--' {{< include /docs/authors.qmd >}}

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- SESSAO
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Usa somente os nucleos fisicos
SET threads = 48;

-- Fatia de memoria das sessoes cliente
SET memory_limit = '256GB';

-- Desativa a fixacao de threads em nucleos (varios processos DuckDB na mesma maquina)
SET pin_threads = 'off';

-- Libera paralelismo sem preservar a ordem de insercao (usar ORDER BY quando a ordem importar)
SET preserve_insertion_order = false;

-- Uniformiza a interpretacao de TIMESTAMPTZ com os servidores
SET TimeZone = 'America/Sao_Paulo';

-- Impede tentativas de download de extensoes (servidor sem acesso a internet)
SET autoinstall_known_extensions = false;

-- Desativa a barra de progresso no console do cliente
SET enable_progress_bar = false;

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- EXTENSOES
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Protocolo cliente-servidor Quack
LOAD '/opt/hpc/duckdb/latest/extensions/quack/quack.duckdb_extension';

-- Oracle por ODPI-C (catalogo completo)
LOAD '/opt/hpc/duckdb/latest/extensions/oracle/oracle.duckdb_extension';

-- Oracle por OCI com leitura paralela e carga direct path
LOAD '/opt/hpc/duckdb/latest/extensions/oraduck/oraduck.duckdb_extension';

-- Parquet (embutida no pacote cliente)
LOAD parquet;

-- JSON
LOAD '/opt/hpc/duckdb/latest/extensions/json/json.duckdb_extension';

-- Excel (leitura e escrita de xlsx)
LOAD '/opt/hpc/duckdb/latest/extensions/excel/excel.duckdb_extension';

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- ORACLE
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Limita o pool de conexoes da extensao oracle
SET ora_connection_limit = 16;

-- Reutiliza conexoes Oracle entre consultas
SET ora_connection_cache = true;

-- Envia os filtros WHERE ao Oracle e reduz o volume transferido
SET ora_experimental_filter_pushdown = true;

-- Oracle pela extensao oracle, com todos os esquemas visiveis ao usuario
ATTACH IF NOT EXISTS '' AS ora (TYPE oracle, SECRET ora_secret, PRIVILEGE_LEVEL 'all');

-- Oracle pela extensao oraduck: 16 sessoes por leitura, divisao e consistencia automaticas
ATTACH IF NOT EXISTS '' AS ora_bulk (TYPE oraduck, SECRET ora_bulk_secret, SESSIONS 16, SPLIT 'auto', SNAPSHOT 'auto');

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- QUACK
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Base nativa do DuckDB no servidor Quack (segredo quack_hpc pelo escopo quack:localhost)
ATTACH IF NOT EXISTS 'quack:localhost:9494' AS qk (TYPE quack);

-- Base em memoria no servidor Quack
ATTACH IF NOT EXISTS 'quack:localhost:9696' AS im (TYPE quack);

-- Base padrao para nomes sem prefixo (opcional; sem esta linha, a base local do cliente)
-- USE qk;
