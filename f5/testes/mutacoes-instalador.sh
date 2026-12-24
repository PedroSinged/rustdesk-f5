#!/usr/bin/env bash
# f5/testes/mutacoes-instalador.sh: prova que os testes dos instaladores (Linux e macOS) pegam erro.
#
# Para cada propriedade importante de f5/instalar-linux.sh e f5/instalar-macos.sh, quebra uma
# cópia do instalador, roda o teste dele contra a cópia (F5_SCRIPT) e confere que o teste falha
# com a mensagem certa. Não mexe em nada fora de uma pasta temporária.
#     bash f5/testes/mutacoes-instalador.sh
# shellcheck disable=SC2016 # nas mutações, os $ são do perl ou do texto plantado, não do bash
set -uo pipefail

AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# instalador | nome | o que o teste tem que acusar | código perl que quebra o instalador
MUTACOES=(
    'linux|sem_sha|FALHA: diz que o SHA-256 não confere|s/\[ "\$calculado" = "\$esperado" \] \|\| para "o SHA-256 do pacote não confere/true || para "o SHA-256 do pacote não confere/'
    'linux|sem_id|FALHA: para quando o ID não é o mesmo|s/if \[ -n "\$ID_ANTIGO" \] && \[ "\$ID_NOVO" != "\$ID_ANTIGO" \]; then/if false; then/'
    'linux|sem_volta|FALHA: volta: F5AcessoRemoto removido|s/\[ "\$TERMINOU" = 1 \] && return 0/return 0/'
    'linux|sem_renomear|FALHA: configuração do serviço renomeada|s/mv "\$f" "\$nova\/\$NOVO_NOME\$\{f##\*\/"\$ANTIGO_NOME"\}"/true/'
    'linux|senha_na_tela|FALHA: a senha não aparece na saída|s/(        SENHA="\$s1"\n)/$1        msg "senha: \$SENHA"\n/'
    'linux|modo_errado|FALHA: modo senha: approve-mode=password|s/    opcao approve-mode password\n/    opcao approve-mode click\n/'
    'linux|remove_antes|FALHA: volta: RustDesk comum instalado e religado|s/(passo "5\. Instalação do pacote"\n)/$1DEBIAN_FRONTEND=noninteractive apt-get remove -y "\$ANTIGO" || true\n/'
    'linux|pacote_da_pasta|FALHA: o que foi instalado é o pacote conferido|s/apt-get install -y "\$COPIA"/apt-get install -y "\$PACOTE"/'
    'linux|copia_como_root|FALHA: a do usuário é copiada e renomeada pelo próprio usuário|s/runuser -u "\$dono" -- cp -a -- "\$pasta" "\$nova"/cp -a -- "\$pasta" "\$nova"/'
    'linux|path_de_quem_chama|FALHA: o sha256sum da pasta de quem chamou não rodou|s/PATH="\$\{F5_PATH:-\/usr\/sbin:\/usr\/bin:\/sbin:\/bin\}"\n/PATH="\$\{F5_PATH:-\$PATH\}"\n/'
    'macos|sem_sha|FALHA: diz que o SHA-256 do .dmg não confere|s/\[ "\$calculado" = "\$esperado" \] \|\| para "o SHA-256 do \.dmg não confere/true || para "o SHA-256 do .dmg não confere/'
    'macos|sem_id|FALHA: para quando o ID não é o mesmo|s/if \[ -n "\$ID_ANTIGO" \] && \[ "\$ID_NOVO" != "\$ID_ANTIGO" \]; then/if false; then/'
    'macos|sem_volta|FALHA: volta: F5AcessoRemoto.app removido|s/    \[ "\$TERMINOU" = 1 \] && return 0\n/    return 0\n/'
    'macos|sem_esperar_servico|FALHA: para depois de esperar|s/\[ -f "\$NOVO_DAEMON" \] \|\| para "o serviço do \$NOVO_NOME não foi instalado a tempo/true || para "o serviço do \$NOVO_NOME não foi instalado a tempo/'
    'macos|senha_na_tela|FALHA: a senha não aparece na saída|s/(        SENHA="\$s1"\n)/$1        msg "senha: \$SENHA"\n/'
    'macos|modo_errado|FALHA: modo senha aplicado|s/    opcao approve-mode password\n/    opcao approve-mode click\n/'
    'macos|tira_antes|FALHA: volta: RustDesk comum no lugar e religado|s/(passo "5\. Instalação do app"\n)/$1mv "\$ANTIGO_APP" "\$BACKUP\/"\n/'
    'macos|dmg_da_pasta|FALHA: o que foi montado é o .dmg conferido|s/-mountpoint "\$MONTAGEM" "\$COPIA"/-mountpoint "\$MONTAGEM" "\$DMG"/'
    'macos|antigo_como_root|FALHA: o RustDesk.app que não é só do root não roda como root|s/    if ! so_do_root "\$ANTIGO_APP"; then\n/    if false; then\n/'
    'macos|app_sem_dono|FALHA: o app vira do root (root:wheel)|s/chown -R root:wheel "\$PRIVADA\/\$NOVO_NOME\.app"\n//'
    'macos|copia_como_root|FALHA: a do usuário é copiada e renomeada pelo próprio usuário|s/sudo -u "\$dono" -- cp -Rp -- "\$pasta" "\$nova"/cp -Rp -- "\$pasta" "\$nova"/'
    'macos|path_de_quem_chama|FALHA: o shasum da pasta de quem chamou não rodou|s/PATH="\$\{F5_PATH:-\/usr\/bin:\/bin:\/usr\/sbin:\/sbin\}"\n/PATH="\$\{F5_PATH:-\$PATH\}"\n/'
)
# Permissões: só num Linux ou macOS de verdade (o Git Bash no Windows não as emula).
case "$(uname -s)" in
    Linux | Darwin)
        MUTACOES+=('linux|backup_aberto|FALHA: backup só para o root (700)|s/    chmod 700 "\$RAIZ\/var\/backups\/\$NOVO-troca" "\$BACKUP"\n/    chmod 755 "\$RAIZ\/var\/backups\/\$NOVO-troca" "\$BACKUP"\n/')
        MUTACOES+=('linux|segue_link|FALHA: a configuração do root não foi renomeada pelo caminho do usuário|s/if \[ -L "\$h" \] \|\| \[ -L "\$h\/\.config" \] \|\| \[ -L "\$p" \]; then/if false; then/')
        MUTACOES+=('macos|backup_aberto|FALHA: backup só para o administrador (700)|s/(    chmod 700 "\$RAIZ\/Library\/Application Support\/\$NOVO_NOME-troca") "\$BACKUP"\n/    chmod 755 "\$RAIZ\/Library\/Application Support\/\$NOVO_NOME-troca" "\$BACKUP"\n/')
        MUTACOES+=('macos|segue_link|FALHA: a configuração do root não foi renomeada pelo caminho da usuária|s/if \[ -L "\$h" \] \|\| \[ -L "\$h\/Library" \] \|\| \[ -L "\$h\/Library\/Preferences" \] \|\| \[ -L "\$h\/\$p" \]; then/if false; then/') ;;
esac

PEGOU=0
ESCAPOU=0
ERRO=0
for m in "${MUTACOES[@]}"; do
    qual="${m%%|*}"
    resto="${m#*|}"
    nome="${resto%%|*}"
    resto="${resto#*|}"
    esperado="${resto%%|*}"
    codigo="${resto#*|}"
    copia="$TMP/instalar-$qual-$nome.sh"
    cp "$AQUI/../instalar-$qual.sh" "$copia"
    if ! F5_COD="$codigo" perl -0777 -i -pe 'my $n = eval $ENV{F5_COD}; die "não plantou\n" unless $n;' -- "$copia"; then
        printf 'ERRO     %s/%s: não consegui plantar a mutação\n' "$qual" "$nome"
        ERRO=$((ERRO + 1))
        continue
    fi
    F5_SCRIPT="$copia" bash "$AQUI/instalar-$qual-teste.sh" > "$TMP/$qual-$nome.log" 2>&1
    rc=$?
    if [ "$rc" -ne 0 ] && grep -qF "$esperado" "$TMP/$qual-$nome.log"; then
        printf 'PEGOU    %s/%s (%s)\n' "$qual" "$nome" "${esperado#FALHA: }"
        PEGOU=$((PEGOU + 1))
    else
        printf 'ESCAPOU  %s/%s: esperava "%s" (saída %s)\n' "$qual" "$nome" "$esperado" "$rc"
        grep -E "FALHA|Resultado" "$TMP/$qual-$nome.log" | head -5 | sed 's/^/         /'
        ESCAPOU=$((ESCAPOU + 1))
    fi
done
printf '\nInstaladores: pegou %d, escapou %d, erro %d.\n' "$PEGOU" "$ESCAPOU" "$ERRO"
if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
    echo "::notice title=Mutações dos instaladores::Pegou: $PEGOU. Escapou: $ESCAPOU. Erro: $ERRO."
fi
[ "$ESCAPOU" -eq 0 ] && [ "$ERRO" -eq 0 ]
