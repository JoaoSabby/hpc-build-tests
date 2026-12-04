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
#' 1. São binários oficiais assinados: carregam sem `allow_unsigned_extensions`.
#'
#' ### Por que não ficam em `extensions/<ext>/`
#'
#' O DuckDB 2.0 confere a assinatura de uma extensão da comunidade com a chave do
#' repositório de origem, registrada no arquivo `.info` gravado pelo `INSTALL`. Carregada
#' pelo caminho do arquivo, sem esse metadado, a extensão é recusada. Por isso o pacote
#' mantém o layout de `extension_directory` em
#' `/opt/hpc/duckdb/v<versão>/extensions/community/v<versão>/linux_amd64/` e as sessões
#' usam `SET extension_directory` e `LOAD <nome>`.
#'
#' ### Extensões fora do pacote (v2.0.1)
#'
#' 1. Sem binário publicado para a versão: `toml`, `ggsql`, `events`, `dash`, `charset`,
#'    `bloom` e `units`.
#' 1. Recusam carregar a partir do repositório da comunidade no DuckDB 2.0 (distribuídas
#'    por outro repositório): `cronjob`, `crypto`, `fuzzycomplete`, `json_schema` e
#'    `minijinja`.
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

# Pacote das extensoes na release do repositorio de testes
pkg_url="https://github.com/JoaoSabby/hpc-build-tests/releases/download/extensions-v${duckdb_version}/duckdb-extensions-v${duckdb_version}-linux_amd64.tar.gz"

# Pasta das extensoes oficiais (layout de extension_directory)
community_dir="${ver_dir}/extensions/community"

# Confere se o executavel existe
[ -e "${duckdb_bin}" ] && echo "OK: ${duckdb_bin}" || echo "ERRO: ${duckdb_bin}"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# DOWNLOAD
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Baixa o pacote (cerca de 570 MB) para a pasta da versao
curl -fL --progress-bar -o "${ver_dir}/extensions/community.tar.gz" "${pkg_url}" && echo "Download OK" || echo "ERRO no download; sem acesso a releases do GitHub, baixe o arquivo no navegador e copie para ${ver_dir}/extensions/community.tar.gz"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# INSTALACAO
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Cria a pasta e extrai o pacote
mkdir -p "${community_dir}" && tar -xzf "${ver_dir}/extensions/community.tar.gz" -C "${community_dir}" && echo "Extracao OK" || echo "ERRO na extracao"

# Lista as extensoes instaladas
ls "${community_dir}/v${duckdb_version}/linux_amd64" | grep -v "\.info$"

# Remove o pacote baixado
rm -f "${ver_dir}/extensions/community.tar.gz"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# VERIFICACAO
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Carrega cada extensao pelo nome no DuckDB compilado e mostra CARREGA ou FALHA
for file in "${community_dir}/v${duckdb_version}/linux_amd64"/*.duckdb_extension; do ext=$(basename "${file}" .duckdb_extension); "${duckdb_bin}" -c "SET extension_directory = '${community_dir}'; SET autoinstall_known_extensions = false; LOAD ${ext};" > /dev/null 2> /tmp/duckdb_ext_err.txt && echo "CARREGA ${ext}" || echo "FALHA ${ext}: $(head -c 160 /tmp/duckdb_ext_err.txt)"; done

## end
