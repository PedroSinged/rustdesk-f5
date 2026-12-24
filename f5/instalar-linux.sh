#!/usr/bin/env bash
# f5/instalar-linux.sh: instala o F5AcessoRemoto no Linux (Debian e Ubuntu). Se o RustDesk comum
# estiver instalado, troca por ele mantendo o mesmo ID e a mesma senha permanente.
#
# Uso, como root, com o pacote e o SHA256SUMS do build (artefato do workflow f5-linux):
#     sudo bash instalar-linux.sh f5acessoremoto-1.4.9-x86_64.deb [SHA256SUMS-deb-rpm]
#
# O servidor da F5 já vem dentro do programa: não há nada para digitar sobre ele.
#
# Passos (nada muda antes do passo 4):
#   1. confere o SHA-256 do pacote contra o SHA256SUMS do build;
#   2. confere o sistema (Debian/Ubuntu), se é root, e se o F5AcessoRemoto já não está instalado;
#   3. pergunta o modo de acesso: senha (só a senha permanente, sem aceitar) ou só com a pessoa
#      clicando em Aceitar;
#   4. com o RustDesk comum: lê o ID, para o serviço, faz backup restrito das configurações e as
#      copia para as do F5AcessoRemoto (mesmo ID, mesmas chaves, mesma senha);
#   5. instala o pacote, espera o serviço e confere o ID;
#   6. aplica o modo de acesso (e a senha, se for preciso definir uma);
#   7. só então remove o RustDesk comum (as configurações dele ficam, e o backup também).
# Se algo falha depois do passo 4, ele volta sozinho: remove o F5AcessoRemoto, apaga as
# configurações que criou e religa o RustDesk comum.
#
# Fedora: o mesmo roteiro serve trocando dpkg/apt-get por rpm/dnf ("dnf install ./pacote.rpm" e
# "dnf remove rustdesk"); os caminhos (/root/.config, ~/.config, systemd) são os mesmos. Este
# script recusa rodar fora de Debian/Ubuntu para não adivinhar.
#
# Como roda como root, ele se protege de quem não é root:
#   - o pacote é copiado para uma pasta só do root antes da conferência, e é essa cópia que se
#     instala: trocar o arquivo da pasta de download depois não muda nada;
#   - o PATH é só o das pastas do sistema, não o de quem chamou;
#   - nas pastas dos usuários (/home), quem copia, renomeia e apaga é o próprio usuário (runuser),
#     e um caminho com link simbólico fica de fora: o root não segue um link que o usuário apontou.
#
# Para os testes (f5/testes/instalar-linux-teste.sh): F5_RAIZ põe todos os caminhos dentro de uma
# pasta, F5_TTY e F5_TTY_SAIDA trocam o terminal das respostas e das perguntas, F5_ESPERA_SEG
# muda o tempo de espera e F5_PATH põe os comandos falsos no PATH.
set -euo pipefail
umask 077
PATH="${F5_PATH:-/usr/sbin:/usr/bin:/sbin:/bin}"
export PATH

RAIZ="${F5_RAIZ:-}"
TTY="${F5_TTY:-/dev/tty}"              # de onde vêm as respostas
TTY_SAIDA="${F5_TTY_SAIDA:-/dev/tty}"  # para onde vão as perguntas
ESPERA="${F5_ESPERA_SEG:-90}"

NOVO="f5acessoremoto"          # pacote, serviço, binário e pasta de configuração
NOVO_NOME="F5AcessoRemoto"     # começo do nome dos arquivos de configuração
ANTIGO="rustdesk"
ANTIGO_NOME="RustDesk"

# ---------------------------------------------------------------------------------------------
msg() { printf '%s\n' "$*"; }
passo() { printf '\n== %s\n' "$*"; }
para() {
    printf '\nPAROU: %s\n' "$*" >&2
    exit 1
}
# As respostas vêm do terminal (fd 3, aberto uma vez só, para ler uma linha por pergunta), mesmo
# com a entrada padrão redirecionada.
abrir_terminal() {
    exec 3< "$TTY" || para "sem terminal para as perguntas (rode num terminal, com sudo)"
}
pergunta() { # texto -> resposta
    local r
    printf '%s ' "$1" > "$TTY_SAIDA"
    IFS= read -r r <&3 || r=""
    printf '%s' "$r"
}
pergunta_secreta() { # texto -> resposta, sem eco na tela (quando é um terminal de verdade)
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
instalado() { # pacote -> 0 se o dpkg diz "install ok installed"
    [ "$(dpkg-query -W -f='${Status}' "$1" 2>/dev/null || true)" = "install ok installed" ]
}
ler_id() { # binário -> ID (o --get-id pergunta ao serviço)
    local id=""
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        id="$("$1" --get-id 2>/dev/null | tr -d '\r' | grep -E '^[A-Za-z0-9_-]{6,}$' | tail -n 1 || true)"
        [ -n "$id" ] && break
        sleep "$(( ESPERA > 30 ? 3 : 0 ))"
    done
    printf '%s' "$id"
}
# Pastas de configuração de quem usa o programa: a do root (serviço) e a de cada usuário com
# pasta em /home. Saída: "dono|pasta_de_configuração_do_programa_antigo".
pastas_config() {
    if [ -d "$RAIZ/root/.config/$ANTIGO" ]; then
        printf 'root|%s\n' "$RAIZ/root/.config/$ANTIGO"
    fi
    local h p u
    for h in "$RAIZ"/home/*; do
        p="$h/.config/$ANTIGO"
        [ -d "$p" ] || continue
        # Com link simbólico no caminho, o root iria parar onde o usuário apontou.
        if [ -L "$h" ] || [ -L "$h/.config" ] || [ -L "$p" ]; then
            printf '   AVISO: %s passa por link simbólico; a configuração desse usuário fica de fora\n' "$p" >&2
            continue
        fi
        u="$(stat -c %U -- "$p")"
        if [ -z "$u" ] || [ "$u" = root ] || [ "$u" = UNKNOWN ]; then
            printf '   AVISO: %s não é de um usuário da máquina (%s); fica de fora\n' "$p" "${u:-?}" >&2
            continue
        fi
        printf '%s|%s\n' "$u" "$p"
    done
}

# ---------------------------------------------------------------------------------------------
PACOTE="${1:-}"
SOMAS="${2:-}"
[ -n "$PACOTE" ] || para "falta o pacote. Uso: sudo bash $0 $NOVO-<versão>-x86_64.deb [SHA256SUMS-deb-rpm]"

passo "1. SHA-256 do pacote"
[ -f "$PACOTE" ] || para "não achei o pacote $PACOTE"
if [ -z "$SOMAS" ]; then
    for s in "$(dirname "$PACOTE")"/SHA256SUMS*; do
        [ -f "$s" ] && { SOMAS="$s"; break; }
    done
fi
if [ -z "$SOMAS" ] || [ ! -f "$SOMAS" ]; then
    para "não achei o SHA256SUMS do build (passe como segundo argumento). Sem ele não dá para saber se o pacote é o do build."
fi
esperado="$(awk -v n="$(basename "$PACOTE")" '{ f = $2; sub(/^\*/, "", f); if (f == n) print tolower($1) }' "$SOMAS" | head -n 1)"
[ -n "$esperado" ] || para "o $(basename "$SOMAS") não tem linha para $(basename "$PACOTE")"
# A cópia fica numa pasta só do root dentro do /tmp (que ninguém mais pode renomear); o SHA-256
# conferido é o dela, e é ela que o apt-get instala no passo 5.
PRIVADA="$(mktemp -d "/tmp/$NOVO-instalar.XXXXXX")"
trap 'rm -rf -- "$PRIVADA"' EXIT
COPIA="$PRIVADA/$(basename "$PACOTE")"
cp -- "$PACOTE" "$COPIA"
calculado="$(sha256sum "$COPIA" | awk '{ print tolower($1) }')"
[ "$calculado" = "$esperado" ] || para "o SHA-256 do pacote não confere com o SHA256SUMS (esperado $esperado, deu $calculado). Baixe de novo do build."
msg "   ok: $calculado"

passo "2. Sistema"
[ "$(id -u)" = "0" ] || para "rode como root: sudo bash $0 $PACOTE"
OS_ID=""
OS_LIKE=""
if [ -f "$RAIZ/etc/os-release" ]; then
    # shellcheck source=/dev/null
    OS_ID="$(. "$RAIZ/etc/os-release" && printf '%s' "${ID:-}")"
    # shellcheck source=/dev/null
    OS_LIKE="$(. "$RAIZ/etc/os-release" && printf '%s' "${ID_LIKE:-}")"
fi
case " $OS_ID $OS_LIKE " in
    *" debian "* | *" ubuntu "*) msg "   ok: $OS_ID" ;;
    *" fedora "* | *" rhel "*)
        para "este script é para Debian e Ubuntu. No Fedora: confira o SHA-256 do .rpm, rode 'dnf install ./$NOVO-<versão>.rpm' e veja o f5/INSTALAR.md (o resto do roteiro é o mesmo)." ;;
    *) para "sistema não suportado por este script ($OS_ID). Ele é para Debian e Ubuntu." ;;
esac
for c in dpkg-query apt-get systemctl runuser; do
    command -v "$c" >/dev/null || para "falta o comando $c"
done
instalado "$NOVO" && para "o $NOVO_NOME já está instalado nesta máquina."
TEM_ANTIGO=0
instalado "$ANTIGO" && TEM_ANTIGO=1
if [ "$TEM_ANTIGO" = 1 ]; then msg "   RustDesk comum: instalado (vai ser trocado)"; else msg "   RustDesk comum: não está instalado"; fi

# Sessões gráficas: o F5AcessoRemoto (como o RustDesk) funciona sem ajuda no X11. No Wayland, cada
# conexão precisa que a pessoa da máquina aceite o compartilhamento de tela, e a tela de login com
# Wayland não é suportada.
if command -v loginctl >/dev/null; then
    tipos="$(loginctl list-sessions --no-legend 2>/dev/null | awk '{print $1}' | while read -r s; do
        loginctl show-session "$s" -p Type --value 2>/dev/null; done | sort -u | tr '\n' ' ' || true)"
    case "$tipos" in
        *wayland*) msg "   AVISO: há sessão Wayland ($tipos). Veja o f5/INSTALAR.md: no Wayland, alguém na máquina precisa aceitar cada conexão." ;;
        *x11*) msg "   sessão gráfica: X11" ;;
        *) msg "   nenhuma sessão gráfica aberta agora ($tipos)" ;;
    esac
fi

passo "3. Modo de acesso"
abrir_terminal
msg "   1) senha: só a senha permanente, sem a pessoa precisar aceitar (o padrão da F5)"
msg "   2) aceitar: só com a pessoa da máquina clicando em Aceitar"
MODO=""
for _ in 1 2 3; do
    case "$(pergunta "   Escolha 1 ou 2:")" in
        1) MODO="senha"; break ;;
        2) MODO="aceitar"; break ;;
    esac
done
[ -n "$MODO" ] || para "não entendi o modo de acesso. Nada foi alterado."
msg "   modo: $MODO"

# Senha permanente: na troca, a do RustDesk comum vai junto com a configuração (cifrada, como ele
# guarda; este script não a lê). Só se pede uma senha nova quando não há o que manter.
TEM_SENHA=0
if [ "$TEM_ANTIGO" = 1 ] && [ -f "$RAIZ/root/.config/$ANTIGO/$ANTIGO_NOME.toml" ] \
    && grep -Eq "^password = ['\"][^'\"]+['\"]" "$RAIZ/root/.config/$ANTIGO/$ANTIGO_NOME.toml"; then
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
        msg "   aceita). Enquanto o comando roda (menos de um segundo), outro usuário logado nesta"
        msg "   máquina poderia vê-la na lista de processos. Ela não vai para a tela, o histórico ou o log."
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
# Daqui para a frente a máquina muda. Tudo que for criado fica anotado para a volta automática.
CRIADAS=()          # "dono|pasta": pastas de configuração do F5AcessoRemoto criadas por este script
MOVIDAS=()          # "backup|original": pastas do F5AcessoRemoto do root que já existiam e foram para o backup
ANTIGO_PARADO=0
NOVO_INSTALADO=0
TERMINOU=0
BACKUP=""
# shellcheck disable=SC2317 # chamada pelo trap EXIT
voltar() {
    local rc=$?
    rm -rf -- "$PRIVADA"
    [ "$TERMINOU" = 1 ] && return 0
    printf '\n== Algo deu errado (saída %s). Voltando ao que era antes.\n' "$rc" >&2
    if [ "$NOVO_INSTALADO" = 1 ]; then
        DEBIAN_FRONTEND=noninteractive apt-get remove -y "$NOVO" >&2 || printf '   AVISO: não consegui remover o %s\n' "$NOVO" >&2
    fi
    local p
    for p in "${CRIADAS[@]}"; do
        # A pasta de um usuário é apagada por ele mesmo (o caminho é dele).
        if [ "${p%%|*}" = root ]; then
            rm -rf -- "${p#*|}"
        else
            runuser -u "${p%%|*}" -- rm -rf -- "${p#*|}"
        fi && printf '   apagada: %s\n' "${p#*|}" >&2
    done
    for p in "${MOVIDAS[@]}"; do
        mv -- "${p%%|*}" "${p#*|}" && printf '   devolvida: %s\n' "${p#*|}" >&2
    done
    if [ "$ANTIGO_PARADO" = 1 ]; then
        systemctl enable --now "$ANTIGO" >&2 || printf '   AVISO: não consegui religar o serviço %s\n' "$ANTIGO" >&2
    fi
    [ -n "$BACKUP" ] && printf '   Backup das configurações: %s\n' "$BACKUP" >&2
    printf '   O RustDesk comum continua instalado.\n' >&2
}
trap voltar EXIT

ID_ANTIGO=""
if [ "$TEM_ANTIGO" = 1 ]; then
    passo "4. Troca da configuração (mesmo ID e mesma senha)"
    ID_ANTIGO="$(ler_id "$ANTIGO")"
    [ -n "$ID_ANTIGO" ] || para "não consegui ler o ID do RustDesk comum (o serviço está rodando?). Nada foi alterado."
    msg "   ID do RustDesk comum: $ID_ANTIGO"

    BACKUP="$RAIZ/var/backups/$NOVO-troca/$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$BACKUP"
    chmod 700 "$RAIZ/var/backups/$NOVO-troca" "$BACKUP"
    systemctl stop "$ANTIGO"
    systemctl disable "$ANTIGO" >/dev/null 2>&1 || true
    ANTIGO_PARADO=1
    pkill -x "$ANTIGO" 2>/dev/null || true
    msg "   serviço $ANTIGO parado"

    while IFS='|' read -r dono pasta; do
        [ -n "$pasta" ] || continue
        # O backup é do root e só ele lê (o cp -a copia um link como link, sem segui-lo).
        cp -a -- "$pasta" "$BACKUP/$dono-$ANTIGO"
        nova="$(dirname "$pasta")/$NOVO"
        if [ "$dono" = root ]; then
            if [ -e "$nova" ]; then
                mv "$nova" "$BACKUP/$dono-$NOVO-antes"
                MOVIDAS+=("$BACKUP/$dono-$NOVO-antes|$nova")
                msg "   AVISO: já havia $nova (guardado no backup)"
            fi
            cp -a "$pasta" "$nova"
            CRIADAS+=("root|$nova")
            # RustDesk.toml, RustDesk2.toml, RustDesk_local.toml... viram F5AcessoRemoto*.toml.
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
            runuser -u "$dono" -- cp -a -- "$pasta" "$nova"
            CRIADAS+=("$dono|$nova")
            for f in "$nova"/"$ANTIGO_NOME"*; do
                [ -e "$f" ] || continue
                runuser -u "$dono" -- mv -- "$f" "$nova/$NOVO_NOME${f##*/"$ANTIGO_NOME"}"
            done
        fi
        msg "   configuração de $dono: $pasta -> $nova"
    done < <(pastas_config)
    chmod -R go-rwx "$BACKUP"
    msg "   backup (só o root lê): $BACKUP"
fi

passo "5. Instalação do pacote"
# A cópia conferida no passo 1 (o apt-get pode avisar que baixa "unsandboxed as root": é o normal
# para um arquivo numa pasta só do root).
DEBIAN_FRONTEND=noninteractive apt-get install -y "$COPIA"
NOVO_INSTALADO=1
for _ in $(seq 1 "$ESPERA"); do
    systemctl is-active --quiet "$NOVO" && break
    sleep 1
done
systemctl is-active --quiet "$NOVO" || para "o serviço $NOVO não subiu"
ID_NOVO="$(ler_id "$NOVO")"
[ -n "$ID_NOVO" ] || para "não consegui ler o ID do $NOVO_NOME"
if [ -n "$ID_ANTIGO" ] && [ "$ID_NOVO" != "$ID_ANTIGO" ]; then
    para "o ID mudou ($ID_ANTIGO -> $ID_NOVO): a configuração não foi aproveitada"
fi
msg "   ok: $NOVO_NOME instalado, ID $ID_NOVO"

passo "6. Modo de acesso"
opcao() { # chave valor
    "$NOVO" --option "$1" "$2" >/dev/null
    [ "$("$NOVO" --option "$1" 2>/dev/null | tr -d '\r' | tail -n 1)" = "$2" ] || para "não consegui gravar $1=$2"
    msg "   $1 = $2"
}
if [ "$MODO" = "senha" ]; then
    opcao approve-mode password
    opcao verification-method use-permanent-password
    if [ -n "$SENHA" ]; then
        saida="$("$NOVO" --password "$SENHA" 2>&1 || true)"
        SENHA=""
        case "$saida" in *Done*) msg "   senha permanente: definida" ;; *) para "o programa não aceitou a senha nova" ;; esac
    else
        msg "   senha permanente: a mesma do RustDesk comum"
    fi
else
    opcao approve-mode click
fi

if [ "$TEM_ANTIGO" = 1 ]; then
    passo "7. Remoção do RustDesk comum"
    DEBIAN_FRONTEND=noninteractive apt-get remove -y "$ANTIGO" \
        || msg "   AVISO: o F5AcessoRemoto está pronto, mas não consegui remover o $ANTIGO (remova à mão: apt-get remove $ANTIGO)"
    msg "   As configurações do RustDesk comum continuam em /root/.config/$ANTIGO e no backup."
fi

TERMINOU=1
passo "Pronto"
msg "   $NOVO_NOME instalado. ID: $ID_NOVO. Modo: $MODO."
[ -n "$BACKUP" ] && msg "   Backup: $BACKUP"
msg "   Para voltar ao RustDesk comum: apt-get remove $NOVO, reinstale o RustDesk comum e, se faltar"
msg "   algo, copie de volta a pasta $ANTIGO do backup para /root/.config/$ANTIGO."
exit 0
