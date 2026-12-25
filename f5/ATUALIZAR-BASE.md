# Trazer uma versão nova do RustDesk para o F5AcessoRemoto

A base hoje é a tag **1.5.5** (branch `f5/1.5.5`; a `f5/1.4.9` ficou congelada). Este guia diz como trazer uma tag nova,
o que costuma quebrar e o que mudou de segurança depois da 1.4.9. Ele é o passo a passo completo do resumo do `CLAUDE.md`.

## 1. Segurança: por que vale subir

Conferido em 24/12/2026:

- **Não há aviso de segurança publicado.** A lista de avisos dos repositórios `rustdesk/rustdesk` e
  `rustdesk/hbb_common` está vazia; conferi pela API pública do GitHub, os *security advisories* publicados.
- **As notas das versões 1.5.0 a 1.5.5 trazem correções de segurança.** Estas atingem o F5AcessoRemoto na 1.4.9:

| Versão | Correção (link oficial) | Atinge o F5? | Gravidade para nós |
|---|---|---|---|
| 1.5.3 | [Fix/windows ipc server auth #16755](https://github.com/rustdesk/rustdesk/pull/16755): no Windows, outro usuário da máquina podia criar instâncias do pipe do programa, receber conexões dele, capturar dados da IPC ou forjar respostas de configuração. | sim, Windows | **alta** em máquina com mais de um usuário; baixa em máquina de um usuário só |
| 1.5.4 | [Fix/unix ipc auth #17235](https://github.com/rustdesk/rustdesk/pull/17235): a mesma coisa no Linux e no macOS (credencial do processo do outro lado da IPC). | sim, Linux e macOS | alta quando houver frota Linux/Mac |
| 1.5.4 | [subscribe clipboard services ... only after authorization #17065](https://github.com/rustdesk/rustdesk/pull/17065): mexer nas permissões da janela de aceitar, antes de aceitar, já ligava a área de transferência para quem ainda não foi autorizado. | sim, no modo "aceitar" | média |
| 1.5.1 | [auto-login types the OS password only at the logon or lock screen #16520](https://github.com/rustdesk/rustdesk/pull/16520): com "Auto Login" e senha do sistema salva no cliente, a senha podia ser digitada fora da tela de login, num programa aberto. | sim, no lado do técnico | média; até subir, **não usar Auto Login com senha do sistema salva** |
| 1.5.0 | [temporary password: rotate when a peer is let in, not when it leaves #16080](https://github.com/rustdesk/rustdesk/pull/16080): na 1.4.9 a senha de uso único continua valendo durante a sessão inteira (horas). | sim, quando se usa a senha de uso único | baixa (o padrão da F5 é a senha permanente) |
| 1.5.5 | [authenticate the portable service IPC server before sending its token #17455](https://github.com/rustdesk/rustdesk/pull/17455): modo portátil (sem instalar) do Windows. | pouco (a F5 instala) | baixa |

**Feito:** a base subiu para a 1.5.5 em 24/12/2026 (branch `f5/1.5.5`). A correção da IPC do Windows era a mais
importante para a frota.

## 2. Passo a passo

1. **Branch nova a partir da tag:** `git fetch --tags upstream` e `git checkout -b f5/<nova> <nova>`.
2. **Traga da branch anterior:**
   - `f5/`, `.github/workflows/f5-*.yml` e o `CLAUDE.md`;
   - as linhas da F5 no `.gitignore` e no `.gitattributes`.

   Apague os outros workflows.
3. **Workflows:** compare os `f5-*.yml` com os jobs da `.github/workflows/flutter-build.yml` da tag nova: Rust, Flutter,
   LLVM, vcpkg, runners e actions fixadas por commit. Confira também se o runner ainda existe no GitHub: o `macos-14`,
   por exemplo, foi aposentado e é recusado. No `f5-verificar.yml`, troque a branch do push e a versão do Dart, que é
   a do Flutter novo.
   Olhe também a mesma `flutter-build.yml` na `master` do RustDesk: conserto só de CI (como o `llvm` do macOS, na 1.5.5)
   costuma chegar lá antes da tag seguinte.
4. **`f5/marca.sh`:** troque a versão conferida (`version = "<versão>"`). Os links do código-fonte (`LICENCA_URL`,
   `FONTE_COMMIT_URL`) já saem do commit que está sendo marcado.
5. **Rode o `marca.sh` numa cópia limpa da tag nova** (`git worktree add`, nunca na pasta em que você edita). Ele para
   no primeiro trecho que não acha.
   - Para ver todos os que quebraram de uma vez, use uma cópia do `marca.sh` em que `falha()` faz `return 0` em vez de
     `exit 1`. Só para olhar: nunca para o build.
   - Cada trecho que não achou o alvo é um ponto que mudou no RustDesk: leia o código novo e reescreva a troca, sem
     afrouxar a conferência.
6. **Rode o `bash f5/verificar.sh --na-copia`** na cópia. Ele mostra:
   - texto novo com "RustDesk" ou `rustdesk.com` que o usuário vê: corrija pelo `marca.sh` ou ponha em
     `f5/verificar-excecoes.txt`, com o motivo;
   - exceção que não acha mais nada: tire da lista;
   - os pontos dos links e do registro do `rustdesk://` que mudaram.
7. **Rode o `bash f5/testes/mutacoes.sh`** (num commit fechado). Ele prova que a verificação ainda pega erro.
8. **Commit, push e o workflow `F5 - Verificar a marca` verde.** Só então os builds, um de cada vez, na ordem Windows,
   Linux e macOS: avance a branch do build (`f5/build-windows`, `f5/build-linux`, `f5/build-macos`) até o commit verde,
   só para a frente (`git push origin <commit>:refs/heads/f5/build-windows`, nunca `--force`). Também dá para disparar
   pela aba Actions.

## 3. O que quebrou na 1.5.5 (24/12/2026)

O ensaio de 24/12 (de madrugada, com o `marca.sh` da época) previu 4 trocas quebradas. Na subida de verdade foram
**5 de 117**, mais a conferência de "já aplicado" do português. O ensaio errou num ponto: o `get_after_install` não mudou
de arquivo, só o comando dentro dele.

| Troca | O que mudou na 1.5.5 | O que foi feito |
|---|---|---|
| bandeja sem "Parar serviço" (`src/tray.rs`) | `keys::OPTION_HIDE_STOP_SERVICE` em vez de `hbb_common::config::keys::...` | trecho original ajustado |
| links: marca do terminal admin (`flutter/lib/common.dart`) | o `handleUriLink` ganhou `var loginMethod = '';` (pedir aprovação, #16784) | trecho original ajustado; o teste dos links ganhou o `loginMethod` |
| registro do `rustdesk://` (`get_after_install`, `src/platform/windows.rs`) | o caminho do programa vai escapado para o cmd (`{nested_exe}`, `escape_nested_cmd_ampersands`) e entrou a regra de firewall de entrada | trecho reancorado; o registro da F5 usa o mesmo escape |
| MSI: busca e ação do `rustdesk://` (`Regs.wxs`) | depois do `</DirectoryRef>` vem um `<StandardDirectory>` novo | reancorado |
| PAM do Linux (`res/pam.d/rustdesk.debian`) | saiu com o modo headless (#15866) | `derivar` tirado |
| (conferência de "já aplicado" das traduções) | `src/lang/ptbr.rs` virou `pt_BR.rs` | nome trocado; o `marca.sh` para se o arquivo sumir |

**Textos novos com "RustDesk": 28.** Um foi trocado (a mensagem de erro do `--service-control` do Windows, em
`flutter/windows/runner/service_control.h`); os outros viraram exceção com o motivo (testes, chaves de tradução que o
técnico traduz do lado dele, o contexto da assinatura da atualização, código que só entra com a feature `drm`). **Não
troque** o `b"RustDesk update metadata v1\n"` de `src/update_metadata.rs`: é o contexto da assinatura.

**Exceções que deixaram de achar alguma coisa: 8** (o framework de plugins saiu; a atualização do macOS, o `is_public` e
dois testes da IPC mudaram). Saíram da lista.

## 4. O que olhar em toda base nova (além do que o `marca.sh` acusa)

O `marca.sh` só acusa o que ele já troca. O que a base nova **liga sozinha ou manda para fora** não aparece nele. Na 1.5.5
apareceram três, e cada um virou troca e regra da verificação:

- **Atualização por outro caminho.** A 1.5.x tem um atualizador do macOS que roda como root (`start_auto_update_macos`, em
  `src/updater.rs`) e busca metadados assinados no GitHub do RustDesk (`src/updater/artifact.rs`). Procure toda função que
  chama `do_check_software_update`, que baixa algo ou que roda `update_me`/`update_to_verified`.
- **Conexão que fala com terceiros.** O WebRTC da 1.5.x usa servidores STUN públicos (`DEFAULT_ICE_SERVERS`, em
  `libs/hbb_common/src/webrtc.rs`), e quem recebe a conexão respondia sem olhar a opção. Procure `stun:`, `turn:`, domínios
  fixos e opções `enable-*` novas (o `option2bool` liga as `enable-*` quando estão vazias).
- **Componente novo como root.** O Linux da 1.5.x traz a `libdrmtap` (captura DRM/KMS), carregada pelo serviço root a partir
  de `/usr/lib/rustdesk/` (caminho fixo no código). O build da F5 usa `--no-drm`.

Comandos úteis, rodados na tag nova:

```bash
git diff <anterior> <nova> -- src libs/hbb_common flutter/lib | grep -E '^\+' | grep -oE 'https?://[A-Za-z0-9._/-]+' | sort | uniq -c
git diff <anterior> <nova> --stat -- src/updater* src/update_metadata* src/platform/*/verified_update*
grep -rn 'stun:\|turn:' libs/hbb_common/src src
```

## 5. Detalhes que atrapalham

- **Fim de linha no Windows.** No Git Bash, com `core.autocrlf=true`, os `.md`, `.txt`, `.yml`, `.dart` e `.ps1` da cópia de
  trabalho ficam com CRLF (os `.sh` não, pelo `.gitattributes`). Uma edição com `perl` que procura `\n` não casa. Converta para
  LF antes (`perl -pi -e 's/\r$//'`): o git guarda LF do mesmo jeito.
- **Workflows sem cache.** Os builds não usam cache nenhum (regra 6). O `f5-bridge.yml` só gera a ponte do Flutter 3.44 quando
  o build pede (`ponte-3-44: true`, só o macOS arm64).
- **A verificação olha o commit.** O `verificar.sh` confere os workflows e o código do commit da cópia; para testar uma
  mudança de workflow, faça o commit antes.
- **Builds da 1.5.5 que falharam só no CI** (sem nada no código):
  - Linux: o container (Ubuntu 18.04) não tem locale, e o Python 3.6 não grava o acento do fabricante no `control` do
    `.deb`. O script do container roda com `LC_ALL=C.UTF-8`.
  - Linux: o `appimage-builder` roda como root e deixa a pasta `appimage/` e o `.AppImage` do root. O passo seguinte
    devolve os dois ao runner (`chown`) antes de copiar.
  - macOS Intel: o `llvm` do Homebrew não tem pacote pronto para Intel, e o `brew install llvm` compila o LLVM até o
    runner cair. O build não instala o `llvm` (o bindgen usa a libclang do Xcode), como a master do RustDesk.
  - macOS arm64: o GitHub avisa falta de capacidade, e o job fica sem máquina e é cancelado. É só tentar de novo mais
    tarde.

## 6. Depois do build

Compare com o build anterior, só lendo os arquivos e sem executar nada: nome, versão, propriedades, `SHA256SUMS` e a
lista de arquivos do pacote. Depois, teste na Bancada antes de distribuir.
