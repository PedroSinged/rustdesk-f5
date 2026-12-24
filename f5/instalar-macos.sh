#!/usr/bin/env bash
# f5/instalar-macos.sh: instala o F5AcessoRemoto no macOS. Se o RustDesk comum estiver
# instalado, troca por ele mantendo o mesmo ID e a mesma senha permanente.
#
# Uso, num Terminal, com o .dmg e o SHA256SUMS do build (artefato do workflow f5-macos):
#     sudo bash instalar-macos.sh F5AcessoRemoto-1.4.9-arm64.dmg [SHA256SUMS-arm64]
# (arm64 = Mac com chip Apple; x86_64 = Mac com Intel)
#
# O servidor da F5 já vem dentro do programa: não há nada para digitar sobre ele.
#
# Passos (nada muda antes do passo 4):
#   1. confere o SHA-256 do .dmg contra o SHA256SUMS do build;
#   2. confere o sistema (macOS, root, chip) e se o F5AcessoRemoto já não está instalado;
#   3. pergunta o modo de acesso: senha (só a senha permanente) ou só com a pessoa clicando em
#      Aceitar;
#   4. com o RustDesk comum: lê o ID, para o serviço dele, faz backup restrito das configurações e
#      as copia para as do F5AcessoRemoto (mesmo ID, mesmas chaves, mesma senha);
#   5. copia o F5AcessoRemoto.app para /Applications e pede para a PESSOA abri-lo: no Mac, o
#      serviço só é instalado pelo próprio programa, com a senha de administrador do Mac (o
#      "--install-service" do 1.4.9 só confere se ele existe). Na mesma hora a pessoa libera
#      Gravação de Tela e Acessibilidade, que só ela pode liberar;
#   6. espera o serviço, confere o ID e aplica o modo de acesso (e a senha, se for preciso);
#   7. só então tira o RustDesk comum (o app e os serviços vão para o backup, não são apagados).
# Se algo falha depois do passo 4, ele volta sozinho: tira o F5AcessoRemoto, apaga as
# configurações que criou e religa o RustDesk comum.
#
# O programa não tem assinatura da Apple: na primeira abertura o macOS avisa ("não pode ser
# aberto"). Libere SÓ este app em Ajustes do Sistema > Privacidade e Segurança > "Abrir Mesmo
# Assim". Não desligue o Gatekeeper nem nenhuma proteção do sistema inteiro.
#
# Como roda como root, ele se protege de quem não é root:
#   - o .dmg é copiado para uma pasta só do root antes da conferência, e é essa cópia que se
#     monta; o app sai dela para a pasta privada, vira do root (root:wheel, sem escrita para
#     outros) e só então vai para /Applications. Ninguém troca o .dmg ou o app no meio do caminho;
#   - o PATH é só o das pastas do sistema, não o de quem chamou;
#   - o RustDesk.app antigo só roda como root se tudo nele for do root; senão, o ID é lido como
#     a pessoa logada (o antigo e o novo do mesmo jeito, para comparar);
#   - nas pastas dos usuários (/Users), quem copia, renomeia e apaga é o próprio usuário (sudo -u),
#     e um caminho com link simbólico fica de fora.
#
# Compatível com o bash 3.2 que vem no macOS. Para os testes (f5/testes/instalar-macos-teste.sh):
# F5_RAIZ põe todos os caminhos dentro de uma pasta, F5_TTY e F5_TTY_SAIDA trocam o terminal,
# F5_ESPERA_SEG muda o tempo de espera e F5_PATH põe os comandos falsos no PATH.
set -euo pipefail
umask 077
PATH="${F5_PATH:-/usr/bin:/bin:/usr/sbin:/sbin}"
export PATH

RAIZ="${F5_RAIZ:-}"
TTY="${F5_TTY:-/dev/tty}"
TTY_SAIDA="${F5_TTY_SAIDA:-/dev/tty}"
ESPERA="${F5_ESPERA_SEG:-600}"

NOVO_NOME="F5AcessoRemoto"
ANTIGO_NOME="RustDesk"
ORG="com.carriez"
APPS="$RAIZ/Applications"
NOVO_APP="$APPS/$NOVO_NOME.app"
ANTIGO_APP="$APPS/$ANTIGO_NOME.app"
NOVO_BIN="$NOVO_APP/Contents/MacOS/$NOVO_NOME"
ANTIGO_BIN="$ANTIGO_APP/Contents/MacOS/$ANTIGO_NOME"
DAEMONS="$RAIZ/Library/LaunchDaemons"
AGENTS="$RAIZ/Library/LaunchAgents"
NOVO_DAEMON="$DAEMONS/$ORG.${NOVO_NOME}_service.plist"
NOVO_AGENTE="$AGENTS/$ORG.${NOVO_NOME}_server.plist"
ANTIGO_DAEMON="$DAEMONS/$ORG.${ANTIGO_NOME}_service.plist"
ANTIGO_AGENTE="$AGENTS/$ORG.${ANTIGO_NOME}_server.plist"

# ---------------------------------------------------------------------------------------------
msg() { printf '%s\n' "$*"; }
passo() { printf '\n== %s\n' "$*"; }
para() {
    printf '\nPAROU: %s\n' "$*" >&2
    exit 1
}
abrir_terminal() {
    exec 3< "$TTY" || para "sem terminal para as perguntas (rode no Terminal, com sudo)"
}
pergunta() {
    local r
    printf '%s ' "$1" > "$TTY_SAIDA"
    IFS= read -r r <&3 || r=""
    printf '%s' "$r"
}
pergunta_secreta() {
    local r
    printf '%s ' "$1" > "$TTY_SAIDA"
    if [ -t 3 ]; then
        IFS= read -r -s r <&3 || r=""
        printf '\n' > "$TTY_SAIDA"
    else
        IFS= read -r r <&3 || r=""
    fi
    printf '%s' "$r"
}
sha256() {
    if command -v shasum >/dev/null; then shasum -a 256 "$1"; else sha256sum "$1"; fi | awk '{ print tolower($1) }'
}
pedir_id() { # binário [uid] -> saída do --get-id; com uid, roda como esse usuário
    if [ -n "${2:-}" ]; then
        sudo -u "#$2" -- "$1" --get-id
    else
        "$1" --get-id
    fi
}
ler_id() { # binário [uid] -> ID (o --get-id pergunta ao serviço)
    local id="" n=0
    while [ "$n" -lt 10 ]; do
        id="$(pedir_id "$1" "${2:-}" 2>/dev/null | tr -d '\r' | grep -E '^[A-Za-z0-9_-]{6,}$' | tail -n 1 || true)"
        [ -n "$id" ] && break
        n=$((n + 1))
        sleep "$(( ESPERA > 30 ? 3 : 0 ))"
    done
    printf '%s' "$id"
}
so_do_root() { # pasta -> 0 se tudo nela é do root e ninguém além dele pode gravar
    local achou
    [ -d "$1" ] || return 1
    achou="$(find "$1" \( ! -user root -o -perm -020 -o -perm -002 \) -print 2>/dev/null)" || return 1
    [ -z "$achou" ]
}
# Pastas de configuração: a do root (serviço) e a de cada usuário em /Users. Saída: "dono|pasta".
pastas_config() {
    local p="Library/Preferences/$ORG.$ANTIGO_NOME" h u
    if [ -d "$RAIZ/var/root/$p" ]; then
        printf 'root|%s\n' "$RAIZ/var/root/$p"
    fi
    for h in "$RAIZ"/Users/*; do
        [ -d "$h/$p" ] || continue
        # Com link simbólico no caminho, o root iria parar onde o usuário apontou.
        if [ -L "$h" ] || [ -L "$h/Library" ] || [ -L "$h/Library/Preferences" ] || [ -L "$h/$p" ]; then
            printf '   AVISO: %s passa por link simbólico; a configuração desse usuário fica de fora\n' "$h/$p" >&2
            continue
        fi
        u="$(stat -f %Su "$h/$p")"
        if [ -z "$u" ] || [ "$u" = root ]; then
            printf '   AVISO: %s não é de um usuário do Mac (%s); fica de fora\n' "$h/$p" "${u:-?}" >&2
            continue
        fi
        printf '%s|%s\n' "$u" "$h/$p"
    done
}
uid_console() {
    stat -f %u /dev/console 2>/dev/null || printf ''
}
PRIVADA=""          # pasta só do root com a cópia do .dmg (e onde ele é montado)
MONTAGEM=""
# Desmonta o .dmg (se ficou montado) e apaga a pasta privada (se nada ficou montado nela).
# shellcheck disable=SC2317 # chamada pelo trap EXIT e pela volta
limpar() {
    if [ -n "$MONTAGEM" ]; then
        hdiutil detach -quiet "$MONTAGEM" >/dev/null 2>&1 && MONTAGEM=""
    fi
    if [ -z "$MONTAGEM" ] && [ -n "$PRIVADA" ]; then
        rm -rf -- "$PRIVADA"
        PRIVADA=""
    fi
}

# ---------------------------------------------------------------------------------------------
DMG="${1:-}"
SOMAS="${2:-}"
[ -n "$DMG" ] || para "falta o .dmg. Uso: sudo bash $0 $NOVO_NOME-<versão>-<arm64|x86_64>.dmg [SHA256SUMS-<arm64|x86_64>]"

passo "1. SHA-256 do .dmg"
[ -f "$DMG" ] || para "não achei o .dmg $DMG"
if [ -z "$SOMAS" ]; then
    for s in "$(dirname "$DMG")"/SHA256SUMS*; do
        if [ -f "$s" ] && grep -q "$(basename "$DMG")" "$s"; then
            SOMAS="$s"
            break
        fi
    done
fi
if [ -z "$SOMAS" ] || [ ! -f "$SOMAS" ]; then
    para "não achei o SHA256SUMS do build (passe como segundo argumento). Sem ele não dá para saber se o .dmg é o do build."
fi
esperado="$(awk -v n="$(basename "$DMG")" '{ f = $2; sub(/^\*/, "", f); if (f == n) print tolower($1) }' "$SOMAS" | head -n 1)"
[ -n "$esperado" ] || para "o $(basename "$SOMAS") não tem linha para $(basename "$DMG")"
# A cópia fica numa pasta só do root dentro do /tmp (que ninguém mais pode renomear); o SHA-256
# conferido é o dela, e é ela que se monta no passo 5.
PRIVADA="$(mktemp -d "/tmp/$NOVO_NOME-instalar.XXXXXX")"
trap limpar EXIT
COPIA="$PRIVADA/$(basename "$DMG")"
cp -- "$DMG" "$COPIA"
calculado="$(sha256 "$COPIA")"
[ "$calculado" = "$esperado" ] || para "o SHA-256 do .dmg não confere com o SHA256SUMS (esperado $esperado, deu $calculado). Baixe de novo do build."
msg "   ok: $calculado"

passo "2. Sistema"
[ "$(uname -s)" = "Darwin" ] || para "este script é para macOS"
[ "$(id -u)" = "0" ] || para "rode como administrador: sudo bash $0 $DMG"
chip="$(uname -m)"
case "$(basename "$DMG")" in
    *arm64*) [ "$chip" = "arm64" ] || para "este .dmg é para Mac com chip Apple (arm64), e este Mac é $chip. Use o .dmg x86_64." ;;
    *x86_64*) [ "$chip" = "x86_64" ] || msg "   AVISO: .dmg para Intel num Mac $chip (vai rodar pelo Rosetta). Prefira o .dmg arm64." ;;
esac
msg "   ok: macOS, $chip"
[ -e "$NOVO_APP" ] && para "o $NOVO_NOME já está instalado (/Applications/$NOVO_NOME.app)."
TEM_ANTIGO=0
[ -d "$ANTIGO_APP" ] && TEM_ANTIGO=1
if [ "$TEM_ANTIGO" = 1 ]; then msg "   RustDesk comum: instalado (vai ser trocado)"; else msg "   RustDesk comum: não está instalado"; fi
UID_CONSOLE="$(uid_console)"
if [ -z "$UID_CONSOLE" ] || [ "$UID_CONSOLE" = "0" ]; then
    para "ninguém está logado na tela deste Mac. A pessoa precisa estar logada para abrir o $NOVO_NOME e liberar as permissões."
fi

passo "3. Modo de acesso"
abrir_terminal
msg "   1) senha: só a senha permanente, sem a pessoa precisar aceitar (o padrão da F5)"
msg "   2) aceitar: só com a pessoa do Mac clicando em Aceitar"
MODO=""
for _ in 1 2 3; do
    case "$(pergunta "   Escolha 1 ou 2:")" in
        1) MODO="senha"; break ;;
        2) MODO="aceitar"; break ;;
    esac
done
[ -n "$MODO" ] || para "não entendi o modo de acesso. Nada foi alterado."
msg "   modo: $MODO"

TEM_SENHA=0
toml_root="$RAIZ/var/root/Library/Preferences/$ORG.$ANTIGO_NOME/$ANTIGO_NOME.toml"
if [ "$TEM_ANTIGO" = 1 ] && [ -f "$toml_root" ] && grep -Eq "^password = ['\"][^'\"]+['\"]" "$toml_root"; then
    TEM_SENHA=1
fi
SENHA=""
if [ "$MODO" = "senha" ]; then
    trocar_senha=1
    if [ "$TEM_SENHA" = 1 ]; then
        case "$(pergunta "   O RustDesk comum já tem senha permanente. Manter a mesma? (S/n)")" in
            [nN]*) trocar_senha=1 ;;
            *) trocar_senha=0 ;;
        esac
    fi
    if [ "$trocar_senha" = 1 ]; then
        msg "   A senha é passada ao programa por argumento (é a única forma que o F5AcessoRemoto 1.4.9"
        msg "   aceita). Enquanto o comando roda (menos de um segundo), outro usuário logado neste Mac"
        msg "   poderia vê-la na lista de processos. Ela não vai para a tela, o histórico ou o log."
        outros="$(who 2>/dev/null | awk '{print $1}' | sort -u | grep -vx -e root -e "${SUDO_USER:-root}" | tr '\n' ' ' || true)"
        if [ -n "$outros" ]; then
            msg "   AVISO: há outros usuários logados agora: $outros"
            case "$(pergunta "   Continuar mesmo assim? (s/N)")" in
                [sS]*) ;;
                *) para "nada foi alterado. Rode de novo com os outros usuários fora, ou escolha o modo 2 (aceitar)." ;;
            esac
        fi
        s1="$(pergunta_secreta "   Senha permanente nova (mínimo 8 caracteres):")"
        s2="$(pergunta_secreta "   Repita a senha:")"
        [ "$s1" = "$s2" ] || para "as senhas não conferem. Nada foi alterado."
        [ "${#s1}" -ge 8 ] || para "a senha precisa ter pelo menos 8 caracteres. Nada foi alterado."
        SENHA="$s1"
        unset s1 s2
    fi
fi

# ---------------------------------------------------------------------------------------------
# Daqui para a frente o Mac muda. Tudo que for criado fica anotado para a volta automática.
# (Listas como texto, uma linha por item: o bash 3.2 do macOS tem problema com array vazio.)
CRIADAS=""          # "dono|pasta": pastas de configuração do F5AcessoRemoto criadas por este script
MOVIDAS=""          # "backup|original": pastas do F5AcessoRemoto do root que já existiam
QUEM_ID=""          # vazio: o ID é lido como root; senão, o uid de quem lê (ver o passo 4)
ANTIGO_PARADO=0
NOVO_COPIADO=0
TERMINOU=0
BACKUP=""
# shellcheck disable=SC2317 # chamada pelo trap EXIT
voltar() {
    local rc=$?
    limpar
    [ "$TERMINOU" = 1 ] && return 0
    printf '\n== Algo deu errado (saída %s). Voltando ao que era antes.\n' "$rc" >&2
    if [ "$NOVO_COPIADO" = 1 ]; then
        if [ -f "$NOVO_DAEMON" ]; then
            launchctl bootout system "$NOVO_DAEMON" >/dev/null 2>&1 || true
            rm -f "$NOVO_DAEMON"
        fi
        if [ -f "$NOVO_AGENTE" ]; then
            if [ -n "$UID_CONSOLE" ]; then
                launchctl bootout "gui/$UID_CONSOLE" "$NOVO_AGENTE" >/dev/null 2>&1 || true
            fi
            rm -f "$NOVO_AGENTE"
        fi
        pkill -x "$NOVO_NOME" >/dev/null 2>&1 || true
        rm -rf "$NOVO_APP" && printf '   removido: /Applications/%s.app\n' "$NOVO_NOME" >&2
    fi
    local p
    while IFS= read -r p; do
        [ -n "$p" ] || continue
        # A pasta de um usuário é apagada por ele mesmo (o caminho é dele).
        if [ "${p%%|*}" = root ]; then
            rm -rf -- "${p#*|}"
        else
            sudo -u "${p%%|*}" -- rm -rf -- "${p#*|}"
        fi && printf '   apagada: %s\n' "${p#*|}" >&2
    done <<EOF
$CRIADAS
EOF
    while IFS= read -r p; do
        [ -n "$p" ] || continue
        mv -- "${p%%|*}" "${p#*|}" && printf '   devolvida: %s\n' "${p#*|}" >&2
    done <<EOF
$MOVIDAS
EOF
    if [ "$ANTIGO_PARADO" = 1 ]; then
        launchctl bootstrap system "$ANTIGO_DAEMON" >&2 || printf '   AVISO: não consegui religar o serviço do RustDesk\n' >&2
        if [ -n "$UID_CONSOLE" ] && [ -f "$ANTIGO_AGENTE" ]; then
            launchctl bootstrap "gui/$UID_CONSOLE" "$ANTIGO_AGENTE" >&2 || printf '   AVISO: não consegui religar o agente do RustDesk\n' >&2
        fi
    fi
    [ -n "$BACKUP" ] && printf '   Backup das configurações: %s\n' "$BACKUP" >&2
    printf '   O RustDesk comum continua instalado.\n' >&2
}
trap voltar EXIT

ID_ANTIGO=""
if [ "$TEM_ANTIGO" = 1 ]; then
    passo "4. Troca da configuração (mesmo ID e mesma senha)"
    BACKUP="$RAIZ/Library/Application Support/$NOVO_NOME-troca/$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$BACKUP"
    chmod 700 "$RAIZ/Library/Application Support/$NOVO_NOME-troca" "$BACKUP"
    # O RustDesk.app que alguém além do root pode ter alterado (o normal quando foi arrastado para
    # Aplicativos) não roda como root: o ID é lido como a pessoa logada, e o do F5AcessoRemoto
    # também, no passo 5, para comparar do mesmo jeito.
    if ! so_do_root "$ANTIGO_APP"; then
        QUEM_ID="$UID_CONSOLE"
        msg "   o RustDesk.app não é só do administrador: o ID é lido como a pessoa logada (uid $QUEM_ID)"
    fi
    ID_ANTIGO="$(ler_id "$ANTIGO_BIN" "$QUEM_ID")"
    [ -n "$ID_ANTIGO" ] || para "não consegui ler o ID do RustDesk comum (o serviço dele está rodando?). Nada foi alterado."
    msg "   ID do RustDesk comum: $ID_ANTIGO"

    if [ -f "$ANTIGO_DAEMON" ]; then
        launchctl bootout system "$ANTIGO_DAEMON" >/dev/null 2>&1 || true
    fi
    if [ -f "$ANTIGO_AGENTE" ]; then
        launchctl bootout "gui/$UID_CONSOLE" "$ANTIGO_AGENTE" >/dev/null 2>&1 || true
    fi
    ANTIGO_PARADO=1
    pkill -x "$ANTIGO_NOME" >/dev/null 2>&1 || true
    pkill -f "$ANTIGO_NOME.app/Contents/MacOS/service" >/dev/null 2>&1 || true
    msg "   serviço do RustDesk parado"

    while IFS='|' read -r dono pasta; do
        [ -n "$pasta" ] || continue
        # O backup é do root e só ele lê (o cp -R copia um link como link, sem segui-lo).
        cp -Rp "$pasta" "$BACKUP/$dono-$ANTIGO_NOME"
        nova="$(dirname "$pasta")/$ORG.$NOVO_NOME"
        if [ "$dono" = root ]; then
            if [ -e "$nova" ]; then
                mv "$nova" "$BACKUP/$dono-$NOVO_NOME-antes"
                MOVIDAS="$MOVIDAS$BACKUP/$dono-$NOVO_NOME-antes|$nova
"
                msg "   AVISO: já havia $nova (guardado no backup)"
            fi
            cp -Rp "$pasta" "$nova"
            CRIADAS="${CRIADAS}root|$nova
"
            for f in "$nova"/"$ANTIGO_NOME"*; do
                [ -e "$f" ] || continue
                mv "$f" "$nova/$NOVO_NOME${f##*/"$ANTIGO_NOME"}"
            done
            [ -f "$nova/$NOVO_NOME.toml" ] || para "a configuração do serviço não tem $ANTIGO_NOME.toml (onde fica o ID)"
        else
            # Pasta de usuário: quem copia e renomeia é o próprio usuário, então um link que ele
            # ponha no caminho não leva o root a lugar nenhum. Se a do F5 já existe, fica como está.
            if [ -e "$nova" ] || [ -L "$nova" ]; then
                msg "   AVISO: já havia $nova; a configuração de $dono fica como está"
                continue
            fi
            sudo -u "$dono" -- cp -Rp -- "$pasta" "$nova"
            CRIADAS="$CRIADAS$dono|$nova
"
            for f in "$nova"/"$ANTIGO_NOME"*; do
                [ -e "$f" ] || continue
                sudo -u "$dono" -- mv -- "$f" "$nova/$NOVO_NOME${f##*/"$ANTIGO_NOME"}"
            done
        fi
        msg "   configuração de $dono: $pasta -> $nova"
    done <<EOF
$(pastas_config)
EOF
    chmod -R go-rwx "$BACKUP"
    msg "   backup (só o administrador lê): $BACKUP"
fi

passo "5. Instalação do app"
# Monta a cópia conferida no passo 1, dentro da pasta privada; o app vai primeiro para a pasta
# privada, vira do root (root:wheel, sem escrita para outros) e só então vai para /Applications.
MONTAGEM="$PRIVADA/montagem"
mkdir "$MONTAGEM"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$MONTAGEM" "$COPIA"
[ -d "$MONTAGEM/$NOVO_NOME.app" ] || para "o .dmg não tem o $NOVO_NOME.app"
ditto "$MONTAGEM/$NOVO_NOME.app" "$PRIVADA/$NOVO_NOME.app"
hdiutil detach -quiet "$MONTAGEM"
rmdir "$MONTAGEM" 2>/dev/null || true
MONTAGEM=""
chown -R root:wheel "$PRIVADA/$NOVO_NOME.app"
chmod -R go-w "$PRIVADA/$NOVO_NOME.app"
NOVO_COPIADO=1
mv "$PRIVADA/$NOVO_NOME.app" "$NOVO_APP"
msg "   $NOVO_NOME.app copiado para /Applications"
msg ""
msg "   AGORA, NO MAC (a pessoa logada):"
msg "   a) Abra o $NOVO_NOME em Aplicativos. Na primeira vez o macOS diz que ele não pode ser"
msg "      aberto: vá em Ajustes do Sistema > Privacidade e Segurança e clique em \"Abrir Mesmo Assim\""
msg "      (libera só este app)."
msg "   b) Quando o $NOVO_NOME pedir para instalar o serviço, aceite e digite a senha de"
msg "      administrador do Mac."
msg "   c) Libere \"Gravação de Tela\" e \"Acessibilidade\" para o $NOVO_NOME (o próprio app mostra"
msg "      onde). Sem elas, quem conecta não vê a tela ou não consegue mexer."
msg "   Este script espera até $((ESPERA / 60)) minuto(s) pelo serviço."
n=0
while [ ! -f "$NOVO_DAEMON" ] && [ "$n" -lt "$ESPERA" ]; do
    sleep 1
    n=$((n + 1))
done
[ -f "$NOVO_DAEMON" ] || para "o serviço do $NOVO_NOME não foi instalado a tempo (a pessoa abriu o app e aceitou?)"
ID_NOVO="$(ler_id "$NOVO_BIN" "$QUEM_ID")"
[ -n "$ID_NOVO" ] || para "não consegui ler o ID do $NOVO_NOME"
if [ -n "$ID_ANTIGO" ] && [ "$ID_NOVO" != "$ID_ANTIGO" ]; then
    para "o ID mudou ($ID_ANTIGO -> $ID_NOVO): a configuração não foi aproveitada"
fi
msg "   ok: serviço instalado, ID $ID_NOVO"

passo "6. Modo de acesso"
opcao() { # chave valor
    "$NOVO_BIN" --option "$1" "$2" >/dev/null
    [ "$("$NOVO_BIN" --option "$1" 2>/dev/null | tr -d '\r' | tail -n 1)" = "$2" ] || para "não consegui gravar $1=$2"
    msg "   $1 = $2"
}
if [ "$MODO" = "senha" ]; then
    opcao approve-mode password
    opcao verification-method use-permanent-password
    if [ -n "$SENHA" ]; then
        saida="$("$NOVO_BIN" --password "$SENHA" 2>&1 || true)"
        SENHA=""
        case "$saida" in *Done*) msg "   senha permanente: definida" ;; *) para "o programa não aceitou a senha nova" ;; esac
    else
        msg "   senha permanente: a mesma do RustDesk comum"
    fi
else
    opcao approve-mode click
fi

if [ "$TEM_ANTIGO" = 1 ]; then
    passo "7. RustDesk comum para o backup"
    for f in "$ANTIGO_DAEMON" "$ANTIGO_AGENTE"; do
        [ -f "$f" ] && mv "$f" "$BACKUP/"
    done
    mv "$ANTIGO_APP" "$BACKUP/"
    msg "   O RustDesk.app e os serviços dele estão em: $BACKUP"
fi

TERMINOU=1
passo "Pronto"
msg "   $NOVO_NOME instalado. ID: $ID_NOVO. Modo: $MODO."
[ -n "$BACKUP" ] && msg "   Backup: $BACKUP"
msg "   Para voltar ao RustDesk comum: tire o $NOVO_NOME (o próprio app desinstala o serviço), devolva o"
msg "   RustDesk.app do backup para /Applications e abra-o (ele reinstala o serviço)."
exit 0
