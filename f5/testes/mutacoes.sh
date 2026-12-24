#!/usr/bin/env bash
# f5/testes/mutacoes.sh: prova que o f5/verificar.sh pega erro.
#
# Para cada regra, planta um defeito numa cópia descartável (um worktree temporário, criado a
# partir do commit atual), roda o verificar.sh nela e confere que ele FALHA na regra certa.
# Não mexe na pasta de onde foi chamado: rode num commit já fechado.
#     bash f5/testes/mutacoes.sh            (todas)
#     bash f5/testes/mutacoes.sh m3_ m4_    (só as que começam com esses nomes)
# As que dependem de uma ferramenta que falta (dart, shellcheck, PowerShell, rustfmt, python3)
# saem como "não testada aqui"; com F5_EXIGIR_TUDO=1 (o workflow usa assim) elas são obrigatórias.
# shellcheck disable=SC2016 # nas mutações, os $ são do perl ou do texto plantado, não do bash
set -uo pipefail

RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BASE="$(git -C "$RAIZ" rev-parse HEAD)"
EXIGIR="${F5_EXIGIR_TUDO:-0}"
FILTROS=("$@")

TMP="$(mktemp -d)"
COPIA="$TMP/copia"
limpar() {
    git -C "$RAIZ/libs/hbb_common" worktree remove --force "$COPIA/libs/hbb_common" >/dev/null 2>&1 || true
    git -C "$RAIZ/libs/hbb_common" worktree prune >/dev/null 2>&1 || true
    git -C "$RAIZ" worktree remove --force "$COPIA" >/dev/null 2>&1 || true
    git -C "$RAIZ" worktree prune >/dev/null 2>&1 || true
    rm -rf "$TMP"
}
trap limpar EXIT

echo "Mutações sobre $(git -C "$RAIZ" rev-parse --short HEAD), numa cópia em $COPIA"
git -C "$RAIZ" worktree add -q --detach "$COPIA" "$BASE" || exit 2
# O submódulo da cópia é um worktree do próprio repositório do submódulo, no commit que o
# repositório principal registra. Assim não precisa de rede nem de histórico completo (o checkout
# do GitHub Actions é raso, e o "submodule update --reference" recusa repositório raso).
SUB_COMMIT="$(git -C "$RAIZ" rev-parse "$BASE:libs/hbb_common")" || exit 2
rmdir "$COPIA/libs/hbb_common" 2>/dev/null || true
git -C "$RAIZ/libs/hbb_common" worktree add -q --detach "$COPIA/libs/hbb_common" "$SUB_COMMIT" || exit 2

# Ferramentas (as mesmas que o verificar.sh procura).
tem_ferramenta() {
    case "$1" in
        "") return 0 ;;
        dart) [ -n "${F5_DART:-}" ] || command -v dart >/dev/null 2>&1 ;;
        shellcheck) [ -n "${F5_SHELLCHECK:-}" ] || command -v shellcheck >/dev/null 2>&1 ;;
        powershell) command -v pwsh >/dev/null 2>&1 || command -v powershell.exe >/dev/null 2>&1 ;;
        rustfmt) command -v rustfmt >/dev/null 2>&1 ;;
        python3) command -v python3 >/dev/null 2>&1 && python3 -c 'import sys' >/dev/null 2>&1 ;;
    esac
}

repor() {
    git -C "$COPIA" checkout -q -f --detach "$BASE"
    git -C "$COPIA" clean -q -fdx -e libs/hbb_common
    git -C "$COPIA/libs/hbb_common" checkout -q -f -- .
    git -C "$COPIA/libs/hbb_common" clean -q -fdx
}
# Mutação no código do RustDesk ou nos workflows: vira um commit local da cópia (nunca enviado),
# para a cópia continuar "limpa" e a falha aparecer na regra certa.
fechar() {
    git add -A . && git -c user.name=mutacao -c user.email=mutacao@example.invalid commit -q -m "mutação"
}
# perl -i com conferência: a substituição tem que acontecer, senão a mutação é inválida.
trocar_em() { # arquivo, código perl (s/.../.../)
    F5_COD="$2" perl -0777 -i -pe 'my $n = eval $ENV{F5_COD}; die "não plantou\n" unless $n;' -- "$1"
}

# ---------------------------------------------------------------------------------------------
# As mutações. Cada função roda dentro da cópia.
m1_alvo_sumiu() { trocar_em flutter/windows/CMakeLists.txt 's/set\(BINARY_NAME "rustdesk"\)/set(BINARY_NAME "rustdesk2")/' && fechar; }
m1_nao_idempotente() { printf '\necho "# $(date +%%s%%N)" >> "res/$NOME_MIN.service"\n' >> f5/marca.sh; }
m1_ja_aplicada() { bash f5/marca.sh > /dev/null; }
m2_traducao() { trocar_em src/lang/pt_BR.rs 's/^(\s*\("Website", "Website"\),)/$1\n        ("f5_mutacao", "veja https:\/\/rustdesk.com\/x"),/m' && fechar; }
m2_texto_dart() { printf "\nfinal kF5Mutacao = 'Baixe o RustDesk';\n" >> flutter/lib/desktop/pages/desktop_home_page.dart && fechar; }
m2_pacote() { trocar_em f5/marca.sh 's/(VALUE \\"ProductName\\", \\")\$NOME(\\")/$1RustDesk$2/'; }
m2_excecao_sem_uso() { echo "src/common.rs | um texto que não existe em lugar nenhum | mutação" >> f5/verificar-excecoes.txt; }
m2_doc_link() { trocar_em f5/marca.sh 's/^INSTALAR_X11="\$FONTE_URL\/blob\/\$COMMIT\/f5\/INSTALAR\.md#x11-e-wayland"/INSTALAR_X11="https:\/\/rustdesk.com\/docs\/en\/client\/linux\/#x11-required"/m'; }
m2_licenca_privacidade() { trocar_em f5/marca.sh 's/instalar_arquivo "MSI: a tela de licença é a AGPL-3\.0 \(sem a política de privacidade do RustDesk\)" "\$F5_RTF" \\\n    res\/msi\/Package\/License\.rtf substitui\n//'; }
m2_licenca_nomes() { trocar_em f5/marca.sh 's/trocar "MSI: o preprocess\.py não troca nomes na licença da F5" res\/msi\/preprocess\.py \\\n/: "MSI: o preprocess.py não troca nomes na licença da F5" res\/msi\/preprocess.py \\\n/'; }
m3_servidor() { trocar_em f5/marca.sh 's/^SERVIDOR="remoto\.f5solucoesemti\.com"/SERVIDOR="remoto.example.invalid"/m'; }
m3_chave() { trocar_em f5/marca.sh 's/^CHAVE_PUBLICA="[^"]*"/CHAVE_PUBLICA="QUJDREVGR0hJSktMTU5PUFFSU1RVVldYWVphYmNkZWY="/m'; }
m3_api() { trocar_em f5/marca.sh 's/^API="https:\/\/remoto\.f5solucoesemti\.com"/API="https:\/\/api.example.invalid"/m'; }
m3_atualizacao() { trocar_em f5/marca.sh 's/(pelo RustDesk oficial\)\.\n)    return;\x27/$1    let _ = 0;\x27/'; }
m3_relay() { trocar_em src/rendezvous_mediator.rs 's/relay_server = provided_by_rendezvous_server;/relay_server = "relay.example.invalid:21117".to_owned();/' && fechar; }
m3_atualiza_macos() { trocar_em f5/marca.sh 's/(trocaria o cliente da F5 pelo RustDesk oficial\)\.\n)    return;\x27/$1    let _ = 0;\x27/'; }
m3_metadados() { trocar_em f5/marca.sh 's/    return Err\(hbb_common::anyhow::anyhow!\("F5AcessoRemoto: atualização desligada"\)\);/    let _ = 0;/'; }
m3_webrtc_oferece() { trocar_em f5/marca.sh 's/(sem WebRTC \(o ICE falaria com servidores STUN de fora\)\.\n)    false\n/$1    true\n/'; }
m3_webrtc_responde() { trocar_em f5/marca.sh 's/        let webrtc_viable = false\n/        let webrtc_viable = true\n/'; }
m3_webrtc_opcao() { trocar_em f5/marca.sh 's/if \(false && !incomingOnly\) \.\.\.webrtcOptions/if (true \&\& !incomingOnly) ...webrtcOptions/'; }
m3_webrtc_outro_ponto() { trocar_em src/rendezvous_mediator.rs 's/(    async fn spawn_webrtc_answerer\()/    #[allow(dead_code)]\n    fn f5_mutacao() -> bool {\n        let webrtc_viable = true;\n        webrtc_viable\n    }\n\n$1/' && fechar; }
m4_dart_ponto() { trocar_em f5/marca.sh 's/    if \(f5IsUriLink\(url\) &&/    if (url.startsWith(bind.mainUriPrefixSync()) &&/'; }
m4_rust_ponto() { trocar_em f5/marca.sh 's/crate::common::f5_is_uni_link\(&args\[0\]\)/args[0].starts_with(&crate::get_uri_prefix())/'; }
m4_toma_link() { trocar_em f5/marca.sh 's/if f5_link_rustdesk_e_nosso\(\) == Some\(false\) \{/if false {/'; }
m4_apaga_link() { trocar_em f5/marca.sh 's/if f5_link_rustdesk_e_nosso\(\) != Some\(true\) \{/if f5_link_rustdesk_e_nosso() == Some(false) {/'; }
m4_msi() { trocar_em f5/marca.sh 's/ Permanent="yes" Condition="NOT F5_LINK_RUSTDESK OR F5_LINK_RUSTDESK ~&gt;&lt; &quot;\\\$\(var\.Product\)\.exe&quot;"//'; }
m4_link_servidor() { trocar_em f5/marca.sh 's/  if \(id != null && \(id\.contains/  if (false && (id.contains/'; }
m4_link_admin() { trocar_em f5/marca.sh 's/\n        f5TerminalAdmin = true;\n/\n        setEnvTerminalAdmin();\n        f5TerminalAdmin = true;\n/'; }
m4_digitado_rust() { trocar_em f5/marca.sh 's/        if other_server\.is_some\(\) \{\n            bail!/        if other_server.is_none() {\n            bail!/'; }
m4_digitado_dart() { trocar_em f5/marca.sh 's/  if \(id\.contains\(\x27\@\x27\) \|\| id\.toLowerCase\(\)\.contains\(\x27%40\x27\)\) \{\n    showToast/  if (false) {\n    showToast/'; }
m4_config_por_link() {
    trocar_em flutter/lib/common.dart 's/(\} else if \(uri\.authority == "config"\) \{\s*)if \(isAndroid \|\| isIOS\) \{/$1if (true) {/' \
        && trocar_em flutter/lib/common.dart 's/if \(!allowDeepLinkServerSettings\) \{/if (false) {/' && fechar
}
m5_bash() { printf 'if [ x\n' > f5/quebrado.sh; }
m5_shellcheck() { printf '#!/usr/bin/env bash\nrm -rf $1/tmp\n' > f5/aviso.sh; }
m5_ps1() { printf '\nif ($x {\n' >> f5/trocar-para-f5.ps1; }
m5_dart() { trocar_em f5/marca.sh 's/^              if \(false\)$/              if (false/m'; }
m5_rust() { trocar_em f5/marca.sh 's/(o público do RustDesk\.\n    false\n)\}/$1}}/'; }
# Os dados plantados abaixo são montados na hora, para o texto deste script não ser ele mesmo um
# IP, um token ou um caminho de usuário (a regra 6 olha este arquivo também).
m6_ip() { echo "servidor interno: 10.20.30.$((40))" > f5/notas.txt; }
m6_token() { echo "token: ghp_$(printf 'A%.0s' $(seq 36))" > f5/notas.txt; }
m6_caminho() { printf 'backup em C:\\%s\\fulano\\Desktop\n' Users > f5/notas.txt; }
m6_arquivo() { echo "X=1" > f5/servidor.env; }
m6_workflow() { trocar_em .github/workflows/f5-windows.yml 's/^  contents: read(\r?)$/  contents: write$1/m' && fechar; }
m6_action() { trocar_em .github/workflows/f5-bridge.yml 's/actions\/checkout@[0-9a-f]{40}/actions\/checkout\@v4/' && fechar; }
m6_credencial() { trocar_em .github/workflows/f5-windows.yml 's/\n          persist-credentials: false\r?\n/\n/' && fechar; }
m6_cache_vcpkg() { trocar_em .github/workflows/f5-windows.yml 's/doNotCache: true/doNotCache: false/' && fechar; }
m6_cache_rust() { trocar_em .github/workflows/f5-windows.yml 's/(      - name: Install Rust toolchain\r?\n)/      - uses: Swatinem\/rust-cache@e18b497796c12c097a38f9edb9d0641fb99eee32 # v2\n\n$1/' && fechar; }
m6_download() { trocar_em .github/workflows/f5-windows.yml 's/if \(\$shaIdd -ne \$f5ShaIdd\)/if (\$shaIdd -ne \$shaIdd)/' && fechar; }
m6_pip_git() { trocar_em .github/workflows/f5-linux.yml 's/appimage-builder\.git\@[0-9a-f]{40}/appimage-builder.git/' && fechar; }
m6_linux_drm() { trocar_em .github/workflows/f5-linux.yml 's/python3 \.\/build\.py --flutter --skip-cargo --no-drm/python3 .\/build.py --flutter --skip-cargo/' && fechar; }
m6_linux_download() { trocar_em .github/workflows/f5-linux.yml 's/\n[^\n]*FLUTTER_SHA256:\?[^\n]*sha256sum -c - \|\| exit 1\r?\n/\n/' && fechar; }
m6_mac_download() { trocar_em .github/workflows/f5-macos.yml 's/\n[^\n]*\| shasum -a 256 -c -\r?\n/\n/' && fechar; }
m6_gatilho_pr() { trocar_em .github/workflows/f5-windows.yml 's/^on:\r?\n/on:\n  pull_request_target:\n/m' && fechar; }
m6_gatilho_branch() { trocar_em .github/workflows/f5-linux.yml 's/branches: \["f5\/build-linux"\]/branches: ["f5\/build-linux", "f5\/*"]/' && fechar; }
m7_sobre_ramo() { trocar_em f5/marca.sh 's{^FONTE_COMMIT_URL="\$FONTE_URL/tree/\$COMMIT"$}{FONTE_COMMIT_URL="\$FONTE_URL"}m'; }
m7_leiame_fora() { trocar_em .github/workflows/f5-windows.yml 's/\n            SignOutput\/LEIA-ME-[^\n]*//' && fechar; }
m8_janela_servidor() { trocar_em f5/marca.sh 's/        let no_server = no_server \|\| crate::platform::is_installed\(\);\n//'; }
m8_janela_outro_ponto() { printf '\n#[allow(dead_code)]\nfn f5_mutacao() {\n    crate::start_server(false, false);\n}\n' >> src/core_main.rs && fechar; }
m8_status() { trocar_em f5/marca.sh 's/            status_num: -2,\x27/            status_num: -1,\x27/'; }
m8_mensagem() { trocar_em f5/marca.sh 's/O acesso remoto está desligado\. A F5 liga quando for atender\./Pronto./'; }
m8_bandeja_pipe() { trocar_em f5/marca.sh 's/if crate::platform::is_self_service_running\(\) \|\| pipe_recente \{/if crate::platform::is_self_service_running() \&\& pipe_recente {/'; }
m8_bandeja_sem_vigia() { trocar_em f5/marca.sh 's/    std::thread::spawn\(f5_vigia_servico\);\x27/    let _ = f5_vigia_servico;\x27/'; }
m8_bandeja_nao_volta() { trocar_em f5/marca.sh 's/run_exe_in_cur_session\(&exe, vec!\["--tray"\], true\)/run_exe_in_cur_session(\&exe, vec!["--cm"], true)/'; }
m8_server_manual() { trocar_em f5/marca.sh 's/if crate::platform::is_installed\(\) && !crate::platform::is_root\(\) \{\n                log::warn!\("F5AcessoRemoto: --server fora/if false \&\& crate::platform::is_installed() {\n                log::warn!("F5AcessoRemoto: --server fora/'; }
m9_dacl_todos() { trocar_em f5/marca.sh 's/O:SYD:P\(A;;GA;;;SY\)\(A;;GA;;;BA\)/O:SYD:P(A;;GA;;;SY)(A;;GA;;;BA)(A;;GA;;;WD)/'; }
m9_impostor() { trocar_em f5/marca.sh 's/            if let Err\(err\) = conferir\(h\) \{/            if let Err(err) = Ok::<(), hbb_common::anyhow::Error>(()) {/'; }
m9_dono() { trocar_em f5/marca.sh 's/if sid\(dono\)\? != SID_SYSTEM \{/if sid(dono)?.is_empty() {/'; }
m9_nao_fecha() { trocar_em f5/marca.sh 's/\} else if let Some\(h\) = alca\.take\(\) \{/} else if let Some(h) = alca.clone() {/'; }
m9_sem_chamada() { trocar_em f5/marca.sh 's/            super::f5_sessao::atualizar\(\);\n        \}\x27/            let _ = 0;\n        }\x27/'; }
m9_nome() { trocar_em f5/marca.sh 's/w!\("Global\\\\F5AcessoRemoto-sessao"\)/w!("Local\\\\F5AcessoRemoto-sessao")/'; }

#            nome                 regra  ferramenta  o que planta
MUTACOES=(
    "m1_alvo_sumiu|1||um trecho que o marca.sh troca some do código"
    "m1_nao_idempotente|1||o marca.sh muda um arquivo toda vez que roda"
    "m1_ja_aplicada|1||a cópia já estava com a marca (não está limpa)"
    "m2_traducao|2||uma tradução com link do rustdesk.com"
    "m2_texto_dart|2||um texto \"RustDesk\" novo na interface"
    "m2_pacote|2||o ProductName do .exe continua RustDesk"
    "m2_excecao_sem_uso|2||uma exceção que não acha nada"
    "m2_doc_link|2||a ajuda do Linux volta para a documentação do RustDesk"
    "m2_licenca_privacidade|2||o MSI volta a mostrar a política de privacidade do RustDesk"
    "m2_licenca_nomes|2||o preprocess.py volta a trocar nomes na licença da F5"
    "m3_servidor|3||o marca.sh põe outro servidor"
    "m3_chave|3||o marca.sh põe outra chave pública"
    "m3_api|3||o marca.sh põe outra API"
    "m3_atualizacao|3||o atualizador automático volta a rodar"
    "m3_relay|3||um relay fixo no código"
    "m3_atualiza_macos|3||o atualizador do macOS (root) volta a rodar"
    "m3_metadados|3||a atualização volta a buscar os metadados no GitHub do RustDesk"
    "m3_webrtc_oferece|3||quem conecta volta a oferecer WebRTC"
    "m3_webrtc_responde|3||quem recebe a conexão volta a responder WebRTC"
    "m3_webrtc_opcao|3||a opção do WebRTC volta às Configurações"
    "m3_webrtc_outro_ponto|3||um segundo ponto decide responder WebRTC"
    "m4_dart_ponto|4||o model.dart volta a aceitar só o esquema próprio"
    "m4_rust_ponto|4||o core_main.rs volta a aceitar só o esquema próprio"
    "m4_toma_link|4||o instalador registra o rustdesk:// mesmo sendo de outro programa"
    "m4_apaga_link|4||a desinstalação apaga o rustdesk:// sem ser nosso"
    "m4_msi|4||o MSI registra o rustdesk:// sem condição"
    "m4_link_servidor|4||um link com <ID>@<outro servidor> volta a abrir"
    "m4_link_admin|4|dart|um link recusado deixa o terminal admin ligado"
    "m4_digitado_rust|4||uma conexão com <ID>@<servidor> volta a usar outro servidor"
    "m4_digitado_dart|4||a tela de conexão abre um <ID>@<servidor> sem avisar"
    "m4_config_por_link|4|dart|um link config/ troca o servidor no desktop"
    "m5_bash|5||um .sh com erro de sintaxe no f5/"
    "m5_shellcheck|5|shellcheck|um .sh com variável sem aspas no f5/"
    "m5_ps1|5|powershell|o .ps1 com erro de sintaxe"
    "m5_dart|5|dart|o marca.sh gera Dart inválido"
    "m5_rust|5|rustfmt|o marca.sh gera Rust inválido"
    "m6_ip|6||um IP interno num arquivo do f5/"
    "m6_token|6||um token do GitHub num arquivo do f5/"
    "m6_caminho|6||um caminho de usuário do Windows no f5/"
    "m6_arquivo|6||um arquivo .env no f5/"
    "m6_workflow|6||um workflow com permissão de escrita"
    "m6_action|6||uma action sem commit fixado"
    "m6_credencial|6||um checkout de build deixa o token no .git/config"
    "m6_cache_vcpkg|6||o build do Windows volta a usar o cache do vcpkg"
    "m6_cache_rust|6||o build do Windows volta a usar o cache do Rust"
    "m6_download|6||um zip baixado no build sem conferir o SHA-256"
    "m6_pip_git|6||o pip instala de um repositório git sem commit fixo"
    "m6_linux_drm|6||o build do Linux volta a ter a captura DRM (libdrmtap como root)"
    "m6_linux_download|6||o Flutter do Linux é baixado sem conferir o SHA-256"
    "m6_mac_download|6||o NASM do macOS é baixado sem conferir o SHA-256"
    "m6_gatilho_pr|6||um build com gatilho de pull_request_target"
    "m6_gatilho_branch|6||o build do Linux dispara por push em qualquer branch f5/*"
    "m7_sobre_ramo|7||o Sobre aponta para o repositório, não para o commit"
    "m7_leiame_fora|7||o build do Windows não põe o LEIA-ME no artefato"
    "m8_janela_servidor|8||a janela do programa instalado volta a virar servidor"
    "m8_janela_outro_ponto|8||um segundo ponto da janela chama start_server"
    "m8_status|8||sem o serviço, o status volta a ser o -1 de sempre"
    "m8_mensagem|8||a janela não diz que o acesso remoto está desligado"
    "m8_bandeja_pipe|8||a bandeja sai por uma falha rápida do pipe"
    "m8_bandeja_sem_vigia|8||a bandeja não vigia o serviço"
    "m8_bandeja_nao_volta|8||o --server não abre a bandeja de volta"
    "m8_server_manual|8||um --server aberto à mão volta a virar servidor"
    "m9_dacl_todos|9||o evento deixa qualquer um abrir"
    "m9_impostor|9||um evento que já existia e não é nosso é usado"
    "m9_dono|9||o evento de outro dono passa como nosso"
    "m9_nao_fecha|9||o evento continua depois da última conexão sair"
    "m9_sem_chamada|9||a entrada e a saída de conexão não atualizam o evento"
    "m9_nome|9||o evento sai com outro nome (fora do contrato)"
)

PEGOU=0
ESCAPOU=0
NAO_TESTADA=0
ERRO=0
RESUMO=()
for item in "${MUTACOES[@]}"; do
    IFS='|' read -r nome regra precisa desc <<< "$item"
    if [ "${#FILTROS[@]}" -gt 0 ]; then
        casou=0
        for f in "${FILTROS[@]}"; do [[ "$nome" == "$f"* ]] && casou=1; done
        [ "$casou" = 1 ] || continue
    fi
    if ! tem_ferramenta "$precisa"; then
        if [ "$EXIGIR" = "1" ]; then
            RESUMO+=("ERRO        $nome (regra $regra): falta $precisa")
            ERRO=$((ERRO + 1))
        else
            RESUMO+=("NÃO TESTADA $nome (regra $regra): falta $precisa aqui")
            NAO_TESTADA=$((NAO_TESTADA + 1))
        fi
        continue
    fi
    repor
    if ! (cd "$COPIA" && "$nome") > "$TMP/plantar.log" 2>&1; then
        RESUMO+=("ERRO        $nome (regra $regra): não consegui plantar: $(tail -1 "$TMP/plantar.log")")
        ERRO=$((ERRO + 1))
        continue
    fi
    (cd "$COPIA" && bash f5/verificar.sh --na-copia) > "$TMP/$nome.log" 2>&1
    rc=$?
    regras_falhas="$(sed -n 's/^  - regra \([0-9]\):.*/\1/p' "$TMP/$nome.log" | sort -u | tr '\n' ' ')"
    if [ "$rc" -eq 1 ] && grep -q "^  - regra $regra:" "$TMP/$nome.log"; then
        RESUMO+=("PEGOU       $nome (regra $regra): $desc  [falharam: $regras_falhas]")
        PEGOU=$((PEGOU + 1))
    else
        RESUMO+=("ESCAPOU     $nome (regra $regra): $desc  [saída $rc; falharam: ${regras_falhas:-nenhuma}]")
        ESCAPOU=$((ESCAPOU + 1))
        echo "--- log de $nome:"
        grep -E "FALHA|^OK|^FALHOU" "$TMP/$nome.log" | head -10
    fi
    echo "${RESUMO[-1]}"
done

echo ""
echo "== Resumo das mutações"
printf '%s\n' "${RESUMO[@]}"
echo "Pegou: $PEGOU. Escapou: $ESCAPOU. Não testada aqui: $NAO_TESTADA. Erro: $ERRO."
if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
    # O resumo vira uma anotação (::notice), que a API pública mostra sem precisar do log.
    texto="Pegou: $PEGOU. Escapou: $ESCAPOU. Não testada: $NAO_TESTADA. Erro: $ERRO."
    for l in "${RESUMO[@]}"; do texto+=$'\n'"$l"; done
    texto="${texto//'%'/%25}"
    texto="${texto//$'\n'/%0A}"
    echo "::notice title=Mutações::$texto"
fi
[ "$ESCAPOU" -eq 0 ] && [ "$ERRO" -eq 0 ]
