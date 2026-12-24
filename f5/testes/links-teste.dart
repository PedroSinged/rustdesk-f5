// Teste dos links (f5/verificar.sh, regra 4). Não roda sozinho: o verificar.sh junta este arquivo
// com o trecho real do flutter/lib/common.dart já trocado pelo f5/marca.sh (do "enum UriLinkType"
// até o fim de urlLinkToCmdArgs) e roda com o Dart. O resto do programa vira registro em
// `chamadas`, para ver o que cada link faria.
//
// Prova que:
// - os dois esquemas (f5acessoremoto:// e rustdesk://) dão o mesmo resultado em todos os casos;
// - os tipos que o painel usa abrem a janela certa;
// - config e password por link continuam recusados (nada de trocar servidor ou senha);
// - um ID com outro servidor ("<ID>@<servidor>", "%40", "@public") é recusado no desktop, por link
//   e pela linha de comando, sem deixar o terminal admin ligado.
// IDs e senhas daqui são inventados.
import 'dart:async' hide Timer;

final List<String> chamadas = [];
bool isMobile = false;
bool isAndroid = false;
bool isIOS = false;
const String kOptionAllowDeepLinkServerSettings = "allow-deep-link-server-settings";
const String kOptionAllowDeepLinkPassword = "allow-deep-link-password";

class _Bind {
  String mainUriPrefixSync() => 'f5acessoremoto://';
  String mainGetBuildinOption({required String key}) => '';
  void mainSetEnv({required String key, required String value}) =>
      chamadas.add('setEnv $key=$value');
  Future<bool> mainSetPermanentPasswordWithResult({required String password}) async {
    chamadas.add('TROCOU A SENHA PERMANENTE');
    return true;
  }
}

final bind = _Bind();

class _Wm {
  // 1.5.x: loginMethod = 'request-approval' pede a aprovação de quem está na máquina (sem senha).
  Future<void> newRemoteDesktop(String id,
          {String loginMethod = '', String? password, String? switchUuid, bool? forceRelay}) async =>
      chamadas.add('remoto id=$id senha=$password relay=$forceRelay${_metodo(loginMethod)}');
  Future<void> newFileTransfer(String id,
          {String loginMethod = '', String? password, bool? forceRelay}) async =>
      chamadas.add('arquivos id=$id senha=$password relay=$forceRelay${_metodo(loginMethod)}');
  Future<void> newViewCamera(String id,
          {String loginMethod = '', String? password, bool? forceRelay}) async =>
      chamadas.add('camera id=$id senha=$password relay=$forceRelay${_metodo(loginMethod)}');
  Future<void> newPortForward(String id, bool isRdp,
          {String loginMethod = '', String? password, bool? forceRelay}) async =>
      chamadas.add(
          '${isRdp ? "rdp" : "portas"} id=$id senha=$password relay=$forceRelay${_metodo(loginMethod)}');
  Future<void> newTerminal(String id,
          {String loginMethod = '', String? password, bool? forceRelay}) async =>
      chamadas.add('terminal id=$id senha=$password relay=$forceRelay${_metodo(loginMethod)}');
}

String _metodo(String m) => m.isEmpty ? '' : ' metodo=$m';

final rustDeskWinManager = _Wm();

void windowOnTop(dynamic _) => chamadas.add('janela principal na frente');
void debugPrint(String s) {}
void showToast(String s) => chamadas.add('aviso: $s');
String translate(String s) => s;
void importConfig(dynamic a, dynamic b, String config) => chamadas.add('IMPORTOU CONFIG');

// O trecho usa Timer(1 s) para os avisos; aqui ele dispara na hora, para o teste ser rápido.
class Timer {
  Timer(Duration d, void Function() f) {
    Future(f);
  }
}

class Get {
  static dynamic context = "contexto";
}

void connect(dynamic ctx, String id,
        {String loginMethod = '',
        bool isFileTransfer = false,
        bool isViewCamera = false,
        bool isTerminal = false,
        bool? forceRelay,
        String? password}) =>
    chamadas.add('celular: conectar id=$id arquivos=$isFileTransfer camera=$isViewCamera '
        'terminal=$isTerminal relay=$forceRelay senha=$password${_metodo(loginMethod)}');

Future<void> esperar() async {
  for (var i = 0; i < 5; i++) {
    await Future.delayed(const Duration(milliseconds: 2));
  }
}

// Argumentos crus, como na linha de comando (sem link).
Future<String> rodarArgs(List<String> args) async {
  chamadas.clear();
  final r = handleUriLink(cmdArgs: args);
  await esperar();
  return 'tratado=$r -> ${chamadas.isEmpty ? "(nada)" : chamadas.join(" | ")}';
}

Future<String> rodar(String modo, String link) async {
  chamadas.clear();
  final args = '${urlLinkToCmdArgs(Uri.parse(link))}';
  await esperar();
  chamadas.clear();
  final bool r;
  if (modo == 'argumento') {
    r = handleUriLink(cmdArgs: [link]);
  } else {
    r = handleUriLink(uriString: link);
  }
  await esperar();
  return 'tratado=$r args=$args -> ${chamadas.isEmpty ? "(nada)" : chamadas.join(" | ")}';
}

var falhas = 0;
void confere(bool cond, String oque) {
  if (!cond) {
    falhas++;
    print('FALHA: $oque');
  }
}

Future<void> main() async {
  const id = 'idteste01';
  // caminho depois do esquema -> o que o desktop tem que fazer (null: não confere o conteúdo)
  const casos = <String, List<String>?>{
    id: ['remoto id=$id'],
    '$id/': ['remoto id=$id'],
    'connection/new/$id': ['remoto id=$id'],
    'connect/$id': ['remoto id=$id'],
    'terminal-admin/$id': ['setEnv IS_TERMINAL_ADMIN=Y', 'terminal id=$id'],
    'terminal/$id': ['terminal id=$id'],
    'file-transfer/$id': ['arquivos id=$id'],
    'view-camera/$id': ['camera id=$id'],
    'port-forward/$id': ['portas id=$id'],
    'rdp/$id': ['rdp id=$id'],
    '$id?relay': ['remoto id=$id', 'relay=true'],
    '$id/r': ['remoto id=$id/r'],
    '$id?password=s%40nha': ['remoto id=$id', 'senha=s@nha'],
    // 1.5.x: pedir aprovação descarta a senha do link.
    '$id?request-approval=true': ['remoto id=$id senha=null', 'metodo=request-approval'],
    '$id?request-approval=true&password=senhateste': ['remoto id=$id senha=null', 'metodo=request-approval'],
    'terminal/$id?request-approval=true': ['terminal id=$id senha=null', 'metodo=request-approval'],
    '$id@servidor.example?request-approval=true': ['tratado=false', '(nada)'],
    // Outro servidor no ID: recusado (nada abre, nada é ligado).
    '$id@servidor.example?key=chaveteste': ['tratado=false', '(nada)'],
    '$id/r@servidor.example': ['tratado=false', '(nada)'],
    '$id@public': ['tratado=false', '(nada)'],
    'connection/new/$id@servidor.example': ['tratado=false', '(nada)'],
    'connect/$id%40servidor.example': ['tratado=false', '(nada)'],
    'terminal-admin/$id@servidor.example': ['tratado=false', '(nada)'],
    '': ['janela principal na frente'],
    '/': ['janela principal na frente'],
    'config/host=servidor.example,key=x': ['(nada)'],
    'password/senhateste': ['(nada)'],
  };
  var total = 0;
  for (final celular in [false, true]) {
    isMobile = celular;
    isAndroid = celular;
    for (final modo in celular ? ['uriString'] : ['argumento', 'uriString']) {
      for (final c in casos.keys) {
        total++;
        final f5 = await rodar(modo, 'f5acessoremoto://$c');
        final rd = await rodar(modo, 'rustdesk://$c');
        final onde = '${celular ? "celular" : "desktop"}/$modo/"$c"';
        confere(f5 == rd, '$onde: os esquemas dão resultados diferentes\n  f5: $f5\n  rd: $rd');
        confere(!rd.contains('IMPORTOU CONFIG') && !rd.contains('TROCOU A SENHA'),
            '$onde: o link trocou config ou senha: $rd');
        if (!celular) {
          for (final esperado in casos[c] ?? const <String>[]) {
            confere(rd.contains(esperado), '$onde: esperava "$esperado" em: $rd');
          }
          if (c == 'terminal/$id') {
            confere(!rd.contains('IS_TERMINAL_ADMIN'), '$onde: terminal comum virou admin: $rd');
          }
        }
      }
    }
  }
  // Linha de comando e esquema em maiúsculas (o Windows não diferencia).
  isMobile = false;
  isAndroid = false;
  const argsCasos = <List<String>, List<String>>{
    ['--connect', '$id@servidor.example']: ['tratado=false', '(nada)'],
    ['--terminal-admin', '$id@servidor.example']: ['tratado=false', '(nada)'],
    ['--connect', '$id', '--password', 'p@ss']: ['tratado=true', 'remoto id=$id', 'senha=p@ss'],
    ['--connect', '$id', '--password', 'p@ss', '--request-approval']: ['tratado=true', 'remoto id=$id senha=null', 'metodo=request-approval'],
    ['--terminal-admin', '$id']: ['tratado=true', 'setEnv IS_TERMINAL_ADMIN=Y', 'terminal id=$id'],
    ['RUSTDESK://$id@servidor.example']: ['tratado=false', '(nada)'],
  };
  for (final a in argsCasos.keys) {
    total++;
    final r = await rodarArgs(a);
    for (final esperado in argsCasos[a]!) {
      confere(r.contains(esperado), 'argumentos $a: esperava "$esperado" em: $r');
    }
  }
  for (final link in ['RUSTDESK://$id@servidor.example', 'RustDesk://connect/$id@servidor.example']) {
    total++;
    final r = await rodar('uriString', link);
    confere(r.contains('tratado=false') && r.contains('(nada)'), 'link "$link": esperava recusa em: $r');
  }
  confere(f5IsUriLink('f5acessoremoto://$id'), 'f5IsUriLink recusou f5acessoremoto://');
  confere(f5IsUriLink('rustdesk://$id'), 'f5IsUriLink recusou rustdesk://');
  confere(!f5IsUriLink('--connect'), 'f5IsUriLink aceitou --connect');
  confere(!f5IsUriLink('https://servidor.example'), 'f5IsUriLink aceitou https://');
  print('links: $total casos x 2 esquemas, $falhas falha(s)');
  if (falhas > 0) {
    throw Exception('teste dos links falhou');
  }
}
