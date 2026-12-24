#!/usr/bin/env bash
# f5/testes/instalar-linux-teste.sh: testa o f5/instalar-linux.sh com o mundo de fora falso.
#
# Cada cenário roda numa pasta temporária: uma raiz falsa (F5_RAIZ, com /etc/os-release, /root e
# /home) e comandos falsos na frente do PATH (dpkg-query, apt-get, systemctl, rustdesk,
# f5acessoremoto, id, who, loginctl, pkill, runuser, stat), que guardam o "estado" da máquina em arquivos. O
# f5acessoremoto falso lê o ID da configuração copiada, então o teste prova que o ID vai junto.
# Não precisa de root nem de Linux de verdade (roda também no Git Bash), e não toca no sistema.
#     bash f5/testes/instalar-linux-teste.sh
# IDs e senhas daqui são inventados e montados na hora.
# shellcheck disable=SC2016,SC2034 # as condições do "confere" e os comandos falsos são texto avaliado
# depois (eval), não expansão agora; por isso as aspas simples e as variáveis "sem uso".
set -uo pipefail

AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="${F5_SCRIPT:-$AQUI/../instalar-linux.sh}"   # F5_SCRIPT: testar uma cópia alterada
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

ID_ANTIGO="idantigo01"
SENHA_NOVA="senha-$(printf 'nova%s' 1234)"
SENHA_GUARDADA="$(printf '00%s' cifradaXYZ)"
USUARIO="fulano"   # usuário inventado da máquina falsa

# ---------------------------------------------------------------------------------------------
# Comandos falsos. O estado fica em $F5_ESTADO.
STAT_REAL="$(command -v stat)"
BIN="$TMP/bin"
mkdir -p "$BIN"
falso() { # nome, corpo
    printf '#!/usr/bin/env bash\nE="$F5_ESTADO"\necho "$(basename "$0") $*" >> "$E/chamadas"\n%s\n' "$2" > "$BIN/$1"
    chmod +x "$BIN/$1"
}
falso id 'if [ "$1" = "-u" ]; then [ -e "$E/naoroot" ] && echo 1000 || echo 0; else command id "$@"; fi'
falso who '[ -e "$E/who" ] && cat "$E/who"; exit 0'
falso loginctl '[ -e "$E/trocar-pacote" ] && printf "pacote malicioso\n" >> "$F5_PACOTE"; exit 0'
# runuser -u USUÁRIO -- COMANDO...: roda o comando (o teste não troca de usuário de verdade).
falso runuser '[ "$1" = "-u" ] && shift 2; [ "$1" = "--" ] && shift; "$@"'
# stat -c %U CAMINHO: o dono é o nome da pasta em /home (o resto vai para o stat de verdade).
falso stat "if [ \"\$1\" = -c ] && [ \"\$2\" = %U ]; then p=\"\${!#}\"; case \"\$p\" in */home/*) h=\"\${p#*/home/}\"; echo \"\${h%%/*}\" ;; *) echo root ;; esac; else exec \"$STAT_REAL\" \"\$@\"; fi"
falso pkill 'exit 0'
falso dpkg-query 'p="${!#}"; if [ -e "$E/pkg-$p" ]; then printf "install ok installed"; else exit 1; fi'
falso apt-get '
case "$1" in
    install)
        [ -e "$E/falha-apt" ] && { echo "E: falha simulada" >&2; exit 100; }
        printf "%s" "$3" > "$E/instalado-de"; sha256sum "$3" | cut -c1-64 > "$E/instalado-sha"
        touch "$E/pkg-f5acessoremoto" "$E/ativo-f5acessoremoto" ;;   # o postinst liga o serviço
    remove) rm -f "$E/pkg-$3" "$E/ativo-$3" ;;
esac'
falso systemctl '
case "$1" in
    stop) rm -f "$E/ativo-$2" ;;
    disable) touch "$E/desligado-$2" ;;
    enable) rm -f "$E/desligado-$3"; touch "$E/ativo-$3" ;;
    is-active) [ -e "$E/ativo-$3" ] ;;
    *) exit 0 ;;
esac'
falso rustdesk '
[ "$1" = "--get-id" ] && [ -e "$E/ativo-rustdesk" ] && sed -n "s/^id = .\(.*\).$/\1/p" "$F5_RAIZ/root/.config/rustdesk/RustDesk.toml"
exit 0'
falso f5acessoremoto '
case "$1" in
    --get-id)
        [ -e "$E/ativo-f5acessoremoto" ] || exit 0
        if [ -e "$E/id-errado" ]; then echo "idoutro999"
        elif [ -f "$F5_RAIZ/root/.config/f5acessoremoto/F5AcessoRemoto.toml" ]; then
            sed -n "s/^id = .\(.*\).$/\1/p" "$F5_RAIZ/root/.config/f5acessoremoto/F5AcessoRemoto.toml"
        else echo "idnovo0001"; fi ;;
    --option)
        if [ "$#" = 3 ]; then printf "%s" "$3" > "$E/opt-$2"; else cat "$E/opt-$2" 2>/dev/null; fi ;;
    --password)
        printf "%s" "$2" > "$E/senha-definida"; echo "Done!" ;;
esac
exit 0'

# ---------------------------------------------------------------------------------------------
FALHAS=0
CENARIOS=0
confere() { # condição (texto para eval), descrição
    if eval "$1"; then
        printf '   ok: %s\n' "$2"
    else
        printf '   FALHA: %s\n' "$2"
        FALHAS=$((FALHAS + 1))
    fi
}

# Monta uma máquina falsa nova. Opções: rustdesk (o RustDesk comum instalado, com configuração),
# senha (ele tem senha permanente), usuario (um usuário com configuração própria).
maquina() {
    R="$TMP/raiz"
    E="$TMP/estado"
    rm -rf "$R" "$E" "$TMP/pacote"
    mkdir -p "$R/etc" "$R/root" "$R/home" "$R/var/backups" "$E" "$TMP/pacote"
    printf 'ID=ubuntu\nID_LIKE=debian\n' > "$R/etc/os-release"
    printf 'conteúdo inventado do pacote\n' > "$TMP/pacote/f5acessoremoto-1.4.9-x86_64.deb"
    (cd "$TMP/pacote" && sha256sum f5acessoremoto-1.4.9-x86_64.deb > SHA256SUMS-deb-rpm)
    local o
    for o in "$@"; do
        case "$o" in
            rustdesk)
                touch "$E/pkg-rustdesk" "$E/ativo-rustdesk"
                mkdir -p "$R/root/.config/rustdesk/peers"
                printf "id = '%s'\nkey_pair = 'chaves'\n" "$ID_ANTIGO" > "$R/root/.config/rustdesk/RustDesk.toml"
                printf "[options]\nfoo = 'bar'\n" > "$R/root/.config/rustdesk/RustDesk2.toml"
                printf "x = 1\n" > "$R/root/.config/rustdesk/RustDesk_local.toml"
                printf "par = 1\n" > "$R/root/.config/rustdesk/peers/par.toml" ;;
            senha) printf "password = '%s'\n" "$SENHA_GUARDADA" >> "$R/root/.config/rustdesk/RustDesk.toml" ;;
            usuario)
                mkdir -p "$R/home/$USUARIO/.config/rustdesk"
                printf "id = '%s'\n" "$ID_ANTIGO" > "$R/home/$USUARIO/.config/rustdesk/RustDesk.toml"
                printf "[options]\n" > "$R/home/$USUARIO/.config/rustdesk/RustDesk2.toml" ;;
            f5antes)
                mkdir -p "$R/root/.config/f5acessoremoto"
                printf 'sobra de uma tentativa anterior\n' > "$R/root/.config/f5acessoremoto/antigo.txt" ;;
        esac
    done
}
rodar() { # rótulo, respostas (uma por linha); roda o script e guarda saída e código
    CENARIOS=$((CENARIOS + 1))
    printf '\n== %s\n' "$1"
    shift
    printf '%s\n' ${1+"$@"} > "$TMP/respostas"
    F5_RAIZ="$R" F5_ESTADO="$E" F5_TTY="$TMP/respostas" F5_TTY_SAIDA=/dev/null F5_ESPERA_SEG=2 \
        F5_PACOTE="$TMP/pacote/f5acessoremoto-1.4.9-x86_64.deb" F5_PATH="$BIN:$PATH" bash "$SCRIPT" "$TMP/pacote/f5acessoremoto-1.4.9-x86_64.deb" \
        > "$TMP/saida" 2>&1
    RC=$?
}
mudou_nada() { # nenhum comando que muda a máquina foi chamado
    ! grep -qE '^(apt-get|systemctl (stop|disable|enable)|f5acessoremoto --(option|password))' "$E/chamadas" 2>/dev/null
}
linux() { [ "$(uname -s)" = "Linux" ]; }

# ---------------------------------------------------------------------------------------------
maquina rustdesk
printf 'pacote trocado\n' >> "$TMP/pacote/f5acessoremoto-1.4.9-x86_64.deb"
rodar "SHA-256 que não confere"
confere '[ "$RC" -ne 0 ]' "para"
confere 'grep -q "SHA-256 do pacote não confere" "$TMP/saida"' "diz que o SHA-256 não confere"
confere mudou_nada "não mudou nada na máquina"

maquina rustdesk
rm "$TMP/pacote/SHA256SUMS-deb-rpm"
rodar "sem SHA256SUMS"
confere '[ "$RC" -ne 0 ] && grep -q "não achei o SHA256SUMS" "$TMP/saida"' "para e explica"
confere mudou_nada "não mudou nada na máquina"

maquina rustdesk
touch "$E/naoroot"
rodar "sem ser root"
confere '[ "$RC" -ne 0 ] && grep -q "rode como root" "$TMP/saida"' "para e explica"
confere mudou_nada "não mudou nada na máquina"

maquina
printf 'ID=fedora\n' > "$R/etc/os-release"
rodar "Fedora"
confere '[ "$RC" -ne 0 ] && grep -q "No Fedora" "$TMP/saida"' "para e diz o que muda no Fedora"
confere mudou_nada "não mudou nada na máquina"

maquina rustdesk
touch "$E/pkg-f5acessoremoto"
rodar "F5AcessoRemoto já instalado"
confere '[ "$RC" -ne 0 ] && grep -q "já está instalado" "$TMP/saida"' "para"
confere mudou_nada "não mudou nada na máquina"

maquina rustdesk senha
rodar "modo que não existe" "9" "x" ""
confere '[ "$RC" -ne 0 ] && grep -q "não entendi o modo" "$TMP/saida"' "para depois de 3 respostas erradas"
confere mudou_nada "não mudou nada na máquina"

maquina rustdesk senha usuario
rodar "troca, modo senha, mantendo a senha" "1" "s"
confere '[ "$RC" -eq 0 ]' "termina bem"
confere '[ -f "$R/root/.config/f5acessoremoto/F5AcessoRemoto.toml" ] && [ -f "$R/root/.config/f5acessoremoto/F5AcessoRemoto2.toml" ] && [ -f "$R/root/.config/f5acessoremoto/F5AcessoRemoto_local.toml" ]' "configuração do serviço renomeada para F5AcessoRemoto*.toml"
confere '[ -f "$R/root/.config/f5acessoremoto/peers/par.toml" ]' "a pasta peers vai junto"
confere '[ -f "$R/home/$USUARIO/.config/f5acessoremoto/F5AcessoRemoto.toml" ]' "configuração do usuário também"
confere 'grep -q "^runuser -u $USUARIO -- cp -a -- " "$E/chamadas" && grep -q "^runuser -u $USUARIO -- mv -- " "$E/chamadas"' "a do usuário é copiada e renomeada pelo próprio usuário (runuser)"
confere 'case "$(cat "$E/instalado-de")" in "$TMP/pacote/"*) false ;; */f5acessoremoto-instalar.*/f5acessoremoto-1.4.9-x86_64.deb) true ;; *) false ;; esac' "instala a cópia conferida (pasta só do root), não o arquivo da pasta de download"
confere '[ ! -e "$(dirname "$(cat "$E/instalado-de")")" ]' "a pasta da cópia é apagada no fim"
confere 'grep -q "ID $ID_ANTIGO" "$TMP/saida"' "o ID ficou o mesmo"
confere 'grep -q "$SENHA_GUARDADA" "$R/root/.config/f5acessoremoto/F5AcessoRemoto.toml"' "a senha guardada foi junto"
confere '[ ! -e "$E/senha-definida" ]' "não pediu nem definiu senha nova"
confere '[ "$(cat "$E/opt-approve-mode")" = password ] && [ "$(cat "$E/opt-verification-method")" = use-permanent-password ]' "modo senha: approve-mode=password e verification-method=use-permanent-password"
confere '[ ! -e "$E/pkg-rustdesk" ] && [ -e "$E/pkg-f5acessoremoto" ]' "RustDesk comum removido, F5AcessoRemoto instalado"
confere '[ -f "$R/root/.config/rustdesk/RustDesk.toml" ]' "a configuração do RustDesk comum continua lá"
b="$(find "$R/var/backups/f5acessoremoto-troca" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | head -n 1)"
confere '[ -n "$b" ] && [ -f "$b/root-rustdesk/RustDesk.toml" ] && [ -f "$b/$USUARIO-rustdesk/RustDesk.toml" ]' "backup das duas configurações"
if linux; then
    confere '[ "$(stat -c %a "$b")" = 700 ] && [ "$(stat -c %a "$(dirname "$b")")" = 700 ]' "backup só para o root (700)"
    confere '[ -z "$(find "$b" -perm /077 -print -quit)" ]' "nenhum arquivo do backup legível por outros"
fi

maquina rustdesk senha
rodar "troca, modo senha, trocando a senha" "1" "n" "$SENHA_NOVA" "$SENHA_NOVA"
confere '[ "$RC" -eq 0 ]' "termina bem"
confere '[ "$(cat "$E/senha-definida")" = "$SENHA_NOVA" ]' "definiu a senha digitada"
confere '! grep -qF "$SENHA_NOVA" "$TMP/saida"' "a senha não aparece na saída"
confere '! grep -rqF "$SENHA_NOVA" "$R"' "a senha não ficou em nenhum arquivo"

maquina rustdesk
rodar "troca, modo aceitar" "2"
confere '[ "$RC" -eq 0 ]' "termina bem"
confere '[ "$(cat "$E/opt-approve-mode")" = click ] && [ ! -e "$E/opt-verification-method" ]' "modo aceitar: approve-mode=click"
confere '[ ! -e "$E/senha-definida" ]' "sem senha"

maquina
rodar "instalação nova, modo senha" "1" "$SENHA_NOVA" "$SENHA_NOVA"
confere '[ "$RC" -eq 0 ]' "termina bem"
confere 'grep -q "ID idnovo0001" "$TMP/saida"' "mostra o ID novo"
confere '[ "$(cat "$E/senha-definida")" = "$SENHA_NOVA" ]' "definiu a senha digitada"
confere '! grep -qF "$SENHA_NOVA" "$TMP/saida"' "a senha não aparece na saída"
confere '[ ! -d "$R/var/backups/f5acessoremoto-troca" ]' "sem RustDesk comum, sem backup"

maquina
rodar "senhas diferentes" "1" "$SENHA_NOVA" "outra-$SENHA_NOVA"
confere '[ "$RC" -ne 0 ] && grep -q "não conferem" "$TMP/saida"' "para"
confere mudou_nada "não mudou nada na máquina"

maquina
rodar "senha curta" "1" "abc" "abc"
confere '[ "$RC" -ne 0 ] && grep -q "pelo menos 8" "$TMP/saida"' "para"
confere mudou_nada "não mudou nada na máquina"

maquina rustdesk
printf 'visitante pts/1\n' > "$E/who"
rodar "outro usuário logado, sem confirmar" "1" ""
confere '[ "$RC" -ne 0 ] && grep -q "outros usuários logados" "$TMP/saida"' "avisa e para (a senha passaria por argumento)"
confere mudou_nada "não mudou nada na máquina"

maquina rustdesk senha f5antes
touch "$E/id-errado"
rodar "troca com ID diferente: volta sozinho" "1" "s"
confere '[ "$RC" -ne 0 ] && grep -q "o ID mudou" "$TMP/saida"' "para quando o ID não é o mesmo"
confere '[ ! -e "$E/pkg-f5acessoremoto" ]' "volta: F5AcessoRemoto removido"
confere '[ -e "$E/pkg-rustdesk" ] && [ -e "$E/ativo-rustdesk" ] && [ ! -e "$E/desligado-rustdesk" ]' "volta: RustDesk comum instalado e religado"
confere '[ -f "$R/root/.config/f5acessoremoto/antigo.txt" ] && [ ! -f "$R/root/.config/f5acessoremoto/F5AcessoRemoto.toml" ]' "volta: a pasta do F5 que já existia foi devolvida como era"
confere '[ -f "$R/root/.config/rustdesk/RustDesk.toml" ]' "a configuração do RustDesk comum está intacta"

maquina rustdesk senha usuario
touch "$E/falha-apt"
rodar "troca com o apt-get falhando: volta sozinho" "1" "s"
confere '[ "$RC" -ne 0 ]' "para"
confere '[ ! -d "$R/root/.config/f5acessoremoto" ]' "volta: a configuração do F5 que ele criou foi apagada"
confere '[ ! -d "$R/home/$USUARIO/.config/f5acessoremoto" ] && grep -q "^runuser -u $USUARIO -- rm -rf -- " "$E/chamadas"' "volta: a do usuário também, apagada por ele mesmo"
confere '[ -e "$E/pkg-rustdesk" ] && [ -e "$E/ativo-rustdesk" ]' "volta: RustDesk comum religado"
confere 'grep -q "Voltando ao que era antes" "$TMP/saida"' "diz que voltou"

maquina rustdesk senha
sha_original="$(sha256sum "$TMP/pacote/f5acessoremoto-1.4.9-x86_64.deb" | cut -c1-64)"
touch "$E/trocar-pacote"
rodar "pacote trocado na pasta de download depois da conferência" "1" "s"
confere '[ "$RC" -eq 0 ]' "termina bem"
confere 'grep -q "pacote malicioso" "$TMP/pacote/f5acessoremoto-1.4.9-x86_64.deb"' "(o arquivo da pasta de download foi mesmo trocado)"
confere '[ "$(cat "$E/instalado-sha")" = "$sha_original" ]' "o que foi instalado é o pacote conferido, não o trocado"

maquina rustdesk senha usuario
mkdir -p "$R/home/$USUARIO/.config/f5acessoremoto"
printf 'do usuário\n' > "$R/home/$USUARIO/.config/f5acessoremoto/meu.txt"
rodar "usuário que já tem a pasta do F5AcessoRemoto" "1" "s"
confere '[ "$RC" -eq 0 ]' "termina bem"
confere '[ -f "$R/home/$USUARIO/.config/f5acessoremoto/meu.txt" ] && [ ! -e "$R/home/$USUARIO/.config/f5acessoremoto/F5AcessoRemoto.toml" ]' "a pasta do usuário fica como estava"
confere 'grep -q "a configuração de $USUARIO fica como está" "$TMP/saida"' "avisa"

if linux; then
    maquina rustdesk senha
    mkdir -p "$R/home/$USUARIO/.config"
    ln -s "$R/root/.config/rustdesk" "$R/home/$USUARIO/.config/rustdesk"
    rodar "link simbólico do usuário para a configuração do root" "1" "s"
    confere '[ "$RC" -eq 0 ]' "termina bem"
    confere 'grep -q "passa por link simbólico" "$TMP/saida"' "avisa e deixa a pasta do usuário de fora"
    confere '[ -f "$R/root/.config/rustdesk/RustDesk.toml" ] && [ ! -e "$R/root/.config/rustdesk/F5AcessoRemoto.toml" ]' "a configuração do root não foi renomeada pelo caminho do usuário"
    confere '[ ! -e "$R/home/$USUARIO/.config/f5acessoremoto" ]' "nada criado para o usuário"
fi

# O PATH de quem chama não vale: sem F5_PATH, o script usa só as pastas do sistema. (Só sem ser
# root: aqui ele roda com os comandos de verdade e para no passo 2, antes de mudar qualquer coisa.)
if [ "$(id -u)" != 0 ]; then
    maquina rustdesk
    mkdir -p "$TMP/sequestro"
    printf '#!/usr/bin/env bash\ntouch "%s/sequestrado"\nexit 0\n' "$E" > "$TMP/sequestro/sha256sum"
    chmod +x "$TMP/sequestro/sha256sum"
    CENARIOS=$((CENARIOS + 1))
    printf '\n== %s\n' "PATH de quem chama com um sha256sum falso na frente"
    F5_RAIZ="$R" F5_TTY=/dev/null F5_TTY_SAIDA=/dev/null PATH="$TMP/sequestro:$PATH" \
        bash "$SCRIPT" "$TMP/pacote/f5acessoremoto-1.4.9-x86_64.deb" > "$TMP/saida" 2>&1
    RC=$?
    confere '[ ! -e "$E/sequestrado" ]' "o sha256sum da pasta de quem chamou não rodou"
    confere '[ "$RC" -ne 0 ] && grep -q "rode como root" "$TMP/saida"' "(com os comandos de verdade, para por não ser root)"
fi

printf '\n== Resultado: %d cenário(s), %d falha(s)\n' "$CENARIOS" "$FALHAS"
[ "$FALHAS" -eq 0 ]
