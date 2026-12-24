# Contrato: saber se há um técnico conectado (Windows)

Para o agente da F5, que roda como SYSTEM. Vale para o F5AcessoRemoto **1.5.5 em diante** (branch `f5/1.5.5`). O 1.4.9
não cria o evento.

## O que o programa publica

Um evento do Windows com nome fixo:

    Global\F5AcessoRemoto-sessao

- **Existe** (e está ligado) enquanto algum processo `F5AcessoRemoto.exe --server` tem pelo menos uma conexão **autorizada**:
  acesso à tela, transferência de arquivo, terminal, câmera ou encaminhamento de porta. "Autorizada" é depois da senha ou
  do "aceitar"; quem ainda está na tela de senha não conta.
- **Some** quando a última conexão autorizada termina, inclusive por erro ou queda de rede, e também se o processo cair: o
  Windows fecha a alça junto com o processo.
- **Não carrega dado nenhum.** Nem ID, nem IP, nem nome: só existe ou não existe.
- **Dono:** SYSTEM (`S-1-5-18`). **DACL:** só SYSTEM e Administradores (`S-1-5-32-544`), protegida (sem herança). Ninguém
  mais abre o evento.

Onde está no código: a seção "Windows: evento de sessão" do `f5/marca.sh` (módulo `f5_sessao` de
`src/server/connection.rs`, chamado pelo `check_wake_lock`). A regra 9 do `f5/verificar.sh` confere tudo isso a cada push.

## Como o agente lê

A cada verificação (sugestão: a cada 10 s):

1. `OpenEventW(SYNCHRONIZE | READ_CONTROL, FALSE, L"Global\\F5AcessoRemoto-sessao")`.
   - Falhou com `ERROR_FILE_NOT_FOUND` (2): **nenhum técnico conectado**.
   - Falhou com outro erro: **não sei**.
2. Abriu: confira o dono e a DACL (`GetSecurityInfo(h, SE_KERNEL_OBJECT, OWNER_SECURITY_INFORMATION |
   DACL_SECURITY_INFORMATION, ...)`).
   - O dono tem que ser `S-1-5-18`.
   - A DACL só pode ter regras de acesso permitido (`ACCESS_ALLOWED_ACE_TYPE`) para `S-1-5-18` e `S-1-5-32-544`.
   - Se não for assim, é um **impostor**: outro programa criou o nome. Trate como **não sei** e registre no log do agente.
3. `WaitForSingleObject(h, 0)`: `WAIT_OBJECT_0` quer dizer **técnico conectado**. Qualquer outro resultado: **não sei**.
4. `CloseHandle(h)` **na hora**.

## Regras para o agente

- **Nunca** chame `CreateEvent` com esse nome: criar o evento faria parecer que há um técnico conectado.
- **Nunca** segure a alça. Enquanto ela estiver aberta, o evento continua existindo, mesmo depois de o programa soltar a
  dele. Abra, confira e feche.
- **"Não sei" não é "ninguém conectado".** Nesse caso, mantenha a regra de hoje (a janela fixa de atendimento).
- **Saída do técnico:** considere que ele saiu depois de duas verificações seguidas com "nenhum técnico conectado" (uns 20
  s). Assim, uma reconexão rápida não fecha o atendimento.
- **Versão:** antes de confiar em "nenhum técnico conectado", confira que o F5AcessoRemoto instalado é 1.5.5 ou mais novo
  (a versão do arquivo `F5AcessoRemoto.exe`). No 1.4.9, o evento nunca existe.

## Por que é seguro

- **Ninguém finge um técnico conectado para segurar o serviço no ar.** Só processos com o privilégio de criar objetos
  globais (SYSTEM, serviços e administradores) criam esse nome. Um serviço com conta comum (LocalService, NetworkService)
  até consegue, mas o objeto fica com outro dono, e o passo 2 recusa.
- **Ninguém finge que o técnico saiu.** Enquanto o programa tem conexão autorizada, ele segura a alça e o evento existe. A
  DACL não deixa ninguém fora de SYSTEM e Administradores abrir o evento para mexer nele.
- **Se outro programa criou o nome antes**, o F5AcessoRemoto não o usa (confere o dono e a DACL do mesmo jeito) e
  registra o erro no log dele. O agente vê o impostor e cai no "não sei": a falha é para o lado seguro.
- **Dois `--server`** (por exemplo, na troca de sessão): cada um segura a própria alça, e o evento existe se qualquer um
  tiver acesso.
- **Troca de sessão e queda:** o processo antigo termina, a alça fecha e o evento some com ele.
