#!/usr/bin/env bash
# f5/verificar.sh: prova que a marca F5AcessoRemoto está inteira. Não compila nada.
#
# Uso, na raiz de uma cópia LIMPA e descartável do repositório (com o submódulo libs/hbb_common):
#     bash f5/verificar.sh --na-copia        (ou F5_NA_COPIA=1 bash f5/verificar.sh)
# Ele roda o f5/marca.sh, então a cópia fica com a marca aplicada: não rode na pasta em que você
# edita. Sem o --na-copia, ele só explica como fazer a cópia e sai sem mudar nada. O workflow
# .github/workflows/f5-verificar.yml roda este script a cada push da f5/1.4.9.
#
# Regras (cada uma mostra "ok" ou "FALHA"; no fim, a saída é 1 se alguma falhou):
#   1. o marca.sh aplica tudo numa cópia limpa e a segunda execução não muda nada;
#   2. não sobra "RustDesk" nem link do rustdesk.com no que o usuário vê, fora as exceções
#      explicadas em f5/verificar-excecoes.txt;
#   3. servidor, relay, API e chave pública são os da F5, e a atualização automática está desligada;
#   4. os dois esquemas de link (f5acessoremoto:// e rustdesk://) são aceitos em todos os pontos,
#      o registro do rustdesk:// só toma o que é nosso, e link nenhum leva a outro servidor;
#   5. os .sh e .ps1 do f5/ passam na análise de sintaxe (e no shellcheck), e o Dart e o Rust
#      trocados pelo marca.sh continuam válidos (só o parser, sem compilar);
#   6. não há segredo nem dado interno no f5/ nem nos workflows;
#   7. AGPL-3.0: o Sobre, a tela de instalação e o LEIA-ME do pacote levam ao código-fonte do
#      commit exato que gerou o programa.
#
# Precisa de: bash, git, perl, sha256sum (ou shasum). Ferramentas extras: shellcheck, pwsh (ou o
# powershell.exe do Windows), dart (ou F5_DART=/caminho/do/dart), rustfmt e python3. Sem uma
# delas, a parte que a usa é PULADA com aviso; com F5_EXIGIR_TUDO=1 (o workflow usa assim), a
# falta vira FALHA.
set -uo pipefail
# Sem "set -e" de propósito: cada regra registra a falha e segue, para mostrar tudo de uma vez.

RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$RAIZ" || exit 2
EXIGIR="${F5_EXIGIR_TUDO:-0}"

if [ "${1:-}" != "--na-copia" ] && [ "${F5_NA_COPIA:-0}" != "1" ]; then
    cat <<EOF
Este script roda o f5/marca.sh e deixa a pasta com a marca aplicada no código do RustDesk.
Não rode na pasta em que você edita. Numa cópia descartável:
    git worktree add --detach ../verificar HEAD
    git -C ../verificar submodule update --init --reference "$RAIZ/libs/hbb_common" libs/hbb_common
    cd ../verificar && bash f5/verificar.sh --na-copia
    (no fim: git worktree remove --force ../verificar)
Nada foi mudado.
EOF
    exit 2
fi

# Valores esperados. Ficam aqui, separados do marca.sh, de propósito: se alguém trocar um valor
# no marca.sh, esta verificação acusa.
F5_NOME="F5AcessoRemoto"
F5_NOME_MIN="f5acessoremoto"
F5_SERVIDOR="remoto.f5solucoesemti.com"
F5_API="https://remoto.f5solucoesemti.com"
F5_CHAVE="Al8OYTdFhKMT06bBNsSSi6h07qEfutit+Z+g2DHmoqQ="   # pública (a do hbbs da F5)
CHAVE_RUSTDESK="OeVuKk5nlHiXp+APNn0Y3pC1Iwpwn44JGqrQCsWqmBw="  # a do servidor público do RustDesk

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

FALHAS=0
PULOS=0
LISTA_FALHAS=()
REGRA=""

regra() {
    REGRA="$1"
    echo ""
    echo "== Regra $1: $2"
}
ok() { echo "   ok: $*"; }
# No GitHub Actions, cada falha vira também uma anotação (::error), que aparece no resumo da
# execução e na API pública, sem precisar abrir o log.
anotar() { # tipo título mensagem
    [ "${GITHUB_ACTIONS:-}" = "true" ] || return 0
    local m="$3"
    m="${m//'%'/%25}"
    m="${m//$'\r'/%0D}"
    m="${m//$'\n'/%0A}"
    echo "::$1 title=$2::$m"
}
falha() {
    echo "   FALHA: $*"
    FALHAS=$((FALHAS + 1))
    LISTA_FALHAS+=("regra $REGRA: $*")
    anotar error "verificar.sh, regra $REGRA" "$*"
}
pular() {
    if [ "$EXIGIR" = "1" ]; then
        falha "$* (com F5_EXIGIR_TUDO=1 esta parte é obrigatória)"
    else
        echo "   PULADO: $*"
        PULOS=$((PULOS + 1))
    fi
}
# tem ARQUIVO TEXTO ROTULO: o texto literal tem que estar no arquivo.
tem() {
    if [ ! -f "$1" ]; then
        falha "$3: $1 não existe"
    elif grep -qF -- "$2" "$1"; then
        ok "$3"
    else
        falha "$3: não achei em $1: $2"
    fi
}
# nao_tem ARQUIVO TEXTO ROTULO: o texto literal não pode estar no arquivo.
nao_tem() {
    if [ ! -f "$1" ]; then
        falha "$3: $1 não existe"
        return
    fi
    grep -qF -- "$2" "$1"
    case $? in
        0) falha "$3: ainda está em $1: $2" ;;
        1) ok "$3" ;;
        *) falha "$3: a busca em $1 deu erro" ;;
    esac
}
# busca COMANDO...: roda uma busca (grep, git grep) e separa os três casos, para um erro nunca
# passar por "não achei nada": 0 = achou (o que achou fica em $TMP/busca.txt), 1 = não achou,
# 2 = a busca deu erro (e já registra a FALHA).
busca() {
    "$@" > "$TMP/busca.txt" 2> "$TMP/busca.err"
    case $? in
        0) return 0 ;;
        1) return 1 ;;
        *)
            falha "a busca não rodou ($*): $(head -1 "$TMP/busca.err")"
            return 2
            ;;
    esac
}
# tem_perl ARQUIVO REGEX ROTULO: a expressão (perl, arquivo inteiro numa string) tem que casar.
tem_perl() {
    if [ ! -f "$1" ]; then
        falha "$3: $1 não existe"
    elif F5_RE="$2" perl -0777 -ne 'exit(/$ENV{F5_RE}/ ? 0 : 1)' -- "$1"; then
        ok "$3"
    else
        falha "$3 ($1)"
    fi
}
hash_texto() {
    if command -v sha256sum >/dev/null 2>&1; then sha256sum | cut -d' ' -f1; else shasum -a 256 | cut -d' ' -f1; fi
}
# Estado da cópia: o que mudou (com o conteúdo) e os arquivos novos, no repositório e no submódulo.
estado() {
    {
        git status --porcelain=v1 --untracked-files=all
        git diff --binary
        git -C libs/hbb_common status --porcelain=v1 --untracked-files=all
        git -C libs/hbb_common diff --binary
        git ls-files --others --exclude-standard -z | xargs -0 -r cat 2>/dev/null
    } | hash_texto
}

echo "Verificação da marca F5AcessoRemoto em $(git rev-parse --short HEAD 2>/dev/null || echo '?')"
[ -f f5/marca.sh ] || { echo "rode na raiz do repositório rustdesk-f5"; exit 2; }
[ -f libs/hbb_common/src/config.rs ] || { echo "falta o submódulo: git submodule update --init libs/hbb_common"; exit 2; }
command -v perl >/dev/null || { echo "precisa de perl"; exit 2; }
# No Windows o git avisa a cada arquivo que vai trocar LF por CRLF; aqui isso só polui a saída.
git() { command git -c core.safecrlf=false "$@"; }

# Ferramentas extras.
DART="${F5_DART:-$(command -v dart 2>/dev/null || true)}"
PS=""
PS_WIN=0
if command -v pwsh >/dev/null 2>&1; then
    PS="pwsh"
elif command -v powershell.exe >/dev/null 2>&1; then
    PS="powershell.exe"
    PS_WIN=1
fi
PY=""
if command -v python3 >/dev/null 2>&1 && python3 -c 'import sys' >/dev/null 2>&1; then
    PY="python3"
fi
SHELLCHECK="${F5_SHELLCHECK:-$(command -v shellcheck 2>/dev/null || true)}"
RUSTFMT="$(command -v rustfmt 2>/dev/null || true)"
echo "Ferramentas: dart=${DART:--} powershell=${PS:--} python3=${PY:--} shellcheck=${SHELLCHECK:--} rustfmt=${RUSTFMT:--}"

# =============================================================================================
regra 1 "o marca.sh aplica tudo numa cópia limpa e a segunda execução não muda nada"
# Limpa = nada mudado fora do f5/ (o f5/ pode ter mudanças, para testar uma versão nova dele).
sujo="$(git status --porcelain=v1 --untracked-files=all -- . ':(exclude)f5' | head -5)"
sujo_sub="$(git -C libs/hbb_common status --porcelain=v1 --untracked-files=all | head -5)"
if [ -n "$sujo$sujo_sub" ]; then
    falha "a cópia não está limpa (o marca.sh já rodou aqui?): $sujo $sujo_sub"
else
    ok "cópia limpa (nada mudado fora do f5/)"
fi
bash f5/marca.sh > "$TMP/marca1.log" 2>&1
rc1=$?
aplicadas1="$(sed -n 's/^Trocas aplicadas agora: \([0-9]*\)\..*/\1/p' "$TMP/marca1.log")"
ja1="$(sed -n 's/.*Já estavam aplicadas: \([0-9]*\)\./\1/p' "$TMP/marca1.log")"
if [ "$rc1" -ne 0 ]; then
    falha "a primeira execução do marca.sh parou (saída $rc1):"
    grep -E "ERRO|esperava|não achei|não existe" "$TMP/marca1.log" | head -5 | sed 's/^/      /'
elif [ "${ja1:-x}" != "0" ] || [ "${aplicadas1:-0}" -eq 0 ]; then
    falha "a primeira execução tinha que aplicar tudo: aplicadas=${aplicadas1:-?}, já aplicadas=${ja1:-?}"
else
    ok "primeira execução: $aplicadas1 trocas aplicadas, nenhuma já estava"
fi
antes="$(estado)"
bash f5/marca.sh > "$TMP/marca2.log" 2>&1
rc2=$?
depois="$(estado)"
if [ "$rc2" -ne 0 ]; then
    falha "a segunda execução do marca.sh parou (saída $rc2)"
elif ! grep -q "^Trocas aplicadas agora: 0\." "$TMP/marca2.log" \
    || ! grep -q "A marca F5 já estava aplicada por inteiro." "$TMP/marca2.log"; then
    falha "a segunda execução aplicou alguma coisa: $(grep '^Trocas aplicadas agora' "$TMP/marca2.log")"
elif [ "$antes" != "$depois" ]; then
    falha "a segunda execução mudou arquivos (o estado da cópia mudou)"
else
    ok "segunda execução: nada aplicado e nenhum arquivo mudou"
fi

# =============================================================================================
regra 2 "nada de \"RustDesk\" nem rustdesk.com no que o usuário vê, fora as exceções explicadas"
EXC="f5/verificar-excecoes.txt"

# 2a. Traduções (src/lang/*.rs): o valor de cada par é o texto mostrado. O lang.rs troca "RustDesk"
# pelo nome do programa, menos nestas chaves, que ficam de propósito:
#   powered_by_me                 "Powered by RustDesk": crédito ao projeto original;
#   upgrade_rustdesk_server_pro*  nome de produto (RustDesk Server Pro);
# e só estas têm link do rustdesk.com (documentação técnica do RustDesk, sem página da F5):
#   doc_mac_permission, doc_fix_wayland.
perl -ne '
    next unless /^\s*\("((?:[^"\\]|\\.)*)",\s*"((?:[^"\\]|\\.)*)"/;
    my ($k, $v) = ($1, $2);
    if ($v =~ /RustDesk/ && $k ne "powered_by_me" && $k !~ /^upgrade_rustdesk_server_pro/) {
        print "$ARGV: \"$k\" mostra RustDesk\n";
    }
    if ($v =~ /rustdesk\.com/i && $k ne "doc_mac_permission" && $k ne "doc_fix_wayland") {
        print "$ARGV: \"$k\" tem link do rustdesk.com\n";
    }' src/lang/*.rs > "$TMP/lang.txt" 2> "$TMP/lang.err"
rc_lang=$?
# Busca que não roda (perl com erro) não pode passar por "não achei nada".
if [ "$rc_lang" -ne 0 ]; then
    falha "a busca nas traduções não rodou (perl saiu com $rc_lang): $(head -2 "$TMP/lang.err" | tr '\n' ' ')"
elif [ -s "$TMP/lang.txt" ]; then
    falha "traduções com RustDesk ou rustdesk.com fora das chaves permitidas:"
    head -10 "$TMP/lang.txt" | sed 's/^/      /'
else
    ok "traduções: RustDesk só nas chaves de crédito; rustdesk.com só nos links de documentação"
fi
tem_perl src/lang.rs 'if s\.contains\("RustDesk"\)\s*&&\s*!name\.starts_with\("upgrade_rustdesk_server_pro"\)\s*&&\s*name != "powered_by_me"' \
    "lang.rs ainda troca RustDesk pelo nome do programa ao mostrar (fora das chaves de crédito)"

# 2b. Textos no código que vai para o programa de desktop: cada texto entre aspas com "RustDesk"
# ou "rustdesk.com" tem que estar em f5/verificar-excecoes.txt, com o motivo. Ficam de fora o
# celular e a web (flutter/lib/mobile, flutter/lib/web), a interface antiga (src/ui*), as
# traduções (2a), comentários e linhas de log ou de teste. O esquema rustdesk:// e os nomes em
# minúsculas (rustdesk.exe, librustdesk) não entram: a busca é por "RustDesk" e "rustdesk.com".
{
    git ls-files -- 'flutter/lib/*.dart' ':(exclude)flutter/lib/mobile/*' ':(exclude)flutter/lib/web/*'
    git ls-files -- 'src/*.rs' ':(exclude)src/lang/*' ':(exclude)src/ui/*' ':(exclude)src/ui.rs'
    git ls-files -- 'flutter/windows/runner/*' 'flutter/linux/*' 'flutter/macos/Runner/*' \
        | grep -E '\.(cpp|cc|h|swift|xib)$'
    git ls-files -- 'libs/portable/src/*.rs'
} | sort -u > "$TMP/arquivos-codigo.txt"
# Empacotamento da F5 (o que o instalador e o sistema mostram): qualquer linha, não só texto entre
# aspas. O crédito "baseado no RustDesk" é permitido.
{
    echo Cargo.toml
    echo flutter/windows/runner/Runner.rc
    echo flutter/macos/Runner/Info.plist
    echo flutter/macos/Runner/Configs/AppInfo.xcconfig
    echo libs/portable/Cargo.toml
    echo "res/$F5_NOME_MIN.desktop"
    echo "res/$F5_NOME_MIN-link.desktop"
    echo "res/$F5_NOME_MIN.service"
    echo res/rpm-flutter.spec
    echo appimage/AppImageBuilder-x86_64.yml
    ls res/DEBIAN/*
} > "$TMP/arquivos-pacote.txt"
F5_EXC="$EXC" F5_LISTA_COD="$TMP/arquivos-codigo.txt" F5_LISTA_PAC="$TMP/arquivos-pacote.txt" perl -e '
    use strict; use warnings;
    my (@exc, %usada);
    open(my $e, "<", $ENV{F5_EXC}) or die "não abre $ENV{F5_EXC}\n";
    while (my $l = <$e>) {
        chomp $l; $l =~ s/\r$//;
        next if $l =~ /^\s*(#|$)/;
        my @p = split / \| /, $l;
        if (@p < 3) { print "EXC_RUIM\t$l\n"; next; }
        my $arq = shift @p; my $motivo = pop @p; my $trecho = join(" | ", @p);
        if ($motivo !~ /\S{3}/) { print "EXC_RUIM\t$l\n"; next; }
        push @exc, [$arq, $trecho, $l];
    }
    sub olha {
        my ($arq, $linha, $num, $tudo) = @_;
        my $t = $linha; $t =~ s/^\s+//;
        # Comentários: no código, //, /*, * e #; nos arquivos de pacote, só # (menos o #! do script).
        return if !$tudo && $t =~ m{^(//|/\*|\*|#)};
        return if $tudo && $t =~ m{^#(?!!)};
        return if !$tudo && $t =~ m{\b(log::(trace|debug|info|warn|error)!|debugPrint\(|print\(|NSLog\(|println!|eprintln!|assert(_eq|_ne)?!|std::cout)};
        my $acha = 0;
        if ($tudo) {
            $acha = (($linha =~ /RustDesk/ || $linha =~ /rustdesk\.com/i) && $linha !~ /[Bb]aseado no RustDesk/) ? 1 : 0;
        } else {
            while ($linha =~ /("(?:[^"\\]|\\.)*"|\x27(?:[^\x27\\]|\\.)*\x27)/g) {
                my $lit = $1;
                $acha = 1 if $lit =~ /RustDesk/ || $lit =~ /rustdesk\.com/i;
            }
        }
        return unless $acha;
        for my $x (@exc) {
            if ($x->[0] eq $arq && index($linha, $x->[1]) >= 0) { $usada{$x->[2]}++; return; }
        }
        $linha =~ s/^\s+//; chomp $linha;
        print "SOBRA\t$arq:$num: $linha\n";
    }
    for my $par ([$ENV{F5_LISTA_COD}, 0], [$ENV{F5_LISTA_PAC}, 1]) {
        open(my $lista, "<", $par->[0]) or die;
        while (my $arq = <$lista>) {
            chomp $arq;
            next unless -f $arq;
            open(my $f, "<", $arq) or next;
            my $secao = "";
            while (my $linha = <$f>) {
                $linha =~ s/\r$//;
                if ($arq =~ /Cargo\.toml$/) {
                    $secao = $1 if $linha =~ /^\s*\[([^\]]+)\]/;
                    next unless $secao =~ /^package\.metadata/;
                }
                olha($arq, $linha, $., $par->[1]);
            }
        }
    }
    for my $x (@exc) { print "SEM_USO\t$x->[2]\n" unless $usada{$x->[2]}; }
' > "$TMP/textos.txt" 2> "$TMP/textos.err"
rc_textos=$?
if [ "$rc_textos" -ne 0 ]; then
    falha "a busca nos textos não rodou (perl saiu com $rc_textos): $(head -2 "$TMP/textos.err" | tr '\n' ' ')"
fi
if grep -q "^EXC_RUIM" "$TMP/textos.txt"; then
    falha "linhas de $EXC fora do formato \"arquivo | trecho | motivo\":"
    grep "^EXC_RUIM" "$TMP/textos.txt" | cut -f2 | head -5 | sed 's/^/      /'
fi
if grep -q "^SOBRA" "$TMP/textos.txt"; then
    falha "textos com RustDesk ou rustdesk.com que não estão em $EXC:"
    echo "      ($(grep -c "^SOBRA" "$TMP/textos.txt") linha(s))"
    grep "^SOBRA" "$TMP/textos.txt" | cut -f2 | head -60 | sed 's/^/      /'
else
    ok "código e empacotamento: todo RustDesk ou rustdesk.com que sobra está nas exceções ($(grep -vcE '^\s*(#|$)' "$EXC") linhas)"
fi
if grep -q "^SEM_USO" "$TMP/textos.txt"; then
    falha "exceções que não acham mais nada (tire de $EXC ou corrija o trecho):"
    grep "^SEM_USO" "$TMP/textos.txt" | cut -f2 | head -5 | sed 's/^/      /'
else
    ok "toda exceção ainda acha o seu texto"
fi
# A exceção do link de "pricing" só vale porque o aviso que o mostra nunca aparece (regra 3).
tem_perl src/common.rs 'pub fn using_public_server\(\) -> bool \{\s*(?://[^\n]*\n\s*)*false\s*\}' "o aviso \"configure seu próprio servidor\" (rustdesk.com/pricing) nunca aparece"
tem flutter/lib/desktop/pages/connection_page.dart 'final _svcIsUsingPublicServer = false.obs;' \
    "o rodapé começa sem o aviso de servidor público"
# O título "RustDesk" da barra de abas só aparece com showTitle: true, que ninguém usa.
busca git grep -n "showTitle: true" -- flutter/lib
case $? in
    0) falha "alguém passou a usar showTitle: true (a barra de abas mostraria \"RustDesk\"): $(head -1 "$TMP/busca.txt")" ;;
    1) ok "a barra de abas nunca mostra o título \"RustDesk\" (showTitle é sempre falso)" ;;
esac

# 2c. MSI: as telas (.wxl) têm "RustDesk" no código e só viram F5 no build, pelo
# res/msi/preprocess.py. Aqui rodamos a mesma função dele numa cópia. A licença (License.rtf) é a
# da F5, gerada pelo marca.sh a partir do LICENCE: a AGPL-3.0, sem a política de privacidade do
# RustDesk; o preprocess.py não mexe mais nela, e o "RustDesk" só aparece no crédito.
if [ -n "$PY" ]; then
    cp -r res/msi "$TMP/msi"
    if (cd "$TMP/msi" && "$PY" - "$F5_NOME" <<'PYEOF'
import sys
nome = sys.argv[1]
sys.argv = ["preprocess.py"]
import preprocess
preprocess.replace_app_name_in_langs(nome)
PYEOF
    ) > "$TMP/msi.log" 2>&1; then
        busca grep -lE "RustDesk|rustdesk\.com" "$TMP"/msi/Package/Language/*.wxl
        case $? in
            0) falha "MSI: depois do preprocess.py ainda sobra RustDesk ou rustdesk.com em: $(tr '\n' ' ' < "$TMP/busca.txt")" ;;
            1) ok "MSI: telas sem RustDesk e sem rustdesk.com depois do preprocess.py" ;;
        esac
    else
        falha "MSI: não consegui rodar as funções do preprocess.py: $(tail -3 "$TMP/msi.log")"
    fi
else
    pular "MSI: o texto final das telas depende do preprocess.py (precisa de python3)"
fi
# 2d. Links de ajuda: onde o f5/INSTALAR.md deste commit responde o assunto, o link vai para ele.
DOC_BASE="https://github.com/PedroSinged/rustdesk-f5/blob/$(git rev-parse --verify HEAD 2>/dev/null)/f5/INSTALAR.md"
tem f5/INSTALAR.md "### X11 e Wayland" "INSTALAR.md: tem a seção \"X11 e Wayland\" (destino da ajuda do Linux)"
tem f5/INSTALAR.md "### Permissões do macOS" "INSTALAR.md: tem a seção \"Permissões do macOS\" (destino da ajuda do macOS)"
tem flutter/lib/desktop/pages/desktop_home_page.dart "'$DOC_BASE#x11-e-wayland'" "ajuda do Linux (avisos da tela inicial): leva ao INSTALAR.md deste commit"
nao_tem flutter/lib/desktop/pages/desktop_home_page.dart "rustdesk.com/docs" "ajuda do Linux (avisos da tela inicial): nada da documentação do RustDesk"
tem src/client.rs "pub const SCRAP_X11_REF_URL: &str = \"$DOC_BASE#x11-e-wayland\";" "ajuda do Linux (erro da sessão, X11): leva ao INSTALAR.md deste commit"
tem src/client.rs "            link: \"$DOC_BASE#x11-e-wayland\"," "ajuda do Linux (erro da sessão, tela de login): leva ao INSTALAR.md deste commit"
nao_tem src/client.rs "rustdesk.com/docs" "erros da sessão: nada da documentação do RustDesk"
tem src/lang/en.rs "(\"doc_mac_permission\", \"$DOC_BASE#permiss%C3%B5es-do-macos\")," "ajuda do macOS (permissões): leva ao INSTALAR.md deste commit"
tem src/lang/en.rs "(\"doc_fix_wayland\", \"$DOC_BASE#x11-e-wayland\")," "ajuda do Linux (Wayland, texto): leva ao INSTALAR.md deste commit"

LIC_MSI=res/msi/Package/License.rtf
tem "$LIC_MSI" "GNU AFFERO GENERAL PUBLIC LICENSE" "MSI: a tela de licença é a AGPL-3.0"
tem "$LIC_MSI" "https://github.com/PedroSinged/rustdesk-f5/tree/$(git rev-parse --verify HEAD 2>/dev/null)" "MSI: a tela de licença leva ao código-fonte deste commit"
busca grep -ciE "personal data|privacy|GDPR|rustdesk\.com" "$LIC_MSI"
if [ "$(cat "$TMP/busca.txt")" = 0 ]; then
    ok "MSI: nada da política de privacidade do RustDesk na tela de licença"
else
    falha "MSI: a tela de licença ainda tem a política de privacidade do RustDesk ($(cat "$TMP/busca.txt") linha(s))"
fi
n_rd="$(grep -o 'RustDesk' "$LIC_MSI" | wc -l | tr -d ' ')"
n_cred="$(grep -o 'baseada no RustDesk' "$LIC_MSI" | wc -l | tr -d ' ')"
if [ "$n_rd" = 1 ] && [ "$n_cred" = 1 ]; then
    ok "MSI: na tela de licença, \"RustDesk\" só no crédito"
else
    falha "MSI: \"RustDesk\" aparece $n_rd vez(es) na tela de licença, $n_cred no crédito (esperava 1 e 1)"
fi
nao_tem res/msi/preprocess.py "    update_license_file(app_name)" "MSI: o preprocess.py não troca nomes na licença da F5"
tem res/msi/preprocess.py "\"--app-name\", type=str, default=\"$F5_NOME\"" "MSI: o nome padrão do preprocess.py é $F5_NOME"

# =============================================================================================
regra 3 "servidor, relay, API e chave pública da F5; atualização automática e WebRTC desligados"
CFG=libs/hbb_common/src/config.rs
tem "$CFG" "pub static ref APP_NAME: RwLock<String> = RwLock::new(\"$F5_NOME\".to_owned());" "nome do programa: $F5_NOME"
tem "$CFG" "pub const RENDEZVOUS_SERVERS: &[&str] = &[\"$F5_SERVIDOR\"];" "servidor de ID: $F5_SERVIDOR"
tem "$CFG" "pub const RS_PUB_KEY: &str = \"$F5_CHAVE\";" "chave pública do servidor: a da F5"
tem "$CFG" 'pub static ref PROD_RENDEZVOUS_SERVER: RwLock<String> = RwLock::new("".to_owned());' \
    "nenhum outro servidor embutido (PROD_RENDEZVOUS_SERVER vazio)"
tem "$CFG" "pub const RENDEZVOUS_PORT: i32 = 21116;" "porta do servidor de ID: 21116"
tem "$CFG" "pub const RELAY_PORT: i32 = 21117;" "porta do relay: 21117"
# Relay: o cliente não tem relay fixo. Usa a opção relay-server (vazia), senão o que o servidor
# de ID manda (o da F5), senão o mesmo host do servidor de ID na porta seguinte.
tem_perl src/rendezvous_mediator.rs 'fn get_relay_server\(&self, provided_by_rendezvous_server: String\) -> String \{\s*let mut relay_server = Config::get_option\("relay-server"\);\s*if relay_server\.is_empty\(\) \{\s*relay_server = provided_by_rendezvous_server;\s*\}\s*if relay_server\.is_empty\(\) \{\s*relay_server = crate::increase_port\(&self\.host, 1\);' \
    "relay: sem endereço fixo (vem do servidor de ID da F5 ou do mesmo host, porta 21117)"
tem src/common.rs "    \"$F5_API\".to_owned()" "API padrão: $F5_API"
nao_tem src/common.rs '"https://admin.rustdesk.com".to_owned()' "API do RustDesk não é mais a padrão"
# grep -r olha os arquivos como estão (depois do marca.sh), no repositório e no submódulo.
busca grep -rnF -- "$CHAVE_RUSTDESK" src libs flutter/lib
case $? in
    0) falha "a chave do servidor público do RustDesk ainda está no código: $(head -3 "$TMP/busca.txt")" ;;
    1) ok "a chave do servidor público do RustDesk não está em lugar nenhum" ;;
esac
busca grep -rnE "rs-(ny|sg|cn)\.rustdesk\.com" src libs flutter/lib
case $? in
    0) falha "servidor do RustDesk no código: $(head -3 "$TMP/busca.txt")" ;;
    1) ok "nenhum servidor do RustDesk (rs-ny, rs-sg, rs-cn) no código" ;;
esac
# Atualização: cada função começa saindo, antes de qualquer consulta ou download.
RET='\s*(?://[^\n]*\n\s*)*'
tem_perl src/common.rs "pub fn check_software_update\(\) \{${RET}return;" "check_software_update não faz nada"
tem_perl src/common.rs "pub async fn do_check_software_update\(\) -> hbb_common::ResultType<\(\)> \{${RET}\*SOFTWARE_UPDATE_URL\.lock\(\)\.unwrap\(\) = \"\"\.to_string\(\);\s*return Ok\(\(\)\);" \
    "do_check_software_update não consulta nada"
tem_perl src/updater.rs "pub fn start_auto_update\(\) \{${RET}return;" "o atualizador automático não inicia"
tem_perl src/updater.rs "fn check_update\(manually: bool\) -> ResultType<\(\)> \{${RET}return Ok\(\(\)\);" "o atualizador nunca baixa nem instala"
tem_perl flutter/lib/desktop/pages/desktop_home_page.dart 'Widget buildHelpCards\(String updateUrl\) \{\s*updateUrl = "";' \
    "a interface não mostra versão nova"
nao_tem flutter/lib/desktop/pages/desktop_home_page.dart "https://rustdesk.com/download" "sem link de download do rustdesk.com"
tem_perl src/updater.rs "pub fn start_auto_update_macos\(\) \{${RET}return;" "o atualizador do macOS (root) não inicia"
tem_perl src/updater/artifact.rs "pub\(super\) fn verified_update_artifact_from_release_page_url\([^)]*\) -> ResultType<VerifiedUpdateArtifact> \{${RET}return Err\(" \
    "a atualização nunca busca os metadados no GitHub do RustDesk"
# WebRTC (1.5.x): o ICE falaria com servidores STUN de fora. Nenhum dos dois lados o usa.
tem_perl src/common.rs "pub fn get_webrtc_enabled\(\) -> bool \{${RET}false\s*\}" "WebRTC: quem conecta nunca oferece"
tem_perl src/rendezvous_mediator.rs "${RET}let webrtc_viable = false\s*&&" "WebRTC: quem recebe a conexão nunca responde"
tem flutter/lib/desktop/pages/desktop_setting_page.dart "      if (false && !incomingOnly) ...webrtcOptions(context)," \
    "WebRTC: a opção não aparece nas Configurações"
busca grep -nE 'let webrtc_viable = ' src/rendezvous_mediator.rs
if [ "$(wc -l < "$TMP/busca.txt")" -eq 1 ]; then
    ok "WebRTC: só um ponto decide se responde"
else
    falha "WebRTC: mais de um ponto decide se responde (src/rendezvous_mediator.rs): $(head -3 "$TMP/busca.txt")"
fi

# =============================================================================================
regra 4 "links: os dois esquemas aceitos em todo lugar; o rustdesk:// só toma o que é nosso; nenhum leva a outro servidor"
# Rust.
tem src/common.rs 'format!("{}://", get_app_name().to_lowercase())' "get_uri_prefix() continua o esquema próprio ($F5_NOME_MIN://)"
tem src/common.rs 'pub const F5_URI_PREFIX_RUSTDESK: &str = "rustdesk://";' "Rust: esquema rustdesk:// declarado"
tem_perl src/common.rs 'pub fn is_empty_uni_link\(arg: &str\) -> bool \{[^}]*f5_uni_link_sem_prefixo\(arg\)' "Rust: link vazio nos dois esquemas (is_empty_uni_link)"
tem src/core_main.rs "if args.len() > 0 && crate::common::f5_is_uni_link(&args[0]) {" "Rust: link por argumento no Linux nos dois esquemas"
busca git grep -nE "starts_with\(&?(crate::)?get_uri_prefix\(\)|starts_with\(&prefix\)" -- src
case $? in
    0) falha "Rust: ainda há comparação só com o esquema próprio: $(head -3 "$TMP/busca.txt")" ;;
    1) ok "Rust: nenhuma comparação só com o esquema próprio" ;;
esac
# Dart.
tem flutter/lib/common.dart "const String kF5UriPrefixRustdesk = 'rustdesk://';" "Dart: esquema rustdesk:// declarado"
n_cmp="$(git grep -c "startsWith(bind.mainUriPrefixSync())" -- flutter/lib | awk -F: '{s+=$2} END {print s+0}')"
if [ "$n_cmp" = "1" ] && grep -q "s.startsWith(bind.mainUriPrefixSync()) || s.startsWith(kF5UriPrefixRustdesk);" flutter/lib/common.dart; then
    ok "Dart: a única comparação com o esquema próprio é a do f5IsUriLink, que aceita os dois"
else
    falha "Dart: comparações com o esquema próprio fora do f5IsUriLink ($n_cmp no total): $(git grep -n "startsWith(bind.mainUriPrefixSync())" -- flutter/lib | head -3)"
fi
tem flutter/lib/common.dart "if (f5IsUriLink(args[0])) {" "Dart: link na linha de comando (programa fechado)"
tem flutter/lib/models/model.dart "if (f5IsUriLink(url) &&" "Dart: link do D-Bus (Linux) e do IPC (macOS)"
tem flutter/lib/mobile/pages/scan_page.dart "if (f5IsUriLink(result.text)) {" "Dart: link em QR (celular)"
tem flutter/lib/common.dart "  if (id != null && (id.contains('@') || id.toLowerCase().contains('%40'))) {" \
    "Dart: link ou linha de comando com outro servidor no ID (<ID>@<servidor>) é recusado"
tem_perl src/client.rs '(?s)let other_server = interface\.get_lch\(\)\.read\(\)\.unwrap\(\)\.other_server\.clone\(\);\s*// F5AcessoRemoto[^\n]*\n[^\n]*\n\s*if other_server\.is_some\(\) \{\s*bail!\("O F5AcessoRemoto só conecta pelo servidor da F5\.' \
    "ID com outro servidor (\"<ID>@<servidor>\"): toda conexão de saída recusa, com mensagem"
tem_perl flutter/lib/common.dart "(?s)  id = id\.replaceAll\(' ', ''\);\s*// F5AcessoRemoto[^\n]*\n[^\n]*\n\s*if \(id\.contains\('@'\) \|\| id\.toLowerCase\(\)\.contains\('%40'\)\) \{\s*showToast\('O F5AcessoRemoto só conecta pelo servidor da F5\." \
    "ID com outro servidor digitado na tela de conexão: aviso antes de abrir a janela"
# Comportamento: o trecho real do common.dart, com o Dart.
if [ -n "$DART" ]; then
    mkdir -p "$TMP/links"
    if perl -0777 -ne 'if (/(enum UriLinkType \{.*?)\r?\nconnectMainDesktop\(/s) { print $1 } else { exit 1 }' \
        flutter/lib/common.dart > "$TMP/links/trecho.dart"; then
        cat f5/testes/links-teste.dart "$TMP/links/trecho.dart" > "$TMP/links/teste.dart"
        if (cd "$TMP/links" && "$DART" run teste.dart) > "$TMP/links.log" 2>&1; then
            ok "Dart: $(grep '^links:' "$TMP/links.log")"
        else
            falha "Dart: o teste dos links falhou:"
            grep -E "FALHA|Error|rror:" "$TMP/links.log" | head -8 | sed 's/^/      /'
        fi
    else
        falha "Dart: não achei o trecho dos links no common.dart (do enum UriLinkType ao connectMainDesktop)"
    fi
else
    pular "Dart: teste dos tipos de link (precisa do dart)"
fi
# Registro no Windows (instalador .exe).
WIN=src/platform/windows.rs
tem "$WIN" 'const F5_CHAVE_LINK_RUSTDESK: &str = "SOFTWARE\\Classes\\rustdesk";' "Windows: a chave do rustdesk:// é a de sempre (HKLM)"
tem "$WIN" 'let nosso = format!("\\{}.exe", crate::get_app_name()).to_lowercase();' "Windows: \"nosso\" = o comando aponta para um $F5_NOME.exe"
tem_perl "$WIN" 'fn f5_cmds_registrar_link_rustdesk\(exe: &str\) -> String \{\s*if f5_link_rustdesk_e_nosso\(\) == Some\(false\) \{[^}]*return "".to_owned\(\);' \
    "Windows: na instalação, não registra se o rustdesk:// é de outro programa"
tem_perl "$WIN" 'fn f5_cmds_apagar_link_rustdesk\(\) -> String \{\s*if f5_link_rustdesk_e_nosso\(\) != Some\(true\) \{\s*return "".to_owned\(\);' \
    "Windows: na desinstalação, só apaga se o rustdesk:// é nosso"
tem_perl "$WIN" '(?s)fn get_after_install\([^)]*\) -> String \{.*?let f5_link_rustdesk = f5_cmds_registrar_link_rustdesk\(&escape_nested_cmd_ampersands\(exe\)\);.*?\{f5_link_rustdesk\}.*?\n\}' \
    "Windows: get_after_install chama o registro do rustdesk://"
tem_perl "$WIN" '(?s)fn get_before_uninstall\(kill_self: bool\) -> ResultType<String> \{.*?\{f5_apagar_link_rustdesk\}.*?f5_apagar_link_rustdesk = f5_cmds_apagar_link_rustdesk\(\),' \
    "Windows: get_before_uninstall chama a remoção condicional"
# Nenhum outro lugar grava ou apaga a chave rustdesk.
busca git grep -nE 'CLASSES_ROOT\\\\+rustdesk\b|Classes\\\\+rustdesk\b' -- src ':(exclude)src/lang'
rc_chave=$?
grep -v "F5_CHAVE_LINK_RUSTDESK" "$TMP/busca.txt" > "$TMP/outros.txt"
if [ "$rc_chave" -eq 2 ]; then
    : # a falha já foi registrada pela busca
elif [ -s "$TMP/outros.txt" ]; then
    falha "Windows: outro lugar mexe na chave rustdesk: $(head -3 "$TMP/outros.txt")"
else
    ok "Windows: só as funções da F5 mexem na chave rustdesk"
fi
# O comando que o instalador gera (o texto do format! do Rust, montado como o Rust montaria).
if perl -0777 -ne '
    sub lit { my ($fn) = @_;
        /fn \Q$fn\E\b.*?format!\(\s*"(.*?)",\s*chave = F5_CHAVE_LINK_RUSTDESK/s or die "sem $fn\n";
        my $t = $1; $t =~ s/\r\n/\n/g; $t =~ s/\\(["\\])/$1/g;
        $t =~ s/\{chave\}/SOFTWARE\\Classes\\rustdesk/g; $t =~ s/\{exe\}/C:\\Programa\\F5AcessoRemoto.exe/g;
        return $t; }
    my $reg = lit("f5_cmds_registrar_link_rustdesk"); my $del = lit("f5_cmds_apagar_link_rustdesk");
    my @r = grep { /\S/ } split /\n/, $reg; my @d = grep { /\S/ } split /\n/, $del;
    for (@r, @d) { exit 1 unless /^\s*reg (add|delete) HKEY_LOCAL_MACHINE\\SOFTWARE\\Classes\\rustdesk(\\shell\\open\\command)? / }
    exit 1 unless $reg =~ m{/ve /t REG_SZ /d "\\"C:\\Programa\\F5AcessoRemoto\.exe\\" \\"%%1\\""};
    exit 1 unless $reg =~ m{/v "URL Protocol" /t REG_SZ /d ""};
    exit 1 unless @d == 1 && $d[0] =~ m{reg delete HKEY_LOCAL_MACHINE\\SOFTWARE\\Classes\\rustdesk /f};
    ' -- "$WIN"; then
    ok "Windows: o .bat gerado só grava e apaga HKLM\\SOFTWARE\\Classes\\rustdesk, com o comando do programa"
else
    falha "Windows: o texto dos comandos de registro do rustdesk:// mudou ou ficou errado"
fi
# MSI.
REGS=res/msi/Package/Components/Regs.wxs
tem "$REGS" '<Component Id="F5.Registry.LinkRustdesk"' "MSI: componente do rustdesk://"
tem_perl "$REGS" '<Component Id="F5\.Registry\.LinkRustdesk" Guid="[^"]+" Permanent="yes" Condition="NOT F5_LINK_RUSTDESK OR F5_LINK_RUSTDESK ~&gt;&lt; &quot;\\\$\(var\.Product\)\.exe&quot;">' \
    "MSI: o componente só entra se o rustdesk:// está livre ou já é nosso, e o MSI não o apaga sozinho"
tem "$REGS" '<RegistrySearch Id="F5LinkRustdeskSearch" Root="HKLM" Key="SOFTWARE\Classes\rustdesk\shell\open\command" Type="raw" />' \
    "MSI: lê quem atende o rustdesk:// hoje"
tem_perl "$REGS" '<Custom Action="F5ApagarLinkRustdesk" Before="RemoveFiles" Condition="Installed AND REMOVE=&quot;ALL&quot; AND NOT UPGRADINGPRODUCTCODE AND F5_LINK_RUSTDESK ~&gt;&lt; &quot;\\\$\(var\.Product\)\.exe&quot;" />' \
    "MSI: na desinstalação, só apaga se é nosso (e não na troca de versão)"
tem res/msi/Package/Package.wxs '<ComponentRef Id="F5.Registry.LinkRustdesk" />' "MSI: o componente está no pacote"
if [ -n "$PY" ]; then
    if "$PY" -c 'import sys, xml.dom.minidom as m; [m.parse(f) for f in sys.argv[1:]]' "$REGS" res/msi/Package/Package.wxs 2> "$TMP/xml.log"; then
        ok "MSI: Regs.wxs e Package.wxs são XML válido"
    else
        falha "MSI: XML inválido: $(tail -1 "$TMP/xml.log")"
    fi
else
    pular "MSI: XML válido (precisa de python3)"
fi
# Linux e macOS não pedem o rustdesk:// (o sistema escolheria sozinho entre o RustDesk e o F5).
nao_tem "res/$F5_NOME_MIN-link.desktop" "x-scheme-handler/rustdesk;" "Linux: o .desktop não pede o rustdesk://"
tem "res/$F5_NOME_MIN-link.desktop" "x-scheme-handler/$F5_NOME_MIN;" "Linux: o .desktop pede o $F5_NOME_MIN://"
nao_tem flutter/macos/Runner/Info.plist "<string>rustdesk</string>" "macOS: o Info.plist não pede o rustdesk://"
tem flutter/macos/Runner/Info.plist "<string>$F5_NOME_MIN</string>" "macOS: o Info.plist pede o $F5_NOME_MIN://"

# =============================================================================================
regra 5 "sintaxe: scripts do f5/, e o Dart e o Rust trocados pelo marca.sh"
mapfile -t SHS < <(git ls-files -- 'f5/*.sh'; git ls-files --others --exclude-standard -- 'f5/*.sh')
mapfile -t PS1S < <(git ls-files -- 'f5/*.ps1'; git ls-files --others --exclude-standard -- 'f5/*.ps1')
for f in "${SHS[@]}"; do
    if bash -n "$f" 2> "$TMP/bashn.log"; then ok "bash -n $f"; else falha "bash -n $f: $(head -2 "$TMP/bashn.log")"; fi
done
if [ -n "$SHELLCHECK" ]; then
    for f in "${SHS[@]}"; do
        if "$SHELLCHECK" "$f" > "$TMP/sc.log" 2>&1; then
            ok "shellcheck $f"
        else
            falha "shellcheck $f:"
            grep -E "^In |SC[0-9]+" "$TMP/sc.log" | head -6 | sed 's/^/      /'
        fi
    done
else
    pular "shellcheck dos .sh do f5/ (precisa do shellcheck)"
fi
if [ -n "$PS" ]; then
    for f in "${PS1S[@]}"; do
        alvo="$f"
        [ "$PS_WIN" = "1" ] && alvo="$(cygpath -w "$f")"
        # shellcheck disable=SC2016 # o $e é do PowerShell, não do bash
        if F5_PS1="$alvo" "$PS" -NoProfile -NonInteractive -Command \
            '$e = $null; [void][System.Management.Automation.Language.Parser]::ParseFile($env:F5_PS1, [ref]$null, [ref]$e); if ($e.Count) { $e | ForEach-Object { $_.ToString() }; exit 1 }' \
            > "$TMP/ps.log" 2>&1; then
            ok "PowerShell lê $f sem erro de sintaxe"
        else
            falha "PowerShell: erro de sintaxe em $f: $(head -3 "$TMP/ps.log" | tr '\r\n' '  ')"
        fi
    done
else
    pular "sintaxe dos .ps1 do f5/ (precisa do pwsh ou do powershell)"
fi
mapfile -t DARTS < <( { git diff --name-only -- '*.dart'; git ls-files --others --exclude-standard -- '*.dart'; } | sort -u)
if [ -n "$DART" ]; then
    n_ok=0
    for f in "${DARTS[@]}"; do
        if "$DART" format -o none "$f" > "$TMP/dart.log" 2>&1; then
            n_ok=$((n_ok + 1))
        else
            falha "Dart: $f não passa no parser: $(grep -iE "error" "$TMP/dart.log" | head -2 | tr '\n' ' ')"
        fi
    done
    ok "Dart: $n_ok de ${#DARTS[@]} arquivos .dart trocados passam no parser"
else
    pular "parser do Dart nos .dart trocados (precisa do dart)"
fi
mapfile -t RSS < <(git diff --name-only -- '*.rs')
if [ -n "$RUSTFMT" ]; then
    n_ok=0
    for f in "${RSS[@]}" libs/hbb_common/src/config.rs; do
        # Pela entrada padrão, o rustfmt lê só o arquivo, sem procurar os "mod x;" de fora.
        if "$RUSTFMT" --edition 2021 --emit stdout < "$f" > /dev/null 2> "$TMP/rustfmt.log"; then
            n_ok=$((n_ok + 1))
        else
            falha "Rust: $f não passa no parser: $(grep -E "^error" "$TMP/rustfmt.log" | head -2 | tr '\n' ' ')"
        fi
    done
    ok "Rust: $n_ok arquivos .rs trocados passam no parser (rustfmt)"
else
    pular "parser do Rust nos .rs trocados (precisa do rustfmt)"
fi

# =============================================================================================
regra 6 "nada de segredo nem dado interno no f5/ nem nos workflows"
mapfile -t ALVOS < <( { git ls-files -- f5 .github/workflows; git ls-files --others --exclude-standard -- f5 .github/workflows; } | sort -u)
printf '%s\n' "${ALVOS[@]}" > "$TMP/alvos.txt"
busca grep -Ei '(^|/)(\.env(\..*)?|.*\.(env|db|sqlite|pem|key|p12|pfx|jks|keystore|minisign)|id_ed25519.*|id_rsa.*|panel\.env|rclone\.conf|b2\.conf)$' "$TMP/alvos.txt"
case $? in
    0) falha "arquivo que não pode estar aqui: $(tr '\n' ' ' < "$TMP/busca.txt")" ;;
    1) ok "nenhum arquivo de chave, banco, .env ou configuração de servidor" ;;
esac
printf '%s\n' "${ALVOS[@]}" | perl -ne '
    use strict; use warnings;
    chomp(my $arq = $_);
    next unless -f $arq && -T $arq;
    open(my $f, "<", $arq) or next;
    my %regras = (
        "chave privada"            => qr/-----BEGIN [A-Z ]*PRIVATE KEY-----|BEGIN OPENSSH PRIVATE[ ]KEY/,
        "chave minisign"           => qr/untrusted[ ]comment:|RWRTY0I[y]/,
        "token"                    => qr/\b(gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|AKIA[0-9A-Z]{16}|xox[baprs]-[A-Za-z0-9-]{10,}|AIza[0-9A-Za-z_-]{35}|sk-[A-Za-z0-9]{20,})/,
        "IP"                       => qr/\b(?!127\.0\.0\.1\b)(?!0\.0\.0\.0\b)(?!255\.255\.255\.255\b)(?:25[0-5]|2[0-4]\d|1?\d?\d)(?:\.(?:25[0-5]|2[0-4]\d|1?\d?\d)){3}\b/,
        "caminho de usuário"       => qr{[A-Za-z]:\\+Users\\+(?!Public\b)[A-Za-z]|/home/(?!runner\b)[a-z][a-z0-9_-]+/|/Users/(?!runner\b|Shared\b)[A-Za-z][A-Za-z0-9._-]+/},
        "e-mail"                   => qr/(?<![\w\/])[A-Za-z][A-Za-z0-9._%+-]*@(?!users\.noreply\.github\.com|rustdesk\.com|\d+x\.)[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.(?!example\b|invalid\b|test\b|localhost\b|png\b|svg\b|ico\b)[A-Za-z]{2,}\b/,
        "ID de máquina"            => qr/(?<![\w.:\/-])\d{9,10}(?![\w.:\/-])/,
        "senha escrita"            => qr/(?<![A-Za-z])(?i:senha|password|passwd|pwd)\s*[:=]\s*["\x27][^"\x27\s\$]{4,}["\x27]/,
        "segredo do servidor"      => qr/(?i:panel\.env|rclone\.conf|b2\.conf)/,
    );
    while (my $l = <$f>) {
        for my $r (sort keys %regras) {
            if ($l =~ $regras{$r}) {
                my $t = $l; $t =~ s/^\s+//; chomp $t; $t = substr($t, 0, 100);
                print "$r\t$arq:$.: $t\n";
            }
        }
    }' > "$TMP/segredos.txt" 2> "$TMP/segredos.err"
rc_seg=$?
if [ "$rc_seg" -ne 0 ]; then
    falha "a busca de segredos não rodou (perl saiu com $rc_seg): $(head -2 "$TMP/segredos.err" | tr '\n' ' ')"
elif [ -s "$TMP/segredos.txt" ]; then
    falha "possível segredo ou dado interno:"
    head -10 "$TMP/segredos.txt" | tr '\t' ' ' | sed 's/^/      /'
else
    ok "nenhuma chave privada, token, IP, caminho de usuário, e-mail, ID, senha ou segredo de servidor (${#ALVOS[@]} arquivos)"
fi
tem f5/marca.sh "CHAVE_PUBLICA=\"$F5_CHAVE\"" "a única chave no marca.sh é a pública do servidor"
for wf in .github/workflows/f5-*.yml; do
    if grep -qE '^\s*contents:\s*read\s*$' "$wf" && ! grep -qE '^\s*[a-z-]+:\s*write\s*$' "$wf" && ! grep -q 'secrets\.' "$wf"; then
        ok "$wf: só leitura (contents: read), sem segredo"
    else
        falha "$wf: precisa de permissions contents: read, sem write e sem secrets"
    fi
    while IFS= read -r uso; do
        if ! [[ "$uso" =~ @[0-9a-f]{40}([[:space:]]|$) ]] && ! [[ "$uso" =~ uses:[[:space:]]*\./ ]]; then
            falha "$wf: action sem commit fixado: $uso"
        fi
    done < <(grep -E '^\s*(-\s*)?uses:' "$wf")
done
# O que fica com o build e o que ele baixa: credencial do checkout, cache, downloads.
for wf in .github/workflows/f5-*.yml; do
    n_co="$(grep -cE '^\s*(-\s*)?uses:\s*actions/checkout@' "$wf")"
    n_pc="$(grep -cE '^\s*persist-credentials:\s*false\s*$' "$wf")"
    if [ "$n_co" != "$n_pc" ]; then
        falha "$wf: $n_co checkout(s) e só $n_pc com persist-credentials: false (o token ficaria no .git/config)"
    elif [ "$n_co" != 0 ]; then
        ok "$wf: o token do checkout não fica no .git/config ($n_co checkout(s))"
    fi
    # Sem cache nos workflows: um binário distribuído não sai de um cache que outra execução
    # gravou (é o modo dos builds que a flutter-build.yml da tag 1.5.5 publica). Sem cache, o
    # token dele também não vai para o ambiente.
    cache_ruim=""
    grep -qE '^\s*(-\s*)?uses:\s*(actions/cache(/restore|/save)?|Swatinem/rust-cache)@' "$wf" && cache_ruim="$cache_ruim actions/cache ou rust-cache;"
    grep -qE 'vcpkg-cache-(restore|save)' "$wf" && cache_ruim="$cache_ruim cache do vcpkg do RustDesk;"
    grep -qE "exportVariable\('ACTIONS_(RUNTIME_TOKEN|CACHE_URL)'" "$wf" && cache_ruim="$cache_ruim exporta o token do cache;"
    grep -qE 'x-gha' "$wf" && cache_ruim="$cache_ruim cache binário do vcpkg (x-gha);"
    if grep -qE '^\s*(-\s*)?uses:\s*lukka/run-vcpkg@' "$wf" && ! grep -qE '^\s*doNotCache:\s*true\s*$' "$wf"; then
        cache_ruim="$cache_ruim run-vcpkg sem doNotCache: true;"
    fi
    grep -qE '^\s*doNotCache:\s*(false|\$\{\{)' "$wf" && cache_ruim="$cache_ruim run-vcpkg com cache;"
    grep -qE '^\s*cache:\s*(true|\$\{\{)' "$wf" && cache_ruim="$cache_ruim flutter-action com cache;"
    if [ -n "$cache_ruim" ]; then
        falha "$wf: usa cache:$cache_ruim"
    else
        ok "$wf: sem cache (nada que outra execução gravou entra no build)"
    fi
    # Nada instalado de repositório git sem commit fixo; git clone só com checkout de commit fixo.
    while IFS= read -r l; do
        falha "$wf: instala de um repositório git sem commit fixo: $l"
    done < <(grep -nE 'pip3? install .*git\+https?://' "$wf" | grep -vE '\.git@[0-9a-f]{40}([[:space:]"]|$)')
    if grep -qE '^\s*git clone ' "$wf" && ! grep -qE 'git checkout [0-9a-f]{40}' "$wf"; then
        falha "$wf: git clone sem checkout de um commit fixo"
    fi
    # Gatilhos: nada de pull_request (nem pull_request_target, que roda com o token do repositório
    # em código de fora). Um build só dispara pela aba Actions ou pelo push na branch própria.
    if grep -qE '^\s*pull_request(_target)?\s*:' "$wf"; then
        falha "$wf: tem gatilho de pull_request (código de fora rodaria aqui)"
    fi
    case "$wf" in
        */f5-windows.yml|*/f5-linux.yml|*/f5-macos.yml)
            so="${wf##*/f5-}"; so="${so%.yml}"
            if grep -qF "    branches: [\"f5/build-$so\"]" "$wf" && [ "$(grep -cE '^\s*branches:' "$wf")" = 1 ]; then
                ok "$wf: o push só dispara pela branch f5/build-$so"
            else
                falha "$wf: o push tem que disparar só pela branch f5/build-$so"
            fi
            ;;
    esac
    # Linux: sem a captura DRM (a libdrmtap seria carregada pelo serviço root de /usr/lib/rustdesk/),
    # e cada arquivo baixado com wget (o Rust e o Flutter) conferido pelo SHA-256 fixado.
    if [ "$wf" = .github/workflows/f5-linux.yml ]; then
        if grep -qF 'python3 ./build.py --flutter --skip-cargo --no-drm || exit 1' "$wf" \
            && grep -qF -- 'cargo build --locked --lib --features hwcodec,flutter,unix-file-copy-paste --release || exit 1' "$wf" \
            && ! grep -qE -- '--features [^ ]*drm' "$wf"; then
            ok "$wf: sem a captura DRM (--no-drm e sem as features drm)"
        else
            falha "$wf: o build do Linux tem que ser --no-drm e sem as features drm e drm-wake"
        fi
        n_wget="$(grep -cE '^\s*wget (-O \S+ )?https?://' "$wf")"
        n_sha="$(grep -cE '\| sha256sum -c - \|\| exit 1$' "$wf")"
        if [ "$n_wget" -ge 1 ] && [ "$n_wget" = "$n_sha" ]; then
            ok "$wf: os $n_wget arquivo(s) baixados com wget são conferidos por SHA-256 fixado"
        else
            falha "$wf: $n_wget wget e $n_sha conferência(s) de SHA-256 (sha256sum -c)"
        fi
    fi
    # macOS: cada arquivo baixado com wget (o NASM) conferido pelo SHA-256 fixado.
    if [ "$wf" = .github/workflows/f5-macos.yml ]; then
        n_wget="$(grep -cE '^\s*wget (-O \S+ )?https?://' "$wf")"
        n_sha="$(grep -cE '\| shasum -a 256 -c -$' "$wf")"
        if [ "$n_wget" -ge 1 ] && [ "$n_wget" = "$n_sha" ]; then
            ok "$wf: os $n_wget arquivo(s) baixados com wget são conferidos por SHA-256 fixado"
        else
            falha "$wf: $n_wget wget e $n_sha conferência(s) de SHA-256 (shasum -a 256 -c)"
        fi
    fi
    # Windows: cada zip baixado é conferido por um SHA-256 fixado no workflow, e o build para se mudar.
    n_zip="$(grep -cE 'Invoke-WebRequest -Uri \S+ -OutFile \S+\.zip' "$wf")"
    if [ "$n_zip" != 0 ]; then
        n_const="$(grep -cE "^\s*\\\$f5Sha[A-Za-z]+ = '[0-9A-F]{64}'\s*$" "$wf")"
        n_cmp="$(grep -oE -- "-ne \\\$f5Sha[A-Za-z]+\b" "$wf" | wc -l | tr -d ' ')"
        sem_hash=""
        while IFS= read -r z; do
            grep -qE "Get-FileHash (-Path )?$z -Algorithm SHA256" "$wf" || sem_hash="$sem_hash $z"
        done < <(grep -oE -- '-OutFile \S+\.zip' "$wf" | sed 's/^-OutFile //')
        if [ "$n_const" = "$n_zip" ] && [ "$n_cmp" -ge "$n_zip" ] && [ -z "$sem_hash" ]; then
            ok "$wf: os $n_zip zip(s) baixados são conferidos por SHA-256 fixado"
        else
            falha "$wf: $n_zip zip(s) baixados, $n_const SHA-256 fixado(s), $n_cmp comparação(ões); sem Get-FileHash:${sem_hash:- nenhum}"
        fi
    fi
done
tem .github/workflows/f5-windows.yml 'throw "F5: o driver de impressora não entrou no pacote' \
    "Windows: o build para se o driver de impressora não entrar no pacote"

# =============================================================================================
regra 7 "AGPL-3.0: quem recebe o programa chega ao código do commit que o gerou"
F5_FONTE="https://github.com/PedroSinged/rustdesk-f5"   # o fork público (fica aqui, separado do marca.sh)
if ! COMMIT_AQUI="$(git rev-parse --verify HEAD 2>/dev/null)"; then
    falha "não consegui ler o commit desta cópia"
fi
tem LICENCE "GNU AFFERO GENERAL PUBLIC LICENSE" "a licença do repositório é a AGPL-3.0 (LICENCE)"
SET=flutter/lib/desktop/pages/desktop_setting_page.dart
tem "$SET" "'$F5_FONTE/tree/$COMMIT_AQUI'" "Sobre: o link do código-fonte é o deste commit"
tem "$SET" "'código-fonte (commit ${COMMIT_AQUI:0:7})'" "Sobre: mostra o commit"
tem "$SET" "'Versão da F5 Soluções em TI, baseada no RustDesk (AGPL-3.0): '" "Sobre: diz que é baseado no RustDesk, sob a AGPL-3.0"
tem flutter/lib/desktop/pages/install_page.dart "'$F5_FONTE/blob/$COMMIT_AQUI/LICENCE'" "instalação: o acordo de licença é a LICENCE deste commit"
LEIAME="LEIA-ME-$F5_NOME.txt"
tem "$LEIAME" "$F5_FONTE/tree/$COMMIT_AQUI" "LEIA-ME do pacote: o código-fonte deste commit"
tem "$LEIAME" "$F5_FONTE/blob/$COMMIT_AQUI/LICENCE" "LEIA-ME do pacote: a licença deste commit"
# Cada build põe o LEIA-ME no artefato (o Linux tem dois: deb/rpm e AppImage).
for par in windows:1 linux:2 macos:1; do
    wf=".github/workflows/f5-${par%%:*}.yml"
    n="$(grep -c "LEIA-ME-" "$wf" 2>/dev/null)"
    n_upload="$(perl -0777 -ne 'my $n = () = /upload-artifact\@[^\n]*\n(?:[^\n]*\n){0,8}?[^\n]*LEIA-ME-/g; print $n' "$wf")"
    if [ "${n_upload:-0}" -ge "${par##*:}" ]; then
        ok "$wf: o LEIA-ME vai no artefato do build"
    else
        falha "$wf: o LEIA-ME não vai em todos os artefatos (achei em ${n_upload:-0} de ${par##*:}; menções: ${n:-0})"
    fi
done

# =============================================================================================
regra 8 "com o serviço parado, o programa instalado não aceita acesso e diz a verdade (janela, bandeja, status)"
CM=src/core_main.rs
tem_perl "$CM" '        let no_server = no_server \|\| crate::platform::is_installed\(\);\r?\n        std::thread::spawn\(move \|\| crate::start_server\(false, no_server\)\);' \
    "janela: com o programa instalado, nunca vira servidor (espera o serviço)"
n_janela="$(grep -c 'start_server(false, ' "$CM")"
if [ "$n_janela" = 1 ]; then
    ok "janela: só um ponto da janela decide virar servidor"
else
    falha "janela: $n_janela ponto(s) com start_server(false, ...) em $CM, esperava 1"
fi
tem_perl "$CM" '(?s)\} else if args\[0\] == "--server" \{\s*log::info!\("start --server with user \{\}", crate::username\(\)\);\s*//[^\n]*\n\s*//[^\n]*\n\s*//[^\n]*\n\s*#\[cfg\(windows\)\]\s*if crate::platform::is_installed\(\) && !crate::platform::is_root\(\) \{\s*log::warn!\([^\n]*\);\s*return None;' \
    "linha de comando: com o programa instalado, um --server que não veio do serviço (SYSTEM) sai"
tem src/ui_interface.rs "            status_num: -2," "status: sem o pipe do serviço, o status é -2"
nao_tem src/ui_interface.rs "            status_num: -1," "status: o -1 ficou só para o servidor de ID fora"
CD=flutter/lib/desktop/pages/connection_page.dart
tem "$CD" "    _f5ServicoParado.value = statusNum == -2 && bind.mainIsInstalled();" "status: a janela reconhece o serviço parado (programa instalado)"
tem_perl "$CD" "      _f5ServicoParado\.value\r?\n          \? 'O acesso remoto está desligado\. A F5 liga quando for atender\.'" \
    "status: a janela diz \"O acesso remoto está desligado. A F5 liga quando for atender.\""
TR=src/tray.rs
tem "$TR" "const F5_SEM_SERVICO_SEG: u64 = 15;" "bandeja: só sai depois de 15 s sem o serviço"
tem_perl "$TR" '(?s)fn f5_vigia_servico\(\) \{.*?if crate::platform::is_self_service_running\(\) \|\| pipe_recente \{\s*parado_desde = None;' \
    "bandeja: sai só com o serviço parado no Windows E sem o pipe (falha rápida do pipe ou acesso em andamento não a derrubam)"
tem "$TR" "    std::thread::spawn(f5_vigia_servico);" "bandeja: o vigia do serviço roda"
tem_perl "$TR" 'if F5_SAIR\.load\(std::sync::atomic::Ordering::SeqCst\) \{\s*drop\(_tray_icon\.lock\(\)\.unwrap\(\)\.take\(\)\);\s*\*control_flow = ControlFlow::Exit;' \
    "bandeja: tira o ícone e sai quando o vigia manda"
n_pipe="$(grep -c 'f5_pipe_respondeu(); // F5AcessoRemoto' "$TR")"
if [ "$n_pipe" = 2 ]; then
    ok "bandeja: cada resposta do pipe conta como serviço no ar"
else
    falha "bandeja: o pipe marca o serviço no ar em $n_pipe ponto(s), esperava 2"
fi
tem_perl "$CM" '(?s)\} else if args\[0\] == "--tray" \{.*?while !crate::platform::is_self_service_running\(\) \{.*?return None;.*?if !crate::check_process\("--tray", true\)' \
    "bandeja: aberta com o serviço parado, espera e sai sem ícone"
tem_perl "$CM" '(?s)crate::privacy_mode::restore_reg_connectivity\(true, false\);\s*// F5AcessoRemoto[^\n]*\n\s*#\[cfg\(windows\)\]\s*std::thread::spawn\(\|\| \{.*?run_exe_in_cur_session\(&exe, vec!\["--tray"\], true\)' \
    "bandeja: o --server do Windows abre a bandeja da sessão (ela volta com o serviço)"
tem "$TR" '    if !crate::platform::windows::try_lock_tray_single_instance() {' "bandeja: uma por sessão (trava do RustDesk)"
tem f5/TESTE-BANCADA.md "**A máquina não fica acessível:**" "Bancada: o roteiro tem o passo do serviço parado com a janela aberta"
n_passos="$(grep -cE '^\| [0-9]+ \|' f5/TESTE-BANCADA.md)"
if [ "$n_passos" -ge 1 ] && [ "$n_passos" -le 20 ]; then
    ok "Bancada: $n_passos passos (até 20)"
else
    falha "Bancada: o roteiro tem $n_passos passos (tem que ter de 1 a 20)"
fi

# =============================================================================================
regra 9 "Windows: o evento Global\\F5AcessoRemoto-sessao só existe com conexão autorizada, e só SYSTEM e Administradores mexem nele"
CR=src/server/connection.rs
tem "$CR" '            CreateEventW(Some(&sa), true, true, w!("Global\\F5AcessoRemoto-sessao"))' \
    "evento: nome fixo do contrato, ligado ao nascer (f5/CONTRATO-SESSAO.md)"
tem "$CR" '                w!("O:SYD:P(A;;GA;;;SY)(A;;GA;;;BA)"),' "evento: dono SYSTEM; só SYSTEM e Administradores abrem (DACL protegida)"
n_sddl="$(grep -c 'w!("O:SY' "$CR")"
if [ "$n_sddl" = 1 ]; then
    ok "evento: uma descrição de segurança só"
else
    falha "evento: $n_sddl descrições de segurança em $CR, esperava 1"
fi
tem_perl "$CR" '(?s)if ja_existia \{.*?if let Err\(err\) = conferir\(h\) \{\s*unsafe \{\s*let _ = CloseHandle\(h\);\s*\}\s*return Err\(' \
    "evento: um evento que já existia e não é nosso (impostor) não é usado"
tem_perl "$CR" '(?s)fn conferir\(h: HANDLE\).*?if sid\(dono\)\? != SID_SYSTEM \{.*?if quem != SID_SYSTEM && quem != SID_ADMINISTRADORES \{' \
    "evento: \"nosso\" = dono SYSTEM e DACL só com SYSTEM e Administradores"
tem "$CR" '    const SID_SYSTEM: &str = "S-1-5-18";' "evento: SID do SYSTEM"
tem "$CR" '    const SID_ADMINISTRADORES: &str = "S-1-5-32-544";' "evento: SID dos Administradores"
tem_perl "$CR" '(?s)pub\(super\) fn atualizar\(\) \{\s*let mut alca = ALCA\.lock\(\)\.unwrap\(\);\s*let autorizadas = super::AUTHED_CONNS\.lock\(\)\.unwrap\(\)\.len\(\);\s*if autorizadas > 0 \{.*?\} else if let Some\(h\) = alca\.take\(\) \{\s*unsafe \{\s*let _ = CloseHandle\(' \
    "evento: a alça existe só com conexão autorizada (contagem lida com a trava presa) e fecha na última saída"
tem_perl "$CR" '(?s)fn check_wake_lock\(\) \{.*?\.send\(\(conn_count, remote_count\)\)\);\s*// F5AcessoRemoto[^\n]*\n\s*#\[cfg\(windows\)\]\s*super::f5_sessao::atualizar\(\);\s*\}' \
    "evento: atualizado a cada entrada e saída de conexão autorizada (check_wake_lock)"
n_cw="$(grep -c 'Self::check_wake_lock();' "$CR")"
if [ "$n_cw" -ge 2 ] && grep -q 'AUTHED_CONNS.lock().unwrap().push(AuthedConn {' "$CR" && grep -q 'AUTHED_CONNS.lock().unwrap().retain(|c| c.conn_id != self.0);' "$CR"; then
    ok "evento: a lista de conexões autorizadas entra (AuthedConnID::new) e sai (Drop) chamando check_wake_lock"
else
    falha "evento: o ponto em que a conexão autorizada entra ou sai mudou ($n_cw chamadas de check_wake_lock)"
fi
nao_tem "$CR" 'OpenEventW' "evento: o programa só cria o evento; quem abre é o agente"
tem f5/CONTRATO-SESSAO.md 'Global\F5AcessoRemoto-sessao' "evento: o contrato para o agente existe (f5/CONTRATO-SESSAO.md)"

# =============================================================================================
echo ""
echo "== Resultado"
if [ "$FALHAS" -gt 0 ]; then
    echo "FALHOU: $FALHAS problema(s)."
    for l in "${LISTA_FALHAS[@]}"; do echo "  - $l"; done
    anotar notice "verificar.sh" "FALHOU: $FALHAS problema(s)"
    [ "$PULOS" -gt 0 ] && echo "($PULOS parte(s) pulada(s) por falta de ferramenta.)"
    exit 1
fi
if [ "$PULOS" -gt 0 ]; then
    echo "OK, com $PULOS parte(s) pulada(s) por falta de ferramenta (o workflow roda todas)."
else
    echo "OK: todas as regras passaram."
fi
anotar notice "verificar.sh" "OK ($PULOS parte(s) pulada(s))"
exit 0
