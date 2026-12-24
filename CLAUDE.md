# rustdesk-f5: o cliente F5AcessoRemoto

Fork público do `rustdesk/rustdesk` que gera o **F5AcessoRemoto**: o cliente RustDesk com a marca da
F5 Soluções em TI, já apontado para o servidor da F5 (`remoto.f5solucoesemti.com`). O código do
RustDesk fica como veio da tag; a marca é aplicada no build. Licença AGPL-3.0: o fork é público e
tudo o que muda está no `f5/marca.sh`.

Para entender o código do RustDesk em si, veja o `AGENTS.md` (guia do projeto original).

**O repositório é público:** nada de nome de pessoa ou de cliente, ID de máquina, IP interno, caminho
de usuário ou detalhe da rede da F5 no código, nos commits ou nos relatórios.

## Regra principal: tudo passa pelo `f5/marca.sh`

- Nenhuma troca de marca é feita direto no código do RustDesk nem commitada já aplicada. O
  `f5/marca.sh` aplica tudo sobre o código da tag, nos workflows, antes do build.
- Cada troca confere que o trecho original existe e que a troca aconteceu; se não achar, para com
  erro. Nada de `continue-on-error`, `|| true` nem troca silenciosa.
- Rodar de novo tem que dizer "já aplicado", sem quebrar.
- Ícones e logos ficam em `f5/marca/` (ver `f5/marca/LEIA-ME.md`).
- **Nunca rode o `marca.sh` (nem o `verificar.sh`) na pasta em que você edita.** Use uma cópia
  descartável:
  `git worktree add --detach ../verificar HEAD`,
  `git -C ../verificar submodule update --init --reference "$PWD/libs/hbb_common" libs/hbb_common`,
  `cd ../verificar && bash f5/verificar.sh --na-copia`, e no fim `git worktree remove --force ../verificar`.

## Verificação automática (`f5/verificar.sh`)

- Roda o `marca.sh` numa cópia e prova as regras: marca inteira e idempotente; nada de "RustDesk"
  nem `rustdesk.com` no que o usuário vê, fora as exceções de `f5/verificar-excecoes.txt` (cada uma
  com o motivo); servidor, relay, API e chave da F5; atualização desligada; os dois esquemas de link
  (`f5acessoremoto://` e `rustdesk://`) aceitos, e o registro do `rustdesk://` só tomando o que é
  nosso; sintaxe dos scripts do `f5/` (com `shellcheck`); nada de segredo no `f5/` e nos workflows.
- `f5/testes/mutacoes.sh` planta um defeito por regra e confere que a verificação falha na regra
  certa. Teste errado se corrige, nunca se afrouxa.
- O workflow `f5-verificar.yml` roda os dois a cada push da `f5/1.4.9` (não compila nada).
- Uma troca nova no `marca.sh` que mexe em texto, link, servidor ou registro: atualize a regra ou a
  exceção correspondente e rode a verificação.

## O que nunca entra

- Senha de qualquer tipo, e nada que force o modo de acesso (senha ou pedir confirmação): quem
  escolhe é o instalador da F5.
- Chave privada (`id_ed25519`, minisign, keystore) ou token. Só a chave **pública** do servidor.
- Desligar o `secure_tcp` (`!key.is_empty()` em `src/client.rs`), trocar a chave que assina o
  `custom.txt`, baixar script ou patch de fora durante o build.
- A atualização fica desligada no código (`check_software_update`, `do_check_software_update`,
  `start_auto_update`, `check_update`): se uma delas voltar a rodar, a frota troca o cliente da F5
  pelo RustDesk oficial.
- Nada que esconda o programa do antivírus, do módulo do banco ou do usuário: o acesso remoto da F5 é
  sempre visível.

## Branches, builds e versões

- Uma branch `f5/<versão>` por tag do RustDesk (hoje `f5/1.4.9`). A `master` do fork não é usada.
- Na branch ficam só os workflows `f5-*.yml` (os do RustDesk saem), todos com
  `permissions: contents: read`, sem segredo e com as actions fixadas por commit. Os de build são só
  `workflow_dispatch`; o `f5-verificar.yml` roda também no push (só lê e confere).
- Os builds são disparados pelo dono do projeto, pela aba Actions. Não criar release nem tag.
- Nada no servidor (`ssh`, `scp`) e nada nos outros sistemas da F5 (painel, agente).

### Como subir de versão

O passo a passo completo, com o que costuma quebrar, está em `f5/ATUALIZAR-BASE.md`. Em resumo:

1. `git fetch --tags` e `git checkout -b f5/<nova> <nova>` (a partir da tag nova).
2. Traga da branch anterior: `f5/`, `.github/workflows/f5-*.yml`, este `CLAUDE.md` e as linhas da
   F5 no `.gitignore` e no `.gitattributes`. Apague os outros workflows.
3. Compare os workflows `f5-*.yml` com os jobs da `.github/workflows/flutter-build.yml` da tag nova
   (versões de Rust, Flutter, LLVM, vcpkg, actions fixadas) e atualize. No `f5-verificar.yml`, troque
   a branch do push e a versão do Dart (a do Flutter novo).
4. Troque a versão conferida no `f5/marca.sh` (`version = "1.4.9"` e o `LICENCA_URL`, que aponta para
   a branch) e rode-o numa cópia limpa da tag nova. Cada trecho que não for achado é um ponto que
   mudou no RustDesk: leia o código novo e ajuste a troca, sem afrouxar a conferência.
5. Rode o `f5/verificar.sh --na-copia` e o `f5/testes/mutacoes.sh`. Revise o
   `f5/verificar-excecoes.txt`: exceção que não acha mais nada é falha.
6. Só então faça o commit e o push.
