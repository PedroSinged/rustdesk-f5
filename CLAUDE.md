# rustdesk-f5: o cliente F5AcessoRemoto

Fork público do `rustdesk/rustdesk` que gera o **F5AcessoRemoto**: o cliente RustDesk com a marca da
F5 Soluções em TI, já apontado para o servidor da F5 (`remoto.f5solucoesemti.com`). O código do
RustDesk fica como veio da tag; a marca é aplicada no build. Licença AGPL-3.0: o fork é público e
tudo o que muda está no `f5/marca.sh`.

Para entender o código do RustDesk em si, veja o `AGENTS.md` (guia do projeto original).

## Regra principal: tudo passa pelo `f5/marca.sh`

- Nenhuma troca de marca é feita direto no código do RustDesk nem commitada já aplicada. O
  `f5/marca.sh` aplica tudo sobre o código da tag, nos workflows, antes do build.
- Cada troca confere que o trecho original existe e que a troca aconteceu; se não achar, para com
  erro. Nada de `continue-on-error`, `|| true` nem troca silenciosa.
- Rodar de novo tem que dizer "já aplicado", sem quebrar.
- Ícones e logos ficam em `f5/marca/` (ver `f5/marca/LEIA-ME.md`).
- Conferir localmente (Git Bash), numa cópia limpa: `bash f5/marca.sh`, `git diff --stat`, rodar de
  novo, e depois desfazer (`git checkout -- .`, `git -C libs/hbb_common checkout -- .` e apagar os
  arquivos novos que ele cria).

## O que nunca entra

- Senha de qualquer tipo, e nada que force o modo de acesso (senha ou pedir confirmação): quem
  escolhe é o instalador do `sistema_F5`.
- Chave privada (`id_ed25519`, minisign, keystore) ou token. Só a chave **pública** do servidor.
- Desligar o `secure_tcp` (`!key.is_empty()` em `src/client.rs`), trocar a chave que assina o
  `custom.txt`, baixar script ou patch de fora durante o build.
- A atualização fica desligada no código (`check_software_update`, `do_check_software_update`,
  `start_auto_update`, `check_update`): se uma delas voltar a rodar, a frota troca o cliente da F5
  pelo RustDesk oficial.

## Branches, builds e versões

- Uma branch `f5/<versão>` por tag do RustDesk (hoje `f5/1.4.9`). A `master` do fork não é usada.
- Na branch ficam só os workflows `f5-*.yml` (os do RustDesk saem). Todos são só
  `workflow_dispatch`, com `permissions: contents: read`, sem segredo.
- Quem dispara o build é o Pedro, pela aba Actions. Não criar release nem tag.
- Nada no servidor (`ssh`, `scp`), nada no `sistema_F5` nem no `agente-f5`.

### Como subir de versão

1. `git fetch --tags` e `git checkout -b f5/<nova> <nova>` (a partir da tag nova).
2. Traga da branch anterior: `f5/`, `.github/workflows/f5-*.yml`, este `CLAUDE.md` e as linhas da
   F5 no `.gitignore` e no `.gitattributes`. Apague os outros workflows.
3. Compare os workflows `f5-*.yml` com os jobs da `.github/workflows/flutter-build.yml` da tag nova
   (versões de Rust, Flutter, LLVM, vcpkg, actions fixadas) e atualize.
4. Troque a versão conferida no `f5/marca.sh` (`version = "1.4.9"`) e rode-o numa cópia limpa da
   tag nova. Cada trecho que não for achado é um ponto que mudou no RustDesk: leia o código novo e
   ajuste a troca, sem afrouxar a conferência.
5. Rode duas vezes (a segunda tem que dizer "já aplicado") e só então faça o commit e o push.
