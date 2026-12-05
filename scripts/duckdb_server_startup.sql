--' @title Configuração dos servidores Quack do DuckDB (bases qk e im)
--'
--' @description
--' Configura a sessão de cada processo `duckdb` que publica uma base pelo protocolo Quack
--' no HPC: a base nativa (`qk`, porta 9494) e a base em memória (`im`, porta 9696). Define
--' recursos, temporários e cache e carrega todas as extensões instaladas, pois as consultas
--' enviadas pelos clientes às bases `qk` e `im` são executadas neste processo.
--'
--' @details
--' ### Uso
--'
--' Lido por `duckdb_server_startup.sh` com `-init`, antes de `quack_serve`. O executável
--' é iniciado com `-unsigned`. Variáveis de ambiente lidas com `getenv` (função do
--' executável `duckdb`):
--'
--' | Variável | Conteúdo |
--' | :--- | :--- |
--' | `DUCKDB_THREADS_LIMIT` | threads do processo (48, núcleos físicos) |
--' | `DUCKDB_MEMORY_LIMIT` | memória do processo (`512GB` em `qk`, `1024GB` em `im`) |
--' | `TMPDIR` | raiz dos temporários; cada processo usa uma subpasta própria (`uuid`) |
--'
--' ### Base padrão
--'
--' Neste processo, um nome sem prefixo usa a base aberta pelo servidor: o arquivo
--' `analytics.duckdb` no servidor `qk` e a base em memória no servidor `im`. Os prefixos
--' `qk` e `im` existem somente nos clientes, definidos no `ATTACH`.
--'
--' ### Decisões
--'
--' 1. `pin_threads = 'off'`: dois servidores e as sessões cliente dividem a máquina; com
--'    96 threads lógicas o padrão `auto` fixaria todos nos mesmos núcleos.
--' 1. `max_temp_directory_size = '45GB'`: os dois servidores dividem o tmpfs de 100 GB.
--' 1. `checkpoint_threshold = '256MiB'`: agrupa mais alterações no WAL em cargas mensais.
--' 1. `quack_server_stream_buffer_bytes = 1 GiB` por fluxo (padrão 256 MiB): resultados
--'    grandes em `localhost`; o limite da extensão é um quarto de `memory_limit`.
--' 1. Extensões não carregadas: `oracle`, `oraduck`, `oracle_scanner` e `orkidea` (o
--'    acesso ao Oracle fica nos clientes), `ui` (interface baixada da internet) e
--'    `autocomplete` e `fuzzycomplete` (autocompletar do terminal interativo).
--'
--' @references
--' - DuckDB, Configuration: https://duckdb.org/docs/2.0/configuration/overview
--' - DuckDB, Quack Remote Protocol: https://duckdb.org/docs/2.0/quack/overview
--' - DuckDB, Performance Guide: https://duckdb.org/docs/2.0/guides/performance/overview
--' - DuckDB Community Extensions: https://duckdb.org/community_extensions/
--'
--' @md
--'
--' @author
--' {{< include /docs/authors.qmd >}}

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- RECURSOS
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Threads do processo (nucleos fisicos), definidas pelo script de inicializacao
SET threads = CAST(getenv('DUCKDB_THREADS_LIMIT') AS INTEGER);

-- Memoria do processo, definida pelo script de inicializacao
SET memory_limit = getenv('DUCKDB_MEMORY_LIMIT');

-- Desativa a fixacao de threads em nucleos (varios processos DuckDB na mesma maquina)
SET pin_threads = 'off';

-- Libera memoria em threads de segundo plano do alocador
SET allocator_background_threads = true;

-- Pasta de temporarios exclusiva do processo dentro de TMPDIR
SET temp_directory = rtrim(getenv('TMPDIR'), '/') || '/duckdb_spill_' || uuid()::VARCHAR;

-- Limita os temporarios deste processo (dois servidores no tmpfs de 100 GB)
SET max_temp_directory_size = '45GB';

-- ─────────────────────────────────────────────────────────────────────────────────────────────────
-- EXECUCAO E ARMAZENAMENTO
-- ─────────────────────────────────────────────────────────────────────────────────────────────────

-- Libera paralelismo sem preservar a ordem de insercao (usar ORDER BY quando a ordem importar)
SET preserve_insertion_order = false;

-- Agrupa mais alteracoes no WAL antes do checkpoint automatico
SET checkpoint_threshold = '256MiB';

-- Mantem o cache de arquivos externos para leituras repetidas
SET enable_external_file_cache = true;

-- Nao duplica no cache do motor arquivos locais ja atendidos pelo cache do Linux
SET cache_local_files = false;

-- Uniformiza a interpretacao de TIMESTAMPTZ para todos os clientes
SET GLOBAL TimeZone = 'America/Sao_Paulo';

-- Impede tentativas de download de extensoes (servidor sem acesso a internet)
SET autoinstall_known_extensions = false;

-- Desativa a barra de progresso (processo sem terminal)
SET enable_progress_bar = false;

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

-- Conversao de dados para Lance
LOAD '/opt/hpc/duckdb/latest/extensions/lance_conversion/lance_conversion.duckdb_extension';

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

-- Amplia o buffer por fluxo de resultado (padrao 256 MiB) para resultados grandes em localhost
SET quack_server_stream_buffer_bytes = 1073741824;
