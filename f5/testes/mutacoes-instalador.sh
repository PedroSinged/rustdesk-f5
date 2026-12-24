#!/usr/bin/env bash
# f5/testes/mutacoes-instalador.sh: prova que os testes do instalador Linux pegam erro.
#
# Para cada propriedade importante do f5/instalar-linux.sh, quebra uma cópia dele, roda o
# f5/testes/instalar-linux-teste.sh contra a cópia (F5_SCRIPT) e confere que o teste falha com a
# mensagem certa. Não mexe em nada fora de uma pasta temporária.
#     bash f5/testes/mutacoes-instalador.sh
# shellcheck disable=SC2016 # nas mutações, os $ são do perl ou do texto plantado, não do bash
set -uo pipefail

AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ORIGINAL="$AQUI/../instalar-linux.sh"
TESTE="$AQUI/instalar-linux-teste.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

#        nome            | o que o teste tem que acusar          | código perl que quebra o instalador
MUTACOES=(
    'sem_sha|FALHA: diz que o SHA-256 não confere|s/\[ "\$calculado" = "\$esperado" \] \|\| para "o SHA-256 do pacote não confere/true || para "o SHA-256 do pacote não confere/'
    'sem_id|FALHA: para quando o ID não é o mesmo|s/if \[ -n "\$ID_ANTIGO" \] && \[ "\$ID_NOVO" != "\$ID_ANTIGO" \]; then/if false; then/'
    'sem_volta|FALHA: volta: F5AcessoRemoto removido|s/\[ "\$TERMINOU" = 1 \] && return 0/return 0/'
    'sem_renomear|FALHA: configuração do serviço renomeada|s/mv "\$f" "\$nova\/\$NOVO_NOME\$\{f##\*\/"\$ANTIGO_NOME"\}"/true/'
    'senha_na_tela|FALHA: a senha não aparece na saída|s/(        SENHA="\$s1"\n)/$1        msg "senha: \$SENHA"\n/'
    'modo_errado|FALHA: modo senha: approve-mode=password|s/    opcao approve-mode password\n/    opcao approve-mode click\n/'
    'remove_antes|FALHA: volta: RustDesk comum instalado e religado|s/(passo "5\. Instalação do pacote"\n)/$1DEBIAN_FRONTEND=noninteractive apt-get remove -y "\$ANTIGO" || true\n/'
)
# Só no Linux (as permissões do Git Bash no Windows não são as do Linux):
if [ "$(uname -s)" = "Linux" ]; then
    MUTACOES+=('backup_aberto|FALHA: backup só para o root (700)|s/    chmod 700 "\$RAIZ\/var\/backups\/\$NOVO-troca" "\$BACKUP"\n/    chmod 755 "\$RAIZ\/var\/backups\/\$NOVO-troca" "\$BACKUP"\n/')
fi

PEGOU=0
ESCAPOU=0
ERRO=0
for m in "${MUTACOES[@]}"; do
    nome="${m%%|*}"
    resto="${m#*|}"
    esperado="${resto%%|*}"
    codigo="${resto#*|}"
    copia="$TMP/instalar-linux-$nome.sh"
    cp "$ORIGINAL" "$copia"
    if ! F5_COD="$codigo" perl -0777 -i -pe 'my $n = eval $ENV{F5_COD}; die "não plantou\n" unless $n;' -- "$copia"; then
        printf 'ERRO     %s: não consegui plantar a mutação\n' "$nome"
        ERRO=$((ERRO + 1))
        continue
    fi
    F5_SCRIPT="$copia" bash "$TESTE" > "$TMP/$nome.log" 2>&1
    rc=$?
    if [ "$rc" -ne 0 ] && grep -qF "$esperado" "$TMP/$nome.log"; then
        printf 'PEGOU    %s (%s)\n' "$nome" "${esperado#FALHA: }"
        PEGOU=$((PEGOU + 1))
    else
        printf 'ESCAPOU  %s: esperava "%s" (saída %s)\n' "$nome" "$esperado" "$rc"
        grep -E "FALHA|Resultado" "$TMP/$nome.log" | head -5 | sed 's/^/         /'
        ESCAPOU=$((ESCAPOU + 1))
    fi
done
printf '\nInstalador Linux: pegou %d, escapou %d, erro %d.\n' "$PEGOU" "$ESCAPOU" "$ERRO"
if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
    echo "::notice title=Mutações do instalador Linux::Pegou: $PEGOU. Escapou: $ESCAPOU. Erro: $ERRO."
fi
[ "$ESCAPOU" -eq 0 ] && [ "$ERRO" -eq 0 ]
