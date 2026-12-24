# Teste na Bancada: F5AcessoRemoto 1.5.5 (Windows)

Numa máquina de teste da F5, nunca na de um cliente e nunca no computador usado para acessar as outras. Use o build
que o Claude conferiu (o número da execução e os SHA-256 estão na seção 7 do relatório da base 1.5.5). Faça os passos
em ordem; cada um diz o resultado certo. Qualquer resultado diferente: pare e anote o passo.

| # | O que fazer | O resultado certo |
|---|---|---|
| 1 | Confira o SHA-256 do instalador (`Get-FileHash`) contra o `SHA256SUMS` do build e contra o relatório. | Os três iguais. |
| 2 | Na máquina com o F5 1.4.9, anote o ID e o modo de acesso. Instale o 1.5.5 por cima (o kit, ou `F5AcessoRemoto-1.5.5-x86_64.exe --silent-install`). | O mesmo ID, a mesma senha permanente e o mesmo modo de acesso. |
| 3 | Abra Configurações → Sobre. | Versão 1.5.5, a linha "Versão da F5 Soluções em TI, baseada no RustDesk (AGPL-3.0)" e o link do commit, que abre o commit do build no GitHub. |
| 4 | Abra Configurações → Rede. | Não aparecem "Enable WebRTC P2P connection", "Allow insecure TLS fallback" nem "Disable UDP". |
| 5 | De um técnico no F5 1.4.9, conecte nesta máquina: tela, um arquivo em cada sentido e o terminal. | Tudo funciona. |
| 6 | De um técnico no F5 1.5.5, conecte numa máquina com o F5 1.4.9: tela, arquivo e terminal. | Tudo funciona. |
| 7 | No painel, use o Conectar desta máquina. | A sessão abre no F5AcessoRemoto do técnico. |
| 8 | Na tela de conexão do técnico, digite o ID desta máquina seguido de `@servidor.example` e conecte. | O aviso "O F5AcessoRemoto só conecta pelo servidor da F5…" aparece e nenhuma janela de sessão abre. |
| 9 | Com um técnico conectado, num PowerShell **como administrador** desta máquina: `[System.Threading.EventWaitHandle]::TryOpenExisting('Global\F5AcessoRemoto-sessao', [ref]$null)` | `True`. Depois que o técnico sai: `False`. |
| 10 | O mesmo comando num PowerShell **sem** "Executar como administrador", com o técnico conectado. | Nunca `True` (`False` ou acesso negado). |
| 11 | Pare o serviço, como administrador: `sc stop F5AcessoRemoto`. | Em até uns 20 s, o ícone da bandeja some. |
| 12 | **Com o serviço parado, abra o F5AcessoRemoto pelo menu Iniciar.** Do técnico, tente conectar no ID desta máquina. | A janela abre e diz "O acesso remoto está desligado. A F5 liga quando for atender.". **A máquina não fica acessível:** o técnico não conecta (a máquina aparece desligada). |
| 13 | Ainda com o serviço parado, num PowerShell comum: `& "C:\Program Files\F5AcessoRemoto\F5AcessoRemoto.exe" --server`. Do técnico, tente conectar de novo. | O processo sai sozinho, e o técnico continua sem conectar. |
| 14 | Com o serviço parado, saia do Windows e entre de novo. | Nenhum ícone de bandeja aparece (nem por um instante com "serviço rodando"). |
| 15 | Ligue o serviço: `sc start F5AcessoRemoto`. | Em até 1 minuto, a bandeja volta, uma só. A janela volta a "Pronto", e o técnico conecta. |
| 16 | Numa máquina sem F5, instale pelo `.msi` e leia a tela de licença. | A linha da F5, o link do commit e a licença AGPL-3.0. Nenhuma política de privacidade. |
| 17 | Se a máquina de teste usar senha de uso único: conecte com ela. | A senha mostrada na máquina muda assim que o técnico entra. |
| 18 | Numa máquina de teste em "acesso sob demanda" (com o arquivo `%ProgramData%\F5\Agente\rustdesk_access.json`), rode o `trocar-para-f5.ps1`. | Ele para antes do backup e manda desmarcar o sob demanda no painel. Nada muda na máquina. |
| 19 | Numa máquina de teste com o módulo do banco (Warsaw/Itaú), deixe o agente parar o serviço e abra o internet banking. | O banco abre sem o bloqueio. Anote o que o módulo ainda acusa, se acusar. |
| 20 | Volta: desinstale o 1.5.5 e instale o 1.4.9 da F5 (o mesmo tipo de instalador, `.exe` ou `.msi`). | O mesmo ID, a mesma senha e o mesmo modo de acesso. |
