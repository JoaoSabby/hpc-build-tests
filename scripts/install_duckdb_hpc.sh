#' @title Instalação do DuckDB e extensões compilados com Intel oneAPI no HPC
#'
#' @description
#' Compila o DuckDB a partir do código-fonte com os compiladores Intel oneAPI (`icx`/`icpx`)
#' e os flags HPC para Cascade Lake, junto com as extensões usadas nos projetos: `quack`,
#' `excel`, `fts` e `encodings` (oficiais), `oracle` (rinie/duckdb-oracle) e `oraduck`
#' (hugues31/oraduck), além de `parquet`, `json`, `icu`, `core_functions` e `autocomplete`,
#' que vêm no próprio repositório do DuckDB. O script é executado linha a linha no
#' terminal bash e não exige `sudo`.
#'
#' @details
#' ### Estrutura gerada
#'
#' | Caminho | Conteúdo |
#' | :--- | :--- |
#' | `/opt/hpc/duckdb/v<versão>/src` | clone do DuckDB na tag `v<versão>` |
#' | `/opt/hpc/duckdb/v<versão>/src/build` | compilação única do motor e das extensões |
#' | `/opt/hpc/duckdb/v<versão>/{bin,lib,include}` | instalação do motor |
#' | `/opt/hpc/duckdb/v<versão>/extensions/<ext>/src` | clone de cada extensão |
#' | `/opt/hpc/duckdb/v<versão>/extensions/<ext>/<ext>.duckdb_extension` | binário carregável |
#' | `/opt/hpc/duckdb/v<versão>/deps` | `expat` e `minizip-ng`, estáticos, exigidos pelo `excel` |
#' | `/opt/hpc/duckdb/latest` | link para a versão instalada |
#'
#' ### Decisões
#'
#' 1. As extensões são compiladas na mesma árvore de compilação do motor, por meio de
#'    `DUCKDB_EXTENSION_CONFIGS` com `SOURCE_DIR` apontando para cada
#'    `extensions/<ext>/src`. Uma única compilação garante que todas as extensões usem
#'    exatamente o mesmo código do motor (extensões C++ só carregam na versão exata).
#'    Por esse motivo, a pasta `extensions/<ext>/src/build` não é usada.
#' 1. As extensões oficiais são clonadas no commit fixado pelo próprio DuckDB em
#'    `.github/config/extensions/<ext>.cmake` (`GIT_TAG`), com os patches de
#'    `.github/patches/extensions/<ext>`, o mesmo que a compilação oficial aplica.
#' 1. `OVERRIDE_GIT_DESCRIBE=v<versão>` grava a versão exata no motor e nos metadados das
#'    extensões; sem ele, a compilação a partir do código pode gerar versão de
#'    desenvolvimento e as extensões são recusadas no R.
#' 1. `DUCKDB_OPTIMIZATION_PROFILE=NONE` impede que o CMake do DuckDB acrescente
#'    `-march=x86-64-v3` (motor) ou `-march=x86-64-v2` (extensões) depois dos flags HPC,
#'    o que anularia `-march=cascadelake`.
#' 1. O CMake do DuckDB só reconhece os compiladores GNU e Clang e recusa o `icx`/`icpx`
#'    (identificado como `IntelLLVM`) com `EXTENSION static build is only intended for
#'    Linux and Windows on MVSC`. O script inclui `IntelLLVM` nessas verificações, pois o
#'    compilador Intel é baseado no Clang.
#' 1. A extensão `oracle` (tag `v2.0.4`, feita para o DuckDB v2.0.0) recebe um `#include`
#'    ausente em `oracle_storage.cpp`; sem ele, a compilação contra o v2.0.1 falha com
#'    `incomplete type 'duckdb::OracleTransaction'`.
#' 1. `-static-intel` incorpora as bibliotecas de execução da Intel nos binários, de modo
#'    que as extensões carregam no processo do R sem `LD_LIBRARY_PATH` do oneAPI.
#' 1. `-fp-model=precise` é mantido: o padrão do `icx` é `fast`, que altera o tratamento de
#'    `NaN` e a ordem de somas de ponto flutuante, com risco de resultados SQL incorretos.
#' 1. `lance`, `vortex` e `ui` ficam fora desta etapa: `lance` e `vortex` são escritas em
#'    Rust e baixam dependências do crates.io (inacessível no servidor) e `ui` carrega a
#'    interface web a partir da internet.
#' 1. `quack`, `excel`, `fts` e `encodings` também são ligadas estaticamente ao executável
#'    `duckdb`, usado pelos servidores Quack; o R carrega os arquivos `.duckdb_extension`.
#'
#' ### Pré-requisitos
#'
#' 1. Cabeçalhos de OpenSSL (`/usr/include/openssl/ssl.h`), exigidos pelo `quack`.
#' 1. Cabeçalhos de zlib (`/usr/include/zlib.h`), exigidos pelo `excel`.
#' 1. Acesso de leitura ao GitHub.
#' 1. O pacote R `duckdb` deve estar na mesma versão do motor compilado aqui.
#'
#' @references
#' - DuckDB, Building DuckDB from Source:
#'   https://duckdb.org/docs/2.0/dev/building/overview
#' - DuckDB, Building Extensions:
#'   https://duckdb.org/docs/2.0/dev/building/building_extensions
#' - DuckDB, Quack Remote Protocol: https://duckdb.org/docs/2.0/quack/overview
#' - DuckDB, Announcing DuckDB 2.0.0: https://duckdb.org/2026/10/21/announcing-duckdb-200
#' - OraDuck: https://github.com/hugues31/oraduck
#' - duckdb-oracle: https://github.com/rinie/duckdb-oracle
#' - Intel oneAPI DPC++/C++ Compiler Developer Guide and Reference:
#'   https://www.intel.com/content/www/us/en/docs/dpcpp-cpp-compiler/developer-guide-reference/
#'
#' @md
#'
#' @author
#' {{< include /docs/authors.qmd >}}

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# SETUP
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Versao do DuckDB (deve ser a mesma do pacote R duckdb)
duckdb_version="2.0.1"

# Raiz das aplicacoes HPC
hpc_dir="/opt/hpc"

# Repositorio do DuckDB
duckdb_repo="https://github.com/duckdb/duckdb.git"

# Repositorio e tag da extensao oracle (rinie/duckdb-oracle)
oracle_repo="https://github.com/rinie/duckdb-oracle.git"
oracle_ref="v2.0.4"

# Repositorio e tag da extensao oraduck (hugues31/oraduck)
oraduck_repo="https://github.com/hugues31/oraduck.git"
oraduck_ref="v0.5.0"

# Repositorios e tags das dependencias do excel (versoes do vcpkg do duckdb-excel)
expat_repo="https://github.com/libexpat/libexpat.git"
expat_ref="R_2_6_4"
minizip_repo="https://github.com/zlib-ng/minizip-ng.git"
minizip_ref="4.0.7"

# Raiz dos compiladores Intel oneAPI
intel_dir="/opt/intel/oneapi/compiler/latest"

# Script de ambiente do compilador Intel
intel_env="${intel_dir}/env/vars.sh"

# Pasta do llvm-ar e do llvm-ranlib da Intel
llvm_dir="${intel_dir}/bin/compiler"

# Compilador C
c_compiler="${intel_dir}/bin/icx"

# Compilador C++
cxx_compiler="${intel_dir}/bin/icpx"

# Executavel do CMake
cmake_bin="/opt/hpc/cmake/latest/bin/cmake"

# Executavel do Ninja
ninja_bin="/opt/hpc/ninja/latest/bin/ninja"

# Flags HPC de C e C++ para Cascade Lake
hpc_flags="-O3 -march=cascadelake -mtune=cascadelake -fPIC -pipe -D_GNU_SOURCE -DNDEBUG -fno-math-errno -fstrict-aliasing -funroll-loops -fno-semantic-interposition -fp-model=precise -qopt-dynamic-align -fvec-peel-loops -fvec-remainder-loops -qopt-streaming-stores=auto"

# Flags de ligacao: bibliotecas Intel incorporadas aos binarios
hpc_ldflags="-static-intel"

# Extensoes oficiais clonadas no commit fixado pelo DuckDB
core_exts="quack excel fts encodings"

# Numero de processos de compilacao (nucleos fisicos)
build_jobs="48"

# Pasta da aplicacao
app_dir="${hpc_dir}/duckdb"

# Pasta da versao
ver_dir="${app_dir}/v${duckdb_version}"

# Pasta das extensoes da versao
ext_dir="${ver_dir}/extensions"

# Pasta das dependencias da versao
deps_dir="${ver_dir}/deps"

# Confere se cada caminho informado existe
for path in "${intel_env}" "${llvm_dir}/llvm-ar" "${llvm_dir}/llvm-ranlib" "${c_compiler}" "${cxx_compiler}" "${cmake_bin}" "${ninja_bin}" /usr/include/openssl/ssl.h /usr/include/zlib.h; do [ -e "${path}" ] && echo "OK: ${path}" || echo "ERRO: ${path}"; done

# Carrega o ambiente do compilador Intel
source "${intel_env}"

# Confere a versao do compilador C++
"${cxx_compiler}" --version | head -1

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# VERSAO
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Informa se a versao ja esta instalada
[ -d "${ver_dir:?versao nao definida}" ] && echo "DuckDB v${duckdb_version} ja instalado em ${ver_dir}. PARE AQUI" || echo "DuckDB v${duckdb_version} nao instalado. CONTINUE"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# INSTALACAO
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Cria a pasta da versao (sem -p para parar se ja existir)
mkdir "${ver_dir}" && echo "Pasta criada: ${ver_dir}" || echo "ERRO: pasta ${ver_dir} ja existe ou sem permissao"

# Aponta o link latest para a versao
ln -sfn "${ver_dir}" "${app_dir}/latest" && ls -l "${app_dir}/latest"

# Clona o DuckDB na tag da versao
git -c advice.detachedHead=false clone --depth 1 --branch "v${duckdb_version}" "${duckdb_repo}" "${ver_dir}/src" && echo "Clone DuckDB OK" || echo "ERRO no clone do DuckDB"

# Faz o CMake do DuckDB tratar o icx/icpx (IntelLLVM) como Clang, base do compilador Intel
sed -i -E 's/MATCHES "Clang\$"/MATCHES "Clang$|IntelLLVM"/g; s/MATCHES "GNU\|Clang"/MATCHES "GNU|Clang|IntelLLVM"/g; s/MATCHES "Clang"\)/MATCHES "Clang|IntelLLVM")/g' "${ver_dir}/src/CMakeLists.txt" "${ver_dir}/src/extension/extension_build_tools.cmake" "${ver_dir}/src/third_party/re2/CMakeLists.txt" && grep -c "IntelLLVM" "${ver_dir}/src/CMakeLists.txt" "${ver_dir}/src/extension/extension_build_tools.cmake"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# EXTENSOES OFICIAIS
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Clona cada extensao oficial no commit fixado pelo DuckDB e aplica os patches oficiais
for ext in ${core_exts}; do

    # Arquivo de configuracao oficial da extensao
    ext_cfg="${ver_dir}/src/.github/config/extensions/${ext}.cmake"

    # Repositorio informado em GIT_URL
    ext_url=$(grep -m1 'GIT_URL' "${ext_cfg}" | awk '{print $2}')

    # Commit informado em GIT_TAG
    ext_tag=$(grep -m1 'GIT_TAG' "${ext_cfg}" | awk '{print $2}')

    # Mostra a origem da extensao
    echo "${ext}: ${ext_url} @ ${ext_tag}"

    # Cria a pasta de codigo, busca o commit, posiciona e aplica os patches
    mkdir -p "${ext_dir}/${ext}/src" && git -C "${ext_dir}/${ext}/src" init -q && git -C "${ext_dir}/${ext}/src" fetch -q --depth 1 "${ext_url:?GIT_URL vazio}" "${ext_tag:?GIT_TAG vazio}" && git -C "${ext_dir}/${ext}/src" -c advice.detachedHead=false checkout -q FETCH_HEAD && for patch in "${ver_dir}"/src/.github/patches/extensions/"${ext}"/*.patch; do [ -e "${patch}" ] || continue; git -C "${ext_dir}/${ext}/src" apply "${patch}" && echo "  patch: $(basename "${patch}")"; done && echo "  ${ext} OK" || { echo "ERRO na extensao ${ext}"; break; }

# Fim do laco das extensoes oficiais
done

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# EXTENSOES DE TERCEIROS
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Clona a extensao oracle (rinie/duckdb-oracle), com ODPI-C incluido no repositorio
mkdir -p "${ext_dir}/oracle" && git -c advice.detachedHead=false clone --depth 1 --branch "${oracle_ref}" "${oracle_repo}" "${ext_dir}/oracle/src" && echo "Clone oracle OK" || echo "ERRO no clone da extensao oracle"

# Corrige include ausente da extensao oracle (OracleTransaction incompleto ao compilar com o DuckDB v2.0.1)
grep -q '"storage/oracle_transaction.hpp"' "${ext_dir}/oracle/src/src/oracle_storage.cpp" || sed -i 's|#include "storage/oracle_transaction_manager.hpp"|&\n#include "storage/oracle_transaction.hpp"|' "${ext_dir}/oracle/src/src/oracle_storage.cpp" && grep -n "oracle_transaction" "${ext_dir}/oracle/src/src/oracle_storage.cpp"

# Clona a extensao oraduck (sem submodulos: compila na arvore do DuckDB desta versao)
mkdir -p "${ext_dir}/oraduck" && git -c advice.detachedHead=false clone --depth 1 --branch "${oraduck_ref}" "${oraduck_repo}" "${ext_dir}/oraduck/src" && echo "Clone oraduck OK" || echo "ERRO no clone da extensao oraduck"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# DEPENDENCIAS DO EXCEL
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Opcoes comuns de CMake das dependencias (estaticas, com flags HPC)
deps_cmake="-G Ninja -DCMAKE_MAKE_PROGRAM=${ninja_bin} -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_COMPILER=${c_compiler} -DCMAKE_CXX_COMPILER=${cxx_compiler} -DCMAKE_AR=${llvm_dir}/llvm-ar -DCMAKE_RANLIB=${llvm_dir}/llvm-ranlib -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DBUILD_SHARED_LIBS=OFF -DCMAKE_INSTALL_PREFIX=${deps_dir} -DCMAKE_PREFIX_PATH=${deps_dir} -DCMAKE_INSTALL_LIBDIR=lib"

# Clona o expat na tag indicada
git -c advice.detachedHead=false clone --depth 1 --branch "${expat_ref}" "${expat_repo}" "${deps_dir}/expat/src" && echo "Clone expat OK" || echo "ERRO no clone do expat"

# Configura, compila e instala o expat estatico
"${cmake_bin}" -S "${deps_dir}/expat/src/expat" -B "${deps_dir}/expat/src/build" ${deps_cmake} -DCMAKE_C_FLAGS="${hpc_flags}" -DEXPAT_BUILD_EXAMPLES=OFF -DEXPAT_BUILD_TESTS=OFF -DEXPAT_BUILD_TOOLS=OFF -DEXPAT_BUILD_DOCS=OFF -DEXPAT_SHARED_LIBS=OFF 2>&1 | tee "${deps_dir}/expat_build.log" | tail --lines 3 && "${cmake_bin}" --build "${deps_dir}/expat/src/build" --target install 2>&1 | tee -a "${deps_dir}/expat_build.log" | tail --lines 3

# Confere a biblioteca do expat
[ -e "${deps_dir}/lib/libexpat.a" ] && echo "expat OK" || echo "ERRO: ver ${deps_dir}/expat_build.log"

# Clona o minizip-ng na tag indicada
git -c advice.detachedHead=false clone --depth 1 --branch "${minizip_ref}" "${minizip_repo}" "${deps_dir}/minizip-ng/src" && echo "Clone minizip-ng OK" || echo "ERRO no clone do minizip-ng"

# Configura, compila e instala o minizip-ng estatico, so com zlib do sistema (ignora zlib-ng, como no vcpkg do excel)
"${cmake_bin}" -S "${deps_dir}/minizip-ng/src" -B "${deps_dir}/minizip-ng/src/build" ${deps_cmake} -DCMAKE_C_FLAGS="${hpc_flags}" -DCMAKE_DISABLE_FIND_PACKAGE_ZLIBNG=ON -DMZ_FETCH_LIBS=OFF -DMZ_LIB_SUFFIX=-ng -DMZ_ICONV=OFF -DMZ_ZLIB=ON -DMZ_BZIP2=OFF -DMZ_LZMA=OFF -DMZ_ZSTD=OFF -DMZ_LIBCOMP=OFF -DMZ_OPENSSL=OFF -DMZ_PKCRYPT=OFF -DMZ_WZAES=OFF 2>&1 | tee "${deps_dir}/minizip_build.log" | tail --lines 3 && "${cmake_bin}" --build "${deps_dir}/minizip-ng/src/build" --target install 2>&1 | tee -a "${deps_dir}/minizip_build.log" | tail --lines 3

# Confere a biblioteca do minizip-ng
[ -e "${deps_dir}/lib/libminizip-ng.a" ] && echo "minizip-ng OK" || echo "ERRO: ver ${deps_dir}/minizip_build.log"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# CONFIGURACAO DAS EXTENSOES
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Grava a lista de extensoes compiladas na arvore do DuckDB
printf '%s\n' \
  "# Extensoes compiladas na arvore do DuckDB v${duckdb_version} (gerado por install_duckdb_hpc.sh)" \
  "duckdb_extension_load(autocomplete)" \
  "duckdb_extension_load(quack SOURCE_DIR ${ext_dir}/quack/src)" \
  "duckdb_extension_load(excel SOURCE_DIR ${ext_dir}/excel/src INCLUDE_DIR ${ext_dir}/excel/src/src/excel/include)" \
  "duckdb_extension_load(fts SOURCE_DIR ${ext_dir}/fts/src)" \
  "duckdb_extension_load(encodings SOURCE_DIR ${ext_dir}/encodings/src)" \
  "duckdb_extension_load(oracle SOURCE_DIR ${ext_dir}/oracle/src)" \
  "duckdb_extension_load(oraduck SOURCE_DIR ${ext_dir}/oraduck/src)" \
  "duckdb_extension_statically_link(autocomplete)" \
  "duckdb_extension_statically_link(quack)" \
  "duckdb_extension_statically_link(excel)" \
  "duckdb_extension_statically_link(fts)" \
  "duckdb_extension_statically_link(encodings)" \
  > "${ext_dir}/extensions_hpc.cmake" && cat "${ext_dir}/extensions_hpc.cmake"

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# COMPILACAO
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Configura o DuckDB com compiladores Intel, flags HPC, versao exata e extensoes
"${cmake_bin}" -S "${ver_dir}/src" -B "${ver_dir}/src/build" -G Ninja -DCMAKE_MAKE_PROGRAM="${ninja_bin}" -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_COMPILER="${c_compiler}" -DCMAKE_CXX_COMPILER="${cxx_compiler}" -DCMAKE_AR="${llvm_dir}/llvm-ar" -DCMAKE_RANLIB="${llvm_dir}/llvm-ranlib" -DCMAKE_C_FLAGS="${hpc_flags}" -DCMAKE_CXX_FLAGS="${hpc_flags}" -DCMAKE_EXE_LINKER_FLAGS="${hpc_ldflags}" -DCMAKE_SHARED_LINKER_FLAGS="${hpc_ldflags}" -DCMAKE_MODULE_LINKER_FLAGS="${hpc_ldflags}" -DCMAKE_PREFIX_PATH="${deps_dir}" -DCMAKE_INSTALL_PREFIX="${ver_dir}" -DOVERRIDE_GIT_DESCRIBE="v${duckdb_version}" -DDUCKDB_EXTENSION_CONFIGS="${ext_dir}/extensions_hpc.cmake" -DDUCKDB_OPTIMIZATION_PROFILE=NONE -DBUILD_UNITTESTS=OFF -DENABLE_SANITIZER=OFF -DENABLE_UBSAN=OFF 2>&1 | tee "${ver_dir}/configure.log" | tail --lines 5

# Confere a configuracao
grep -q "Build files have been written" "${ver_dir}/configure.log" && echo "Configuracao OK" || echo "ERRO: ver ${ver_dir}/configure.log. PARE AQUI"

# Compila motor, executavel e extensoes (demora; acompanhe com tail -f no log)
"${cmake_bin}" --build "${ver_dir}/src/build" -j "${build_jobs}" > "${ver_dir}/build.log" 2>&1 && echo "Compilacao OK" || { tail --lines 30 "${ver_dir}/build.log"; echo "ERRO: ver ${ver_dir}/build.log. PARE AQUI"; }

# Instala bin, lib e include na pasta da versao
"${cmake_bin}" --install "${ver_dir}/src/build" > "${ver_dir}/install.log" 2>&1 && echo "Instalacao OK" || echo "ERRO: ver ${ver_dir}/install.log"

# Copia cada extensao carregavel para extensions/<ext>/
for file in "${ver_dir}"/src/build/extension/*/*.duckdb_extension; do ext=$(basename "${file}" .duckdb_extension); mkdir -p "${ext_dir}/${ext}" && cp -f "${file}" "${ext_dir}/${ext}/" && echo "OK: ${ext_dir}/${ext}/${ext}.duckdb_extension" || { echo "ERRO ao copiar ${file}"; break; }; done

# ──────────────────────────────────────────────────────────────────────────────────────────────────
# VERIFICACAO
# ──────────────────────────────────────────────────────────────────────────────────────────────────

# Lista bibliotecas nao encontradas no executavel (vazio = OK)
ldd "${ver_dir}/bin/duckdb" | grep "not found"

# Lista bibliotecas nao encontradas nas extensoes (vazio = OK)
for file in "${ext_dir}"/*/*.duckdb_extension; do ldd "${file}" | grep "not found" && echo "  em ${file}"; done

# Mostra a versao do executavel (deve ser v<versao>)
"${ver_dir}/bin/duckdb" -version

# Carrega as extensoes oracle e oraduck pelo caminho e lista as extensoes carregadas
"${ver_dir}/bin/duckdb" -unsigned -c "LOAD '${ext_dir}/oracle/oracle.duckdb_extension'; LOAD '${ext_dir}/oraduck/oraduck.duckdb_extension'; LOAD '${ext_dir}/json/json.duckdb_extension'; SELECT extension_name, extension_version, install_mode FROM duckdb_extensions() WHERE loaded ORDER BY 1;"

## end
