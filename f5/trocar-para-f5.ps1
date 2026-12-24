<#
.SYNOPSIS
    Troca o RustDesk comum pelo F5AcessoRemoto nesta máquina, mantendo o mesmo ID.
    SÓ PARA O TESTE NA BANCADA (Windows). Depois de aprovado, a lógica vai para o
    instalador da F5.

.DESCRIPTION
    O RustDesk guarda ID, chaves e senha permanente em arquivos com o nome do programa
    (RustDesk.toml, RustDesk2.toml...) numa pasta RustDesk. O F5AcessoRemoto procura
    F5AcessoRemoto*.toml numa pasta F5AcessoRemoto; sem a cópia, o ID seria outro.

    0. Confere o SHA-256 do instalador contra o SHA256SUMS do build (os dois vêm no zip do
       artefato; o SHA256SUMS fica ao lado do instalador). O instalador que roda é uma cópia
       conferida de novo, dentro da pasta de backup.
    0b. Recusa uma máquina em "acesso sob demanda" (o Agente F5 só liga o RustDesk durante o
       atendimento): manda desmarcar no painel antes. O sinal é o arquivo do agente
       (%ProgramData%\F5\Agente\rustdesk_access.json); sem um Agente F5 0.2.12 ou mais novo que
       diga que não é, pergunta.
    1. Lê o ID do RustDesk comum (pelo serviço) e para o serviço e os processos dele.
    2. Faz backup com data das pastas de config (em %ProgramData%\F5AcessoRemoto-troca,
       só Administradores e SYSTEM leem) e copia a config da conta do serviço e a do usuário
       para as pastas F5AcessoRemoto\config, trocando o prefixo RustDesk por F5AcessoRemoto no
       nome de cada arquivo.
    3. Desinstala o RustDesk comum e instala o F5AcessoRemoto em silêncio (--silent-install).
    4. Lê o ID novo (pelo serviço novo) e compara com o antigo.

    Nada de senha na tela, no log ou em argumento: a senha permanente vai junto com a config
    (cifrada, como o próprio RustDesk guarda) e o script não abre o conteúdo dos arquivos.

.PARAMETER Instalador
    Caminho do F5AcessoRemoto-<versão>-x86_64.exe (artefato do workflow f5-windows). O SHA256SUMS do
    mesmo artefato tem que estar na mesma pasta. Sem o -Instalador, o script procura um
    F5AcessoRemoto-*-x86_64.exe na pasta do próprio script: se achar um só, mostra o nome e
    pergunta se é esse (S/N); se não achar nenhum, ou achar mais de um, explica como rodar e sai.

.PARAMETER TimeoutSec
    Quanto esperar (em segundos) pela desinstalação, pela instalação e pelo serviço novo.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\trocar-para-f5.ps1
    (no PowerShell aberto como administrador, com o instalador na mesma pasta do script)

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\trocar-para-f5.ps1 -Instalador .\F5AcessoRemoto-1.5.5-x86_64.exe
#>
[CmdletBinding()]
param(
    [string]$Instalador = '',
    [int]$TimeoutSec = 180
)

Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'
$script:Backup = $null   # a pasta de backup só existe depois da conferência inicial (Stop-Troca a mostra)

$NomeAntigo = 'RustDesk'
$NomeNovo = 'F5AcessoRemoto'
$ChaveUninstall = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
# Pastas de config (libs/hbb_common/src/config.rs: Config::path() e patch()): a conta do serviço
# (SYSTEM) é redirecionada para o perfil LocalService.
$PerfilServico = Join-Path $env:windir 'ServiceProfiles\LocalService\AppData\Roaming'
$Pastas = @(
    @{ Nome = 'servico'; Antiga = (Join-Path $PerfilServico "$NomeAntigo\config"); Nova = (Join-Path $PerfilServico "$NomeNovo\config"); Obrigatoria = $true },
    @{ Nome = 'usuario'; Antiga = (Join-Path $env:APPDATA "$NomeAntigo\config"); Nova = (Join-Path $env:APPDATA "$NomeNovo\config"); Obrigatoria = $false }
)

function Write-Passo([string]$Texto) { Write-Host ''; Write-Host "== $Texto" -ForegroundColor Cyan }
function Write-Ok([string]$Texto) { Write-Host "   ok: $Texto" -ForegroundColor Green }
function Write-Info([string]$Texto) { Write-Host "   $Texto" }
function Write-Aviso([string]$Texto) { Write-Host "   AVISO: $Texto" -ForegroundColor Yellow }

# Aberto sem o -Instalador (por exemplo, pelo botão direito, "Executar com o PowerShell"), a
# janela fecha sozinha quando o script termina: antes de sair, ele espera uma tecla.
$script:EsperarTecla = [string]::IsNullOrWhiteSpace($Instalador)
function Wait-Tecla {
    # Entrada redirecionada (automação, pipe): não há quem aperte a tecla.
    if ([Console]::IsInputRedirected) { return }
    Write-Host ''
    Write-Host 'Aperte uma tecla para fechar.' -ForegroundColor Yellow
    try { $null = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown') } catch { try { $null = Read-Host } catch {} }
}
$ComoRodar = @(
    '',
    'Como rodar:',
    "  1. Deixe UM instalador F5AcessoRemoto-<versão>-x86_64.exe na mesma pasta deste script ($PSScriptRoot).",
    '  2. Abra o PowerShell como administrador (menu Iniciar, digite PowerShell, botão direito,',
    '     "Executar como administrador") e rode:',
    "       powershell -ExecutionPolicy Bypass -File `"$PSCommandPath`"",
    '     Com o instalador em outra pasta, diga qual é:',
    "       powershell -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Instalador `"C:\caminho\F5AcessoRemoto-1.5.5-x86_64.exe`""
)
# Para antes de mudar qualquer coisa: explica, espera uma tecla e sai.
function Exit-Explicando([string]$Motivo, [string[]]$Mais = @()) {
    Write-Host ''
    Write-Host "PAROU: $Motivo" -ForegroundColor Red
    foreach ($l in $Mais) { Write-Host $l }
    Write-Host 'Nada foi alterado nesta máquina.'
    Wait-Tecla
    exit 1
}
function Read-SimNao([string]$Pergunta) {
    for ($i = 0; $i -lt 5; $i++) {
        try { $r = Read-Host $Pergunta } catch { $r = $null }
        # $null: a entrada acabou (ou não há teclado); não tem como perguntar.
        if ($null -eq $r) { Exit-Explicando 'não consegui perguntar (esta janela não tem teclado).' $ComoRodar }
        if ($r -match '^\s*(s|sim)\s*$') { return $true }
        if ($r -match '^\s*(n|nao|não)\s*$') { return $false }
        Write-Host '   Responda S (sim) ou N (não).'
    }
    Exit-Explicando 'não entendi a resposta (era S ou N).'
}
function Stop-Troca([string]$Texto) {
    Write-Host ''
    Write-Host "PAROU: $Texto" -ForegroundColor Red
    if ($script:Backup) { Write-Host "Backup e log: $script:Backup" -ForegroundColor Yellow }
    try { Stop-Transcript | Out-Null } catch {}
    if ($script:EsperarTecla) { Wait-Tecla }
    exit 1
}

function Get-Instalacao([string]$Nome) {
    $k = Join-Path $ChaveUninstall $Nome
    if (-not (Test-Path $k)) { return $null }
    return Get-ItemProperty -Path $k
}

function Get-Valor($Objeto, [string]$Campo) {
    $prop = $Objeto.PSObject.Properties[$Campo]
    if ($prop) { return [string]$prop.Value }
    return ''
}

# Roda o programa com argumentos fixos (nunca senha) e devolve a saída, com limite de tempo.
function Invoke-Cli([string]$Exe, [string]$Argumentos, [int]$Segundos = 30) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    $psi.Arguments = $Argumentos
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $saida = $p.StandardOutput.ReadToEndAsync()
    if (-not $p.WaitForExit($Segundos * 1000)) {
        try { $p.Kill() } catch {}
        return ''
    }
    return ($saida.Result | Out-String).Trim()
}

# O --get-id pergunta ao serviço pelo pipe \\.\pipe\<nome>\query (src/ipc.rs: get_id). Se o pipe
# não existe, ele lê a config do usuário que rodou o comando, que pode ter outro ID (ou gerar um
# novo). Por isso só lemos o ID com o pipe do serviço no ar.
function Test-PipeServico([string]$Nome) {
    $alvo = "$Nome\query"
    try {
        $pipes = [System.IO.Directory]::GetFiles('\\.\pipe\')
    } catch {
        $pipes = @(Get-ChildItem '\\.\pipe\' -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
    }
    foreach ($p in $pipes) {
        if ($p -like "*\pipe\$alvo") { return $true }
    }
    return $false
}

function Wait-Ate([scriptblock]$Condicao, [int]$Segundos, [string]$Oque) {
    $fim = (Get-Date).AddSeconds($Segundos)
    while ((Get-Date) -lt $fim) {
        if (& $Condicao) { return $true }
        Start-Sleep -Seconds 2
    }
    Write-Aviso "passou de $Segundos s esperando: $Oque"
    return $false
}

function Get-IdPeloServico([string]$Exe, [string]$Nome) {
    if (-not (Wait-Ate { Test-PipeServico $Nome } $TimeoutSec "o serviço $Nome responder (pipe $Nome\query)")) {
        return ''
    }
    for ($i = 0; $i -lt 10; $i++) {
        $id = Invoke-Cli $Exe '--get-id'
        $id = ($id -split "`r?`n" | Where-Object { $_ -match '^\s*[A-Za-z0-9_-]{6,}\s*$' } | Select-Object -Last 1)
        if ($id) { return $id.Trim() }
        Start-Sleep -Seconds 3
    }
    return ''
}

function Get-ResumoPasta([string]$Pasta) {
    # Nomes e tamanhos, nunca o conteúdo.
    return @(Get-ChildItem -LiteralPath $Pasta -Recurse -File | ForEach-Object {
        $_.FullName.Substring($Pasta.Length).TrimStart('\') + " ($($_.Length) bytes)"
    })
}

# SHA-256 que o SHA256SUMS do build (linhas "hash  nome", do sha256sum) dá para o arquivo; '' se não há linha.
function Get-ShaEsperado([string]$Somas, [string]$Nome) {
    foreach ($l in @(Get-Content -LiteralPath $Somas)) {
        if ($l -match '^([0-9a-fA-F]{64})\s+\*?(.+?)\s*$' -and $Matches[2] -ceq $Nome) { return $Matches[1].ToLower() }
    }
    return ''
}

# Pasta que só Administradores (S-1-5-32-544) e SYSTEM (S-1-5-18) abrem, já criada com essa ACL
# (nada de criar e restringir depois). A pasta mãe, se já existe, tem que ser uma pasta comum (não
# link nem junção) de um dos donos aceitos: um usuário comum que a criasse antes seria o dono dela e
# poderia mudar a ACL e ler o backup. O nome da pasta nova tem uma parte aleatória, para ninguém
# criá-la antes.
function New-AclSoAdmin {
    $acl = New-Object System.Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($sid in 'S-1-5-32-544', 'S-1-5-18') {
        $quem = New-Object System.Security.Principal.SecurityIdentifier($sid)
        $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($quem, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')))
    }
    return , $acl
}
function New-PastaSoAdmin([string]$Mae, [string]$Prefixo, [string[]]$DonosAceitos) {
    $acl = New-AclSoAdmin
    if (Test-Path -LiteralPath $Mae) {
        $item = Get-Item -LiteralPath $Mae -Force
        if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "$Mae não é uma pasta comum (é arquivo, link ou junção)"
        }
        $dono = (Get-Acl -LiteralPath $Mae).GetOwner([System.Security.Principal.SecurityIdentifier]).Value
        if ($DonosAceitos -notcontains $dono) { throw "$Mae já existe e o dono dela ($dono) não é um administrador" }
        Set-Acl -LiteralPath $Mae -AclObject $acl
    } else {
        [void][System.IO.Directory]::CreateDirectory($Mae, $acl)
    }
    $pasta = Join-Path $Mae ($Prefixo + '-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    if (Test-Path -LiteralPath $pasta) { throw "$pasta já existe" }
    [void][System.IO.Directory]::CreateDirectory($pasta, $acl)
    return $pasta
}

function Copy-Conferido([string]$De, [string]$Para) {
    New-Item -ItemType Directory -Force -Path $Para | Out-Null
    Copy-Item -Path (Join-Path $De '*') -Destination $Para -Recurse -Force
    $a = @(Get-ChildItem -LiteralPath $De -Recurse -File)
    foreach ($f in $a) {
        $rel = $f.FullName.Substring($De.Length).TrimStart('\')
        $g = Join-Path $Para $rel
        if (-not (Test-Path -LiteralPath $g)) { Stop-Troca "a cópia não trouxe $rel" }
        if ((Get-FileHash -LiteralPath $f.FullName).Hash -ne (Get-FileHash -LiteralPath $g).Hash) {
            Stop-Troca "a cópia de $rel não confere"
        }
    }
    return $a.Count
}

# ------------------------------------------------------------------------------------------
# Acesso sob demanda: numa máquina marcada no painel, o Agente F5 deixa o serviço do RustDesk
# parado e só o liga durante o atendimento. A troca ligaria o serviço (para ler o ID) e
# instalaria o F5AcessoRemoto com início automático: quebraria isso. Então a troca recusa, e
# manda desmarcar no painel antes (o agente devolve o RustDesk ao normal e apaga o arquivo).
# O sinal confiável é o arquivo do agente (docs/acesso-sob-demanda.md do agente-f5): existe
# numa máquina sob demanda, e um arquivo ilegível conta como sob demanda. Sem agente que
# conheça o sob demanda (0.2.12 ou mais novo), a ausência do arquivo não prova nada: pergunta.
$AgenteServico = 'AgenteSuporteF5'
$AgenteVersaoMinima = [version]'0.2.12'
$AgenteArquivoSobDemanda = Join-Path $env:ProgramData 'F5\Agente\rustdesk_access.json'

# A decisão, sem tocar em nada (testada em f5/testes/trocar-para-f5-teste.ps1):
# 'sim' (é sob demanda: recusa), 'nao' (não é: segue) ou 'nao-sei' (pergunta).
function Get-DecisaoSobDemanda([bool]$ArquivoExiste, [bool]$AgenteInstalado, [string]$VersaoAgente, [string]$InicioServico) {
    if ($ArquivoExiste) { return 'sim' }
    $versao = $null
    if ($VersaoAgente -match '(\d+)\.(\d+)\.(\d+)') { $versao = [version]"$($Matches[1]).$($Matches[2]).$($Matches[3])" }
    if ($AgenteInstalado -and $null -ne $versao -and $versao -ge $AgenteVersaoMinima -and $InicioServico -eq 'Auto') { return 'nao' }
    return 'nao-sei'
}

# Os fatos da máquina, só lendo (o agente roda "version", como o kit do cliente faz).
function Get-FatosSobDemanda {
    $arquivo = $false
    try { $arquivo = [System.IO.File]::Exists($AgenteArquivoSobDemanda) -or (Test-Path -LiteralPath $AgenteArquivoSobDemanda) } catch { $arquivo = $true }
    $instalado = $false
    $versao = ''
    $svc = Get-CimInstance Win32_Service -Filter "Name='$AgenteServico'" -ErrorAction SilentlyContinue
    if ($null -ne $svc) {
        $instalado = $true
        $exe = [string]$svc.PathName
        if ($exe -match '^\s*"([^"]+)"') { $exe = $Matches[1] } elseif ($exe -match '^\s*(\S+)') { $exe = $Matches[1] }
        if ($exe -and (Test-Path -LiteralPath $exe -PathType Leaf)) {
            $versao = ((Invoke-Cli $exe 'version' 20) -split "`r?`n")[0]
        }
    }
    $inicio = ''
    $rd = Get-CimInstance Win32_Service -Filter "Name='$NomeAntigo'" -ErrorAction SilentlyContinue
    if ($null -ne $rd) { $inicio = [string]$rd.StartMode }
    return [pscustomobject]@{ Arquivo = $arquivo; AgenteInstalado = $instalado; VersaoAgente = $versao; InicioServico = $inicio }
}

$MsgSobDemanda = @(
    '',
    'Esta máquina está em "acesso sob demanda": o Agente F5 só liga o RustDesk durante o atendimento,',
    'e a troca ligaria o serviço e o deixaria com início automático.',
    'Antes de trocar:',
    '  1. No painel, desmarque "acesso sob demanda" nesta máquina.',
    "  2. Espere o Agente F5 devolver o RustDesk ao normal (início Automático e ligado; o arquivo $AgenteArquivoSobDemanda some).",
    '  3. Rode este script de novo.'
)

# ------------------------------------------------------------------------------------------
Write-Host "Troca do RustDesk comum pelo $NomeNovo, mantendo o ID (teste na Bancada)" -ForegroundColor Cyan

Write-Passo 'Conferência inicial'
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) {
    Exit-Explicando 'este script precisa rodar como administrador (ele para o serviço do RustDesk, desinstala o RustDesk comum e instala o F5AcessoRemoto).' $ComoRodar
}
if (-not [Environment]::Is64BitProcess) { Exit-Explicando 'rode no PowerShell de 64 bits (o "Windows PowerShell", não o "Windows PowerShell (x86)").' $ComoRodar }
if ([string]::IsNullOrWhiteSpace($Instalador)) {
    # Sem -Instalador: procura na pasta do script.
    $achados = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter 'F5AcessoRemoto-*-x86_64.exe' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like 'F5AcessoRemoto-*-x86_64.exe' })
    if ($achados.Count -eq 0) {
        Exit-Explicando "não achei nenhum F5AcessoRemoto-*-x86_64.exe na pasta do script ($PSScriptRoot)." $ComoRodar
    }
    if ($achados.Count -gt 1) {
        Exit-Explicando 'achei mais de um instalador na pasta do script e não sei qual usar:' (@($achados | ForEach-Object { "  - $($_.Name)" }) + $ComoRodar)
    }
    Write-Info "instalador achado na pasta do script: $($achados[0].Name)"
    if (-not (Read-SimNao "   Usar o $($achados[0].Name) para trocar o RustDesk comum pelo ${NomeNovo}? (S/N)")) {
        Exit-Explicando 'você respondeu N.'
    }
    $Instalador = $achados[0].FullName
}
$resolvido = Resolve-Path -LiteralPath $Instalador -ErrorAction SilentlyContinue
if (-not $resolvido -or -not (Test-Path -LiteralPath $resolvido.Path -PathType Leaf)) { Stop-Troca "não achei o arquivo do instalador: $Instalador" }
$Instalador = $resolvido.Path
Write-Ok "instalador: $Instalador"
# SHA-256 contra o SHA256SUMS do build, que vem no mesmo artefato (zip) e fica ao lado do instalador.
$somas = Join-Path (Split-Path -Parent $Instalador) 'SHA256SUMS'
if (-not (Test-Path -LiteralPath $somas -PathType Leaf)) {
    Exit-Explicando "não achei o SHA256SUMS do build ao lado do instalador ($somas). Extraia o zip do artefato inteiro: o SHA256SUMS vem junto. Sem ele não dá para saber se o instalador é o do build." $ComoRodar
}
$script:ShaEsperado = Get-ShaEsperado $somas (Split-Path -Leaf $Instalador)
if (-not $script:ShaEsperado) { Exit-Explicando "o SHA256SUMS não tem linha para $(Split-Path -Leaf $Instalador)." }
$shaInstalador = (Get-FileHash -LiteralPath $Instalador -Algorithm SHA256).Hash.ToLower()
if ($shaInstalador -ne $script:ShaEsperado) {
    Exit-Explicando "o SHA-256 do instalador não confere com o SHA256SUMS (esperado $script:ShaEsperado, deu $shaInstalador). Baixe de novo do build."
}
Write-Ok "SHA-256 confere com o SHA256SUMS: $shaInstalador"

if (Get-Instalacao $NomeNovo) { Stop-Troca "o $NomeNovo já está instalado nesta máquina." }
$velho = Get-Instalacao $NomeAntigo
if (-not $velho) { Stop-Troca 'o RustDesk comum não está instalado (não achei a chave de desinstalação RustDesk).' }
$pastaVelha = (Get-Valor $velho 'InstallLocation').TrimEnd('\')
if (-not $pastaVelha) { $pastaVelha = Join-Path $env:ProgramFiles $NomeAntigo }
$exeVelho = Join-Path $pastaVelha "$NomeAntigo.exe"
if (-not (Test-Path -LiteralPath $exeVelho)) { Stop-Troca "não achei $exeVelho" }
Write-Ok "RustDesk comum instalado em $pastaVelha"
foreach ($p in $Pastas) {
    if (Test-Path -LiteralPath $p.Antiga) {
        Write-Ok "config ($($p.Nome)): $($p.Antiga)"
    } elseif ($p.Obrigatoria) {
        Stop-Troca "não achei a config da conta do serviço em $($p.Antiga)"
    } else {
        Write-Aviso "sem config do usuário em $($p.Antiga) (só a do serviço será copiada)"
    }
}
if (-not (Test-Path -LiteralPath (Join-Path $Pastas[0].Antiga "$NomeAntigo.toml"))) {
    Stop-Troca "não achei $NomeAntigo.toml (o arquivo do ID) na config da conta do serviço."
}

# Acesso sob demanda (ver Get-DecisaoSobDemanda): antes de mudar qualquer coisa.
$fatos = Get-FatosSobDemanda
switch (Get-DecisaoSobDemanda $fatos.Arquivo $fatos.AgenteInstalado $fatos.VersaoAgente $fatos.InicioServico) {
    'sim' { Exit-Explicando 'esta máquina está em "acesso sob demanda" (o Agente F5 cuida do serviço do RustDesk).' $MsgSobDemanda }
    'nao' { Write-Ok "não é uma máquina sob demanda (Agente F5 $($fatos.VersaoAgente), sem o arquivo do sob demanda; serviço do RustDesk com início $($fatos.InicioServico))" }
    default {
        if (-not $fatos.AgenteInstalado) { Write-Aviso "o Agente F5 ($AgenteServico) não está nesta máquina: não dá para saber se ela está em acesso sob demanda." }
        else { Write-Aviso "o Agente F5 desta máquina ($(if ($fatos.VersaoAgente) { $fatos.VersaoAgente } else { 'versão não lida' })) não diz se ela está em acesso sob demanda (precisa da $AgenteVersaoMinima ou mais nova)." }
        if ($fatos.InicioServico -and $fatos.InicioServico -ne 'Auto') { Write-Aviso "o serviço do RustDesk está com início $($fatos.InicioServico) (o sob demanda deixa em Manual)." }
        if (Read-SimNao '   Esta máquina está marcada "acesso sob demanda" no painel? (S/N)') {
            Exit-Explicando 'você respondeu que a máquina está em "acesso sob demanda".' $MsgSobDemanda
        }
        Write-Ok 'você respondeu que a máquina não está em acesso sob demanda.'
    }
}


# Backup e log ficam numa pasta que só Administradores (S-1-5-32-544) e SYSTEM (S-1-5-18) abrem:
# a config tem as chaves da máquina e a senha permanente cifrada. Donos aceitos para a pasta mãe:
# Administradores, SYSTEM e quem está rodando (um administrador; depende da política de dono).
$euSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
try {
    $script:Backup = New-PastaSoAdmin (Join-Path $env:ProgramData "$NomeNovo-troca") ('backup-' + (Get-Date -Format 'yyyyMMdd-HHmmss')) @('S-1-5-32-544', 'S-1-5-18', $euSid)
} catch {
    Stop-Troca "não consegui criar a pasta de backup protegida: $($_.Exception.Message)"
}
Start-Transcript -Path (Join-Path $script:Backup 'troca.log') | Out-Null
# O instalador que vai rodar é uma cópia nesta pasta, conferida de novo pelo SHA-256: trocar o
# arquivo da pasta de download depois da conferência não muda o que é instalado.
$copiaInstalador = Join-Path $script:Backup (Split-Path -Leaf $Instalador)
Copy-Item -LiteralPath $Instalador -Destination $copiaInstalador
$shaCopia = (Get-FileHash -LiteralPath $copiaInstalador -Algorithm SHA256).Hash.ToLower()
if ($shaCopia -ne $script:ShaEsperado) { Stop-Troca "o instalador mudou depois da conferência (SHA-256 $shaCopia). Nada foi alterado além do backup." }
Write-Ok "cópia conferida do instalador: $copiaInstalador"

Write-Passo '1. ID do RustDesk comum e parada do serviço'
$servicoVelho = Get-Service -Name $NomeAntigo -ErrorAction SilentlyContinue
if (-not $servicoVelho) { Stop-Troca "não achei o serviço $NomeAntigo." }
if ($servicoVelho.Status -ne 'Running') {
    Write-Info "o serviço $NomeAntigo está $($servicoVelho.Status); iniciando para ler o ID..."
    Start-Service -Name $NomeAntigo
}
$idAntigo = Get-IdPeloServico $exeVelho $NomeAntigo
if (-not $idAntigo) { Stop-Troca 'não consegui ler o ID do RustDesk comum pelo serviço. Nada foi alterado.' }
Write-Ok "ID do RustDesk comum: $idAntigo"

Stop-Service -Name $NomeAntigo -Force
if (-not (Wait-Ate { (Get-Service -Name $NomeAntigo).Status -eq 'Stopped' } 60 "o serviço $NomeAntigo parar")) {
    Stop-Troca "o serviço $NomeAntigo não parou. Nada foi copiado."
}
Get-Process -Name $NomeAntigo -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 2
Write-Ok "serviço $NomeAntigo parado e processos encerrados"

Write-Passo '2. Backup e cópia da config'
foreach ($p in $Pastas) {
    if (Test-Path -LiteralPath $p.Antiga) {
        $n = Copy-Conferido $p.Antiga (Join-Path $script:Backup "$($p.Nome)-$NomeAntigo")
        Write-Ok "backup da config $($p.Nome) do RustDesk: $n arquivo(s)"
    }
    if (Test-Path -LiteralPath $p.Nova) {
        $n = Copy-Conferido $p.Nova (Join-Path $script:Backup "$($p.Nome)-$NomeNovo-antes")
        Write-Aviso "já existia config $($p.Nome) do $NomeNovo (backup: $n arquivo(s)); será substituída"
        Remove-Item -LiteralPath $p.Nova -Recurse -Force
    }
}
Set-Content -LiteralPath (Join-Path $script:Backup 'LEIA-ME.txt') -Encoding UTF8 -Value @(
    "Backup da troca RustDesk -> $NomeNovo, $(Get-Date -Format 'dd/MM/yyyy HH:mm:ss')",
    "ID do RustDesk comum: $idAntigo",
    "servico-$NomeAntigo  = $($Pastas[0].Antiga)",
    "usuario-$NomeAntigo  = $($Pastas[1].Antiga)",
    "Para voltar: veja o fim do troca.log."
)

foreach ($p in $Pastas) {
    if (-not (Test-Path -LiteralPath $p.Antiga)) { continue }
    Write-Info "config $($p.Nome): $($p.Antiga) -> $($p.Nova)"
    $n = Copy-Conferido $p.Antiga $p.Nova
    # Troca o prefixo RustDesk -> F5AcessoRemoto no nome dos arquivos da pasta config
    # (RustDesk.toml, RustDesk2.toml, RustDesk_local.toml, RustDesk_default.toml,
    # RustDesk_status.toml, RustDesk_lan_peers.toml, RustDesk_ab, RustDesk_group...).
    # A pasta peers\ não tem o nome do programa e vai como está.
    Get-ChildItem -LiteralPath $p.Nova -File | Where-Object { $_.Name -clike "$NomeAntigo*" } | ForEach-Object {
        $novo = $NomeNovo + $_.Name.Substring($NomeAntigo.Length)
        Rename-Item -LiteralPath $_.FullName -NewName $novo
        Write-Info "   $($_.Name) -> $novo"
    }
    $idVelhoArq = Join-Path $p.Antiga "$NomeAntigo.toml"
    $idNovoArq = Join-Path $p.Nova "$NomeNovo.toml"
    if (Test-Path -LiteralPath $idVelhoArq) {
        if (-not (Test-Path -LiteralPath $idNovoArq)) { Stop-Troca "não ficou $idNovoArq" }
        if ((Get-FileHash -LiteralPath $idVelhoArq).Hash -ne (Get-FileHash -LiteralPath $idNovoArq).Hash) { Stop-Troca "$idNovoArq não confere com o original" }
    }
    Write-Ok "config $($p.Nome) copiada ($n arquivo(s))"
    Get-ResumoPasta $p.Nova | ForEach-Object { Write-Info "      $_" }
}

Write-Passo '3. Desinstalação do RustDesk comum'
$desinst = Get-Valor $velho 'UninstallString'
if ($desinst -match '(?i)msiexec') {
    if ($desinst -notmatch '\{[0-9A-Fa-f-]{36}\}') { Stop-Troca "não entendi o desinstalador MSI: $desinst" }
    Write-Info "RustDesk instalado por MSI: msiexec /x $($Matches[0]) /qn"
    $proc = Start-Process -FilePath 'msiexec.exe' -ArgumentList "/x $($Matches[0]) /qn" -PassThru
} else {
    Write-Info "$exeVelho --uninstall"
    $proc = Start-Process -FilePath $exeVelho -ArgumentList '--uninstall' -PassThru
}
$okDesinst = Wait-Ate { (-not (Get-Instalacao $NomeAntigo)) -and (-not (Get-Service -Name $NomeAntigo -ErrorAction SilentlyContinue)) } $TimeoutSec 'a desinstalação do RustDesk comum'
if (-not $okDesinst) { Stop-Troca 'o RustDesk comum não saiu por inteiro (chave de desinstalação ou serviço ainda lá). O F5 não foi instalado.' }
Write-Ok 'RustDesk comum desinstalado'
foreach ($p in $Pastas) {
    if (Test-Path -LiteralPath (Join-Path $p.Antiga "$NomeAntigo.toml")) {
        Write-Ok "o desinstalador não apagou a config $($p.Nome) do RustDesk ($($p.Antiga))"
    }
}

Write-Passo "4. Instalação do $NomeNovo (--silent-install)"
$null = Start-Process -FilePath $copiaInstalador -ArgumentList '--silent-install' -PassThru
$okInst = Wait-Ate {
    (Get-Instalacao $NomeNovo) -and ((Get-Service -Name $NomeNovo -ErrorAction SilentlyContinue) -and ((Get-Service -Name $NomeNovo).Status -eq 'Running'))
} $TimeoutSec "a instalação do $NomeNovo e o serviço dele rodando"
if (-not $okInst) { Stop-Troca "o $NomeNovo não terminou de instalar (ou o serviço não subiu). Veja 'Para voltar' abaixo no log." }
$novo = Get-Instalacao $NomeNovo
$pastaNova = (Get-Valor $novo 'InstallLocation').TrimEnd('\')
if (-not $pastaNova) { $pastaNova = Join-Path $env:ProgramFiles $NomeNovo }
$exeNovo = Join-Path $pastaNova "$NomeNovo.exe"
if (-not (Test-Path -LiteralPath $exeNovo)) { Stop-Troca "não achei $exeNovo" }
Write-Ok "$NomeNovo instalado em $pastaNova, serviço rodando"

Write-Passo '5. Conferência do ID'
$idNovo = Get-IdPeloServico $exeNovo $NomeNovo
Write-Host ''
Write-Host "   ID antigo (RustDesk comum): $idAntigo"
Write-Host "   ID novo   ($NomeNovo):  $(if ($idNovo) { $idNovo } else { '(não consegui ler)' })"
Write-Host ''
if ($idNovo -and ($idNovo -eq $idAntigo)) {
    Write-Host "   ID MANTIDO: a máquina continua como $idAntigo." -ForegroundColor Green
    Write-Host "   Backup e log: $script:Backup"
    try { Stop-Transcript | Out-Null } catch {}
    if ($script:EsperarTecla) { Wait-Tecla }
    exit 0
}

Write-Host '   O ID NÃO É O MESMO (ou não foi possível ler o ID novo).' -ForegroundColor Red
Write-Host ''
Write-Host '   Para voltar ao RustDesk comum com o ID antigo:' -ForegroundColor Red
Write-Host "   1. Desinstale o ${NomeNovo}: `"$exeNovo`" --uninstall" -ForegroundColor Red
Write-Host "   2. A config do RustDesk comum continua em $($Pastas[0].Antiga) (o desinstalador não apaga)." -ForegroundColor Red
Write-Host "      Se faltar algo, copie de volta do backup: $script:Backup\servico-$NomeAntigo -> $($Pastas[0].Antiga)" -ForegroundColor Red
Write-Host "      e $script:Backup\usuario-$NomeAntigo -> $($Pastas[1].Antiga)" -ForegroundColor Red
Write-Host '   3. Reinstale o RustDesk comum pelo instalador da F5.' -ForegroundColor Red
Write-Host "   Backup e log: $script:Backup" -ForegroundColor Yellow
try { Stop-Transcript | Out-Null } catch {}
if ($script:EsperarTecla) { Wait-Tecla }
exit 2
