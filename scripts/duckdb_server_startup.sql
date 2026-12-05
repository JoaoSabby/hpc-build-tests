/*
#' @title Configuração dos servidores Quack do DuckDB (bases qk e im)
#'
#' @description
#' Configura a sessão de cada processo `duckdb` que publica uma base pelo protocolo Quack
#' no HPC: a base nativa (`qk`, porta 9494) e a base em memória (`im`, porta 9696). Define
#' recursos, temporários e cache e carrega todas as extensões instaladas, pois as consultas
#' enviadas pelos clientes às bases `qk` e `im` são executadas neste processo.
#'
#' @details
#' ### Uso
#'
#' Lido por `duckdb_server_startup.sh` com `-init`, antes de `quack_serve`. O executável
#' é iniciado com `-unsigned`. Variáveis de ambiente lidas com `getenv` (função do
#' executável `duckdb`), definidas a partir de `duckdb_config.sh`:
#'
#' | Variável | Conteúdo |
#' | :--- | :--- |
#' | `DUCKDB_THREADS_LIMIT` | threads do processo (`HPC_DUCKDB_THREADS_LIMIT`) |
#' | `DUCKDB_MEMORY_LIMIT` | memória do processo em percentual da RAM (`32%` em `qk`, `64%` em `im`) |
#' | `TMPDIR` | raiz dos temporários; cada processo usa uma subpasta própria (`uuid`) |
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
#'
#' ### Base padrão
#'
#' Neste processo, um nome sem prefixo usa a base aberta pelo servidor: o arquivo
#' `analytics.duckdb` no servidor `qk` e a base em memória no servidor `im`. Os prefixos
#' `qk` e `im` existem somente nos clientes, definidos no `ATTACH`.
#'
#' ### Decisões
#'
#' 1. `pin_threads = 'off'`: dois servidores e as sessões cliente dividem a máquina; com
#'    96 threads lógicas o padrão `auto` fixaria todos nos mesmos núcleos.
#' 1. `max_temp_directory_size = '45GB'`: os dois servidores dividem o tmpfs de 100 GB.
#' 1. `checkpoint_threshold = '256MiB'`: agrupa mais alterações no WAL em cargas mensais.
#' 1. `quack_server_stream_buffer_bytes = 1 GiB` por fluxo (padrão 256 MiB): resultados
#'    grandes em `localhost`; o limite da extensão é um quarto de `memory_limit`.
#' 1. Extensões não carregadas: `oracle`, `oraduck`, `oracle_scanner` e `orkidea` (o
#'    acesso ao Oracle fica nos clientes), `ui` (interface baixada da internet) e
#'    `autocomplete` e `fuzzycomplete` (autocompletar do terminal interativo) e
#'    `lance_conversion` (registra a mesma função `COPY ... (FORMAT lance)` da `lance`).
#'
#' @references
#' - DuckDB, Configuration: https://duckdb.org/docs/2.0/configuration/overview
#' - DuckDB, Quack Remote Protocol: https://duckdb.org/docs/2.0/quack/overview
#' - DuckDB, Performance Guide: https://duckdb.org/docs/2.0/guides/performance/overview
#' - DuckDB Community Extensions: https://duckdb.org/community_extensions/
#'
#' @md
#'
#' @author
#' {{< include /docs/authors.qmd >}}
*/

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- RECURSOS
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Threads de trabalho do processo (padrao: nucleos logicos do sistema; ajustado: nucleos fisicos, definido pelo script de inicializacao)
SET threads = CAST(getenv('DUCKDB_THREADS_LIMIT') AS INTEGER);

-- Threads externas que tambem executam tarefas do DuckDB (padrao: 1)
SET external_threads = 1;

-- Limite de memoria do processo (aceita percentual da RAM) (padrao: 80% da RAM; ajustado: percentual da RAM, definido pelo script de inicializacao)
SET memory_limit = getenv('DUCKDB_MEMORY_LIMIT');

-- Limite de memoria por conexao para intermediarios (ordenacao, hash); NULL = sem limite proprio (padrao: NULL)
SET operator_memory_limit = NULL;

-- Fixacao de threads em nucleos (auto, on, off) (padrao: auto; ajustado: varios processos DuckDB na mesma maquina)
SET pin_threads = 'off';

-- Threads de segundo plano do alocador (padrao: false; ajustado: libera memoria em segundo plano)
SET allocator_background_threads = true;

-- Pico de alocacao a partir do qual o alocador devolve memoria ao fim de uma tarefa (padrao: 134217728B)
SET allocator_flush_threshold = '134217728B';

-- Desalocacao em lote a partir da qual o alocador devolve memoria (padrao: 512.0 MiB)
SET allocator_bulk_deallocation_flush_threshold = '512.0 MiB';

-- Memoria fisica reservada uma unica vez para o alocador de blocos (padrao: 0 bytes)
SET block_allocator_memory = '0 bytes';

-- Pasta de temporarios (spill) (padrao: .tmp na base em memoria, <base>.tmp na base em arquivo; ajustado: pasta exclusiva do processo em $TMPDIR)
SET temp_directory = rtrim(getenv('TMPDIR'), '/') || '/duckdb_spill_' || uuid()::VARCHAR;

-- Limite de temporarios em disco (padrao: 90% of available disk space; ajustado: dois servidores no tmpfs de 100 GB)
SET max_temp_directory_size = '45GB';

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

-- Tamanho do WAL que dispara checkpoint automatico (padrao: 16.0 MiB; ajustado: agrupa mais alteracoes no WAL em cargas mensais)
SET checkpoint_threshold = '256MiB';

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
-- EXTENSOES LIGADAS AO EXECUTAVEL
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Protocolo cliente-servidor Quack
LOAD quack;

-- Leitura e escrita de JSON
LOAD json;

-- Leitura e escrita de Parquet
LOAD parquet;

-- Fusos horarios e calendarios
LOAD icu;

-- Leitura e escrita de planilhas XLSX
LOAD excel;

-- Busca textual
LOAD fts;

-- Codificacoes de texto legadas na leitura de CSV
LOAD encodings;

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- EXTENSOES OFICIAIS INSTALADAS (CARREGADAS PELO CAMINHO)
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Acesso a arquivos HTTP e S3
LOAD '/opt/hpc/duckdb/latest/extensions/httpfs/httpfs.duckdb_extension';

-- Cache local de arquivos remotos (depende de httpfs)
LOAD '/opt/hpc/duckdb/latest/extensions/cache_httpfs/cache_httpfs.duckdb_extension';

-- Preaquecimento do cache de arquivos
LOAD '/opt/hpc/duckdb/latest/extensions/cache_prewarm/cache_prewarm.duckdb_extension';

-- Formato colunar Lance
LOAD '/opt/hpc/duckdb/latest/extensions/lance/lance.duckdb_extension';

-- Formato colunar Vortex
LOAD '/opt/hpc/duckdb/latest/extensions/vortex/vortex.duckdb_extension';

-- Leitura e escrita de Arrow IPC
LOAD '/opt/hpc/duckdb/latest/extensions/nanoarrow/nanoarrow.duckdb_extension';

-- Conexao ADBC com outros bancos
LOAD '/opt/hpc/duckdb/latest/extensions/adbc/adbc.duckdb_extension';

-- Leitura de arquivos dentro de ZIP
LOAD '/opt/hpc/duckdb/latest/extensions/zipfs/zipfs.duckdb_extension';

-- Leitura de arquivos comprimidos pelo sistema de arquivos
LOAD '/opt/hpc/duckdb/latest/extensions/compression_fs/compression_fs.duckdb_extension';

-- Inspecao de linhas de arquivos de texto
LOAD '/opt/hpc/duckdb/latest/extensions/read_lines/read_lines.duckdb_extension';

-- Leitura de YAML
LOAD '/opt/hpc/duckdb/latest/extensions/yaml/yaml.duckdb_extension';

-- Leitura de Markdown
LOAD '/opt/hpc/duckdb/latest/extensions/markdown/markdown.duckdb_extension';

-- Leitura de PDF
LOAD '/opt/hpc/duckdb/latest/extensions/pdf/pdf.duckdb_extension';

-- Leitura de HTML e XML
LOAD '/opt/hpc/duckdb/latest/extensions/webbed/webbed.duckdb_extension';

-- Coleta de paginas web com extracao de HTML
LOAD '/opt/hpc/duckdb/latest/extensions/crawler/crawler.duckdb_extension';

-- Validacao de JSON por JSON Schema
LOAD '/opt/hpc/duckdb/latest/extensions/json_schema/json_schema.duckdb_extension';

-- Identificacao semantica de tipos em textos
LOAD '/opt/hpc/duckdb/latest/extensions/finetype/finetype.duckdb_extension';

-- Funcoes estatisticas
LOAD '/opt/hpc/duckdb/latest/extensions/stats_duck/stats_duck.duckdb_extension';

-- Estimativas de cardinalidade aprendidas para o otimizador de juncoes
LOAD '/opt/hpc/duckdb/latest/extensions/cardinal/cardinal.duckdb_extension';

-- Agregacoes sobre juncoes muitos-para-muitos sem materializar a juncao
LOAD '/opt/hpc/duckdb/latest/extensions/factorize/factorize.duckdb_extension';

-- Tabelas dinamicas (pivot)
LOAD '/opt/hpc/duckdb/latest/extensions/pivot_table/pivot_table.duckdb_extension';

-- Funcoes de analise comportamental (sessionize, retention, window_funnel)
LOAD '/opt/hpc/duckdb/latest/extensions/behavioral/behavioral.duckdb_extension';

-- Sintaxe de pipeline dplyr do R traduzida para SQL
LOAD '/opt/hpc/duckdb/latest/extensions/dplyr/dplyr.duckdb_extension';

-- Leitura de documentos (DOCX, ODT, EPUB, RTF, LaTeX e outros)
LOAD '/opt/hpc/duckdb/latest/extensions/panduck/panduck.duckdb_extension';

-- Aprendizado de maquina em SQL (mlpack)
LOAD '/opt/hpc/duckdb/latest/extensions/mlpack/mlpack.duckdb_extension';

-- Evita a saida detalhada nos ajustes de modelos
SET mlpack_verbose = false;

-- Aprendizado de maquina em SQL (ml)
LOAD '/opt/hpc/duckdb/latest/extensions/ml/ml.duckdb_extension';

-- Inferencia de modelos ONNX em SQL
LOAD '/opt/hpc/duckdb/latest/extensions/infera/infera.duckdb_extension';

-- Graficos e relatorios HTML a partir de SQL
LOAD '/opt/hpc/duckdb/latest/extensions/miniplot/miniplot.duckdb_extension';

-- Modelos de texto Jinja
LOAD '/opt/hpc/duckdb/latest/extensions/minijinja/minijinja.duckdb_extension';

-- Funcoes de hash criptografico e HMAC
LOAD '/opt/hpc/duckdb/latest/extensions/crypto/crypto.duckdb_extension';

-- Agendamento de tarefas (cronjob)
LOAD '/opt/hpc/duckdb/latest/extensions/cronjob/cronjob.duckdb_extension';

-- Captura da linhagem de dados das consultas (OpenLineage)
LOAD '/opt/hpc/duckdb/latest/extensions/duck_lineage/duck_lineage.duckdb_extension';

-- Metricas do sistema operacional
LOAD '/opt/hpc/duckdb/latest/extensions/system_stats/system_stats.duckdb_extension';

-- Reuso de predicados seletivos em tabelas nativas
LOAD '/opt/hpc/duckdb/latest/extensions/query_condition_cache/query_condition_cache.duckdb_extension';

-- Aprende filtros recorrentes e evita reler vetores sem correspondencia
SET use_query_condition_cache = true;

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- QUACK
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Buffer por fluxo de resultado no servidor (no maximo um quarto de memory_limit) (padrao: 268435456; ajustado: 1 GiB para resultados grandes em localhost)
SET quack_server_stream_buffer_bytes = 1073741824;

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

