#' @title Instalação das extensões oficiais assinadas do DuckDB no HPC
#'
#' @description
#' Instala no servidor HPC, sem acesso à internet além do GitHub, as extensões oficiais da
#' comunidade e do núcleo do DuckDB que não são compiladas localmente (por exemplo `lance`,
#' `vortex`, `httpfs`, `zipfs`, `yaml`, `pdf`, `ml`, `mlpack`, `oracle_scanner`). As
#' extensões são baixadas de uma release do repositório `JoaoSabby/hpc-build-tests`, gerada
#' pelo workflow `duckdb-extensions`, que as instala pelo repositório oficial e confere o
#' carregamento de cada uma no DuckDB da mesma versão. Executado linha a linha no terminal.
#'
#' @details
#' ### Por que não compilar estas extensões
#'
#' 1. Várias são escritas em Rust e baixam dependências do crates.io, inacessível no servidor.
#' 1. São binários oficiais, conferidos (assinatura e versão) no workflow antes do
#'    empacotamento.
#'
#' ### Local de instalação
#'
#' Cada extensão fica em `/opt/hpc/duckdb/v<versão>/extensions/<ext>/<ext>.duckdb_extension`,
#' junto das compiladas, e é carregada pelo caminho com `LOAD`. O DuckDB 2.0 só aceita a
#' assinatura de uma extensão da comunidade com o registro do repositório de origem, que
#' não existe na carga pelo caminho; por isso a carga exige `allow_unsigned_extensions`
#' (`-unsigned` no executável), a mesma opção já exigida pelas extensões compiladas.
#'
#' ### Extensões fora do pacote (v2.0.1)
#'
#' 1. Sem binário publicado para a versão: `toml`, `ggsql`, `events`, `dash` e `bloom`.
#' 1. `charset` e `units` existem só para a v2.0.0 e não carregam na v2.0.1.
#'
#' ### Origem especial
#'
#' 1. `cronjob`, `crypto`, `fuzzycomplete`, `json_schema` e `minijinja` vêm do repositório
#'    Query.Farm (`https://duckdb-extensions.query.farm`), que as distribui no DuckDB 2.0.
#' 1. `ui` carrega, mas baixa a interface web da internet ao abrir; no servidor isolado
#'    a interface não abre.
#'
#' @references
#' - DuckDB, Extensions Overview: https://duckdb.org/docs/2.0/extensions/overview
#' - DuckDB, Installing Extensions: https://duckdb.org/docs/2.0/extensions/installing_extensions
#' - DuckDB Community Extensions: https://duckdb.org/community_extensions/
#'
#' @md
#'
#' @author
#' {{< include /docs/authors.qmd >}}

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# SETUP
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Versao do DuckDB (a mesma da instalacao compilada)
duckdb_version="2.0.1"

# Pasta da versao do DuckDB
ver_dir="/opt/hpc/duckdb/v${duckdb_version}"

# Executavel do DuckDB compilado
duckdb_bin="${ver_dir}/bin/duckdb"

# Pasta das extensoes da versao
ext_dir="${ver_dir}/extensions"

# Pacote das extensoes na release do repositorio de testes
pkg_url="https://github.com/JoaoSabby/hpc-build-tests/releases/download/extensions-v${duckdb_version}/duckdb-extensions-v${duckdb_version}-linux_amd64.tar.gz"

# Confere se o executavel existe
[ -e "${duckdb_bin}" ] && echo "OK: ${duckdb_bin}" || echo "ERRO: ${duckdb_bin}"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# DOWNLOAD
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Baixa o pacote (cerca de 630 MB) para a pasta das extensoes
curl -fL --progress-bar -o "${ext_dir}/oficiais.tar.gz" "${pkg_url}" && echo "Download OK" || echo "ERRO no download; sem acesso a releases do GitHub, baixe o arquivo no navegador e copie para ${ext_dir}/oficiais.tar.gz"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# INSTALACAO
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Extrai cada extensao em extensions/<ext>/<ext>.duckdb_extension (nao sobrescreve as compiladas)
tar -xzf "${ext_dir}/oficiais.tar.gz" -C "${ext_dir}" --skip-old-files && echo "Extracao OK" || echo "ERRO na extracao"

# Remove o pacote baixado
rm -f "${ext_dir}/oficiais.tar.gz"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# VERIFICACAO
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Carrega cada extensao pelo caminho no DuckDB compilado e mostra CARREGA ou FALHA
for file in "${ext_dir}"/*/*.duckdb_extension; do ext=$(basename "${file}" .duckdb_extension); [ "${ext}" = cache_httpfs ] && pre="LOAD '${ext_dir}/httpfs/httpfs.duckdb_extension';" || pre=""; "${duckdb_bin}" -unsigned -c "SET autoinstall_known_extensions = false; ${pre} LOAD '${file}';" > /dev/null 2> /tmp/duckdb_ext_err.txt && echo "CARREGA ${ext}" || echo "FALHA ${ext}: $(head -c 160 /tmp/duckdb_ext_err.txt)"; done

## end
