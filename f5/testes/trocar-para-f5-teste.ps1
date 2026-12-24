<#
f5/testes/trocar-para-f5-teste.ps1: testa as partes do f5/trocar-para-f5.ps1 que protegem a troca no
Windows (o script inteiro precisa de um RustDesk instalado e não roda aqui):
  - Get-ShaEsperado lê o SHA256SUMS do build;
  - Get-DecisaoSobDemanda recusa a máquina em acesso sob demanda e pergunta quando não há sinal confiável;
  - New-PastaSoAdmin cria a pasta do backup já com a ACL só de Administradores e SYSTEM, com nome
    imprevisível, e recusa uma pasta mãe que é junção ou que é de outro dono.
As funções saem do próprio script (pela árvore de sintaxe do PowerShell), sem rodar o resto.
Com -Mutacoes, também quebra uma cópia do script de cada jeito e confere que o teste pega.
Roda num Windows de verdade (as ACLs são do Windows). Só mexe numa pasta temporária.
    powershell -ExecutionPolicy Bypass -File f5\testes\trocar-para-f5-teste.ps1 [-Mutacoes]
#>
param([switch]$Mutacoes, [string]$Script = '')
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

if (-not $Script) { $Script = Join-Path $PSScriptRoot '..\trocar-para-f5.ps1' }
$Script = (Resolve-Path -LiteralPath $Script).Path

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin -and ($Mutacoes -or $env:F5_EXIGIR_TUDO -eq '1')) {
    Write-Host 'FALHA: este teste precisa rodar como administrador, como o trocar-para-f5.ps1 (a pasta do backup só deixa administradores criarem nela).'
    exit 1
}

if ($Mutacoes) {
    # nome | o que o teste tem que acusar | trecho original | trecho quebrado
    $lista = @(
        @('herda_acl', 'FALHA: pasta do backup: não herda permissão de cima', '$acl.SetAccessRuleProtection($true, $false)', '$acl.SetAccessRuleProtection($false, $false)'),
        @('segue_juncao', 'FALHA: recusa a pasta mãe que é junção', ' -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)', ''),
        @('qualquer_dono', 'FALHA: recusa a pasta mãe que é de outro dono', 'if ($DonosAceitos -notcontains $dono) {', 'if ($false) {'),
        @('nome_previsivel', 'FALHA: o nome tem uma parte aleatória', "(`$Prefixo + '-' + [guid]::NewGuid().ToString('N').Substring(0, 8))", '$Prefixo'),
        @('nome_sem_caixa', 'FALHA: SHA256SUMS: o nome tem que ser igual (maiúsculas contam)', '$Matches[2] -ceq $Nome', '$Matches[2] -eq $Nome'),
        @('ignora_arquivo', 'FALHA: sob demanda: o arquivo do agente basta (é sob demanda)', "if (`$ArquivoExiste) { return 'sim' }", "if (`$false) { return 'sim' }"),
        @('versao_texto', 'FALHA: sob demanda: 0.10.0 é mais nova que 0.2.12', '$versao -ge $AgenteVersaoMinima', "`$VersaoAgente -ge '0.2.12'"),
        @('manual_confiavel', 'FALHA: sob demanda: serviço com início Manual não prova nada (pergunta)', " -and `$InicioServico -eq 'Auto'", '')
    )
    $pegou = 0; $escapou = 0; $erro = 0
    $nomesEscapou = @()
    $texto = [IO.File]::ReadAllText($Script)
    foreach ($m in $lista) {
        $n = ([regex]::Matches($texto, [regex]::Escape($m[2]))).Count
        if ($n -ne 1) { Write-Host "ERRO     $($m[0]): o trecho original aparece $n vez(es)"; $erro++; continue }
        $copia = Join-Path ([IO.Path]::GetTempPath()) ("f5-mutacao-" + $m[0] + '.ps1')
        [IO.File]::WriteAllText($copia, $texto.Replace($m[2], $m[3]), (New-Object Text.UTF8Encoding($true)))
        $saida = & powershell -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath -Script $copia 2>&1 | Out-String
        $rc = $LASTEXITCODE
        Remove-Item -LiteralPath $copia -Force
        if ($rc -ne 0 -and $saida.Contains($m[1])) {
            Write-Host "PEGOU    $($m[0]) ($($m[1].Substring(7)))"; $pegou++
        } else {
            Write-Host "ESCAPOU  $($m[0]): esperava `"$($m[1])`" (saída $rc)"; $escapou++
            $nomesEscapou += $m[0]
            # No Actions, o que falhou vira anotação (o log do job só se lê com login).
            if ($env:GITHUB_ACTIONS -eq 'true') {
                $falhou = (($saida -split "`n" | Where-Object { $_ -match 'FALHA|rro' } | Select-Object -First 4) -join ' / ').Trim()
                Write-Host "::warning title=Mutação $($m[0]) escapou::esperava `"$($m[1])`"; saída $rc; o teste disse: $falhou"
            }
            ($saida -split "`n" | Where-Object { $_ -match 'FALHA|Resultado|rro' } | Select-Object -First 5) | ForEach-Object { Write-Host "         $_" }
        }
    }
    Write-Host ''
    Write-Host "trocar-para-f5.ps1: pegou $pegou, escapou $escapou, erro $erro."
    if ($env:GITHUB_ACTIONS -eq 'true') { Write-Host "::notice title=Mutações do trocar-para-f5.ps1::Pegou: $pegou. Escapou: $escapou $($nomesEscapou -join ', '). Erro: $erro." }
    if ($escapou -ne 0 -or $erro -ne 0) { exit 1 }
    exit 0
}

# As funções testadas, tiradas do script.
$tokens = $null; $erros = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($Script, [ref]$tokens, [ref]$erros)
if ($erros.Count -gt 0) { Write-Host "FALHA: o script tem erro de sintaxe: $($erros[0].Message)"; exit 1 }
foreach ($nome in 'Get-ShaEsperado', 'New-AclSoAdmin', 'New-PastaSoAdmin', 'Get-DecisaoSobDemanda') {
    $f = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $nome }, $true)
    if (-not $f) { Write-Host "FALHA: não achei a função $nome no script"; exit 1 }
    . ([scriptblock]::Create($f.Extent.Text))
}

# A versão mínima do agente sai do próprio script (a decisão do sob demanda usa).
$atrib = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$AgenteVersaoMinima' }, $true)
if (-not $atrib) { Write-Host 'FALHA: não achei o $AgenteVersaoMinima no script'; exit 1 }
. ([scriptblock]::Create($atrib.Extent.Text))

$script:falhas = 0
$script:total = 0
function Confere([bool]$Cond, [string]$Oque) {
    $script:total++
    if ($Cond) { Write-Host "   ok: $Oque" } else { Write-Host "   FALHA: $Oque"; $script:falhas++ }
}
function Get-Erro([scriptblock]$Bloco) {
    try { & $Bloco | Out-Null; return '' } catch { return $_.Exception.Message }
}
# Só Administradores e SYSTEM, sem herança? (Quem criou é o dono e consegue ler a ACL.)
function Test-SoAdmin([string]$Pasta) {
    $acl = Get-Acl -LiteralPath $Pasta
    $sids = @($acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier]) |
        ForEach-Object { $_.IdentityReference.Value } | Sort-Object -Unique)
    return @{ Protegida = $acl.AreAccessRulesProtected; Sids = ($sids -join ',') }
}

$tmp = Join-Path ([IO.Path]::GetTempPath()) ('f5-teste-troca-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp | Out-Null
$eu = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$donos = @('S-1-5-32-544', 'S-1-5-18', $eu)
$juncao = Join-Path $tmp 'mae-juncao'
try {
    Write-Host '== SHA256SUMS do build'
    $somas = Join-Path $tmp 'SHA256SUMS'
    [IO.File]::WriteAllLines($somas, @(
            (('a' * 64) + '  F5AcessoRemoto-1.4.9-x86_64.exe'),
            (('b' * 64) + '  F5AcessoRemoto-1.4.9-x86_64.msi'),
            (('C' * 64) + ' *outro.exe')))
    Confere ((Get-ShaEsperado $somas 'F5AcessoRemoto-1.4.9-x86_64.exe') -eq ('a' * 64)) 'SHA256SUMS: acha a linha do .exe'
    Confere ((Get-ShaEsperado $somas 'outro.exe') -eq ('c' * 64)) 'SHA256SUMS: aceita o "*" do modo binário e devolve em minúsculas'
    Confere ((Get-ShaEsperado $somas 'F5AcessoRemoto-1.4.9-x86_64') -eq '') 'SHA256SUMS: nome parecido não serve'
    Confere ((Get-ShaEsperado $somas 'f5acessoremoto-1.4.9-x86_64.exe') -eq '') 'SHA256SUMS: o nome tem que ser igual (maiúsculas contam)'

    Write-Host '== Acesso sob demanda: a decisão (recusa, segue ou pergunta)'
    Confere ((Get-DecisaoSobDemanda $true $false '' '') -eq 'sim') 'sob demanda: o arquivo do agente basta (é sob demanda)'
    Confere ((Get-DecisaoSobDemanda $true $true '0.2.12' 'Auto') -eq 'sim') 'sob demanda: com o arquivo, nem o agente novo nem o início Automático mudam a resposta'
    Confere ((Get-DecisaoSobDemanda $false $true '0.2.12' 'Auto') -eq 'nao') 'sob demanda: agente 0.2.12 sem o arquivo e serviço Automático: não é (segue sem perguntar)'
    Confere ((Get-DecisaoSobDemanda $false $true 'agente-f5 0.2.13' 'Auto') -eq 'nao') 'sob demanda: lê a versão no meio do texto do agente'
    Confere ((Get-DecisaoSobDemanda $false $true '0.10.0' 'Auto') -eq 'nao') 'sob demanda: 0.10.0 é mais nova que 0.2.12'
    Confere ((Get-DecisaoSobDemanda $false $true '0.2.11' 'Auto') -eq 'nao-sei') 'sob demanda: agente antigo (sem o sob demanda) não prova nada (pergunta)'
    Confere ((Get-DecisaoSobDemanda $false $true '' 'Auto') -eq 'nao-sei') 'sob demanda: versão do agente não lida (pergunta)'
    Confere ((Get-DecisaoSobDemanda $false $false '' 'Auto') -eq 'nao-sei') 'sob demanda: sem agente (pergunta)'
    Confere ((Get-DecisaoSobDemanda $false $true '0.2.12' 'Manual') -eq 'nao-sei') 'sob demanda: serviço com início Manual não prova nada (pergunta)'

    if (-not $admin) {
        Write-Host 'AVISO: sem administrador, só o SHA256SUMS e o sob demanda foram testados (a pasta do backup precisa de administrador, como no uso real).'
    } else {
        Write-Host '== Pasta do backup, com a pasta mãe nova'
        $mae = Join-Path $tmp 'mae-nova'
        $p = New-PastaSoAdmin $mae 'backup-teste' $donos
        Confere ((Split-Path -Leaf $p) -match '^backup-teste-[0-9a-f]{8}$') "o nome tem uma parte aleatória ($(Split-Path -Leaf $p))"
        foreach ($par in @(@('mãe nova', $mae), @('pasta do backup', $p))) {
            $r = Test-SoAdmin $par[1]
            Confere $r.Protegida "$($par[0]): não herda permissão de cima"
            Confere ($r.Sids -eq 'S-1-5-18,S-1-5-32-544') "$($par[0]): só Administradores e SYSTEM (achei: $($r.Sids))"
        }

        Write-Host '== Pasta mãe que já existe, de um dono aceito'
        $mae2 = Join-Path $tmp 'mae-existente'
        New-Item -ItemType Directory -Path $mae2 | Out-Null
        $p2 = New-PastaSoAdmin $mae2 'backup-teste' $donos
        $r = Test-SoAdmin $mae2
        Confere ($r.Protegida -and $r.Sids -eq 'S-1-5-18,S-1-5-32-544') 'a mãe passa a ser só de Administradores e SYSTEM'
        Confere ((Test-SoAdmin $p2).Sids -eq 'S-1-5-18,S-1-5-32-544') 'a pasta do backup também'

        Write-Host '== Pasta mãe de outro dono (um usuário comum que a criou antes)'
        $mae3 = Join-Path $tmp 'mae-de-outro'
        New-Item -ItemType Directory -Path $mae3 | Out-Null
        $erro = Get-Erro { New-PastaSoAdmin $mae3 'backup-teste' @('S-1-5-18') }
        Confere ($erro -match 'não é um administrador') "recusa a pasta mãe que é de outro dono ($erro)"
        Confere (@(Get-ChildItem -LiteralPath $mae3 -Force).Count -eq 0) 'e não cria nada nela'
        Confere (-not (Test-SoAdmin $mae3).Protegida) 'e não mexe na ACL dela'

        Write-Host '== Pasta mãe que é uma junção para outro lugar'
        $alvo = Join-Path $tmp 'alvo'
        New-Item -ItemType Directory -Path $alvo | Out-Null
        New-Item -ItemType Junction -Path $juncao -Target $alvo | Out-Null
        $erro = Get-Erro { New-PastaSoAdmin $juncao 'backup-teste' $donos }
        Confere ($erro -match 'não é uma pasta comum') "recusa a pasta mãe que é junção ($erro)"
        Confere (@(Get-ChildItem -LiteralPath $alvo -Force).Count -eq 0) 'e não cria nada no destino da junção'
    }
} finally {
    # A junção sai primeiro (sem seguir), depois o resto; as pastas só de administradores voltam a
    # herdar a permissão da pasta temporária (quem criou é o dono e pode fazer isso).
    if (Test-Path -LiteralPath $juncao) { cmd /c rmdir "$juncao" | Out-Null }
    & icacls.exe $tmp /reset /T /C /Q 2>&1 | Out-Null
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host "== Resultado: $script:total conferência(s), $script:falhas falha(s)"
if ($script:falhas -ne 0) { exit 1 }
exit 0
