#!/usr/bin/env bash
# f5/marca.sh: aplica a marca F5AcessoRemoto sobre o código da tag do RustDesk.
#
# Uso (na raiz do repositório, com o submódulo libs/hbb_common presente):
#     bash f5/marca.sh
#
# - Aplica tudo, para as três plataformas (Windows, Linux e macOS): o mesmo script roda nos
#   três workflows f5-*.yml, antes do build.
# - Cada troca confere que o trecho original existe (na quantidade esperada) e que a troca
#   aconteceu. Se não achar, para com erro. Nada é trocado em silêncio.
# - Rodar de novo é seguro: o que já foi trocado aparece como "já aplicado".
# - Os ícones e as logos vêm de f5/marca/ (ver f5/marca/LEIA-ME.md). Para testar com outra
#   pasta: F5_MARCA_DIR=/caminho bash f5/marca.sh
#
# Precisa de: bash, perl, cmp, base64 (o Git Bash do Windows e os runners do GitHub têm).
set -euo pipefail

RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$RAIZ"
MARCA="${F5_MARCA_DIR:-$RAIZ/f5/marca}"

# ---------------------------------------------------------------------------------------------
# Valores da F5 (decisões da F5, 22/12/2026)
# ---------------------------------------------------------------------------------------------
NOME="F5AcessoRemoto"                 # nome do programa: sem espaço e sem acento
NOME_MIN="f5acessoremoto"             # Linux: pacote, binário, serviço, .desktop
EMPRESA="F5 Soluções em TI"           # metadados (pode ter acento)
SERVIDOR="remoto.f5solucoesemti.com"  # ID e relay, portas padrão 21116/21117
API="https://remoto.f5solucoesemti.com"
# Chave PÚBLICA do hbbs, a mesma do instalador da F5 (conferida contra o hbbs em 04/10/2026).
# Pública: não é segredo. Nenhuma chave privada passa aqui.
CHAVE_PUBLICA="Al8OYTdFhKMT06bBNsSSi6h07qEfutit+Z+g2DHmoqQ="
BUNDLE_ID="com.f5solucoesemti.acessoremoto"
AZUL_CLARO="324788"                   # azul F5 no tema claro
AZUL_ESCURO="3B54A0"                  # azul F5 no tema escuro (e onde a interface tem uma cor só)
COPYRIGHT="Copyright © 2026 $EMPRESA. Baseado no RustDesk, © Purslane Tech Pte. Ltd. (AGPL-3.0)."
FONTE_URL="https://github.com/PedroSinged/rustdesk-f5"      # código-fonte deste fork (AGPL-3.0)
# FONTE_COMMIT_URL e LICENCA_URL apontam para o commit exato que está sendo marcado: ficam na
# "Conferência inicial", depois de ler o commit.

# ---------------------------------------------------------------------------------------------
# Ferramentas
# ---------------------------------------------------------------------------------------------
GRUPO=""
APLICADAS=0
JA_APLICADAS=0
RESUMO=()

falha() {
    echo "" >&2
    echo "ERRO [$GRUPO]: $*" >&2
    echo "Nada foi forçado. Corrija o motivo acima e rode de novo (o que já foi trocado fica como está)." >&2
    exit 1
}

secao() {
    GRUPO="$1"
    echo ""
    echo "== $GRUPO"
}

registrar() { # estado, arquivo, rótulo
    if [ "$1" = "aplicado" ]; then
        APLICADAS=$((APLICADAS + 1))
    else
        JA_APLICADAS=$((JA_APLICADAS + 1))
    fi
    RESUMO+=("$GRUPO|$2|$3|$1")
    printf '   %-12s %s: %s\n' "$1" "$2" "$3"
}

# Quantas vezes o texto literal $2 aparece no arquivo $1. Um "\n" no texto aceita LF ou CRLF
# (o checkout do Windows pode trazer CRLF).
contar() {
    F5_TXT="$2" perl -0777 -ne '
        my $p = quotemeta($ENV{F5_TXT});
        $p =~ s/\\\n/\\r?\\n/g;
        my $n = () = /$p/g;
        print $n;' -- "$1"
}

contem() { # texto, pedaço
    case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac
}

# guardar NOME <<'FIM' ... FIM: guarda o trecho do heredoc na variável NOME, sem o fim de linha
# do final. O heredoc fica fora de $(...), então aspas e parênteses do trecho não confundem
# nenhuma versão do bash.
guardar() {
    local _trecho
    _trecho="$(cat)"
    printf -v "$1" '%s' "$_trecho"
}

# trocar ROTULO ARQUIVO ORIGINAL NOVO [QUANTIDADE]
# Troca o texto literal ORIGINAL por NOVO. ORIGINAL tem que aparecer exatamente QUANTIDADE vezes
# (padrão 1); depois da troca, NOVO tem que aparecer e ORIGINAL não (a menos que NOVO o contenha).
trocar() {
    local rot="$1" arq="$2" de="$3" para="$4" n="${5:-1}"
    [ -f "$arq" ] || falha "$arq não existe ($rot)"
    local n_de n_para
    n_de=$(contar "$arq" "$de")
    n_para=$(contar "$arq" "$para")
    if [ "$n_para" -ge "$n" ] && { [ "$n_de" -eq 0 ] || contem "$para" "$de"; }; then
        registrar "já aplicado" "$arq" "$rot"
        return 0
    fi
    [ "$n_de" -eq "$n" ] || falha "$arq: esperava $n ocorrência(s) do trecho original e achei $n_de ($rot). Trecho: $de"
    F5_DE="$de" F5_PARA="$para" perl -0777 -i -pe '
        my $p = quotemeta($ENV{F5_DE});
        $p =~ s/\\\n/\\r?\\n/g;
        my $r = $ENV{F5_PARA};
        s/$p/$r/g;' -- "$arq"
    local d_de d_para
    d_de=$(contar "$arq" "$de")
    d_para=$(contar "$arq" "$para")
    [ "$d_para" -ge "$n" ] || falha "$arq: a troca não aconteceu ($rot)"
    if ! contem "$para" "$de"; then
        [ "$d_de" -eq 0 ] || falha "$arq: o trecho original continua lá depois da troca ($rot)"
    fi
    registrar "aplicado" "$arq" "$rot"
}

# Troca de nome em massa, para os arquivos de empacotamento do Linux: "rustdesk" vira
# "f5acessoremoto" e "RustDesk" vira "F5AcessoRemoto". Ficam como estão: "librustdesk" e
# "liblibrustdesk" (a biblioteca do Rust não muda de nome), endereços "github.com/rustdesk...",
# "rustdesk.com" e "rustdesk-org", e o crédito "baseado no RustDesk" das descrições.
# Com INICIO/FIM, só no trecho entre os dois textos.
# shellcheck disable=SC2016 # código perl: os $ são do perl, não do bash
PERL_RENOMEAR='
    sub ren {
        my $t = shift;
        $t =~ s{(?<!lib)(?<!github\.com/)(?<!github\.com/rustdesk/)rustdesk(?!\.com)(?!-org)}{f5acessoremoto}g;
        $t =~ s{(?<!lib)(?<!github\.com/)(?<!github\.com/rustdesk/)(?<!baseado no )RustDesk(?!\.com)}{F5AcessoRemoto}g;
        return $t;
    }
    sub sobra {
        my $t = shift;
        my $n = () = $t =~ m{(?<!lib)(?<!github\.com/)(?<!github\.com/rustdesk/)(?<!baseado no )rustdesk(?!\.com)(?!-org)}gi;
        return $n;
    }
    sub trecho {
        my ($t, $ini, $fim) = @_;
        return (0, length($t)) if $ini eq "";
        my $i = index($t, $ini);
        die "INICIO não encontrado\n" if $i < 0;
        my $j = index($t, $fim, $i + length($ini));
        die "FIM não encontrado\n" if $j < 0;
        return ($i, $j - $i);
    }
'

renomear() { # ROTULO ARQUIVO [INICIO FIM]
    local rot="$1" arq="$2" ini="${3:-}" fim="${4:-}"
    [ -f "$arq" ] || falha "$arq não existe ($rot)"
    local antes
    antes=$(F5_INI="$ini" F5_FIM="$fim" perl -0777 -ne "$PERL_RENOMEAR"'
        my ($i, $l) = trecho($_, $ENV{F5_INI}, $ENV{F5_FIM});
        print sobra(substr($_, $i, $l));' -- "$arq") || falha "$arq: trecho não encontrado ($rot)"
    if [ "$antes" -eq 0 ]; then
        if [ "$(contar "$arq" "$NOME_MIN")" -gt 0 ] || [ "$(contar "$arq" "$NOME")" -gt 0 ]; then
            registrar "já aplicado" "$arq" "$rot"
            return 0
        fi
        falha "$arq: não achei nenhum \"rustdesk\" para trocar ($rot)"
    fi
    F5_INI="$ini" F5_FIM="$fim" perl -0777 -i -pe "$PERL_RENOMEAR"'
        my ($i, $l) = trecho($_, $ENV{F5_INI}, $ENV{F5_FIM});
        substr($_, $i, $l) = ren(substr($_, $i, $l));' -- "$arq"
    local depois
    depois=$(F5_INI="$ini" F5_FIM="$fim" perl -0777 -ne "$PERL_RENOMEAR"'
        my ($i, $l) = trecho($_, $ENV{F5_INI}, $ENV{F5_FIM});
        print sobra(substr($_, $i, $l));' -- "$arq")
    [ "$depois" -eq 0 ] || falha "$arq: ainda sobrou \"rustdesk\" depois da troca ($rot)"
    registrar "aplicado" "$arq" "$rot ($antes ocorrência(s))"
}

# derivar ROTULO ORIGINAL NOVO: cria NOVO a partir de ORIGINAL, com a troca de nome do Linux.
# O ORIGINAL fica onde está (os arquivos do RustDesk não são apagados).
derivar() {
    local rot="$1" orig="$2" novo="$3"
    [ -f "$orig" ] || falha "$orig não existe ($rot)"
    local tmp
    tmp="$(mktemp)"
    perl -0777 -pe "$PERL_RENOMEAR"'$_ = ren($_);' -- "$orig" > "$tmp"
    local sobra
    sobra=$(perl -0777 -ne "$PERL_RENOMEAR"'print sobra($_);' -- "$tmp")
    [ "$sobra" -eq 0 ] || { rm -f "$tmp"; falha "$novo: ainda sobrou \"rustdesk\" ($rot)"; }
    instalar_arquivo "$rot" "$tmp" "$novo" novo
    rm -f "$tmp"
}

# instalar_arquivo ROTULO ORIGEM DESTINO substitui|novo
#   substitui: DESTINO tem que existir no código da tag (é um arquivo do RustDesk sendo trocado).
#   novo:      DESTINO não existe na tag (arquivo novo da F5).
instalar_arquivo() {
    local rot="$1" src="$2" dst="$3" modo="$4"
    [ -f "$src" ] || falha "origem $src não existe ($rot)"
    if [ -f "$dst" ] && cmp -s "$src" "$dst"; then
        registrar "já aplicado" "$dst" "$rot"
        return 0
    fi
    if [ "$modo" = "substitui" ] && [ ! -f "$dst" ]; then
        falha "$dst não existe: era para substituir um arquivo do RustDesk ($rot)"
    fi
    if [ "$modo" = "novo" ] && [ -e "$dst" ]; then
        falha "$dst já existe e é diferente do esperado ($rot)"
    fi
    mkdir -p "$(dirname "$dst")"
    cp -f "$src" "$dst"
    cmp -s "$src" "$dst" || falha "$dst: a cópia não confere ($rot)"
    registrar "aplicado" "$dst" "$rot"
}

# Tamanho de um PNG (LxA), lido do cabeçalho IHDR. Falha se não for PNG.
png_tamanho() {
    perl -e '
        open(my $f, "<:raw", $ARGV[0]) or die "não abre $ARGV[0]\n";
        read($f, my $h, 24) == 24 or die "curto demais: $ARGV[0]\n";
        substr($h, 0, 8) eq "\x89PNG\r\n\x1a\n" or die "não é PNG: $ARGV[0]\n";
        my ($w, $a) = unpack("NN", substr($h, 16, 8));
        print "${w}x${a}";' "$1"
}

# SVG que embute um PNG (para os lugares que pedem SVG: flutter/assets/icon.svg e o ícone
# "scalable" do Linux).
gerar_svg() { # PNG SAIDA
    local png="$1" out="$2" tam w a
    tam=$(png_tamanho "$png")
    w="${tam%x*}"
    a="${tam#*x}"
    {
        printf '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="%s" height="%s" viewBox="0 0 %s %s">' "$w" "$a" "$w" "$a"
        printf '<image width="%s" height="%s" xlink:href="data:image/png;base64,' "$w" "$a"
        base64 < "$png" | tr -d '\r\n'
        printf '"/></svg>\n'
    } > "$out"
}

# .icns do macOS montado a partir dos PNG (entradas PNG: ic11=32, ic12=64, ic07=128, ic08=256,
# ic13=256, ic09=512, ic14=512, ic10=1024). É o mesmo formato que o iconutil gera, montado em
# perl para dar o mesmo resultado em qualquer sistema (e poder ser conferido no Windows).
gerar_icns() { # SAIDA
    perl -e '
        my $out = shift;
        my $corpo = "";
        while (@ARGV) {
            my ($tipo, $arq) = splice(@ARGV, 0, 2);
            open(my $f, "<:raw", $arq) or die "não abre $arq\n";
            local $/;
            my $d = <$f>;
            $corpo .= $tipo . pack("N", length($d) + 8) . $d;
        }
        open(my $o, ">:raw", $out) or die "não grava $out\n";
        print $o "icns", pack("N", length($corpo) + 8), $corpo;' "$1" \
        ic11 "$MARCA/icone-32.png" \
        ic12 "$MARCA/icone-64.png" \
        ic07 "$MARCA/icone-128.png" \
        ic08 "$MARCA/icone-256.png" \
        ic13 "$MARCA/icone-256.png" \
        ic09 "$MARCA/icone-512.png" \
        ic14 "$MARCA/icone-512.png" \
        ic10 "$MARCA/icone-1024.png"
}

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# ---------------------------------------------------------------------------------------------
# Antes de trocar qualquer coisa: o código e os arquivos da marca estão no lugar?
# ---------------------------------------------------------------------------------------------
secao "Conferência inicial"
[ -f Cargo.toml ] || falha "rode na raiz do repositório rustdesk-f5"
[ -f libs/hbb_common/src/config.rs ] || falha "falta o submódulo: git submodule update --init libs/hbb_common"
grep -q '^version = "1.5.5"' Cargo.toml || falha "este script foi conferido contra a tag 1.5.5; Cargo.toml tem outra versão (ver CLAUDE.md: como subir de versão)"
command -v perl >/dev/null || falha "precisa de perl"
command -v cmp >/dev/null || falha "precisa de cmp"
command -v base64 >/dev/null || falha "precisa de base64"

faltam=""
confere_png() { # arquivo, tamanho esperado (vazio = qualquer)
    local arq="$MARCA/$1" esperado="$2" tam
    if [ ! -f "$arq" ]; then
        faltam="$faltam\n  - $1${esperado:+ (PNG $esperado)}"
        return 0
    fi
    tam=$(png_tamanho "$arq") || falha "$arq não é um PNG válido"
    if [ -n "$esperado" ] && [ "$tam" != "$esperado" ]; then
        falha "$arq tem $tam; precisa ter $esperado"
    fi
}
for t in 32 64 128 256 512 1024; do
    confere_png "icone-$t.png" "${t}x${t}"
done
confere_png "logo-tema-claro.png" ""
confere_png "logo-tema-escuro.png" ""
if [ ! -f "$MARCA/icone.ico" ]; then
    faltam="$faltam\n  - icone.ico (ícone do Windows, com 16 a 256 px)"
elif [ "$(head -c 4 "$MARCA/icone.ico" | od -An -tx1 | tr -d ' \n')" != "00000100" ]; then
    falha "$MARCA/icone.ico não é um arquivo .ico"
fi
if [ -n "$faltam" ]; then
    falha "faltam arquivos da marca em $MARCA (ver f5/marca/LEIA-ME.md):$(printf '%b' "$faltam")"
fi
echo "   ok: código da 1.5.5 e arquivos da marca em $MARCA"
# AGPL-3.0: quem recebe o programa tem que chegar ao código-fonte do commit que gerou aquele
# arquivo. O Sobre, a tela de instalação e o LEIA-ME do pacote apontam para este commit.
COMMIT="$(git rev-parse --verify HEAD 2>/dev/null)" || COMMIT="${GITHUB_SHA:-}"
[[ "$COMMIT" =~ ^[0-9a-f]{40}$ ]] || falha "não achei o commit que está sendo marcado (rode numa cópia do repositório git)"
FONTE_COMMIT_URL="$FONTE_URL/tree/$COMMIT"
LICENCA_URL="$FONTE_URL/blob/$COMMIT/LICENCE"
echo "   ok: commit $COMMIT (o código-fonte deste build)"

# =============================================================================================
# COMUM (as três plataformas)
# =============================================================================================
secao "Comum: nome e servidor"
CFG=libs/hbb_common/src/config.rs
trocar "nome do programa (APP_NAME)" "$CFG" \
    'pub static ref APP_NAME: RwLock<String> = RwLock::new("RustDesk".to_owned());' \
    "pub static ref APP_NAME: RwLock<String> = RwLock::new(\"$NOME\".to_owned());"
trocar "servidor de ID/relay padrão" "$CFG" \
    'pub const RENDEZVOUS_SERVERS: &[&str] = &["rs-ny.rustdesk.com"];' \
    "pub const RENDEZVOUS_SERVERS: &[&str] = &[\"$SERVIDOR\"];"
trocar "chave pública padrão do servidor (RS_PUB_KEY)" "$CFG" \
    'pub const RS_PUB_KEY: &str = "OeVuKk5nlHiXp+APNn0Y3pC1Iwpwn44JGqrQCsWqmBw=";' \
    "pub const RS_PUB_KEY: &str = \"$CHAVE_PUBLICA\";"
trocar "API padrão" src/common.rs \
    '    "https://admin.rustdesk.com".to_owned()' \
    "    \"$API\".to_owned()"
# using_public_server(): no RustDesk, "nenhum servidor próprio configurado" quer dizer o servidor
# público deles. Aqui o embutido é o da F5, então nunca é "público". O que muda em cada uso:
#   - connection_page.dart (rodapé): some o "configure seu próprio servidor" (link para
#     rustdesk.com/pricing); fica só "Pronto".
#   - client.rs (qualidade personalizada) e dialog.dart (janela de qualidade): a qualidade acima
#     de 100% e o FPS acima de 30 deixam de ser cortados quando a conexão passa pelo relay.
#   - peers_view.dart (lista): consulta quem está online a cada 6 s, sem limite de consultas.
#   - desktop_setting_page.dart (Rede): "Allow insecure TLS fallback" e "Disable UDP" apareceriam;
#     a troca logo abaixo as mantém escondidas.
#   - rendezvous_mediator.rs (registro no servidor): sem resposta, tenta de novo a cada 3 s, sem ir
#     espaçando até 30 s.
guardar SERV_PUBLICO <<'FIM'
#[inline]
pub fn using_public_server() -> bool {
    crate::get_custom_rendezvous_server(get_option("custom-rendezvous-server")).is_empty()
}
FIM
guardar SERV_PUBLICO_F5 <<'FIM'
#[inline]
pub fn using_public_server() -> bool {
    // F5AcessoRemoto (f5/marca.sh): o servidor embutido é o da F5, não o público do RustDesk.
    false
}
FIM
trocar "nunca \"servidor público\" (using_public_server)" src/common.rs \
    "$SERV_PUBLICO" \
    "$SERV_PUBLICO_F5"
# O rodapé começa achando que é servidor público e marca "Pronto" antes de perguntar ao Rust: o
# aviso podia piscar na abertura. Começa em falso também.
trocar "rodapé: não começa como \"servidor público\"" flutter/lib/desktop/pages/connection_page.dart \
    '  final _svcIsUsingPublicServer = true.obs;' \
    '  // F5AcessoRemoto (f5/marca.sh): nunca "servidor público" (using_public_server).
  final _svcIsUsingPublicServer = false.obs;'
# Configurações → Rede: o bloco que só aparece fora do servidor público traz "Allow insecure TLS
# fallback" (aceita certificado que não confere: enfraquece a conexão) e "Disable UDP" (o servidor
# da F5 não suporta). Ele continua escondido, como era antes de o using_public_server() virar
# falso. A linha divisória desse bloco fica dentro dele, então não sobra divisória solta.
guardar REDE_AVANCADA <<'FIM'
              if (!isWeb)
                futureBuilder(
                  future: bind.mainIsUsingPublicServer(),
FIM
guardar REDE_AVANCADA_F5 <<'FIM'
              // F5AcessoRemoto (f5/marca.sh): "Allow insecure TLS fallback" e "Disable UDP" ficam
              // escondidas (a primeira enfraquece a conexão; a segunda o servidor da F5 não
              // suporta), como no servidor público do RustDesk.
              if (false)
                futureBuilder(
                  future: bind.mainIsUsingPublicServer(),
FIM
trocar "Rede: sem \"Allow insecure TLS fallback\" nem \"Disable UDP\"" flutter/lib/desktop/pages/desktop_setting_page.dart \
    "$REDE_AVANCADA" \
    "$REDE_AVANCADA_F5"

secao "Comum: atualização desligada no código"
# check_software_update: o aviso de versão nova (consulta api.rustdesk.com).
trocar "check_software_update não faz nada" src/common.rs \
    'pub fn check_software_update() {' \
    '#[allow(unreachable_code)]
pub fn check_software_update() {
    // F5AcessoRemoto (f5/marca.sh): não procura versão nova no rustdesk.com.
    return;'
# do_check_software_update: quem de fato consulta api.rustdesk.com. O atualizador automático
# (updater.rs) chama esta função direto, sem passar pela trava de "cliente personalizado".
trocar "do_check_software_update não consulta nada" src/common.rs \
    'pub async fn do_check_software_update() -> hbb_common::ResultType<()> {' \
    '#[allow(unreachable_code)]
pub async fn do_check_software_update() -> hbb_common::ResultType<()> {
    // F5AcessoRemoto (f5/marca.sh): não consulta api.rustdesk.com; nunca há "versão nova".
    *SOFTWARE_UPDATE_URL.lock().unwrap() = "".to_string();
    return Ok(());'
# updater.rs: o atualizador automático, que baixaria e instalaria o RustDesk oficial.
trocar "atualizador automático não inicia" src/updater.rs \
    'pub fn start_auto_update() {' \
    '#[allow(unreachable_code)]
pub fn start_auto_update() {
    // F5AcessoRemoto (f5/marca.sh): sem atualizador automático (trocaria o cliente da F5
    // pelo RustDesk oficial).
    return;'
trocar "atualizador nunca baixa nem instala" src/updater.rs \
    'fn check_update(manually: bool) -> ResultType<()> {' \
    '#[allow(unreachable_code, unused_variables)]
fn check_update(manually: bool) -> ResultType<()> {
    // F5AcessoRemoto (f5/marca.sh): nunca baixa nem instala versão nova.
    return Ok(());'
# 1.5.x: o macOS ganhou um atualizador próprio, que roda como root no serviço (LaunchDaemon) e
# chama check_update_as_root uma vez por dia. Ele já pula cliente personalizado; aqui ele nem
# começa.
trocar "atualizador do macOS (root) não inicia" src/updater.rs \
    'pub fn start_auto_update_macos() {' \
    '#[allow(unreachable_code)]
pub fn start_auto_update_macos() {
    // F5AcessoRemoto (f5/marca.sh): sem atualizador automático no macOS (rodaria como root e
    // trocaria o cliente da F5 pelo RustDesk oficial).
    return;'
# 1.5.x: quem busca, no GitHub do RustDesk, os metadados assinados da versão nova (para o
# cartão de atualização e o botão de baixar). Nunca busca nada.
trocar "atualização: nunca busca os metadados no GitHub do RustDesk" src/updater/artifact.rs \
    'pub(super) fn verified_update_artifact_from_release_page_url(
    update_url: &str,
    query: &UpdateArtifactQuery<'"'"'_>,
) -> ResultType<VerifiedUpdateArtifact> {' \
    '#[allow(unreachable_code, unused_variables)]
pub(super) fn verified_update_artifact_from_release_page_url(
    update_url: &str,
    query: &UpdateArtifactQuery<'"'"'_>,
) -> ResultType<VerifiedUpdateArtifact> {
    // F5AcessoRemoto (f5/marca.sh): nunca busca atualização no GitHub do RustDesk.
    return Err(hbb_common::anyhow::anyhow!("F5AcessoRemoto: atualização desligada"));'
# Interface: o cartão "nova versão" com o botão de baixar do rustdesk.com e o link de changelog.
HOME_DART=flutter/lib/desktop/pages/desktop_home_page.dart
trocar "interface: sem cartão de versão nova" "$HOME_DART" \
    '  Widget buildHelpCards(String updateUrl) {' \
    '  Widget buildHelpCards(String updateUrl) {
    updateUrl = ""; // F5AcessoRemoto (f5/marca.sh): sem aviso de versão nova'
trocar "interface: sem link de download do rustdesk.com" "$HOME_DART" \
    "Uri.parse('https://rustdesk.com/download')" \
    "Uri.parse('' /* F5AcessoRemoto: sem download do rustdesk.com */)"
trocar "interface: sem link de changelog do RustDesk" "$HOME_DART" \
    "'https://github.com/rustdesk/rustdesk/releases/tag/\${bind.mainGetNewVersion()}'" \
    "'' /* F5AcessoRemoto: sem changelog do RustDesk */"

secao "Comum: WebRTC desligado (servidores STUN de fora)"
# 1.5.x: conexão direta por WebRTC. O ICE dele fala com servidores STUN públicos
# (DEFAULT_ICE_SERVERS em libs/hbb_common/src/webrtc.rs: Cloudflare, Google, antisip e Nextcloud),
# o que mostra o IP da máquina a eles. Com servidor próprio a opção já começa desligada para
# quem conecta, mas quem recebe a conexão responde ao WebRTC sem olhar a opção
# (rendezvous_mediator.rs: "No enable-webrtc check here"). No F5AcessoRemoto, nenhum dos dois lados
# usa WebRTC: a conexão segue pelo caminho da 1.4.9 (direta pelo servidor de ID ou relay da F5).
trocar "WebRTC: quem conecta nunca oferece" src/common.rs \
    'pub fn get_webrtc_enabled() -> bool {
    config::option2bool(
        keys::OPTION_ENABLE_WEBRTC,
        &get_local_option(keys::OPTION_ENABLE_WEBRTC),
    )
}' \
    'pub fn get_webrtc_enabled() -> bool {
    // F5AcessoRemoto (f5/marca.sh): sem WebRTC (o ICE falaria com servidores STUN de fora).
    false
}'
trocar "WebRTC: quem recebe a conexão nunca responde" src/rendezvous_mediator.rs \
    '        let webrtc_viable = !ph.webrtc_sdp_offer.is_empty()' \
    '        // F5AcessoRemoto (f5/marca.sh): nunca responde WebRTC (o ICE falaria com servidores
        // STUN de fora). A conexão segue pelo caminho de sempre (direta ou pelo relay da F5).
        let webrtc_viable = false
            && !ph.webrtc_sdp_offer.is_empty()'
trocar "WebRTC: sem a opção nas Configurações (Rede)" flutter/lib/desktop/pages/desktop_setting_page.dart \
    '      if (!incomingOnly) ...webrtcOptions(context),' \
    '      // F5AcessoRemoto (f5/marca.sh): sem WebRTC, então sem a opção (nem o atraso do relay).
      if (false && !incomingOnly) ...webrtcOptions(context),'

secao "Comum: textos (src/lang/*.rs)"
# Troca "RustDesk" por "F5AcessoRemoto" só nos textos traduzidos (o segundo campo de cada par).
# As chaves ficam como estão: a interface procura a tradução pela chave original. Ficam de fora
# "powered_by_me" (crédito ao RustDesk) e "upgrade_rustdesk_server_pro*" (nome de produto), que o
# próprio src/lang.rs também não troca.
# shellcheck disable=SC2016 # código perl: os $ são do perl, não do bash
PERL_IDIOMA='
    sub troca_valor {
        my ($pre, $chave, $valor, $fim) = @_;
        return $pre . $valor . $fim
            if $chave eq "powered_by_me" || $chave =~ /^upgrade_rustdesk_server_pro/;
        $valor =~ s/RustDesk/F5AcessoRemoto/g;
        return $pre . $valor . $fim;
    }
    sub conta_valor {
        my ($chave, $valor) = @_;
        return 0 if $chave eq "powered_by_me" || $chave =~ /^upgrade_rustdesk_server_pro/;
        my $n = () = $valor =~ /RustDesk/g;
        return $n;
    }
    our $RE = qr/^(\s*\("((?:[^"\\]|\\.)*)",\s*")((?:[^"\\]|\\.)*)(")/m;
'
# A conferência de "já aplicado" usa o português do Brasil (src/lang/pt_BR.rs; era ptbr.rs na 1.4.9).
[ -f src/lang/pt_BR.rs ] || falha "src/lang/pt_BR.rs não existe (o arquivo do português do Brasil mudou de nome?)"
idioma_total=0
idioma_arquivos=0
for arq in src/lang/*.rs; do
    antes=$(perl -0777 -ne "$PERL_IDIOMA"'
        my $n = 0;
        while (/^(\s*\("((?:[^"\\]|\\.)*)",\s*")((?:[^"\\]|\\.)*)(")/mg) { $n += conta_valor($2, $3); }
        print $n;' -- "$arq")
    [ "$antes" -eq 0 ] && continue
    perl -0777 -i -pe "$PERL_IDIOMA"'
        s/^(\s*\("((?:[^"\\]|\\.)*)",\s*")((?:[^"\\]|\\.)*)(")/troca_valor($1, $2, $3, $4)/mge;' -- "$arq"
    depois=$(perl -0777 -ne "$PERL_IDIOMA"'
        my $n = 0;
        while (/^(\s*\("((?:[^"\\]|\\.)*)",\s*")((?:[^"\\]|\\.)*)(")/mg) { $n += conta_valor($2, $3); }
        print $n;' -- "$arq")
    [ "$depois" -eq 0 ] || falha "$arq: sobrou \"RustDesk\" em texto traduzido"
    idioma_total=$((idioma_total + antes))
    idioma_arquivos=$((idioma_arquivos + 1))
done
if [ "$idioma_total" -gt 0 ]; then
    registrar "aplicado" "src/lang/*.rs" "\"RustDesk\" -> \"$NOME\" em $idioma_total texto(s) de $idioma_arquivos arquivo(s)"
elif [ "$(contar src/lang/pt_BR.rs "$NOME")" -gt 0 ]; then
    registrar "já aplicado" "src/lang/*.rs" "\"RustDesk\" -> \"$NOME\" nos textos"
else
    falha "src/lang: não achei nenhum \"RustDesk\" nos textos traduzidos"
fi

secao "Comum: cor de destaque (azul F5)"
# A 1.4.9 tem uma cor de destaque só (constante MyTheme.accent, usada nos dois temas): vai o
# azul do tema escuro, #3B54A0. O ColorScheme é por tema, então lá vai #324788 no claro.
COMMON_DART=flutter/lib/common.dart
trocar "MyTheme.accent" "$COMMON_DART" \
    'static const Color accent = Color(0xFF0071FF);' \
    "static const Color accent = Color(0xFF$AZUL_ESCURO);"
trocar "MyTheme.accent50" "$COMMON_DART" \
    'static const Color accent50 = Color(0x770071FF);' \
    "static const Color accent50 = Color(0x77$AZUL_ESCURO);"
trocar "MyTheme.accent80" "$COMMON_DART" \
    'static const Color accent80 = Color(0xAA0071FF);' \
    "static const Color accent80 = Color(0xAA$AZUL_ESCURO);"
trocar "MyTheme.button" "$COMMON_DART" \
    'static const Color button = Color(0xFF2C8CFF);' \
    "static const Color button = Color(0xFF$AZUL_ESCURO);"
trocar "cor dos avisos (info)" "$COMMON_DART" \
    '  return Color(0xFF2C8CFF);' \
    "  return Color(0xFF$AZUL_ESCURO);"
trocar "ColorScheme do tema claro" "$COMMON_DART" \
    'primary: Colors.blue, secondary: accent, background: grayBg),' \
    "primary: Color(0xFF$AZUL_CLARO), secondary: accent, background: grayBg),"
trocar "ColorScheme do tema escuro" "$COMMON_DART" \
    'ColorScheme.dark(
      primary: Colors.blue,' \
    "ColorScheme.dark(
      primary: Color(0xFF$AZUL_ESCURO),"
trocar "faixa do Sobre (configurações)" flutter/lib/desktop/pages/desktop_setting_page.dart \
    'decoration: const BoxDecoration(color: Color(0xFF2c8cff)),' \
    "decoration: const BoxDecoration(color: Color(0xFF$AZUL_ESCURO)),"
trocar "degradê da janela de conexão recebida" flutter/lib/desktop/pages/server_page.dart \
    '            Color(0xff00bfe1),
            Color(0xff0071ff),' \
    "            Color(0xFF$AZUL_ESCURO),
            Color(0xFF$AZUL_CLARO),"

secao "Comum: bandeja sem \"Parar serviço\" e crédito da F5 no Sobre"
# Bandeja (src/tray.rs): o item "Parar serviço" sai do menu (decisão da F5, 23/12/2026). Na
# 1.4.9 ele só sai com a opção embutida hide-stop-service = Y; aqui fica sempre escondido.
# O botão "Parar" do cartão "Serviço" nas Configurações (desktop_setting_page.dart, _General,
# service()) fica como está: ele pede administrador (UAC no Windows; no Linux, uma janela do
# próprio programa pede a senha de um usuário com sudo; no macOS, a senha de administrador).
trocar "bandeja: sem \"Parar serviço\"" src/tray.rs \
    '    let hide_stop_service = crate::ui_interface::get_builtin_option(
        keys::OPTION_HIDE_STOP_SERVICE,
    ) == "Y";' \
    '    // F5AcessoRemoto (f5/marca.sh): a bandeja nunca oferece "Parar serviço".
    let hide_stop_service = true;'
# Sobre (Configurações): uma linha logo abaixo da versão, com o link do código-fonte deste fork
# (AGPL-3.0). O copyright da Purslane e o "Powered by RustDesk" ficam como estão.
SOBRE_VERSAO=$(cat <<'FIM'
              SelectionArea(
                  child: Text('${translate('Version')}: $version')
                      .marginSymmetric(vertical: 4.0)),
FIM
)
SOBRE_F5=$(cat <<'FIM'
              // F5AcessoRemoto (f5/marca.sh): de quem é esta versão e onde está o código deste
              // build, no commit exato que o gerou (AGPL-3.0).
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                      'Versão da F5 Soluções em TI, baseada no RustDesk (AGPL-3.0): '),
                  InkWell(
                      onTap: () {
                        launchUrlString(
                            '@FONTE_COMMIT_URL@');
                      },
                      child: Text(
                        'código-fonte (commit @COMMIT_CURTO@)',
                        style: linkStyle,
                      )),
                ],
              ).marginSymmetric(vertical: 4.0),
FIM
)
SOBRE_F5="${SOBRE_F5//@FONTE_COMMIT_URL@/$FONTE_COMMIT_URL}"
SOBRE_F5="${SOBRE_F5//@COMMIT_CURTO@/${COMMIT:0:7}}"
trocar "Sobre: linha da F5 abaixo da versão" flutter/lib/desktop/pages/desktop_setting_page.dart \
    "$SOBRE_VERSAO" \
    "$SOBRE_VERSAO
$SOBRE_F5"

secao "Comum: textos e links do RustDesk que o usuário via"
# Achados pela verificação (f5/verificar.sh). Ficam de propósito, como crédito: o "Powered by
# RustDesk" e o copyright da Purslane (ver f5/verificar-excecoes.txt).
# Sobre: "Declaração de Privacidade" e "Website" abriam as páginas da empresa do RustDesk, que
# tratam do servidor público dela, não do F5AcessoRemoto (que usa o servidor da F5).
guardar SOBRE_LINKS <<'FIM'
              InkWell(
                  onTap: () {
                    launchUrlString('https://rustdesk.com/privacy.html');
                  },
                  child: Text(
                    translate('Privacy Statement'),
                    style: linkStyle,
                  ).marginSymmetric(vertical: 4.0)),
              InkWell(
                  onTap: () {
                    launchUrlString('https://rustdesk.com');
                  },
                  child: Text(
                    translate('Website'),
                    style: linkStyle,
                  ).marginSymmetric(vertical: 4.0)),
FIM
guardar SOBRE_LINKS_F5 <<'FIM'
              // F5AcessoRemoto (f5/marca.sh): sem "Declaração de Privacidade" e "Website" do
              // RustDesk (são da empresa do RustDesk e do servidor público dela).
FIM
trocar "Sobre: sem a privacidade e o site do RustDesk" flutter/lib/desktop/pages/desktop_setting_page.dart \
    "$SOBRE_LINKS" \
    "$SOBRE_LINKS_F5"
# Tela de instalação: "Ao iniciar a instalação, você concorda com o acordo de licença" levava à
# página de privacidade do RustDesk. A licença deste programa é a AGPL-3.0 do fork.
trocar "instalação: o acordo de licença é a AGPL-3.0 do fork" flutter/lib/desktop/pages/install_page.dart \
    "'https://rustdesk.com/privacy.html'" \
    "'$LICENCA_URL'" 2
# Autenticação em dois fatores: o aplicativo autenticador mostrava "RustDesk Login".
trocar "2FA: emissor com o nome do programa" src/auth_2fa.rs \
    'const ISSUER: &str = "RustDesk";' \
    "const ISSUER: &str = \"$NOME\";"
# Linux (KDE com X11): para limpar a área de transferência de arquivos, o programa põe este texto
# nela; quem colar depois vê o texto.
trocar "Linux: texto que limpa a área de transferência" src/clipboard.rs \
    '"RustDesk placeholder to clear the file clipboard"' \
    "\"$NOME placeholder to clear the file clipboard\""
# Windows: as caixas com a saída dos comandos de linha (--get-id, --version...) tinham o título
# "RustDesk Output".
trocar "Windows: título da caixa de saída dos comandos" src/platform/windows.rs \
    '    let caption = "RustDesk Output"' \
    "    let caption = \"$NOME Output\""

secao "Comum: links de documentação que o f5/INSTALAR.md responde"
# Os links de ajuda do RustDesk levam à documentação dele. Onde o f5/INSTALAR.md deste commit
# responde o assunto, o link vai para ele (decisão de 24/12/2026); os outros ficam (exceções da
# regra 2): X11 e Wayland no Linux, a tela de login com Wayland e as permissões do macOS.
INSTALAR_X11="$FONTE_URL/blob/$COMMIT/f5/INSTALAR.md#x11-e-wayland"
INSTALAR_MAC="$FONTE_URL/blob/$COMMIT/f5/INSTALAR.md#permiss%C3%B5es-do-macos"
grep -q '^### X11 e Wayland$' f5/INSTALAR.md || falha "f5/INSTALAR.md não tem o título \"### X11 e Wayland\" (o link de ajuda aponta para ele)"
grep -q '^### Permissões do macOS$' f5/INSTALAR.md || falha "f5/INSTALAR.md não tem o título \"### Permissões do macOS\" (o link de ajuda aponta para ele)"
trocar "ajuda do Linux: X11 e Wayland (avisos da tela inicial)" flutter/lib/desktop/pages/desktop_home_page.dart \
    "'https://rustdesk.com/docs/en/client/linux/#x11-required'" \
    "'$INSTALAR_X11'" 2
trocar "ajuda do Linux: tela de login com Wayland (avisos da tela inicial)" flutter/lib/desktop/pages/desktop_home_page.dart \
    "'https://rustdesk.com/docs/en/client/linux/#login-screen'" \
    "'$INSTALAR_X11'" 2
trocar "ajuda do Linux: X11 e Wayland (erro da sessão)" src/client.rs \
    'pub const SCRAP_X11_REF_URL: &str = "https://rustdesk.com/docs/en/manual/linux/#x11-required";' \
    "pub const SCRAP_X11_REF_URL: &str = \"$INSTALAR_X11\";"
trocar "ajuda do Linux: tela de login com Wayland (erro da sessão)" src/client.rs \
    '            link: "https://rustdesk.com/docs/en/manual/linux/#login-screen",' \
    "            link: \"$INSTALAR_X11\","
trocar "ajuda do macOS: permissões (texto)" src/lang/en.rs \
    '("doc_mac_permission", "https://rustdesk.com/docs/en/client/mac/#enable-permissions"),' \
    "(\"doc_mac_permission\", \"$INSTALAR_MAC\"),"
trocar "ajuda do Linux: Wayland (texto)" src/lang/en.rs \
    '("doc_fix_wayland", "https://rustdesk.com/docs/en/client/linux/#x11-required"),' \
    "(\"doc_fix_wayland\", \"$INSTALAR_X11\"),"

secao "Comum: links rustdesk:// também abrem o F5AcessoRemoto"
# O painel da F5 (Conectar, Terminal (admin), a lista) abre os links com rustdesk://, e o
# navegador não sabe qual programa está instalado. Então o cliente aceita os dois esquemas: o
# próprio (get_uri_prefix() / mainUriPrefixSync(), que continua f5acessoremoto://) e o rustdesk://.
# Quem lê o link (urlLinkToCmdArgs, em common.dart) não olha o esquema, só o que vem depois dele:
# os dois esquemas dão os mesmos comandos (<ID>, connection/new, terminal, terminal-admin,
# file-transfer...), e as travas de config e password por link ficam como estão nos dois.
# Por onde o link chega:
#   - Windows, programa fechado: vem como argumento; o main.dart lê pelo uni_links_desktop
#     (getInitialLink) e, se não der, pelo handleUriLink(cmdArgs), que compara com o esquema.
#   - Windows, programa aberto: o main.cpp manda o link para a janela aberta (WM_COPYDATA do
#     uni_links_desktop), e o listenUniLinks entrega ao handleUriLink (sem comparar o esquema).
#   - Linux: o core_main.rs manda pelo D-Bus (try_send_by_dbus) e o model.dart recebe em
#     onUrlSchemeReceived, que compara com o esquema. macOS: o delegate.rs recebe do sistema e
#     manda pelo IPC até o mesmo onUrlSchemeReceived.
guardar LINK_RS_VAZIO <<'FIM'
#[inline]
pub fn is_empty_uni_link(arg: &str) -> bool {
    let prefix = crate::get_uri_prefix();
    if !arg.starts_with(&prefix) {
        return false;
    }
    arg[prefix.len()..].chars().all(|c| c == '/')
}
FIM
guardar LINK_RS_VAZIO_F5 <<'FIM'
/// F5AcessoRemoto (f5/marca.sh): o painel da F5 abre os links com rustdesk://, e este programa
/// atende esse esquema também, além do próprio (get_uri_prefix() continua o do programa).
pub const F5_URI_PREFIX_RUSTDESK: &str = "rustdesk://";

/// F5AcessoRemoto (f5/marca.sh): o que vem depois do esquema, se o texto for um link de um dos
/// dois esquemas aceitos.
pub fn f5_uni_link_sem_prefixo(arg: &str) -> Option<&str> {
    let prefix = crate::get_uri_prefix();
    if let Some(resto) = arg.strip_prefix(prefix.as_str()) {
        return Some(resto);
    }
    arg.strip_prefix(F5_URI_PREFIX_RUSTDESK)
}

/// F5AcessoRemoto (f5/marca.sh): o texto é um link de um dos dois esquemas aceitos?
#[inline]
pub fn f5_is_uni_link(arg: &str) -> bool {
    f5_uni_link_sem_prefixo(arg).is_some()
}

#[inline]
pub fn is_empty_uni_link(arg: &str) -> bool {
    // F5AcessoRemoto (f5/marca.sh): vale para os dois esquemas.
    let Some(resto) = f5_uni_link_sem_prefixo(arg) else {
        return false;
    };
    resto.chars().all(|c| c == '/')
}
FIM
trocar "Rust: link vazio (só abrir o programa) nos dois esquemas" src/common.rs \
    "$LINK_RS_VAZIO" \
    "$LINK_RS_VAZIO_F5"
# Linux: o link que chega como argumento vai pelo D-Bus para o programa aberto.
trocar "Rust: link por argumento no Linux (D-Bus) nos dois esquemas" src/core_main.rs \
    '    if args.len() > 0 && args[0].starts_with(&crate::get_uri_prefix()) {' \
    '    // F5AcessoRemoto (f5/marca.sh): aceita também os links rustdesk://.
    if args.len() > 0 && crate::common::f5_is_uni_link(&args[0]) {'
guardar LINK_DART_HANDLE <<'FIM'
// uri link handler
bool handleUriLink({List<String>? cmdArgs, Uri? uri, String? uriString}) {
  List<String>? args;
  if (cmdArgs != null && cmdArgs.isNotEmpty) {
    args = cmdArgs;
    // rustdesk <uri link>
    if (args[0].startsWith(bind.mainUriPrefixSync())) {
FIM
guardar LINK_DART_HANDLE_F5 <<'FIM'
/// F5AcessoRemoto (f5/marca.sh): o painel da F5 abre os links com rustdesk://, e este programa
/// atende esse esquema também, além do próprio (bind.mainUriPrefixSync() continua o do programa).
const String kF5UriPrefixRustdesk = 'rustdesk://';

/// F5AcessoRemoto (f5/marca.sh): o texto é um link de um dos dois esquemas aceitos?
bool f5IsUriLink(String s) =>
    s.startsWith(bind.mainUriPrefixSync()) || s.startsWith(kF5UriPrefixRustdesk);

// uri link handler
bool handleUriLink({List<String>? cmdArgs, Uri? uri, String? uriString}) {
  List<String>? args;
  if (cmdArgs != null && cmdArgs.isNotEmpty) {
    args = cmdArgs;
    // rustdesk <uri link>
    if (f5IsUriLink(args[0])) {
FIM
trocar "Dart: link na linha de comando (programa fechado) nos dois esquemas" "$COMMON_DART" \
    "$LINK_DART_HANDLE" \
    "$LINK_DART_HANDLE_F5"
trocar "Dart: link do D-Bus (Linux) e do IPC (macOS) nos dois esquemas" flutter/lib/models/model.dart \
    '    if (url.startsWith(bind.mainUriPrefixSync()) &&' \
    '    // F5AcessoRemoto (f5/marca.sh): aceita também os links rustdesk://.
    if (f5IsUriLink(url) &&'
# Celular (QR de imagem): a F5 não gera o app de celular, mas fica igual aos outros pontos.
trocar "Dart: QR com link (celular) nos dois esquemas" flutter/lib/mobile/pages/scan_page.dart \
    '        if (result.text.startsWith(bind.mainUriPrefixSync())) {' \
    '        // F5AcessoRemoto (f5/marca.sh): aceita também os links rustdesk://.
        if (f5IsUriLink(result.text)) {'
# Link vindo de qualquer página: o ID não pode trazer outro servidor. No RustDesk, um ID
# "<ID>@<servidor>?key=..." (ou "<ID>/r@<servidor>", "<ID>@public") faz o cliente conectar por
# aquele servidor e mandar, no pedido de login, o ID desta máquina com o servidor dela e o nome do
# usuário (create_login_msg, em src/client.rs). O painel da F5 só abre rustdesk://connect/<ID>, e
# este programa só conecta pelo servidor da F5. Todo link (argumento, uni_links, D-Bus, IPC) e
# todo "--connect <ID>" da linha de comando passam pelo handleUriLink: a trava fica lá. O
# "terminal admin" só é ligado depois da trava, para um link recusado não deixar a marca ligada
# para o próximo terminal. Quem digita "<ID>@<servidor>" na tela de conexão é recusado mais abaixo
# (connect() e Client::_start).
trocar "Dart: link com outro servidor no ID (1/3: marca do terminal admin)" "$COMMON_DART" \
    '  bool? forceRelay;
  var loginMethod = '"''"';
  for (int i = 0; i < args.length; i++) {' \
    '  bool? forceRelay;
  // F5AcessoRemoto (f5/marca.sh): o terminal admin só vale depois de conferir o ID (abaixo).
  bool f5TerminalAdmin = false;
  var loginMethod = '"''"';
  for (int i = 0; i < args.length; i++) {'
trocar "Dart: link com outro servidor no ID (2/3: terminal admin depois da conferência)" "$COMMON_DART" \
    "      case '--terminal-admin':
        setEnvTerminalAdmin();
        type = UriLinkType.terminal;" \
    "      case '--terminal-admin':
        f5TerminalAdmin = true;
        type = UriLinkType.terminal;"
trocar "Dart: link com outro servidor no ID (3/3: a trava)" "$COMMON_DART" \
    '  if (type != null && id != null) {
    switch (type) {
      case UriLinkType.remoteDesktop:' \
    "  // F5AcessoRemoto (f5/marca.sh): nada de \"<ID>@<servidor>\" vindo de link ou da linha de
  // comando: este programa só conecta pelo servidor da F5 (ver o f5/marca.sh).
  if (id != null && (id.contains('@') || id.toLowerCase().contains('%40'))) {
    debugPrint('Ignore uri link: the id carries another server.');
    return false;
  }
  if (f5TerminalAdmin) {
    setEnvTerminalAdmin();
  }
  if (type != null && id != null) {
    switch (type) {
      case UriLinkType.remoteDesktop:"

# <ID>@<servidor> digitado à mão (ou vindo do catálogo, das sessões recentes ou da linha de
# comando): o F5AcessoRemoto é preso ao servidor da F5. O RustDesk usa o que vem depois do "@"
# como o servidor da conexão (other_server, em src/client.rs) e manda para ele, no pedido de login,
# o ID desta máquina e o nome do usuário. Recusado em dois lugares: no Rust, em Client::_start, por
# onde passa toda conexão de saída (o erro aparece na janela da sessão), e no Dart, no connect() da
# tela de conexão, que avisa antes de abrir a janela.
F5_MSG_SERVIDOR='O F5AcessoRemoto só conecta pelo servidor da F5. Tire do ID o @ e o que vem depois dele.'
trocar "ID com outro servidor: recusado em toda conexão de saída (Rust)" src/client.rs \
    '        let other_server = interface.get_lch().read().unwrap().other_server.clone();
        let (peer, other_server, key, token) = if let Some((a, b, c)) = other_server.as_ref() {' \
    "        let other_server = interface.get_lch().read().unwrap().other_server.clone();
        // F5AcessoRemoto (f5/marca.sh): preso ao servidor da F5; um ID com outro servidor
        // (\"<ID>@<servidor>\") é recusado aqui, por onde passa toda conexão de saída.
        if other_server.is_some() {
            bail!(\"$F5_MSG_SERVIDOR\");
        }
        let (peer, other_server, key, token) = if let Some((a, b, c)) = other_server.as_ref() {"
trocar "ID com outro servidor: recusado na tela de conexão, com aviso (Dart)" "$COMMON_DART" \
    "  id = id.replaceAll(' ', '');
  final oldId = id;" \
    "  id = id.replaceAll(' ', '');
  // F5AcessoRemoto (f5/marca.sh): preso ao servidor da F5; um ID com outro servidor
  // (\"<ID>@<servidor>\") é recusado antes de abrir a janela da sessão.
  if (id.contains('@') || id.toLowerCase().contains('%40')) {
    showToast('$F5_MSG_SERVIDOR', timeout: const Duration(seconds: 8));
    return;
  }
  final oldId = id;"

secao "Comum: o programa para de verdade quando o serviço para (janela, bandeja e status)"
# Com o programa instalado e o serviço parado (o agente da F5 para o serviço fora do atendimento),
# nada do programa pode voltar a aceitar acesso, e o que aparece tem que dizer a verdade. Não é
# esconder o programa: o acesso remoto só existe com o serviço no ar, e aí tudo aparece.
# C. A janela não vira servidor. O RustDesk faz a janela procurar o serviço pelo pipe e, sem achar,
#    virar ela mesma o servidor (start_server(false, no_server), em src/server.rs), o que deixava
#    a máquina acessível como o usuário logado. Com o programa instalado, ela espera o serviço,
#    como no --no-server. A cópia portátil, numa máquina sem instalação, continua como no RustDesk.
CORE_MAIN=src/core_main.rs
trocar "janela: com o programa instalado, nunca vira servidor (espera o serviço)" "$CORE_MAIN" \
    '        std::thread::spawn(move || crate::start_server(false, no_server));' \
    '        // F5AcessoRemoto (f5/marca.sh): com o programa instalado nesta máquina, a janela nunca
        // vira servidor: com o serviço parado, ela espera o serviço (como no --no-server). Só a
        // cópia portátil, numa máquina sem instalação, continua virando servidor (como no RustDesk).
        let no_server = no_server || crate::platform::is_installed();
        std::thread::spawn(move || crate::start_server(false, no_server));'
# Status da janela: sem o pipe do serviço, o RustDesk mostra "não pronto" (status_num -1), o mesmo
# de quando o servidor de ID não responde. Aqui o "sem serviço" vira -2, e a janela diz a verdade.
trocar "status: sem o serviço é -2 (não o -1 de \"servidor de ID fora\")" src/ui_interface.rs \
    '        *UI_STATUS.lock().unwrap() = UiStatus {
            status_num: -1,' \
    '        // F5AcessoRemoto (f5/marca.sh): -2 = o pipe do serviço não responde (serviço parado);
        // o -1 fica para o servidor de ID fora. A janela mostra a mensagem da F5 (connection_page.dart).
        *UI_STATUS.lock().unwrap() = UiStatus {
            status_num: -2,'
CONN_DART=flutter/lib/desktop/pages/connection_page.dart
trocar "status: estado \"serviço parado\" na janela" "$CONN_DART" \
    "  final _svcStopped = Get.find<RxBool>(tag: 'stop-service');" \
    "  final _svcStopped = Get.find<RxBool>(tag: 'stop-service');
  // F5AcessoRemoto (f5/marca.sh): programa instalado e o serviço parado (status -2, sem o pipe).
  final _f5ServicoParado = false.obs;"
trocar "status: lê o \"serviço parado\" (status -2, programa instalado)" "$CONN_DART" \
    "    final statusNum = status['status_num'] as int;
    if (statusNum == 0) {" \
    "    final statusNum = status['status_num'] as int;
    _f5ServicoParado.value = statusNum == -2 && bind.mainIsInstalled();
    if (statusNum == 0) {"
trocar "status: a mensagem da F5 com o serviço parado" "$CONN_DART" \
    '      _svcStopped.value
          ? translate("Service is not running")' \
    "      _f5ServicoParado.value
          ? 'O acesso remoto está desligado. A F5 liga quando for atender.'
          : _svcStopped.value
          ? translate(\"Service is not running\")"
trocar "status: o ponto fica laranja com o serviço parado" "$CONN_DART" \
    '                color: _svcStopped.value ||' \
    '                color: _f5ServicoParado.value || _svcStopped.value ||'
# C, pela linha de comando: no Windows, o --server de verdade é aberto pelo serviço, como SYSTEM
# (launch_server -> launch_privileged_process, em src/platform/windows.rs). Com o programa
# instalado e o serviço parado, um "F5AcessoRemoto.exe --server" aberto à mão por um usuário viraria
# servidor e deixaria a máquina acessível, como a janela fazia: ele sai.
trocar "linha de comando: --server fora do serviço (não SYSTEM) sai, com o programa instalado" "$CORE_MAIN" \
    '            log::info!("start --server with user {}", crate::username());' \
    '            log::info!("start --server with user {}", crate::username());
            // F5AcessoRemoto (f5/marca.sh): no Windows, o --server de verdade é aberto pelo
            // serviço, como SYSTEM. Com o programa instalado, um --server aberto à mão (com o
            // serviço parado) deixaria a máquina acessível: sai.
            #[cfg(windows)]
            if crate::platform::is_installed() && !crate::platform::is_root() {
                log::warn!("F5AcessoRemoto: --server fora do serviço (não é SYSTEM); recusado");
                return None;
            }'
# A. A bandeja do Windows sai quando o serviço some. Ela já consulta o pipe do --server a cada
#    segundo para contar as sessões; agora um vigia também pergunta ao gerenciador de serviços do
#    Windows. Só sai depois de 15 s seguidos sem o serviço E sem o pipe: uma falha rápida do pipe,
#    uma troca de sessão ou um acesso em andamento (que só existe com o serviço no ar) não a derrubam.
#    Aberta com o serviço parado (no login, pelo atalho da pasta Inicializar), ela espera até 15 s e
#    sai sem mostrar o ícone (abaixo, no --tray).
TRAY_RS=src/tray.rs
guardar BANDEJA_VIGIA <<'RUST'
#[cfg(windows)]
use std::time::Duration;

// F5AcessoRemoto (f5/marca.sh): a bandeja do Windows sai quando o serviço some e volta com ele (o
// --server a abre de novo). Só sai depois de F5_SEM_SERVICO_SEG segundos seguidos sem o serviço no
// gerenciador de serviços do Windows E sem resposta do pipe do --server.
#[cfg(windows)]
const F5_SEM_SERVICO_SEG: u64 = 15;
#[cfg(windows)]
static F5_PIPE_OK: Mutex<Option<std::time::Instant>> = Mutex::new(None);
#[cfg(windows)]
static F5_SAIR: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

#[cfg(windows)]
fn f5_pipe_respondeu() {
    *F5_PIPE_OK.lock().unwrap() = Some(std::time::Instant::now());
}

#[cfg(windows)]
fn f5_vigia_servico() {
    let limite = Duration::from_secs(F5_SEM_SERVICO_SEG);
    let mut parado_desde: Option<std::time::Instant> = None;
    loop {
        let pipe_recente = F5_PIPE_OK
            .lock()
            .unwrap()
            .map_or(false, |t| t.elapsed() < limite);
        if crate::platform::is_self_service_running() || pipe_recente {
            parado_desde = None;
        } else if parado_desde
            .get_or_insert_with(std::time::Instant::now)
            .elapsed()
            >= limite
        {
            log::info!("F5AcessoRemoto: serviço parado há {F5_SEM_SERVICO_SEG} s; a bandeja sai");
            F5_SAIR.store(true, std::sync::atomic::Ordering::SeqCst);
            return;
        }
        std::thread::sleep(Duration::from_secs(1));
    }
}
RUST
trocar "bandeja: vigia do serviço (sai 15 s depois de o serviço sumir)" "$TRAY_RS" \
    '#[cfg(windows)]
use std::time::Duration;' \
    "$BANDEJA_VIGIA"
trocar "bandeja: o vigia roda junto com a contagem de sessões" "$TRAY_RS" \
    '    #[cfg(windows)]
    std::thread::spawn(move || {
        start_query_session_count(ipc_sender.clone());
    });' \
    '    #[cfg(windows)]
    std::thread::spawn(move || {
        start_query_session_count(ipc_sender.clone());
    });
    // F5AcessoRemoto (f5/marca.sh): a bandeja sai quando o serviço some (f5_vigia_servico).
    #[cfg(windows)]
    std::thread::spawn(f5_vigia_servico);'
trocar "bandeja: sai (e tira o ícone) quando o vigia manda" "$TRAY_RS" \
    '        *control_flow = ControlFlow::WaitUntil(
            std::time::Instant::now() + std::time::Duration::from_millis(100),
        );' \
    '        *control_flow = ControlFlow::WaitUntil(
            std::time::Instant::now() + std::time::Duration::from_millis(100),
        );
        // F5AcessoRemoto (f5/marca.sh): serviço parado: tira o ícone e encerra a bandeja.
        #[cfg(windows)]
        if F5_SAIR.load(std::sync::atomic::Ordering::SeqCst) {
            drop(_tray_icon.lock().unwrap().take());
            *control_flow = ControlFlow::Exit;
            return;
        }'
trocar "bandeja: o pipe respondeu (ao conectar)" "$TRAY_RS" \
    '        if let Ok(mut c) = crate::ipc::connect(1000, "").await {
            let mut timer = crate::rustdesk_interval(tokio::time::interval(Duration::from_secs(1)));' \
    '        if let Ok(mut c) = crate::ipc::connect(1000, "").await {
            f5_pipe_respondeu(); // F5AcessoRemoto (f5/marca.sh)
            let mut timer = crate::rustdesk_interval(tokio::time::interval(Duration::from_secs(1)));'
trocar "bandeja: o pipe respondeu (a cada contagem)" "$TRAY_RS" \
    '                            Ok(Some(Data::ControlledSessionCount(count))) => {
                                if count != last_count {' \
    '                            Ok(Some(Data::ControlledSessionCount(count))) => {
                                f5_pipe_respondeu(); // F5AcessoRemoto (f5/marca.sh)
                                if count != last_count {'
trocar "bandeja: com o serviço parado, espera até 15 s e sai sem ícone" "$CORE_MAIN" \
    '        } else if args[0] == "--tray" {
            if !crate::check_process("--tray", true) {' \
    '        } else if args[0] == "--tray" {
            // F5AcessoRemoto (f5/marca.sh): no Windows, a bandeja só aparece com o serviço no ar.
            // Aberta com ele parado (no login, por exemplo), espera até 15 s e sai sem ícone; o
            // --server a abre de novo quando o serviço voltar.
            #[cfg(windows)]
            {
                let inicio = std::time::Instant::now();
                while !crate::platform::is_self_service_running() {
                    if inicio.elapsed() >= std::time::Duration::from_secs(15) {
                        log::info!("F5AcessoRemoto: serviço parado; a bandeja não abre");
                        return None;
                    }
                    std::thread::sleep(std::time::Duration::from_secs(1));
                }
            }
            if !crate::check_process("--tray", true) {'
# B. A bandeja volta com o serviço. O --server do Windows (aberto pelo serviço na sessão do
#    console) abre a bandeja dessa sessão como o usuário dela (run_exe_in_cur_session: como SYSTEM,
#    usa o token do Explorer da sessão), como o --server do Linux já faz. Não duplica: só roda uma
#    bandeja por sessão (try_lock_tray_single_instance, a trava Local\<programa>_tray). Tenta por até
#    1 minuto, até o Explorer da sessão existir.
trocar "bandeja: o --server do Windows abre a bandeja da sessão" "$CORE_MAIN" \
    '            #[cfg(windows)]
            crate::privacy_mode::restore_reg_connectivity(true, false);' \
    '            #[cfg(windows)]
            crate::privacy_mode::restore_reg_connectivity(true, false);
            // F5AcessoRemoto (f5/marca.sh): a bandeja volta junto com o serviço.
            #[cfg(windows)]
            std::thread::spawn(|| {
                let exe = std::env::current_exe()
                    .map(|p| p.to_string_lossy().to_string())
                    .unwrap_or_default();
                for _ in 0..12 {
                    std::thread::sleep(std::time::Duration::from_secs(5));
                    match crate::platform::run_exe_in_cur_session(&exe, vec!["--tray"], true) {
                        Ok(_) => break,
                        Err(err) => log::info!("F5AcessoRemoto: a bandeja ainda não abriu: {err}"),
                    }
                }
            });'

secao "Comum: logo e ícone da interface (flutter/assets)"
# A interface (common.dart, _Logo) procura assets/logo_light.png no tema claro e
# assets/logo_dark.png no tema escuro, e mostra na coluna da esquerda (cliente personalizado).
#   logo_light.png = logo para fundo claro (nome da F5 em letra escura)
#   logo_dark.png  = logo para fundo escuro (nome da F5 em letra clara)
instalar_arquivo "logo do tema claro" "$MARCA/logo-tema-claro.png" flutter/assets/logo_light.png novo
instalar_arquivo "logo do tema escuro" "$MARCA/logo-tema-escuro.png" flutter/assets/logo_dark.png novo
# loadIcon() usa assets/icon.png e, se faltar, assets/icon.svg.
instalar_arquivo "ícone da interface (PNG)" "$MARCA/icone-256.png" flutter/assets/icon.png novo
gerar_svg "$MARCA/icone-256.png" "$TMP_DIR/icon.svg"
instalar_arquivo "ícone da interface (SVG com o PNG embutido)" "$TMP_DIR/icon.svg" flutter/assets/icon.svg substitui
# Windows, cliente personalizado: atalhos e registro usam data/flutter_assets/assets/icon.ico.
instalar_arquivo "ícone dos atalhos (Windows)" "$MARCA/icone.ico" flutter/assets/icon.ico novo

secao "Comum: ícones em res/ (usados por Windows, Linux e macOS)"
instalar_arquivo "ícone 32x32" "$MARCA/icone-32.png" res/32x32.png substitui
instalar_arquivo "ícone 64x64" "$MARCA/icone-64.png" res/64x64.png substitui
instalar_arquivo "ícone 128x128" "$MARCA/icone-128.png" res/128x128.png substitui
instalar_arquivo "ícone 256x256 (128x128@2x)" "$MARCA/icone-256.png" res/128x128@2x.png substitui
instalar_arquivo "ícone 1024x1024 (icon.png)" "$MARCA/icone-1024.png" res/icon.png substitui

# =============================================================================================
# WINDOWS
# =============================================================================================
secao "Windows: metadados"
trocar "Cargo.toml: description" Cargo.toml \
    'description = "RustDesk Remote Desktop"' \
    "description = \"$NOME\""
trocar "Cargo.toml: LegalCopyright" Cargo.toml \
    'LegalCopyright = "Copyright © 2026 Purslane Tech Pte. Ltd. All rights reserved."' \
    "LegalCopyright = \"$COPYRIGHT\""
trocar "Cargo.toml: ProductName e CompanyName" Cargo.toml \
    'ProductName = "RustDesk"' \
    "ProductName = \"$NOME\"
CompanyName = \"$EMPRESA\""
trocar "Cargo.toml: FileDescription" Cargo.toml \
    'FileDescription = "RustDesk Remote Desktop"' \
    "FileDescription = \"$NOME\""
trocar "Cargo.toml: OriginalFilename" Cargo.toml \
    'OriginalFilename = "rustdesk.exe"' \
    "OriginalFilename = \"$NOME.exe\""

PORT_TOML=libs/portable/Cargo.toml
trocar "portable: description" "$PORT_TOML" \
    'description = "RustDesk Remote Desktop"' \
    "description = \"$NOME\""
trocar "portable: LegalCopyright" "$PORT_TOML" \
    'LegalCopyright = "Copyright © 2026 Purslane Tech Pte. Ltd. All rights reserved."' \
    "LegalCopyright = \"$COPYRIGHT\""
trocar "portable: ProductName e CompanyName" "$PORT_TOML" \
    'ProductName = "RustDesk"' \
    "ProductName = \"$NOME\"
CompanyName = \"$EMPRESA\""
trocar "portable: OriginalFilename" "$PORT_TOML" \
    'OriginalFilename = "rustdesk.exe"' \
    "OriginalFilename = \"$NOME.exe\""
trocar "portable: FileDescription" "$PORT_TOML" \
    'FileDescription = "RustDesk Remote Desktop"' \
    "FileDescription = \"$NOME\""
trocar "portable: pasta de extração (APP_PREFIX)" libs/portable/src/main.rs \
    'const APP_PREFIX: &str = "rustdesk";' \
    "const APP_PREFIX: &str = \"$NOME\";"

RC=flutter/windows/runner/Runner.rc
trocar "Runner.rc: CompanyName" "$RC" \
    'VALUE "CompanyName", "Purslane Tech Pte. Ltd." "\0"' \
    "VALUE \"CompanyName\", \"$EMPRESA\" \"\\0\""
trocar "Runner.rc: FileDescription" "$RC" \
    'VALUE "FileDescription", "RustDesk Remote Desktop" "\0"' \
    "VALUE \"FileDescription\", \"$NOME\" \"\\0\""
trocar "Runner.rc: InternalName" "$RC" \
    'VALUE "InternalName", "rustdesk" "\0"' \
    "VALUE \"InternalName\", \"$NOME\" \"\\0\""
trocar "Runner.rc: LegalCopyright" "$RC" \
    'VALUE "LegalCopyright", "Copyright © 2026 Purslane Tech Pte. Ltd. All rights reserved." "\0"' \
    "VALUE \"LegalCopyright\", \"$COPYRIGHT\" \"\\0\""
trocar "Runner.rc: OriginalFilename" "$RC" \
    'VALUE "OriginalFilename", "rustdesk.exe" "\0"' \
    "VALUE \"OriginalFilename\", \"$NOME.exe\" \"\\0\""
trocar "Runner.rc: ProductName" "$RC" \
    'VALUE "ProductName", "RustDesk" "\0"' \
    "VALUE \"ProductName\", \"$NOME\" \"\\0\""
# O executável do Flutter sai como F5AcessoRemoto.exe (o MSI procura <nome do app>.exe e o
# instalador do RustDesk instala o programa com esse nome).
trocar "nome do executável (CMake)" flutter/windows/CMakeLists.txt \
    'set(BINARY_NAME "rustdesk")' \
    "set(BINARY_NAME \"$NOME\")"
# 1.5.x: o executável também controla o serviço (--service-control, chamado pelo instalador);
# a mensagem de erro sai no console.
trocar "mensagem de erro do controle do serviço (service_control.h)" flutter/windows/runner/service_control.h \
    'L"RustDesk service control failed with Windows error %lu\n",' \
    "L\"$NOME service control failed with Windows error %lu\\n\","

# MSI: o res/msi/preprocess.py já troca o nome no produto, nas telas e no License.rtf, e tira o
# UpgradeCode do nome; aqui mudam os padrões dele, para o workflow chamar igual ao oficial.
trocar "MSI: nome do produto (padrão do preprocess.py)" res/msi/preprocess.py \
    '"--app-name", type=str, default="RustDesk", help="The app name."' \
    "\"--app-name\", type=str, default=\"$NOME\", help=\"The app name.\""
trocar "MSI: fabricante (padrão do preprocess.py)" res/msi/preprocess.py \
    'default="Purslane Tech Pte. Ltd.",' \
    "default=\"$EMPRESA\","

secao "Windows: evento de sessão para o agente da F5 (Global\\F5AcessoRemoto-sessao)"
# O agente da F5 (que roda como SYSTEM) precisa saber se há um técnico conectado, sem ler arquivo,
# sem rede e sem dado pessoal. O --server publica um evento do Windows com nome fixo: ele EXISTE (e
# fica ligado) enquanto o --server tem pelo menos uma conexão autorizada; some quando a última sai.
# Contrato para o agente: f5/CONTRATO-SESSAO.md.
# - Cada --server segura a alça do evento só enquanto tem conexão autorizada (AUTHED_CONNS: a
#   conexão entra depois de autorizada e sai quando acaba, até por erro). Com dois --server, o
#   evento existe se qualquer um tiver acesso. Se o processo cai, a alça fecha e o evento some.
# - Só SYSTEM e Administradores abrem o evento (DACL O:SY D:P(A;;GA;;;SY)(A;;GA;;;BA)).
# - Se o nome já existia antes, só é usado se for nosso (dono SYSTEM e DACL só com SYSTEM e
#   Administradores). Um evento criado por outro programa (impostor) não é usado e não é ligado.
CONN_RS=src/server/connection.rs
guardar SESSAO_RAII <<'RUST'
mod raii {
    // ALIVE_CONNS: all connections, including unauthorized connections
RUST
guardar SESSAO_MOD <<'RUST'
// F5AcessoRemoto (f5/marca.sh): evento Global\F5AcessoRemoto-sessao para o agente da F5. Existe (e
// fica ligado) enquanto este --server tem pelo menos uma conexão autorizada. Contrato:
// f5/CONTRATO-SESSAO.md.
#[cfg(windows)]
mod f5_sessao {
    use hbb_common::{anyhow::anyhow, log, ResultType};
    use std::sync::Mutex;
    use windows::{
        core::{w, PWSTR},
        Win32::{
            Foundation::{CloseHandle, LocalFree, ERROR_ALREADY_EXISTS, HANDLE, HLOCAL},
            Security::{
                Authorization::{
                    ConvertSidToStringSidW, ConvertStringSecurityDescriptorToSecurityDescriptorW,
                    GetSecurityInfo, SDDL_REVISION_1, SE_KERNEL_OBJECT,
                },
                GetAce, ACCESS_ALLOWED_ACE, ACE_HEADER, ACL, DACL_SECURITY_INFORMATION,
                OWNER_SECURITY_INFORMATION, PSECURITY_DESCRIPTOR, PSID, SECURITY_ATTRIBUTES,
            },
            System::Threading::{CreateEventW, SetEvent},
        },
    };

    const SID_SYSTEM: &str = "S-1-5-18";
    const SID_ADMINISTRADORES: &str = "S-1-5-32-544";

    // A alça do evento (o valor do HANDLE), só enquanto há conexão autorizada.
    static ALCA: Mutex<Option<isize>> = Mutex::new(None);

    struct Local(*mut core::ffi::c_void);
    impl Drop for Local {
        fn drop(&mut self) {
            unsafe { LocalFree(Some(HLOCAL(self.0))) };
        }
    }

    /// Chamado a cada entrada e saída de conexão autorizada (check_wake_lock). Lê a contagem com
    /// a trava da alça presa: a última chamada sempre vê a contagem final.
    pub(super) fn atualizar() {
        let mut alca = ALCA.lock().unwrap();
        let autorizadas = super::AUTHED_CONNS.lock().unwrap().len();
        if autorizadas > 0 {
            if alca.is_none() {
                match criar() {
                    Ok(h) => *alca = Some(h),
                    Err(err) => log::error!("F5AcessoRemoto: evento de sessão: {err}"),
                }
            }
        } else if let Some(h) = alca.take() {
            unsafe {
                let _ = CloseHandle(HANDLE(h as *mut core::ffi::c_void));
            }
        }
    }

    fn criar() -> ResultType<isize> {
        let mut sd = PSECURITY_DESCRIPTOR::default();
        unsafe {
            ConvertStringSecurityDescriptorToSecurityDescriptorW(
                w!("O:SYD:P(A;;GA;;;SY)(A;;GA;;;BA)"),
                SDDL_REVISION_1,
                &mut sd,
                None,
            )?;
        }
        let _sd = Local(sd.0);
        let sa = SECURITY_ATTRIBUTES {
            nLength: std::mem::size_of::<SECURITY_ATTRIBUTES>() as u32,
            lpSecurityDescriptor: sd.0,
            bInheritHandle: false.into(),
        };
        let h = unsafe {
            CreateEventW(Some(&sa), true, true, w!("Global\\F5AcessoRemoto-sessao"))
        }?;
        let ja_existia = std::io::Error::last_os_error().raw_os_error()
            == Some(ERROR_ALREADY_EXISTS.0 as i32);
        if ja_existia {
            // Outro processo criou antes: só vale se for nosso (outro --server do F5AcessoRemoto).
            if let Err(err) = conferir(h) {
                unsafe {
                    let _ = CloseHandle(h);
                }
                return Err(anyhow!(
                    "Global\\F5AcessoRemoto-sessao já existia e não é do F5AcessoRemoto ({err}); não foi usado"
                ));
            }
            unsafe { SetEvent(h)? };
        }
        Ok(h.0 as isize)
    }

    /// Dono SYSTEM e DACL só com SYSTEM e Administradores (acesso permitido): o que o criar() põe.
    fn conferir(h: HANDLE) -> ResultType<()> {
        let mut dono = PSID::default();
        let mut dacl: *mut ACL = std::ptr::null_mut();
        let mut sd = PSECURITY_DESCRIPTOR::default();
        unsafe {
            GetSecurityInfo(
                h,
                SE_KERNEL_OBJECT,
                OWNER_SECURITY_INFORMATION | DACL_SECURITY_INFORMATION,
                Some(&mut dono),
                None,
                Some(&mut dacl),
                None,
                Some(&mut sd),
            )
            .ok()?;
        }
        let _sd = Local(sd.0);
        if dono.0.is_null() || dacl.is_null() {
            return Err(anyhow!("sem dono ou sem DACL"));
        }
        if sid(dono)? != SID_SYSTEM {
            return Err(anyhow!("o dono não é o SYSTEM"));
        }
        for i in 0..unsafe { (*dacl).AceCount } {
            let mut ace = std::ptr::null_mut();
            unsafe { GetAce(dacl, i.into(), &mut ace) }?;
            let cab = unsafe { &*(ace as *const ACE_HEADER) };
            // 0 = ACCESS_ALLOWED_ACE_TYPE
            if cab.AceType != 0 || usize::from(cab.AceSize) < std::mem::size_of::<ACCESS_ALLOWED_ACE>() {
                return Err(anyhow!("regra de acesso de outro tipo"));
            }
            let ace = unsafe { &*(ace as *const ACCESS_ALLOWED_ACE) };
            let quem = sid(PSID(std::ptr::addr_of!(ace.SidStart) as *mut core::ffi::c_void))?;
            if quem != SID_SYSTEM && quem != SID_ADMINISTRADORES {
                return Err(anyhow!("acesso para {quem}"));
            }
        }
        Ok(())
    }

    fn sid(s: PSID) -> ResultType<String> {
        let mut texto = PWSTR::null();
        unsafe { ConvertSidToStringSidW(s, &mut texto) }?;
        let _texto = Local(texto.0.cast());
        Ok(unsafe { texto.to_string() }?)
    }
}

RUST
trocar "evento de sessão: o módulo (cria, confere o dono e a DACL, fecha)" "$CONN_RS" \
    "$SESSAO_RAII" \
    "$SESSAO_MOD"$'\n\n'"$SESSAO_RAII"
trocar "evento de sessão: atualizado a cada entrada e saída de conexão autorizada" "$CONN_RS" \
    '            allow_err!(WAKELOCK_SENDER
                .lock()
                .unwrap()
                .send((conn_count, remote_count)));
        }' \
    '            allow_err!(WAKELOCK_SENDER
                .lock()
                .unwrap()
                .send((conn_count, remote_count)));
            // F5AcessoRemoto (f5/marca.sh): evento Global\F5AcessoRemoto-sessao (f5_sessao).
            #[cfg(windows)]
            super::f5_sessao::atualizar();
        }'

secao "Windows: tela de licença do MSI (AGPL-3.0)"
# MSI: a tela de licença (WixUILicenseRtf, res/msi/Package/License.rtf) mostrava a política de
# privacidade da empresa do RustDesk (com o nome trocado pelo preprocess.py). A F5 não tem
# política de privacidade própria (decisão de 24/12/2026): a tela mostra só a licença do programa,
# a AGPL-3.0 (o LICENCE do repositório, inteiro), com uma linha de crédito e o link do código-fonte
# deste commit. O preprocess.py deixa de trocar nomes nela: trocaria o crédito ao RustDesk.
F5_RTF="$(mktemp)"
F5_L1="$NOME" \
F5_L2="Versão da $EMPRESA, baseada no RustDesk (© Purslane Tech Pte. Ltd.), distribuída sob a GNU Affero General Public License, versão 3 (AGPL-3.0). O texto completo da licença está abaixo." \
F5_L3="Código-fonte deste build: $FONTE_COMMIT_URL" \
perl -CS -Mutf8 -e '
    use Encode qw(decode_utf8);
    sub esc {
        my $s = shift;
        $s =~ s/([\\{}])/\\$1/g;
        $s =~ s/([^\x00-\x7f])/my $c = ord($1); $c -= 65536 if $c > 32767; "\\u$c?"/ge;
        return $s;
    }
    my @cab = map { esc(decode_utf8($ENV{$_})) } qw(F5_L1 F5_L2 F5_L3);
    open(my $f, "<:encoding(UTF-8)", "LICENCE") or die "LICENCE: $!\n";
    my @lic = map { s/\r?\n\z//r } <$f>;
    print "{\\rtf1\\ansi\\ansicpg1252\\deff0{\\fonttbl{\\f0\\fswiss Arial;}{\\f1\\fmodern Courier New;}}\n";
    print "\\viewkind4\\uc1\\pard\\f0\\fs20\\b $cab[0]\\b0\\par\n$cab[1]\\par\n$cab[2]\\par\n\\par\n\\f1\\fs16\n";
    print esc($_), "\\par\n" for @lic;
    print "}\n";
' > "$F5_RTF" || falha "não consegui gerar a licença do MSI"
grep -q 'GNU AFFERO GENERAL PUBLIC LICENSE' "$F5_RTF" || falha "a licença do MSI gerada não tem o texto da AGPL-3.0"
instalar_arquivo "MSI: a tela de licença é a AGPL-3.0 (sem a política de privacidade do RustDesk)" "$F5_RTF" \
    res/msi/Package/License.rtf substitui
rm -f "$F5_RTF"
trocar "MSI: o preprocess.py não troca nomes na licença da F5" res/msi/preprocess.py \
    '    update_license_file(app_name)

    if not gen_pre_vars(args, dist_dir):' \
    '    # F5AcessoRemoto (f5/marca.sh): o License.rtf já é o da F5 (a AGPL-3.0); trocar "RustDesk"
    # pelo nome do programa nele estragaria o crédito ao RustDesk.

    if not gen_pre_vars(args, dist_dir):'

secao "Windows: ícones"
instalar_arquivo "ícone do programa (res/icon.ico: exe do Rust, MSI e instalador)" "$MARCA/icone.ico" res/icon.ico substitui
instalar_arquivo "ícone da bandeja (res/tray-icon.ico)" "$MARCA/icone.ico" res/tray-icon.ico substitui
instalar_arquivo "ícone do executável (app_icon.ico)" "$MARCA/icone.ico" flutter/windows/runner/resources/app_icon.ico substitui

secao "Windows: registro dos links rustdesk:// (instalador e MSI)"
# O F5AcessoRemoto registra o rustdesk:// ao lado do f5acessoremoto://, na mesma chave que o
# RustDesk comum usa (HKLM\SOFTWARE\Classes\rustdesk). Quem "é dono" do link é quem está no
# comando (shell\open\command):
#   - instalação: registra se ninguém atende o rustdesk:// ou se o comando já aponta para um
#     F5AcessoRemoto.exe; se aponta para outro programa (o RustDesk comum), não mexe;
#   - desinstalação: apaga só se o comando aponta para um F5AcessoRemoto.exe.
# Instalador .exe (install_me, --silent-install, --uninstall): get_after_install e
# get_before_uninstall, em src/platform/windows.rs. MSI: Regs.wxs e Package.wxs.
WIN_RS=src/platform/windows.rs
guardar LINK_WIN_ANTES <<'FIM'
fn get_after_install(
    exe: &str,
    reg_value_start_menu_shortcuts: Option<String>,
    reg_value_desktop_shortcuts: Option<String>,
    reg_value_printer: Option<String>,
) -> String {
    let app_name = crate::get_app_name();
    let ext = app_name.to_lowercase();
FIM
guardar LINK_WIN_FUNCOES <<'FIM'
// F5AcessoRemoto (f5/marca.sh): o painel da F5 abre os links com rustdesk://, então este
// programa também atende esse esquema, ao lado do próprio. A chave é a mesma que o RustDesk
// comum usa, e o dono do link é quem está no comando:
// - na instalação, registra só se ninguém atende o rustdesk:// ou se o comando já aponta para
//   um <nome do programa>.exe; se aponta para outro programa (o RustDesk comum), não mexe;
// - na desinstalação, apaga só se o comando aponta para um <nome do programa>.exe.
// O MSI faz o mesmo em res/msi/Package/Components/Regs.wxs.
const F5_CHAVE_LINK_RUSTDESK: &str = "SOFTWARE\\Classes\\rustdesk";

/// Quem atende o rustdesk:// nesta máquina: None = ninguém (sem comando registrado),
/// Some(true) = este programa, Some(false) = outro programa.
fn f5_link_rustdesk_e_nosso() -> Option<bool> {
    let comando = RegKey::predef(HKEY_LOCAL_MACHINE)
        .open_subkey(format!("{}\\shell\\open\\command", F5_CHAVE_LINK_RUSTDESK))
        .and_then(|k| k.get_value::<String, _>(""))
        .unwrap_or_default();
    if comando.trim().is_empty() {
        return None;
    }
    let nosso = format!("\\{}.exe", crate::get_app_name()).to_lowercase();
    Some(comando.to_lowercase().contains(&nosso))
}

fn f5_cmds_registrar_link_rustdesk(exe: &str) -> String {
    if f5_link_rustdesk_e_nosso() == Some(false) {
        log::info!("rustdesk:// is handled by another program; leaving it as is");
        return "".to_owned();
    }
    format!(
        "
    reg add HKEY_LOCAL_MACHINE\\{chave} /f
    reg add HKEY_LOCAL_MACHINE\\{chave} /f /v \"URL Protocol\" /t REG_SZ /d \"\"
    reg add HKEY_LOCAL_MACHINE\\{chave}\\shell\\open\\command /f /ve /t REG_SZ /d \"\\\"{exe}\\\" \\\"%%1\\\"\"
    ",
        chave = F5_CHAVE_LINK_RUSTDESK,
    )
}

fn f5_cmds_apagar_link_rustdesk() -> String {
    if f5_link_rustdesk_e_nosso() != Some(true) {
        return "".to_owned();
    }
    format!(
        "
    reg delete HKEY_LOCAL_MACHINE\\{chave} /f
    ",
        chave = F5_CHAVE_LINK_RUSTDESK,
    )
}
FIM
trocar "instalador: funções do link rustdesk:// (de quem é, registrar, apagar)" "$WIN_RS" \
    "$LINK_WIN_ANTES" \
    "$LINK_WIN_FUNCOES

$LINK_WIN_ANTES
    // F5AcessoRemoto (f5/marca.sh): rustdesk:// ao lado do esquema próprio (ver acima).
    // O caminho vai escapado para o cmd, como o {nested_exe} do RustDesk (& e ^ no caminho).
    let f5_link_rustdesk = f5_cmds_registrar_link_rustdesk(&escape_nested_cmd_ampersands(exe));"
guardar LINK_WIN_REG <<'FIM'
    reg add HKEY_CLASSES_ROOT\\{ext}\\shell\\open\\command /f /ve /t REG_SZ /d \"\\\"{nested_exe}\\\" \\\"%%1\\\"\"
    reg add HKEY_CLASSES_ROOT\\.{ext} /f /v FIREWALLRULES /t REG_SZ /d \"{firewall_rules}\"
FIM
guardar LINK_WIN_REG_F5 <<'FIM'
    reg add HKEY_CLASSES_ROOT\\{ext}\\shell\\open\\command /f /ve /t REG_SZ /d \"\\\"{nested_exe}\\\" \\\"%%1\\\"\"
    {f5_link_rustdesk}
    reg add HKEY_CLASSES_ROOT\\.{ext} /f /v FIREWALLRULES /t REG_SZ /d \"{firewall_rules}\"
FIM
trocar "instalador: registra o rustdesk:// (get_after_install)" "$WIN_RS" \
    "$LINK_WIN_REG" \
    "$LINK_WIN_REG_F5"
guardar LINK_WIN_DESINST <<'FIM'
    reg delete HKEY_CLASSES_ROOT\\{ext} /f
    netsh advfirewall firewall delete rule name=\"{app_name} Service\"
    ",
        broker_exe = WIN_TOPMOST_INJECTED_PROCESS_EXE,
    )
FIM
guardar LINK_WIN_DESINST_F5 <<'FIM'
    reg delete HKEY_CLASSES_ROOT\\{ext} /f
    {f5_apagar_link_rustdesk}
    netsh advfirewall firewall delete rule name=\"{app_name} Service\"
    ",
        broker_exe = WIN_TOPMOST_INJECTED_PROCESS_EXE,
        f5_apagar_link_rustdesk = f5_cmds_apagar_link_rustdesk(),
    )
FIM
trocar "desinstalação: apaga o rustdesk:// só se for nosso (get_before_uninstall)" "$WIN_RS" \
    "$LINK_WIN_DESINST" \
    "$LINK_WIN_DESINST_F5"

# MSI: a mesma regra, em WiX. F5_LINK_RUSTDESK lê o comando de hoje; o componente só entra se
# ninguém atende o rustdesk:// ou se o comando já é de um F5AcessoRemoto.exe. Ele é Permanent
# (o MSI não apaga sozinho: apagaria o do RustDesk comum, se ele tiver tomado o link depois), e
# quem apaga na desinstalação é a ação F5ApagarLinkRustdesk, só se o comando for nosso. Na troca
# de versão (UPGRADINGPRODUCTCODE) nada é apagado: a versão nova registra de novo.
# O preprocess.py troca o Guid de todos os componentes em cada build (nome diferente de RustDesk).
REGS_WXS=res/msi/Package/Components/Regs.wxs
guardar LINK_MSI_COMP <<'FIM'
				<RegistryKey Root="HKCR" Key="$(var.ProductLower)\shell\open\command">
					<RegistryValue Type="string" Value='"[INSTALLFOLDER_INNER]$(var.Product).exe" "%1"' />
				</RegistryKey>
			</Component>
FIM
guardar LINK_MSI_COMP_F5 <<'FIM'

			<!-- F5AcessoRemoto (f5/marca.sh): os links rustdesk:// também abrem este programa, só se
			ninguém atende esse esquema ou se o comando já é de um F5AcessoRemoto.exe; se é do RustDesk
			comum, não mexe. Permanent: quem apaga é a F5ApagarLinkRustdesk (abaixo), só se for nosso. -->
			<Component Id="F5.Registry.LinkRustdesk" Guid="28FA69F4-796B-4FC9-B977-3324DD825A3C" Permanent="yes" Condition="NOT F5_LINK_RUSTDESK OR F5_LINK_RUSTDESK ~&gt;&lt; &quot;\$(var.Product).exe&quot;">
				<RegistryKey Root="HKLM" Key="SOFTWARE\Classes\rustdesk">
					<RegistryValue Type="string" Name="URL Protocol" Value="" />
				</RegistryKey>
				<RegistryKey Root="HKLM" Key="SOFTWARE\Classes\rustdesk\shell\open\command">
					<RegistryValue Type="string" Value='"[INSTALLFOLDER_INNER]$(var.Product).exe" "%1"' KeyPath="yes" />
				</RegistryKey>
			</Component>
FIM
trocar "MSI: componente do link rustdesk:// (Regs.wxs)" "$REGS_WXS" \
    "$LINK_MSI_COMP" \
    "$LINK_MSI_COMP
$LINK_MSI_COMP_F5"
guardar LINK_MSI_FIM <<'FIM'
		</DirectoryRef>

		<StandardDirectory Id="CommonAppDataFolder">
FIM
guardar LINK_MSI_FIM_F5 <<'FIM'
		</DirectoryRef>

		<!-- F5AcessoRemoto (f5/marca.sh): quem atende hoje o rustdesk:// (o comando registrado). -->
		<Property Id="F5_LINK_RUSTDESK" Secure="yes">
			<RegistrySearch Id="F5LinkRustdeskSearch" Root="HKLM" Key="SOFTWARE\Classes\rustdesk\shell\open\command" Type="raw" />
		</Property>
		<!-- Na desinstalação (não na troca de versão), apaga o rustdesk:// só se o comando é de um F5AcessoRemoto.exe. -->
		<CustomAction Id="F5ApagarLinkRustdesk" Directory="INSTALLFOLDER_INNER" ExeCommand="&quot;[System64Folder]reg.exe&quot; delete HKLM\SOFTWARE\Classes\rustdesk /f" Execute="deferred" Impersonate="no" Return="ignore" />
		<InstallExecuteSequence>
			<Custom Action="F5ApagarLinkRustdesk" Before="RemoveFiles" Condition="Installed AND REMOVE=&quot;ALL&quot; AND NOT UPGRADINGPRODUCTCODE AND F5_LINK_RUSTDESK ~&gt;&lt; &quot;\$(var.Product).exe&quot;" />
		</InstallExecuteSequence>

		<StandardDirectory Id="CommonAppDataFolder">
FIM
trocar "MSI: busca de quem atende o rustdesk:// e ação de desinstalação (Regs.wxs)" "$REGS_WXS" \
    "$LINK_MSI_FIM" \
    "$LINK_MSI_FIM_F5"
trocar "MSI: componente do link rustdesk:// no pacote (Package.wxs)" res/msi/Package/Package.wxs \
    '			<ComponentRef Id="Product.Registry.Command" />' \
    '			<ComponentRef Id="Product.Registry.Command" />
			<!-- F5AcessoRemoto (f5/marca.sh): links rustdesk:// (Components/Regs.wxs). -->
			<ComponentRef Id="F5.Registry.LinkRustdesk" />'

# =============================================================================================
# LINUX
# =============================================================================================
# No Linux o próprio programa procura tudo pelo nome em minúsculas: o serviço
# ("systemctl enable f5acessoremoto"), os processos ("f5acessoremoto --server"),
# /etc/f5acessoremoto/xorg.conf e ~/.config/f5acessoremoto.
# Por isso o pacote inteiro muda de nome, não só o .desktop.
secao "Linux: binário e janela"
trocar "nome do binário (CMake)" flutter/linux/CMakeLists.txt \
    'set(BINARY_NAME "rustdesk")' \
    "set(BINARY_NAME \"$NOME_MIN\")"
trocar "application-id do GTK" flutter/linux/CMakeLists.txt \
    'set(APPLICATION_ID "com.carriez.flutter_hbb")' \
    "set(APPLICATION_ID \"$BUNDLE_ID\")"
trocar "ícone da janela" flutter/linux/my_application.cc \
    'gtk_icon_theme_load_icon(theme, "rustdesk",' \
    "gtk_icon_theme_load_icon(theme, \"$NOME_MIN\","
trocar "título da janela (barra GTK)" flutter/linux/my_application.cc \
    'gtk_header_bar_set_title(header_bar, "rustdesk");' \
    "gtk_header_bar_set_title(header_bar, \"$NOME\");"
trocar "título da janela" flutter/linux/my_application.cc \
    'gtk_window_set_title(window, "rustdesk");' \
    "gtk_window_set_title(window, \"$NOME\");"

secao "Linux: pacote deb (build.py)"
trocar "deb: nome do pacote" build.py \
    'content = """Package: rustdesk' \
    "content = \"\"\"Package: $NOME_MIN"
trocar "deb: mantenedor" build.py \
    'Maintainer: rustdesk <info@rustdesk.com>' \
    "Maintainer: $EMPRESA"
trocar "deb: página" build.py \
    'Homepage: https://rustdesk.com' \
    "Homepage: $API"
trocar "deb: descrição" build.py \
    'Description: A remote control software.' \
    "Description: $NOME - acesso remoto da $EMPRESA (baseado no RustDesk)."
renomear "deb: pastas, serviço, ícones e .desktop (build_flutter_deb)" build.py \
    'def build_flutter_deb(' 'def build_deb_from_folder('

secao "Linux: arquivos do pacote (novos, com o nome F5; os do RustDesk ficam)"
derivar "serviço systemd" res/rustdesk.service "res/$NOME_MIN.service"
derivar "atalho (.desktop)" res/rustdesk.desktop "res/$NOME_MIN.desktop"
# Só f5acessoremoto://. O rustdesk:// fica de fora no Linux: se o RustDesk comum também estiver
# instalado, os dois .desktop pediriam o mesmo x-scheme-handler e o sistema escolheria um sem
# perguntar (podendo tomar o link do RustDesk). O programa aceita o rustdesk:// se receber.
derivar "atalho dos links $NOME_MIN:// (.desktop)" res/rustdesk-link.desktop "res/$NOME_MIN-link.desktop"
# (O PAM do Linux, res/pam.d/rustdesk.debian, saiu do RustDesk na 1.5.x com o modo headless: #15866.)
renomear "deb: preinst" res/DEBIAN/preinst
renomear "deb: postinst" res/DEBIAN/postinst
renomear "deb: prerm" res/DEBIAN/prerm
renomear "deb: postrm" res/DEBIAN/postrm

secao "Linux: pacote rpm (res/rpm-flutter.spec)"
SPEC=res/rpm-flutter.spec
trocar "rpm: página" "$SPEC" \
    'URL:        https://rustdesk.com' \
    "URL:        $API"
trocar "rpm: fornecedor" "$SPEC" \
    'Vendor:     rustdesk <info@rustdesk.com>' \
    "Vendor:     $EMPRESA"
trocar "rpm: descrição" "$SPEC" \
    'The best open-source remote desktop client software, written in Rust.' \
    "$NOME - acesso remoto da $EMPRESA (baseado no RustDesk)."
renomear "rpm: nome, pastas, serviço e .desktop" "$SPEC"

secao "Linux: AppImage"
renomear "AppImage: nome, ícones e executável" appimage/AppImageBuilder-x86_64.yml

secao "Linux: ícone escalável"
gerar_svg "$MARCA/icone-512.png" "$TMP_DIR/scalable.svg"
instalar_arquivo "ícone escalável (SVG com o PNG embutido)" "$TMP_DIR/scalable.svg" res/scalable.svg substitui

# =============================================================================================
# macOS
# =============================================================================================
secao "macOS: nome e identificador"
XCCONFIG=flutter/macos/Runner/Configs/AppInfo.xcconfig
trocar "nome do app (F5AcessoRemoto.app)" "$XCCONFIG" \
    'PRODUCT_NAME = RustDesk' \
    "PRODUCT_NAME = $NOME"
trocar "identificador (xcconfig)" "$XCCONFIG" \
    'PRODUCT_BUNDLE_IDENTIFIER = com.carriez.flutterHbb' \
    "PRODUCT_BUNDLE_IDENTIFIER = $BUNDLE_ID"
trocar "copyright" "$XCCONFIG" \
    'PRODUCT_COPYRIGHT = Copyright © 2026 Purslane Tech Pte. Ltd. All rights reserved.' \
    "PRODUCT_COPYRIGHT = $COPYRIGHT"
# O projeto do Xcode fixa o identificador no alvo Runner (Debug, Release e Profile) e ganha
# do xcconfig.
trocar "identificador (projeto Xcode, 3 configurações)" flutter/macos/Runner.xcodeproj/project.pbxproj \
    'PRODUCT_BUNDLE_IDENTIFIER = com.carriez.rustdesk;' \
    "PRODUCT_BUNDLE_IDENTIFIER = $BUNDLE_ID;" 3
PLIST=flutter/macos/Runner/Info.plist
# shellcheck disable=SC2016 # $(PRODUCT_NAME) é do Xcode, não do bash
trocar "CFBundleDisplayName" "$PLIST" \
    '	<key>CFBundleName</key>
	<string>$(PRODUCT_NAME)</string>' \
    "	<key>CFBundleName</key>
	<string>\$(PRODUCT_NAME)</string>
	<key>CFBundleDisplayName</key>
	<string>$NOME</string>"
trocar "nome do esquema de link" "$PLIST" \
    '<string>com.carriez.rustdesk</string>' \
    "<string>$BUNDLE_ID</string>"
# Só f5acessoremoto://. O rustdesk:// fica de fora no macOS pelo mesmo motivo do Linux: com o
# RustDesk comum instalado, o sistema escolheria sozinho qual app abre o link.
trocar "esquema de link ($NOME_MIN://)" "$PLIST" \
    '<string>rustdesk</string>' \
    "<string>$NOME_MIN</string>"
trocar "Cargo.toml: nome (bundle)" Cargo.toml \
    'name = "RustDesk"' \
    "name = \"$NOME\""
trocar "Cargo.toml: identificador (bundle)" Cargo.toml \
    'identifier = "com.carriez.rustdesk"' \
    "identifier = \"$BUNDLE_ID\""
renomear "build.py: caminho do .app (build_flutter_dmg)" build.py \
    'def build_flutter_dmg(' 'def build_flutter_arch_manjaro('

secao "macOS: ícones"
gerar_icns "$TMP_DIR/AppIcon.icns"
instalar_arquivo "ícone do app (AppIcon.icns, montado dos PNG)" "$TMP_DIR/AppIcon.icns" flutter/macos/Runner/AppIcon.icns substitui
instalar_arquivo "ícone do app (mac-icon.png)" "$MARCA/icone-1024.png" res/mac-icon.png substitui
# Bandeja: o macOS usa a imagem como "template" (só o contorno/transparência conta).
instalar_arquivo "ícone da bandeja (escuro)" "$MARCA/icone-64.png" res/mac-tray-dark-x2.png substitui
instalar_arquivo "ícone da bandeja (claro)" "$MARCA/icone-64.png" res/mac-tray-light-x2.png substitui

# =============================================================================================
# LEIA-ME do pacote (AGPL-3.0)
# =============================================================================================
# Vai junto com os arquivos de cada build (os workflows f5-*.yml o põem no artefato): quem recebe o
# programa acha nele o código-fonte do commit exato que gerou aquele arquivo.
secao "Comum: LEIA-ME com o código-fonte deste build (AGPL-3.0)"
VERSAO="$(sed -n 's/^version = "\(.*\)"$/\1/p' Cargo.toml | head -n 1)"
{
    printf '%s %s: o acesso remoto da %s, baseado no RustDesk.\n\n' "$NOME" "$VERSAO" "$EMPRESA"
    printf 'Licença: GNU AGPL-3.0 (o texto completo está no arquivo LICENCE do código-fonte).\n\n'
    printf 'Código-fonte exato deste build (commit %s):\n    %s\n\n' "$COMMIT" "$FONTE_COMMIT_URL"
    printf 'Licença, no mesmo commit:\n    %s\n\n' "$LICENCA_URL"
    printf 'O que a F5 muda no RustDesk está todo no arquivo f5/marca.sh desse commit.\n'
    printf 'Código original: https://github.com/rustdesk/rustdesk (tag %s).\n' "$VERSAO"
} > "$TMP_DIR/LEIA-ME.txt"
instalar_arquivo "LEIA-ME do pacote (código-fonte deste commit)" "$TMP_DIR/LEIA-ME.txt" "LEIA-ME-$NOME.txt" novo

# =============================================================================================
# Resumo
# =============================================================================================
echo ""
echo "== Resumo"
ultimo=""
for linha in "${RESUMO[@]}"; do
    IFS='|' read -r g arq rot est <<< "$linha"
    if [ "$g" != "$ultimo" ]; then
        echo "  [$g]"
        ultimo="$g"
    fi
    printf '    %-12s %s: %s\n' "$est" "$arq" "$rot"
done
echo ""
echo "Trocas aplicadas agora: $APLICADAS. Já estavam aplicadas: $JA_APLICADAS."
if [ "$APLICADAS" -eq 0 ]; then
    echo "A marca F5 já estava aplicada por inteiro."
fi
