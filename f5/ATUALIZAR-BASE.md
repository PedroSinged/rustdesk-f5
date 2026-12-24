# Trazer uma versão nova do RustDesk para o F5AcessoRemoto

A base hoje é a tag **1.4.9** (branch `f5/1.4.9`). Este guia diz como trazer uma tag nova, o que costuma quebrar e o que
mudou de segurança depois da 1.4.9. Ele é o passo a passo completo do resumo do `CLAUDE.md`.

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

**Recomendação:** subir para a 1.5.5 (ou a seguinte) assim que houver tempo de teste. A correção da IPC do Windows é a
mais importante para a frota.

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
4. **`f5/marca.sh`:** troque a versão conferida (`version = "1.4.9"`) e o `LICENCA_URL`, que aponta para a branch.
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
8. **Commit, push e o workflow `F5 - Verificar a marca` verde.** Só então os builds, na ordem: Windows, depois Linux,
   depois macOS.

## 3. O que quebra: o ensaio com a 1.5.5 (24/12/2026)

O `marca.sh` atual rodou contra a tag 1.5.5, só para olhar, sem commit.

**Trocas que não acharam o alvo: 4 de 113**, fora a conferência de versão.

| Troca | O que mudou na 1.5.5 | O que fazer |
|---|---|---|
| bandeja sem "Parar serviço" (`src/tray.rs`) | o código é o mesmo, só o caminho: `keys::OPTION_HIDE_STOP_SERVICE` em vez de `hbb_common::config::keys::...` | ajustar o trecho original |
| PAM do Linux (`res/pam.d/rustdesk.debian`) | o arquivo e o uso dele no `build.py` saíram | tirar o `derivar` do PAM |
| registro do `rustdesk://` no instalador (`get_after_install`, `src/platform/windows.rs`) | o instalador do Windows foi reorganizado (`src/platform/windows/installer_shell.rs`, `installer_handoff.rs`) | refazer as duas trocas (registrar e apagar) no lugar novo, com a mesma regra de "só o que é nosso" |
| MSI: busca e ação do `rustdesk://` (`res/msi/Package/Components/Regs.wxs`) | o fim do arquivo mudou | reancorar a troca |

**O que a verificação apontou a mais:**

- **28 textos novos com "RustDesk".** A maioria é teste ou nome interno, e cada um vira uma exceção com o motivo. Dois
  pedem atenção:
  - `src/server/wayland.rs`: mensagens de erro do Linux com Wayland ("RustDesk cannot reach the desktop session...")
    que o usuário pode ver. Trocar pelo `marca.sh`.
  - `src/update_metadata.rs`: `b"RustDesk update metadata v1\n"` é um **contexto de assinatura**. **Não trocar**:
    mudaria a conferência da atualização, que no F5 continua desligada. Vira exceção.
- **5 exceções sobrando.** O framework de plugins saiu do código, e um link de documentação do Linux mudou de lugar.
- **O teste dos links em Dart quebra** porque o `connect()` ganhou o parâmetro `loginMethod`: ajuste a função falsa em
  `f5/testes/links-teste.dart`.
- **Comportamento novo a conferir:** a senha de uso único passa a trocar quando o técnico entra, não quando sai (1.5.0,
  #16080).

## 4. Depois do build

Compare com o build anterior, só lendo os arquivos e sem executar nada: nome, versão, propriedades, `SHA256SUMS` e a
lista de arquivos do pacote. Depois, teste na Bancada antes de distribuir.
