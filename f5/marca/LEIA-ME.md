# Arquivos da marca F5 (ícones e logos)

O `f5/marca.sh` copia os arquivos desta pasta para os lugares que o RustDesk usa. Os nomes abaixo
são fixos. Sem eles, o script para antes de trocar qualquer coisa e diz o que falta; ele também
confere que cada PNG tem o tamanho certo.

Origem: `C:\dev\marca-f5-para-o-fork.zip` (logo oficial, fundo transparente), entregue em 23/12/2026.
Copie para cá com estes nomes e faça o commit (o `.gitignore` do RustDesk ignora `*.png`; a
exceção para esta pasta já está no `.gitignore`).

| Arquivo aqui | O que é | Tamanho |
|---|---|---|
| `icone-32.png` | ícone quadrado | 32 x 32 |
| `icone-64.png` | ícone quadrado | 64 x 64 |
| `icone-128.png` | ícone quadrado | 128 x 128 |
| `icone-256.png` | ícone quadrado | 256 x 256 |
| `icone-512.png` | ícone quadrado | 512 x 512 |
| `icone-1024.png` | ícone quadrado | 1024 x 1024 |
| `icone.ico` | ícone do Windows, com várias resoluções dentro (16 a 256) | — |
| `logo-tema-claro.png` | logo horizontal para fundo **claro** (nome da F5 em letra **escura**) | 640 x 200, RGBA (a tela mostra em até 300 x 60, sem distorcer) |
| `logo-tema-escuro.png` | logo horizontal para fundo **escuro** (nome da F5 em letra **clara**) | idem |

## Para onde cada um vai

| Origem | Destino | Plataforma |
|---|---|---|
| `icone.ico` | `res/icon.ico` (exe do Rust, MSI, instalador), `res/tray-icon.ico` (bandeja), `flutter/windows/runner/resources/app_icon.ico` (programa), `flutter/assets/icon.ico` (atalhos) | Windows |
| `icone-32/64/128.png` | `res/32x32.png`, `res/64x64.png`, `res/128x128.png` | todas (AppImage, bundle) |
| `icone-256.png` | `res/128x128@2x.png` (ícone do deb/rpm), `flutter/assets/icon.png` e `flutter/assets/icon.svg` (ícone dentro da interface) | todas |
| `icone-512.png` | `res/scalable.svg` (SVG com o PNG embutido) | Linux |
| `icone-1024.png` | `res/icon.png`, `res/mac-icon.png` | todas / macOS |
| `icone-32` a `icone-1024` | `flutter/macos/Runner/AppIcon.icns` (montado pelo script) | macOS |
| `icone-64.png` | `res/mac-tray-dark-x2.png`, `res/mac-tray-light-x2.png` (bandeja; o macOS usa só o contorno) | macOS |
| `logo-tema-claro.png` | `flutter/assets/logo_light.png` (a interface usa no tema claro) | todas |
| `logo-tema-escuro.png` | `flutter/assets/logo_dark.png` (a interface usa no tema escuro) | todas |

A logo aparece no alto da coluna da esquerda da janela principal (`loadLogo()` em
`flutter/lib/common.dart`, chamada em `flutter/lib/desktop/pages/desktop_home_page.dart`).
