#!/usr/bin/env bash
# f5/testes/instalar-macos-teste.sh: testa o f5/instalar-macos.sh com o mundo de fora falso.
#
# Cada cenário roda numa pasta temporária: uma raiz falsa (F5_RAIZ, com /Applications, /Library,
# /var/root e /Users) e comandos falsos no PATH (uname, id, stat, who, pkill, launchctl,
# hdiutil, ditto, chown, sudo). Os dois apps (RustDesk.app e F5AcessoRemoto.app) são scripts falsos; o
# F5AcessoRemoto falso lê o ID da configuração copiada. O "ditto" falso também faz o papel da
# pessoa que abre o app e aceita instalar o serviço (cria o plist do serviço), menos no cenário em
# que ninguém aceita. Roda no bash 3.2 do macOS e no bash 5; não toca no sistema.
#     bash f5/testes/instalar-macos-teste.sh
# IDs e senhas daqui são inventados e montados na hora.
# shellcheck disable=SC2016,SC2034 # as condições do "confere" e os comandos falsos são texto avaliado
# depois (eval), não expansão agora; por isso as aspas simples e as variáveis "sem uso".
set -uo pipefail

AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="${F5_SCRIPT:-$AQUI/../instalar-macos.sh}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

ID_ANTIGO="idantigo01"
SENHA_NOVA="senha-$(printf 'nova%s' 1234)"
SENHA_GUARDADA="$(printf '00%s' cifradaXYZ)"
USUARIO="fulana"   # usuário inventado do Mac falso
PREF="Library/Preferences/com.carriez"

BIN="$TMP/bin"
mkdir -p "$BIN"
falso() { # nome, corpo
    printf '#!/usr/bin/env bash\nE="$F5_ESTADO"\necho "$(basename "$0") $*" >> "$E/chamadas"\n%s\n' "$2" > "$BIN/$1"
    chmod +x "$BIN/$1"
}
falso uname '[ -e "$E/trocar-dmg" ] && printf "dmg malicioso\n" >> "$F5_DMG"
case "$1" in -s) [ -e "$E/linux" ] && echo Linux || echo Darwin ;; -m) cat "$E/chip" ;; *) echo Darwin ;; esac'
falso id 'if [ "$1" = "-u" ]; then [ -e "$E/naoroot" ] && echo 501 || echo 0; else command id "$@"; fi'
# stat -f %u /dev/console: quem está na tela; stat -f %Su CAMINHO: o dono é o nome da pasta em /Users.
falso stat '
if [ "$1" = "-f" ] && [ "$2" = "%u" ] && [ "$3" = "/dev/console" ]; then cat "$E/console"
elif [ "$1" = "-f" ] && [ "$2" = "%Su" ]; then
    case "$3" in */Users/*) h="${3#*/Users/}"; echo "${h%%/*}" ;; *) echo root ;; esac
else exit 1; fi'
# sudo -u QUEM -- COMANDO...: roda o comando (o teste não troca de usuário de verdade).
falso sudo 'q=""; while [ "$#" -gt 0 ] && [ "$1" != "--" ]; do [ "$1" = "-u" ] && q="$2"; shift; done; [ "$#" -gt 0 ] && shift; F5_COMO="$q" "$@"'
falso chown 'exit 0'
falso who '[ -e "$E/who" ] && cat "$E/who"; exit 0'
falso pkill 'exit 0'
falso launchctl '
case "$1" in
    bootout) case "$3" in *RustDesk_service*) rm -f "$E/ativo-rustdesk" ;; esac ;;
    bootstrap) case "$3" in *RustDesk_service*) touch "$E/ativo-rustdesk" ;; esac ;;
esac
exit 0'
# hdiutil attach -quiet -nobrowse -readonly -mountpoint DIR DMG: "monta" um app falso em DIR.
falso hdiutil '
if [ "$1" = "attach" ]; then
    for a in "$@"; do d="$a"; done
    printf "%s" "$d" > "$E/montado-de"
    if command -v shasum >/dev/null; then shasum -a 256 "$d"; else sha256sum "$d"; fi | cut -c1-64 > "$E/montado-sha"
    m=""; while [ "$#" -gt 0 ]; do [ "$1" = "-mountpoint" ] && m="$2"; shift; done
    a="$m/F5AcessoRemoto.app/Contents/MacOS"
    mkdir -p "$a"
    cp "$F5_APP_FALSO" "$a/F5AcessoRemoto"
    chmod +x "$a/F5AcessoRemoto"
elif [ "$1" = "detach" ]; then
    for a in "$@"; do m="$a"; done
    rm -rf "$m/F5AcessoRemoto.app"
fi
exit 0'
# ditto ORIGEM DESTINO: copia o app e faz o papel da pessoa que aceita instalar o serviço.
falso ditto '
cp -R "$1" "$2"
if [ ! -e "$E/sem-servico" ]; then
    mkdir -p "$F5_RAIZ/Library/LaunchDaemons" "$F5_RAIZ/Library/LaunchAgents"
    touch "$F5_RAIZ/Library/LaunchDaemons/com.carriez.F5AcessoRemoto_service.plist" \
          "$F5_RAIZ/Library/LaunchAgents/com.carriez.F5AcessoRemoto_server.plist"
fi'

# Os apps falsos.
cat > "$TMP/rustdesk-falso" <<'FIM'
#!/usr/bin/env bash
E="$F5_ESTADO"
echo "RustDesk $*" >> "$E/chamadas"
echo "RustDesk como ${F5_COMO:-root}: $*" >> "$E/quem"
[ "$1" = "--get-id" ] && [ -e "$E/ativo-rustdesk" ] && sed -n "s/^id = .\(.*\).$/\1/p" "$F5_RAIZ/var/root/Library/Preferences/com.carriez.RustDesk/RustDesk.toml"
exit 0
FIM
cat > "$TMP/f5-falso" <<'FIM'
#!/usr/bin/env bash
E="$F5_ESTADO"
echo "F5AcessoRemoto $*" >> "$E/chamadas"
cfg="$F5_RAIZ/var/root/Library/Preferences/com.carriez.F5AcessoRemoto/F5AcessoRemoto.toml"
case "$1" in
    --get-id)
        [ -f "$F5_RAIZ/Library/LaunchDaemons/com.carriez.F5AcessoRemoto_service.plist" ] || exit 0
        if [ -e "$E/id-errado" ]; then echo "idoutro999"
        elif [ -f "$cfg" ]; then sed -n "s/^id = .\(.*\).$/\1/p" "$cfg"
        else echo "idnovo0001"; fi ;;
    --option)
        if [ "$#" = 3 ]; then printf "%s" "$3" > "$E/opt-$2"; else cat "$E/opt-$2" 2>/dev/null; fi ;;
    --password)
        printf "%s" "$2" > "$E/senha-definida"; echo "Done!" ;;
esac
exit 0
FIM
chmod +x "$TMP/rustdesk-falso" "$TMP/f5-falso"

FALHAS=0
CENARIOS=0
confere() {
    if eval "$1"; then
        printf '   ok: %s\n' "$2"
    else
        printf '   FALHA: %s\n' "$2"
        FALHAS=$((FALHAS + 1))
    fi
}
soma() { if command -v shasum >/dev/null; then shasum -a 256 "$1"; else sha256sum "$1"; fi; }
permissao() { perl -e 'printf "%o", (stat $ARGV[0])[2] & 07777' "$1"; }

maquina() { # opções: rustdesk, senha, usuario, intel, f5antes
    R="$TMP/raiz"
    E="$TMP/estado"
    rm -rf "$R" "$E" "$TMP/dmg"
    mkdir -p "$R/Applications" "$R/Library/LaunchDaemons" "$R/Library/LaunchAgents" "$R/var/root" \
        "$R/Users" "$E" "$TMP/dmg"
    printf 'arm64' > "$E/chip"
    printf '501' > "$E/console"
    printf 'conteúdo inventado do dmg\n' > "$TMP/dmg/F5AcessoRemoto-1.4.9-arm64.dmg"
    (cd "$TMP/dmg" && soma F5AcessoRemoto-1.4.9-arm64.dmg > SHA256SUMS-arm64)
    local o
    for o in "$@"; do
        case "$o" in
            rustdesk)
                mkdir -p "$R/Applications/RustDesk.app/Contents/MacOS" "$R/var/root/$PREF.RustDesk/peers"
                cp "$TMP/rustdesk-falso" "$R/Applications/RustDesk.app/Contents/MacOS/RustDesk"
                touch "$R/Library/LaunchDaemons/com.carriez.RustDesk_service.plist" \
                      "$R/Library/LaunchAgents/com.carriez.RustDesk_server.plist" "$E/ativo-rustdesk"
                printf "id = '%s'\nkey_pair = 'chaves'\n" "$ID_ANTIGO" > "$R/var/root/$PREF.RustDesk/RustDesk.toml"
                printf "[options]\n" > "$R/var/root/$PREF.RustDesk/RustDesk2.toml"
                printf "par = 1\n" > "$R/var/root/$PREF.RustDesk/peers/par.toml" ;;
            senha) printf "password = '%s'\n" "$SENHA_GUARDADA" >> "$R/var/root/$PREF.RustDesk/RustDesk.toml" ;;
            usuario)
                mkdir -p "$R/Users/$USUARIO/$PREF.RustDesk"
                printf "id = '%s'\n" "$ID_ANTIGO" > "$R/Users/$USUARIO/$PREF.RustDesk/RustDesk.toml" ;;
            intel) printf 'x86_64' > "$E/chip" ;;
            f5antes)
                mkdir -p "$R/var/root/$PREF.F5AcessoRemoto"
                printf 'sobra\n' > "$R/var/root/$PREF.F5AcessoRemoto/antigo.txt" ;;
        esac
    done
}
rodar() { # rótulo, respostas...
    CENARIOS=$((CENARIOS + 1))
    printf '\n== %s\n' "$1"
    shift
    printf '%s\n' ${1+"$@"} > "$TMP/respostas"
    F5_RAIZ="$R" F5_ESTADO="$E" F5_APP_FALSO="$TMP/f5-falso" F5_TTY="$TMP/respostas" F5_TTY_SAIDA=/dev/null \
        F5_ESPERA_SEG=2 F5_DMG="$TMP/dmg/F5AcessoRemoto-1.4.9-arm64.dmg" F5_PATH="$BIN:$PATH" bash "$SCRIPT" "$TMP/dmg/F5AcessoRemoto-1.4.9-arm64.dmg" \
        > "$TMP/saida" 2>&1
    RC=$?
}
mudou_nada() {
    [ ! -e "$R/Applications/F5AcessoRemoto.app" ] && ! grep -qE '^(launchctl|hdiutil|ditto|F5AcessoRemoto --)' "$E/chamadas" 2>/dev/null
}

# ---------------------------------------------------------------------------------------------
maquina rustdesk
printf 'dmg trocado\n' >> "$TMP/dmg/F5AcessoRemoto-1.4.9-arm64.dmg"
rodar "SHA-256 que não confere"
confere '[ "$RC" -ne 0 ] && grep -q "SHA-256 do .dmg não confere" "$TMP/saida"' "diz que o SHA-256 do .dmg não confere"
confere mudou_nada "não mudou nada"

maquina rustdesk
touch "$E/linux"
rodar "não é macOS"
confere '[ "$RC" -ne 0 ] && grep -q "é para macOS" "$TMP/saida"' "para"
confere mudou_nada "não mudou nada"

maquina rustdesk intel
rodar ".dmg arm64 num Mac Intel"
confere '[ "$RC" -ne 0 ] && grep -q "Use o .dmg x86_64" "$TMP/saida"' "para e diz qual .dmg usar"
confere mudou_nada "não mudou nada"

maquina rustdesk
printf '0' > "$E/console"
rodar "ninguém logado na tela"
confere '[ "$RC" -ne 0 ] && grep -q "ninguém está logado" "$TMP/saida"' "para (a pessoa precisa abrir o app)"
confere mudou_nada "não mudou nada"

maquina rustdesk
mkdir -p "$R/Applications/F5AcessoRemoto.app"
rodar "F5AcessoRemoto já instalado"
confere '[ "$RC" -ne 0 ] && grep -q "já está instalado" "$TMP/saida"' "para"

maquina rustdesk senha usuario
rodar "troca, modo senha, mantendo a senha" "1" "s"
confere '[ "$RC" -eq 0 ]' "termina bem"
confere '[ -f "$R/var/root/$PREF.F5AcessoRemoto/F5AcessoRemoto.toml" ] && [ -f "$R/var/root/$PREF.F5AcessoRemoto/F5AcessoRemoto2.toml" ] && [ -f "$R/var/root/$PREF.F5AcessoRemoto/peers/par.toml" ]' "configuração do serviço renomeada (com peers)"
confere '[ -f "$R/Users/$USUARIO/$PREF.F5AcessoRemoto/F5AcessoRemoto.toml" ]' "configuração do usuário também"
confere 'grep -q "^sudo -u $USUARIO -- cp -Rp -- " "$E/chamadas" && grep -q "^sudo -u $USUARIO -- mv -- " "$E/chamadas"' "a do usuário é copiada e renomeada pelo próprio usuário (sudo -u)"
confere 'grep -q "^sudo -u #501 -- .*/RustDesk.app/Contents/MacOS/RustDesk --get-id" "$E/chamadas" && grep -q "^RustDesk como #501: --get-id" "$E/quem" && ! grep -q "^RustDesk como root:" "$E/quem"' "o RustDesk.app que não é só do root não roda como root (o ID é lido como a pessoa logada)"
confere 'grep -q "^sudo -u #501 -- .*/F5AcessoRemoto.app/Contents/MacOS/F5AcessoRemoto --get-id" "$E/chamadas"' "o ID do F5AcessoRemoto é lido do mesmo jeito, para comparar"
confere 'case "$(cat "$E/montado-de")" in "$TMP/dmg/"*) false ;; */F5AcessoRemoto-instalar.*/F5AcessoRemoto-1.4.9-arm64.dmg) true ;; *) false ;; esac' "monta a cópia conferida (pasta só do root), não o arquivo da pasta de download"
confere 'grep -q "^chown -R root:wheel .*/F5AcessoRemoto-instalar\.[^/]*/F5AcessoRemoto.app$" "$E/chamadas"' "o app vira do root (root:wheel) ainda na pasta privada, antes de ir para /Applications"
confere '[ ! -e "$(dirname "$(cat "$E/montado-de")")" ]' "a pasta privada é apagada no fim"
confere 'grep -q "ID $ID_ANTIGO" "$TMP/saida"' "o ID ficou o mesmo"
confere 'grep -q "$SENHA_GUARDADA" "$R/var/root/$PREF.F5AcessoRemoto/F5AcessoRemoto.toml"' "a senha guardada foi junto"
confere '[ ! -e "$E/senha-definida" ]' "não definiu senha nova"
confere '[ "$(cat "$E/opt-approve-mode")" = password ] && [ "$(cat "$E/opt-verification-method")" = use-permanent-password ]' "modo senha aplicado"
confere '[ -x "$R/Applications/F5AcessoRemoto.app/Contents/MacOS/F5AcessoRemoto" ]' "F5AcessoRemoto.app em /Applications"
confere '[ ! -e "$R/Applications/RustDesk.app" ] && [ ! -e "$R/Library/LaunchDaemons/com.carriez.RustDesk_service.plist" ]' "RustDesk.app e o serviço dele saíram"
b="$(find "$R/Library/Application Support/F5AcessoRemoto-troca" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | head -n 1)"
confere '[ -n "$b" ] && [ -d "$b/RustDesk.app" ] && [ -f "$b/com.carriez.RustDesk_service.plist" ] && [ -f "$b/root-RustDesk/RustDesk.toml" ]' "o RustDesk.app, os serviços e a configuração estão no backup"
# Permissões: só num Linux ou macOS de verdade (o Git Bash no Windows não as emula). O RustDesk.app
# vai para o backup com as permissões dele (para poder voltar a /Applications); quem protege é a pasta.
case "$(uname -s)" in
    Linux | Darwin)
        confere '[ "$(permissao "$b")" = 700 ] && [ "$(permissao "$(dirname "$b")")" = 700 ]' "backup só para o administrador (700)"
        confere '[ -z "$(find "$b/root-RustDesk" -perm -004 -print 2>/dev/null | head -n 1)" ]' "a cópia da configuração no backup não é legível por outros" ;;
esac

maquina rustdesk
rodar "troca, modo aceitar" "2"
confere '[ "$RC" -eq 0 ] && [ "$(cat "$E/opt-approve-mode")" = click ]' "modo aceitar: approve-mode=click"

maquina
rodar "instalação nova, modo senha" "1" "$SENHA_NOVA" "$SENHA_NOVA"
confere '[ "$RC" -eq 0 ] && grep -q "ID idnovo0001" "$TMP/saida"' "termina bem, ID novo"
confere '[ "$(cat "$E/senha-definida")" = "$SENHA_NOVA" ]' "definiu a senha digitada"
confere '! grep -qF "$SENHA_NOVA" "$TMP/saida" && ! grep -rqF "$SENHA_NOVA" "$R"' "a senha não aparece na saída nem fica em arquivo"
confere '[ ! -d "$R/Library/Application Support/F5AcessoRemoto-troca" ]' "sem RustDesk comum, sem backup"

maquina rustdesk
printf 'visitante ttys001\n' > "$E/who"
rodar "outro usuário logado, sem confirmar" "1" ""
confere '[ "$RC" -ne 0 ] && grep -q "outros usuários logados" "$TMP/saida"' "avisa e para"
confere mudou_nada "não mudou nada"

maquina rustdesk senha f5antes
touch "$E/sem-servico"
rodar "ninguém aceita instalar o serviço: volta sozinho" "1" "s"
confere '[ "$RC" -ne 0 ] && grep -q "não foi instalado a tempo" "$TMP/saida"' "para depois de esperar"
confere '[ ! -e "$R/Applications/F5AcessoRemoto.app" ]' "volta: F5AcessoRemoto.app removido"
confere '[ -d "$R/Applications/RustDesk.app" ] && [ -e "$E/ativo-rustdesk" ]' "volta: RustDesk comum no lugar e religado"
confere '[ -f "$R/var/root/$PREF.F5AcessoRemoto/antigo.txt" ] && [ ! -f "$R/var/root/$PREF.F5AcessoRemoto/F5AcessoRemoto.toml" ]' "volta: a pasta do F5 que já existia foi devolvida"

maquina rustdesk senha usuario
touch "$E/id-errado"
rodar "ID diferente: volta sozinho" "1" "s"
confere '[ "$RC" -ne 0 ] && grep -q "o ID mudou" "$TMP/saida"' "para quando o ID não é o mesmo"
confere '[ ! -e "$R/Applications/F5AcessoRemoto.app" ] && [ ! -e "$R/Library/LaunchDaemons/com.carriez.F5AcessoRemoto_service.plist" ]' "volta: app e serviço do F5 removidos"
confere '[ -d "$R/Applications/RustDesk.app" ] && [ -e "$E/ativo-rustdesk" ]' "volta: RustDesk comum religado"
confere '[ ! -d "$R/var/root/$PREF.F5AcessoRemoto" ]' "volta: a configuração do F5 criada foi apagada"
confere '[ ! -d "$R/Users/$USUARIO/$PREF.F5AcessoRemoto" ] && grep -q "^sudo -u $USUARIO -- rm -rf -- " "$E/chamadas"' "volta: a do usuário também, apagada por ele mesmo"

maquina rustdesk senha
sha_original="$(soma "$TMP/dmg/F5AcessoRemoto-1.4.9-arm64.dmg" | cut -c1-64)"
touch "$E/trocar-dmg"
rodar ".dmg trocado na pasta de download depois da conferência" "1" "s"
confere '[ "$RC" -eq 0 ]' "termina bem"
confere 'grep -q "dmg malicioso" "$TMP/dmg/F5AcessoRemoto-1.4.9-arm64.dmg"' "(o arquivo da pasta de download foi mesmo trocado)"
confere '[ "$(cat "$E/montado-sha")" = "$sha_original" ]' "o que foi montado é o .dmg conferido, não o trocado"

maquina rustdesk senha usuario
mkdir -p "$R/Users/$USUARIO/$PREF.F5AcessoRemoto"
printf 'da usuária\n' > "$R/Users/$USUARIO/$PREF.F5AcessoRemoto/meu.txt"
rodar "usuária que já tem a pasta do F5AcessoRemoto" "1" "s"
confere '[ "$RC" -eq 0 ]' "termina bem"
confere '[ -f "$R/Users/$USUARIO/$PREF.F5AcessoRemoto/meu.txt" ] && [ ! -e "$R/Users/$USUARIO/$PREF.F5AcessoRemoto/F5AcessoRemoto.toml" ]' "a pasta da usuária fica como estava"
confere 'grep -q "a configuração de $USUARIO fica como está" "$TMP/saida"' "avisa"

case "$(uname -s)" in
    Linux | Darwin)
        maquina rustdesk senha
        mkdir -p "$R/Users/$USUARIO/Library/Preferences"
        ln -s "$R/var/root/$PREF.RustDesk" "$R/Users/$USUARIO/$PREF.RustDesk"
        rodar "link simbólico da usuária para a configuração do root" "1" "s"
        confere '[ "$RC" -eq 0 ]' "termina bem"
        confere 'grep -q "passa por link simbólico" "$TMP/saida"' "avisa e deixa a pasta da usuária de fora"
        confere '[ -f "$R/var/root/$PREF.RustDesk/RustDesk.toml" ] && [ ! -e "$R/var/root/$PREF.RustDesk/F5AcessoRemoto.toml" ]' "a configuração do root não foi renomeada pelo caminho da usuária"
        confere '[ ! -e "$R/Users/$USUARIO/$PREF.F5AcessoRemoto" ]' "nada criado para a usuária" ;;
esac

# O PATH de quem chama não vale: sem F5_PATH, o script usa só as pastas do sistema. (Só sem ser
# root: aqui ele roda com os comandos de verdade e para no passo 2, antes de mudar qualquer coisa.)
if [ "$(id -u)" != 0 ]; then
    maquina rustdesk
    mkdir -p "$TMP/sequestro"
    for c in shasum sha256sum; do
        printf '#!/usr/bin/env bash\ntouch "%s/sequestrado"\nexit 1\n' "$E" > "$TMP/sequestro/$c"
        chmod +x "$TMP/sequestro/$c"
    done
    CENARIOS=$((CENARIOS + 1))
    printf '\n== %s\n' "PATH de quem chama com um shasum falso na frente"
    F5_RAIZ="$R" F5_TTY=/dev/null F5_TTY_SAIDA=/dev/null PATH="$TMP/sequestro:$PATH" \
        bash "$SCRIPT" "$TMP/dmg/F5AcessoRemoto-1.4.9-arm64.dmg" > "$TMP/saida" 2>&1
    RC=$?
    confere '[ ! -e "$E/sequestrado" ]' "o shasum da pasta de quem chamou não rodou"
    confere '[ "$RC" -ne 0 ] && grep -Eq "é para macOS|rode como administrador" "$TMP/saida"' "(com os comandos de verdade, para no passo 2)"
fi

printf '\n== Resultado: %d cenário(s), %d falha(s)\n' "$CENARIOS" "$FALHAS"
[ "$FALHAS" -eq 0 ]
