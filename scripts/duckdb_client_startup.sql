/*
#' @title Configuração da sessão cliente do DuckDB (R, Python, DBeaver e outros)
#'
#' @description
#' Configura a sessão DuckDB aberta por um cliente no HPC (R, Python, Julia, DBeaver),
#' carrega as extensões do cliente e anexa as quatro bases dos projetos: `qk` (base nativa
#' no servidor Quack da porta 9494), `im` (base em memória no servidor Quack da porta
#' 9696), `ora` (Oracle pela extensão `oracle`) e `ora_bulk` (Oracle pela extensão
#' `oraduck`, com leitura paralela e carga em direct path).
#'
#' @details
#' ### Uso
#'
#' Duas opções só são aceitas na criação da base e ficam na conexão, não neste arquivo:
#' `allow_unsigned_extensions = true` (extensões compiladas no HPC) e `temp_directory`
#' (dentro de `$TMPDIR`). No R:
#'
#' ```r
#' con <- DBI::dbConnect(duckdb::duckdb(config = list(
#'   allow_unsigned_extensions = "true",
#'   temp_directory = file.path(tempdir(), "duckdb")
#' )))
#' DBI::dbExecute(con, paste(readLines(sql_file), collapse = "\n"))
#' ```
#'
#' No DBeaver, as mesmas opções entram como propriedades do driver.
#'
#' ### Segredos persistentes (uma vez por usuário)
#'
#' O SQL dos clientes (R, Python, DBeaver) não lê variáveis de ambiente; por isso o token
#' Quack e as credenciais Oracle ficam em segredos persistentes, criados uma vez por
#' usuário em uma sessão já configurada por este script (as extensões precisam estar
#' carregadas). O DuckDB os grava em `~/.duckdb/stored_secrets`, legíveis só pelo usuário.
#'
#' ```sql
#' CREATE PERSISTENT SECRET quack_hpc (TYPE quack, TOKEN '<DUCKDB_QUACK_TOKEN>',
#'     SCOPE 'quack:localhost');
#' CREATE PERSISTENT SECRET ora_secret (TYPE oracle, user '<usuario>',
#'     password '<senha>', connectString 'BDQDBD');
#' CREATE PERSISTENT SECRET ora_bulk_secret (TYPE oraduck, USER '<usuario>',
#'     PASSWORD '<senha>', DSN 'BDQDBD');
#' ```
#'
#' ### Requisitos do processo cliente
#'
#' 1. Pacote `duckdb` da linguagem na mesma versão do motor em `/opt/hpc/duckdb/latest`
#'    (`SELECT version()`); extensões C++ só carregam na versão exata.
#' 1. `TNS_ADMIN=/opt/hpc/oracle` e Oracle Instant Client em `LD_LIBRARY_PATH`. O alias
#'    `BDQDBD` vem do `tnsnames.ora`; o `sqlnet.ora` só resolve nomes pelo `tnsnames.ora`.
#' 1. Servidores Quack ativos (`duckdb_server_startup.sh`).
#'
#' ### Base padrão
#'
#' Um nome sem prefixo usa a base em memória local do próprio cliente (`memory`), não `qk`
#' nem `im`. Tabelas temporárias e resultados intermediários ficam nela. Para trabalhar
#' sem prefixo na base nativa, executar `USE qk;` (linha comentada no fim do arquivo).
#'
#' ### Configurações explícitas
#'
#' Todas as configurações do DuckDB v2.0.1 que podem ser alteradas em sessão são
#' declaradas, inclusive as que mantêm o valor padrão, para que uma mudança de padrão em
#' versão futura não altere o comportamento sem aviso. Cada linha informa o padrão e,
#' quando difere, o motivo do ajuste. Ficam de fora:
#'
#' 1. Só aceitas na abertura da base: `access_mode`, `allow_unsigned_extensions`,
#'    `allow_community_extensions`, `enable_external_access`, `custom_user_agent`,
#'    `disable_database_invalidation`, `extension_repository_directory`.
#' 1. Somente leitura ou próprias do cliente: `standard_vector_size`, `duckdb_api`,
#'    `active_grammar_extensions`, `current_dialect`, `logging_sink`, `enable_logging`,
#'    `enable_profiling` (padrão nulo não aceito em `SET`).
#' 1. Calculadas a partir da máquina: `async_threads`, `http_client_pool_capacity`,
#'    `write_buffer_row_group_memory_limit`.
#' 1. Caminhos e credenciais do usuário: `home_directory`, `secret_directory`,
#'    `extension_directories`, `file_search_path`, `schema`, `search_path`, `user`,
#'    `username`, `password`, `http_proxy`, `http_proxy_username`, `http_proxy_password`.
#' 1. Sinônimos ou obsoletas: `max_memory`, `worker_threads`, `null_order`,
#'    `wal_autocheckpoint`, `streaming_buffer_size`, `profile_output`,
#'    `prefetch_all_parquet_files`, `scalar_subquery_error_on_multiple_rows`,
#'    `debug_checkpoint_scan_sleep_ms`.
#' 1. Definida na conexão: `temp_directory` (dentro de `$TMPDIR`).
#'
#' A `icu` é carregada antes das configurações, pois `Calendar` e `TimeZone`
#' dependem dela.
#'
#' ### Decisões de desempenho
#'
#' 1. `memory_limit = '16%'` da RAM por sessão cliente; servidores com `32%` (`qk`) e
#'    `64%` (`im`).
#' 1. As demais extensões ficam carregadas nos servidores (`duckdb_server_startup.sql`),
#'    onde rodam as consultas enviadas a `qk` e `im`; o cliente carrega só o necessário.
#' 1. `ora_bulk` com `SESSIONS 16`: leitura paralela por ROWID; o padrão abriria uma sessão
#'    Oracle por thread (48). `SPLIT` e `SNAPSHOT` em `auto` (extents com SCN único).
#' 1. `ora`: até 16 conexões em cache, com envio de filtros `WHERE` ao Oracle.
#' 1. Carga no Oracle por `COPY ... (FORMAT oraduck, CONNECTION 'ora_bulk_secret')`; os
#'    escritores seguem `SET threads` e `STREAM_SIZE` (padrão 4 MiB por sessão).
#' 1. Consultas pesadas em uma única base remota rendem mais executadas no servidor:
#'    `FROM qk.query('SELECT ...')`; junções entre `qk`, `im` e `ora` rodam no cliente.
#'
#' @references
#' - DuckDB, Configuration: https://duckdb.org/docs/2.0/configuration/overview
#' - DuckDB, Quack Remote Protocol: https://duckdb.org/docs/2.0/quack/overview
#' - DuckDB, Secrets Manager: https://duckdb.org/docs/2.0/configuration/secrets_manager
#' - OraDuck: https://github.com/hugues31/oraduck
#' - duckdb-oracle: https://github.com/rinie/duckdb-oracle
#'
#' @md
#'
#' @author
#' {{< include /docs/authors.qmd >}}
*/

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- EXTENSOES
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Fusos horarios e calendarios (carregada antes das configuracoes Calendar e TimeZone)
LOAD '/opt/hpc/duckdb/latest/extensions/icu/icu.duckdb_extension';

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
-- RECURSOS
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Threads de trabalho do processo (padrao: nucleos logicos do sistema; ajustado: nucleos fisicos)
SET threads = 48;

-- Threads externas que tambem executam tarefas do DuckDB (padrao: 1)
SET external_threads = 1;

-- Limite de memoria do processo (aceita percentual da RAM) (padrao: 80% da RAM; ajustado: fatia das sessoes cliente na RAM)
SET memory_limit = '16%';

-- Limite de memoria por conexao para intermediarios (ordenacao, hash); NULL = sem limite proprio (padrao: NULL)
SET operator_memory_limit = NULL;

-- Fixacao de threads em nucleos (auto, on, off) (padrao: auto; ajustado: varios processos DuckDB na mesma maquina)
SET pin_threads = 'off';

-- Threads de segundo plano do alocador (padrao: false)
SET allocator_background_threads = false;

-- Pico de alocacao a partir do qual o alocador devolve memoria ao fim de uma tarefa (padrao: 134217728B)
SET allocator_flush_threshold = '134217728B';

-- Desalocacao em lote a partir da qual o alocador devolve memoria (padrao: 512.0 MiB)
SET allocator_bulk_deallocation_flush_threshold = '512.0 MiB';

-- Memoria fisica reservada uma unica vez para o alocador de blocos (padrao: 0 bytes)
SET block_allocator_memory = '0 bytes';

-- Limite de temporarios em disco (padrao: 90% of available disk space)
SET max_temp_directory_size = '90% of available disk space';

-- Criptografia dos temporarios (so com base criptografada) (padrao: false)
SET temp_file_encryption = false;

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- EXECUCAO
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Preservacao da ordem de insercao nos resultados (padrao: true; ajustado: mais paralelismo e menos memoria; usar ORDER BY quando a ordem importar)
SET preserve_insertion_order = false;

-- Processamento parcial de tarefas antes de reagendar (justica entre consultas) (padrao: false)
SET scheduler_process_partial = false;

-- Tarefas de leitura antecipadas antes da decodificacao (-1 = automatico) (padrao: -1)
SET read_ahead_depth = -1;

-- Tempo maximo por consulta em milissegundos (0 = sem limite) (padrao: 0)
SET max_execution_time = 0;

-- Bytes que um resultado em streaming guarda em buffer (padrao: 10.0 MiB)
SET max_streaming_buffer_size = '10.0 MiB';

-- Linhas maximas de LIMIT/SAMPLE para materializacao tardia (padrao: 50)
SET late_materialization_max_rows = 50;

-- Profundidade maxima de expressoes no parser (padrao: 1000)
SET max_expression_depth = 1000;

-- Comportamento IEEE 754 em ponto flutuante (NaN/Inf em vez de erro) (padrao: true)
SET ieee_floating_point_ops = true;

-- Operador / como divisao inteira (padrao: false)
SET integer_division = false;

-- Permite ORDER BY por literal nao inteiro (padrao: false)
SET order_by_non_integer_literal = false;

-- Inicio imediato da transacao no BEGIN (padrao: false)
SET immediate_transaction_mode = false;

-- Erros que invalidam a transacao (padrao: ALL_ERRORS_INVALIDATE_TRANSACTION)
SET default_transaction_invalidation_policy = 'ALL_ERRORS_INVALIDATE_TRANSACTION';

-- Excecoes que invalidam a base na transacao corrente (padrao: STANDARD_POLICY)
SET current_transaction_invalidation_policy = 'STANDARD_POLICY';

-- Avisos tratados como erros (padrao: false)
SET warnings_as_errors = false;

-- Mensagens de erro em JSON (padrao: false)
SET errors_as_json = false;

-- Esquemas varridos para sugerir nomes em erros de catalogo (padrao: 100)
SET catalog_error_max_schemas = 100;

-- Resolucao de SHOW com identificador simples (padrao: AUTO)
SET show_behavior = 'AUTO';

-- Caixa dos identificadores sem aspas (padrao: preserve_case)
SET preserve_identifier_case = 'preserve_case';

-- Compatibilidade de dialeto SQL (padrao: NONE)
SET dialect_compatibility_mode = 'NONE';

-- Desativa conversao de TIMESTAMP para TIMESTAMPTZ (padrao: false)
SET disable_timestamptz_casts = false;

-- Posicao dos NULL quando nao informada (padrao: NULLS_LAST)
SET default_null_order = 'NULLS_LAST';

-- Ordem padrao quando nao informada (padrao: ASCENDING)
SET default_order = 'ASCENDING';

-- Collation padrao (vazio = binaria) (padrao: vazio)
SET default_collation = '';

-- Calendario das funcoes de data (ICU) (padrao: gregorian)
SET Calendar = 'gregorian';

-- Fuso horario das sessoes (ICU) (padrao: fuso do sistema; ajustado: fuso do projeto)
SET TimeZone = 'America/Sao_Paulo';

-- Maximo de colunas em PIVOT (padrao: 100000)
SET pivot_limit = 100000;

-- Limite para o PIVOT trocar agregacao filtrada por operador dedicado (padrao: 20)
SET pivot_filter_threshold = 20;

-- Dependencias de MACRO sobre os objetos referenciados (padrao: false)
SET enable_macro_dependencies = false;

-- Dependencias de VIEW sobre os objetos referenciados (padrao: false)
SET enable_view_dependencies = false;

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- OTIMIZADOR
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Otimizador de consultas (padrao: true)
SET enable_optimizer = true;

-- Otimizadores desativados (vazio = todos ativos) (padrao: vazio)
SET disabled_optimizers = '';

-- Tabelas numa juncao a partir das quais a ordem e aproximada (padrao: 12)
SET approximate_join_order_threshold = 12;

-- Limite (bits) para usar tabela hash perfeita (padrao: 12)
SET perfect_ht_threshold = 12;

-- Linhas maximas para juncao por laco aninhado (padrao: 5)
SET nested_loop_join_threshold = 5;

-- Linhas maximas para merge join (padrao: 1000)
SET merge_join_threshold = 1000;

-- Linhas maximas a esquerda para ASOF por laco aninhado (padrao: 64)
SET asof_loop_join_threshold = 64;

-- Forca range join com predicados mistos (padrao: false)
SET prefer_range_joins = false;

-- Filtros OR gerados dinamicamente a partir de hash join (padrao: 50)
SET dynamic_or_filter_threshold = 50;

-- Linhas acumuladas antes de ordenar em agregacoes ordenadas (padrao: 262144)
SET ordered_aggregate_threshold = 262144;

-- Contagem base para escolher varredura por indice (padrao: 2048)
SET index_scan_max_count = 2048;

-- Percentual para escolher varredura por indice (padrao: 0.001)
SET index_scan_percentage = 0.001;

-- Vetores FSST comprimidos para descompressao tardia (padrao: false)
SET enable_fsst_vectors = false;

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- ARMAZENAMENTO E COMPRESSAO
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Tamanho do WAL que dispara checkpoint automatico (padrao: 16.0 MiB)
SET checkpoint_threshold = '16.0 MiB';

-- Entradas no WAL que disparam checkpoint (0 = desativado) (padrao: 0)
SET wal_autocheckpoint_entries = 0;

-- Escrita estimada a partir da qual grava direto no checkpoint, sem WAL (padrao: 100000)
SET auto_checkpoint_skip_wal_threshold = 100000;

-- Checkpoint ao desanexar uma base (padrao: DEFAULT)
SET checkpoint_on_detach = 'DEFAULT';

-- Gravacao otimista em disco de inserts grandes antes do commit (padrao: true)
SET enable_optimistic_write = true;

-- Sincronizacao com o disco (STANDARD, NONE, FULL) (padrao: STANDARD)
SET fsync_mode = 'STANDARD';

-- Tarefas de vacuum por checkpoint (padrao: 100)
SET max_vacuum_tasks = 100;

-- Tamanho de bloco de bases novas (padrao: 262144)
SET default_block_size = 262144;

-- Versao de formato gravada no checkpoint (padrao: latest)
SET storage_compatibility_version = 'latest';

-- Memoria inicial do primeiro segmento transitorio de coluna (padrao: 2048)
SET initial_column_segment_size = 2048;

-- Metodo de compressao forcado (auto = escolha por segmento) (padrao: auto)
SET force_compression = 'auto';

-- Metodos de compressao desativados (vazio = todos ativos) (padrao: vazio)
SET disabled_compression_methods = '';

-- Tamanho medio de texto a partir do qual usa ZSTD (padrao: 4096)
SET zstd_min_string_length = 4096;

-- Row groups em buffer na carga em lote antes de gravar (padrao: 5)
SET write_buffer_row_group_count = 5;

-- Linhas por thread antes de gravar em PARTITION_BY (padrao: 524288)
SET partitioned_write_flush_threshold = 524288;

-- Arquivos abertos em PARTITION_BY antes de gravar (padrao: 100)
SET partitioned_write_max_open_files = 100;

-- Pre-busca de blocos de armazenamento (padrao: REMOTE_ONLY)
SET storage_block_prefetch = 'REMOTE_ONLY';

-- Row group minimo para decompor GEOMETRY (padrao: 30000)
SET geometry_minimum_shredding_size = 30000;

-- Row group minimo para decompor VARIANT (padrao: 30000)
SET variant_minimum_shredding_size = 30000;

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- ARQUIVOS EXTERNOS E CACHE
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Cache em memoria de arquivos externos (padrao: true)
SET enable_external_file_cache = true;

-- Cache tambem de arquivos locais (padrao: false)
SET cache_local_files = false;

-- Bloco maximo do cache para arquivos locais (padrao: 16384)
SET external_file_cache_local_max_block_size = 16384;

-- Bloco maximo do cache para arquivos remotos (padrao: 2097152)
SET external_file_cache_remote_max_block_size = 2097152;

-- Bloco minimo de leitura de arquivos remotos (padrao: 4096)
SET external_file_cache_remote_min_block_size = 4096;

-- Dimensionamento das leituras do cache (padrao: AUTO)
SET external_file_cache_request_sizing = 'AUTO';

-- Blocos remotos despejados vao para os temporarios (padrao: false)
SET external_file_cache_spill = false;

-- Validacao das entradas do cache (padrao: VALIDATE_ALL)
SET validate_external_file_cache = 'VALIDATE_ALL';

-- Cache global de metadados HTTP (padrao: false)
SET enable_http_metadata_cache = false;

-- Cota de novas tentativas recusa requisicoes limitadas (429/503) (padrao: true)
SET http_retry_quota_throttled = true;

-- Espera base entre novas tentativas limitadas (padrao: 0)
SET http_retry_throttled_wait_ms = 0;

-- Oculta valores de cabecalhos HTTP nos logs (padrao: true)
SET redact_http_logs = true;

-- Sistemas de arquivos desativados (padrao: vazio)
SET disabled_filesystems = '';

-- Pastas sempre permitidas (padrao: [])
SET allowed_directories = '[]';

-- Arquivos sempre permitidos (padrao: [])
SET allowed_paths = '[]';

-- Ignora CRS desconhecido em dados geograficos (padrao: false)
SET ignore_unknown_crs = false;

-- Formato de GEOMETRY em JSON (padrao: wkt)
SET json_geometry_format = 'wkt';

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- PARQUET
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Le colunas binarias do Parquet como texto (padrao: false)
SET binary_as_string = false;

-- Assume NaN fora de min/max em FLOAT/DOUBLE sem nan_count (padrao: false)
SET parquet_can_have_nan = false;

-- Desativa a pre-busca do Parquet (padrao: false)
SET disable_parquet_prefetching = false;

-- Cache de metadados de arquivos Parquet relidos (padrao: false)
SET parquet_metadata_cache = false;

-- Distancia em bytes para agrupar leituras antecipadas (NULL = automatico) (padrao: NULL)
SET parquet_prefetch_column_gap = NULL;

-- Usa o indice de paginas do Parquet para pular paginas (padrao: true)
SET parquet_use_page_index = true;

-- Converte GeoParquet quando a extensao spatial esta presente (padrao: true)
SET enable_geoparquet_conversion = true;

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- ARROW
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Buffers grandes (64 bits) na exportacao Arrow (padrao: false)
SET arrow_large_buffer_size = false;

-- Exportacao Arrow sem perda de tipos sem equivalente (padrao: false)
SET arrow_lossless_conversion = false;

-- ListView para colunas LIST na exportacao Arrow (padrao: false)
SET arrow_output_list_view = false;

-- Versao do formato Arrow exportado (padrao: 1.0)
SET arrow_output_version = '1.0';

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- EXTENSOES E SEGURANCA
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Instalacao automatica de extensoes conhecidas (padrao: true; ajustado: servidor sem acesso a internet)
SET autoinstall_known_extensions = false;

-- Carga automatica de extensoes conhecidas (padrao: true)
SET autoload_known_extensions = true;

-- Repositorio da instalacao automatica (vazio = padrao) (padrao: vazio)
SET autoinstall_extension_repository = '';

-- Repositorio de extensoes (vazio = padrao) (padrao: vazio)
SET custom_extension_repository = '';

-- Repositorios de extensoes permitidos (padrao: hosts)
SET allow_extension_repositories = 'hosts';

-- Aceita extensoes com metadados incompativeis (padrao: false)
SET allow_extensions_metadata_mismatch = false;

-- Extensoes podem substituir o parser (padrao: DEFAULT)
SET allow_parser_override_extension = 'DEFAULT';

-- Permite segredos persistentes (padrao: true)
SET allow_persistent_secrets = true;

-- Permite exibir segredos sem mascara (padrao: false)
SET allow_unredacted_secrets = false;

-- Armazenamento padrao de segredos (padrao: local_file)
SET default_secret_storage = 'local_file';

-- Configuracoes sempre alteraveis com lock_configuration (padrao: [])
SET allowed_configs = '[]';

-- Trava das configuracoes (padrao: false)
SET lock_configuration = false;

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- LOG E PERFIL
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Barra de progresso (padrao: false)
SET enable_progress_bar = false;

-- Impressao da barra de progresso (padrao: true)
SET enable_progress_bar_print = true;

-- Tempo de consulta antes de exibir a barra (ms) (padrao: 2000)
SET progress_bar_time = 2000;

-- Saida do EXPLAIN (padrao: PHYSICAL_ONLY)
SET explain_output = 'PHYSICAL_ONLY';

-- Consultas cobertas pelo profiling (padrao: SELECT)
SET profiling_coverage = 'SELECT';

-- Arquivo de saida do profiling (vazio = terminal) (padrao: vazio)
SET profiling_output = '';

-- Parametros do renderizador do profiling (padrao: {})
SET profiling_renderer_settings = '{}';

-- Metricas coletadas pelo profiling (padrao: [*])
SET tracked_metrics = '[*]';

-- Severidade minima registrada no log (padrao: WARNING)
SET logging_level = 'WARNING';

-- Tipos de mensagem registrados no log (padrao: LEVEL_ONLY)
SET logging_mode = 'LEVEL_ONLY';

-- Tipos de log habilitados (padrao: vazio)
SET enabled_log_types = '';

-- Tipos de log desabilitados (padrao: vazio)
SET disabled_log_types = '';

-- Arquivo de log de consultas (vazio = desativado) (padrao: vazio)
SET log_query_path = '';

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- QUACK
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Buffer por fluxo de resultado no servidor (no maximo um quarto de memory_limit) (padrao: 268435456)
SET quack_server_stream_buffer_bytes = 268435456;

-- Conexoes simultaneas aceitas pelo servidor (padrao: 1024)
SET quack_server_max_connections = 1024;

-- Segundos que uma conexao ociosa fica aberta no servidor (padrao: 300)
SET quack_server_keep_alive_timeout = 300;

-- Tamanho alvo de cada lote enviado (padrao: 33554432)
SET quack_target_batch_bytes = 33554432;

-- Bytes pendentes antes de rebalancear os lotes (0 = padrao interno) (padrao: 0)
SET quack_rebalance_buffer_bytes = 0;

-- Linhas devolvidas junto com o PREPARE (padrao: 24576)
SET quack_prepare_inline_rows = 24576;

-- Requisicoes FETCH antecipadas (0 = numero de threads assincronas) (padrao: 0)
SET quack_fetch_read_ahead = 0;

-- Prazo do heartbeat pedido pelos clientes (segundos) (padrao: 60)
SET quack_default_heartbeat_timeout = 60;

-- Suporte a reconexao com cache do ultimo resultado (padrao: false)
SET quack_enable_reconnects = false;

-- Linhas maximas no cache de resultados do servidor (padrao: 100000)
SET quack_cache_max_rows = 100000;

-- Segundos que um resultado ocioso fica no cache (padrao: 3600)
SET quack_result_ttl = 3600;

-- Funcao de autenticacao (token) (padrao: 'quack_check_token')
SET quack_authentication_function = 'quack_check_token';

-- Funcao de autorizacao (padrao: 'quack_nop_authorization')
SET quack_authorization_function = 'quack_nop_authorization';

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- ORACLE
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Conexoes simultaneas da extensao oracle (padrao: 64; ajustado: limita a carga no Oracle)
SET ora_connection_limit = 16;

-- Reutiliza conexoes Oracle entre consultas (padrao: true)
SET ora_connection_cache = true;

-- Envia os filtros WHERE ao Oracle e reduz o volume transferido (padrao: true)
SET ora_experimental_filter_pushdown = true;

-- Oracle pela extensao oracle, com todos os esquemas visiveis ao usuario
ATTACH IF NOT EXISTS '' AS ora (TYPE oracle, SECRET ora_secret, PRIVILEGE_LEVEL 'all');

-- Oracle pela extensao oraduck: 16 sessoes por leitura, divisao e consistencia automaticas
ATTACH IF NOT EXISTS '' AS ora_bulk (TYPE oraduck, SECRET ora_bulk_secret, SESSIONS 16, SPLIT 'auto', SNAPSHOT 'auto');

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- BASES QUACK
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Base nativa do DuckDB no servidor Quack (segredo quack_hpc pelo escopo quack:localhost)
ATTACH IF NOT EXISTS 'quack:localhost:9494' AS qk (TYPE quack);

-- Base em memoria no servidor Quack
ATTACH IF NOT EXISTS 'quack:localhost:9696' AS im (TYPE quack);

-- Base padrao para nomes sem prefixo (opcional; sem esta linha, a base local do cliente)
-- USE qk;
