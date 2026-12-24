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
    'macos|sem_sha|FALHA: diz que o SHA-256 do .dmg não confere|s/\[ "\$calculado" = "\$esperado" \] \|\| para "o SHA-256 do \.dmg não confere/true || para "o SHA-256 do .dmg não confere/'
    'macos|sem_id|FALHA: para quando o ID não é o mesmo|s/if \[ -n "\$ID_ANTIGO" \] && \[ "\$ID_NOVO" != "\$ID_ANTIGO" \]; then/if false; then/'
    'macos|sem_volta|FALHA: volta: F5AcessoRemoto.app removido|s/    \[ "\$TERMINOU" = 1 \] && return 0\n/    return 0\n/'
    'macos|sem_esperar_servico|FALHA: para depois de esperar|s/\[ -f "\$NOVO_DAEMON" \] \|\| para "o serviço do \$NOVO_NOME não foi instalado a tempo/true || para "o serviço do \$NOVO_NOME não foi instalado a tempo/'
    'macos|senha_na_tela|FALHA: a senha não aparece na saída|s/(        SENHA="\$s1"\n)/$1        msg "senha: \$SENHA"\n/'
    'macos|modo_errado|FALHA: modo senha aplicado|s/    opcao approve-mode password\n/    opcao approve-mode click\n/'
    'macos|tira_antes|FALHA: volta: RustDesk comum no lugar e religado|s/(passo "5\. Instalação do app"\n)/$1mv "\$ANTIGO_APP" "\$BACKUP\/"\n/'
)
# Permissões: só num Linux ou macOS de verdade (o Git Bash no Windows não as emula).
case "$(uname -s)" in
    Linux | Darwin)
        MUTACOES+=('linux|backup_aberto|FALHA: backup só para o root (700)|s/    chmod 700 "\$RAIZ\/var\/backups\/\$NOVO-troca" "\$BACKUP"\n/    chmod 755 "\$RAIZ\/var\/backups\/\$NOVO-troca" "\$BACKUP"\n/')
        MUTACOES+=('macos|backup_aberto|FALHA: backup só para o administrador (700)|s/(    chmod 700 "\$RAIZ\/Library\/Application Support\/\$NOVO_NOME-troca") "\$BACKUP"\n/    chmod 755 "\$RAIZ\/Library\/Application Support\/\$NOVO_NOME-troca" "\$BACKUP"\n/') ;;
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
