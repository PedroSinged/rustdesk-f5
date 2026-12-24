# Instalar o F5AcessoRemoto

Guia curto para o técnico da F5. O servidor da F5 já vem dentro do programa: não há servidor, chave ou relay para
digitar. Os arquivos vêm do build do fork (aba Actions), sempre com o `SHA256SUMS` junto.

## Windows

Use o kit de instalação da F5. Ele instala o programa, aplica o modo de acesso e define a senha permanente.

Para trocar o RustDesk comum pelo F5AcessoRemoto mantendo o mesmo ID, use o `f5/trocar-para-f5.ps1` (teste na
Bancada). É preciso abrir o PowerShell como administrador e deixar o instalador na mesma pasta, junto com o
`SHA256SUMS` do mesmo artefato (extraia o zip inteiro): o script confere o SHA-256 antes de mudar qualquer coisa e
instala uma cópia conferida, de dentro da pasta de backup. O backup fica em `%ProgramData%\F5AcessoRemoto-troca\`, numa
pasta com nome aleatório que já nasce só para Administradores e SYSTEM; se a pasta `F5AcessoRemoto-troca` existir e não
for de um administrador (ou for uma junção), o script para.

**Máquina em "acesso sob demanda"** (o Agente F5 só liga o programa durante o atendimento): o script recusa e manda
desmarcar no painel antes. Depois que o agente devolve o RustDesk ao normal (início Automático e ligado), rode de novo.
Sem um Agente F5 0.2.12 ou mais novo na máquina, o script não tem como saber e pergunta.

## Linux (Debian e Ubuntu)

1. Baixe do build o `f5acessoremoto-<versão>-x86_64.deb` e o `SHA256SUMS-deb-rpm`, para a mesma pasta.
2. Num terminal, nessa pasta: `sudo bash instalar-linux.sh f5acessoremoto-<versão>-x86_64.deb`.
3. O script confere o SHA-256 antes de tudo e pergunta o modo de acesso:
   - **1) senha**: só a senha permanente, sem a pessoa precisar aceitar. É o padrão da F5.
   - **2) aceitar**: só com a pessoa da máquina clicando em Aceitar.

**Se o RustDesk comum estiver instalado**, o script:

1. mantém o ID e a senha permanente (a configuração vai junto, sem ninguém ver a senha);
2. faz backup em `/var/backups/f5acessoremoto-troca/` (só o root lê);
3. confere que o ID ficou o mesmo;
4. só então remove o RustDesk comum.

Se algo dá errado no meio, ele volta sozinho ao RustDesk comum.

**O que o script faz para não ser enganado** (ele roda como root):

- copia o pacote para uma pasta só do root antes de conferir o SHA-256, e instala essa cópia. Trocar o arquivo da
  pasta de download depois da conferência não muda nada. O `apt-get` pode avisar que baixa "unsandboxed as root":
  é o normal para um arquivo numa pasta só do root;
- usa só os comandos das pastas do sistema, não o PATH de quem chamou;
- nas pastas dos usuários (`/home`), quem copia a configuração é o próprio usuário. Uma pasta que passa por link
  simbólico fica de fora (com aviso), e uma pasta do F5AcessoRemoto que já existe fica como está.

O `SHA256SUMS` só prova que o arquivo é o do mesmo build se veio junto com ele, do mesmo artefato. Na dúvida, compare o
SHA-256 que o script mostra com o que a F5 anotou para o build.

**Senha nova.** Ela só é pedida quando não há uma para manter. Na 1.4.9, a senha só pode ser passada ao programa pela
linha de comando. Enquanto o comando roda (menos de um segundo), outro usuário logado na máquina poderia vê-la na lista
de processos. Por isso o script avisa e para se houver outro usuário logado. Também dá para escolher o modo 2.

### X11 e Wayland

- **X11**: tudo funciona sem ninguém ajudar, inclusive a tela de login quando ela também é X11.
- **Wayland**: cada conexão precisa que a pessoa da máquina aceite o compartilhamento de tela, e a tela de login com
  Wayland não funciona. Para acesso sem ninguém na frente, a pessoa entra na sessão "Xorg". No Ubuntu, ela escolhe isso
  na engrenagem da tela de login.
- **Sem ninguém logado**: só a tela de login X11 aparece. Máquina sem monitor e sem sessão gráfica não é atendida por
  padrão.

**Fedora.** O roteiro é o mesmo com o `.rpm`:

- confira o SHA-256 (`sha256sum -c SHA256SUMS-deb-rpm`);
- `sudo dnf install ./f5acessoremoto-<versão>.rpm`;
- para trocar, faça à mão o que o script faz: parar o `rustdesk`, copiar `/root/.config/rustdesk` para
  `/root/.config/f5acessoremoto` renomeando `RustDesk*.toml` para `F5AcessoRemoto*.toml`, e só depois
  `dnf remove rustdesk`.

O script recusa rodar fora do Debian e do Ubuntu, para não adivinhar.

## macOS

1. Baixe do build o `.dmg` do chip do Mac e o `SHA256SUMS` do mesmo chip:
   - `arm64` para chip Apple;
   - `x86_64` para Intel.
2. No Terminal, nessa pasta: `sudo bash instalar-macos.sh F5AcessoRemoto-<versão>-arm64.dmg`.
3. O script confere o SHA-256 e o chip, pergunta o modo de acesso (os mesmos dois do Linux) e copia o
   `F5AcessoRemoto.app` para Aplicativos.
4. **Depois, na tela do Mac, a pessoa logada:**
   1. Abre o F5AcessoRemoto. O app não tem assinatura da Apple, então na primeira vez o macOS diz que ele não pode ser
      aberto. Em **Ajustes do Sistema > Privacidade e Segurança**, ela clica em **Abrir Mesmo Assim**. Isso libera
      **só este app**; não desligue o Gatekeeper nem nenhuma proteção do sistema.
   2. Aceita instalar o serviço, digitando a senha de administrador do Mac. No Mac, só o próprio app instala o serviço.
   3. Libera **Gravação de Tela** e **Acessibilidade** para o F5AcessoRemoto. Só ela pode fazer isso:
      - sem Gravação de Tela, quem conecta não vê a tela;
      - sem Acessibilidade, não consegue mexer.

      O macOS pode pedir de novo de tempos em tempos.
5. O script espera o serviço (até 10 minutos), confere o ID e aplica o modo. **Se o RustDesk comum estava instalado**,
   o ID e a senha são mantidos, e o `RustDesk.app` e os serviços dele vão para o backup, em
   `/Library/Application Support/F5AcessoRemoto-troca/` (só o administrador lê). Se algo dá errado no meio, ele volta
   sozinho ao RustDesk comum.

Sem ninguém logado no Mac, o script não roda: alguém precisa abrir o app e liberar as permissões.

**O que o script faz para não ser enganado** (ele roda como administrador):

- copia o `.dmg` para uma pasta só do root antes de conferir o SHA-256 e monta essa cópia. O app passa a ser do root
  (`root:wheel`, sem escrita para outros) ainda nessa pasta, e só então vai para Aplicativos;
- o `RustDesk.app` antigo só roda como root se tudo nele for do root. Quando ele foi arrastado para Aplicativos (o
  normal), o ID é lido como a pessoa logada, e o do F5AcessoRemoto também, para comparar do mesmo jeito;
- nas pastas dos usuários, quem copia a configuração é o próprio usuário. Uma pasta que passa por link simbólico fica de
  fora;
- usa só os comandos das pastas do sistema.

### Permissões do macOS

Sem as duas permissões do passo 4.3, o técnico conecta mas não vê a tela (**Gravação de Tela**) ou não consegue mexer
(**Acessibilidade**). Elas ficam em **Ajustes do Sistema > Privacidade e Segurança**, com o F5AcessoRemoto ligado nas
duas. Só a pessoa na frente do Mac consegue ligar; depois de ligar, feche e abra o app de novo.

## Voltar ao RustDesk comum

- **Linux**:
  1. `sudo apt-get remove f5acessoremoto`;
  2. reinstale o RustDesk comum;
  3. se faltar algo, copie a pasta `root-rustdesk` do backup para `/root/.config/rustdesk`.
- **macOS**:
  1. desinstale o serviço pelo próprio F5AcessoRemoto e apague o app;
  2. devolva o `RustDesk.app` do backup para Aplicativos e abra-o (ele reinstala o serviço).
- **Windows**: veja o fim do `trocar-para-f5.ps1`.
