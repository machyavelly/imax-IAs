# iMax IA

App nativo para macOS (SwiftUI + WKWebView) com ChatGPT, Claude, Gemini e Grok numa
única janela, interface em inglês, modo claro/escuro e logins que ficam salvos.

Machyavelly Inc. 2026 — Version 2.1.3

## Versão 2.1.0

- **Idiomas**: pastas `Resources/*.lproj` com inglês (EUA), inglês (Reino Unido), alemão,
  francês, espanhol, italiano e português (Brasil) — interface, menus, avisos e Help.
  O app segue o idioma do Mac; para mudar só o iMax IA: Ajustes do Sistema › Geral ›
  Idioma e Região › Apps. Para acrescentar textos, edite `Localizable.strings` de cada pasta.
- **Abrir ao iniciar a sessão**: Preferences › General › Startup (usa `SMAppService`).
- **Bloqueador de anúncios** estilo AdGuard em todas as abas web (regras de conteúdo do
  WebKit + ocultar espaços vazios + pular anúncios em vídeo do YouTube), com lista de
  sites permitidos e "Allow Ads on This Site" no menu ••• do navegador. Login e IAs nunca
  são filtrados.
- **Preferences › Sidebar** redesenhada no padrão do macOS.
- **WhatsApp**: guarda toda mensagem que chega com o app aberto (qualquer chat, aberto ou
  não), com fotos, vídeos, áudios e documentos baixados e decifrados; avisa quando alguém
  apaga e mantém `Deleted Messages.txt` no arquivo.
- **Instagram e X**: vídeo completo, com som, a partir dos dados do próprio post.
- **Favoritos do Safari**: aparecem assim que o Acesso Total ao Disco é concedido, sem
  reabrir o app.
- **Gmail**: usa o mesmo login do Google do Gemini e tem página de login própria.

## Versão 2.0.0

- **Preferences**: Files ganhou aba própria; Compatibility virou um submenu dentro de General.
- **Sidebar**: botão **+ Add** para adicionar qualquer IA pelo endereço (ícone genérico
  do SF Symbols, funciona igual às outras e recebe arquivos; botão direito › Remove);
  itens de todas as seções arrastáveis como no Finder; Locations agora é **Files** e
  Cloud agora é **Clouds**.
- **Browser**: dois navegadores, **Safari** e **Chrome** (user agent do Chrome no Windows),
  cada um com suas abas. Barra de favoritos removida; os favoritos aparecem ao clicar
  na barra de endereço, incluindo os Favoritos do Safari de verdade (precisa de
  **Full Disk Access** para o iMax IA; leitura sempre atualizada, só do Safari → app).
- **Files**: toolbar personalizável (⌘-arrastar ou Customize Toolbar…), barra de envio
  cinza do macOS, botão de arquivos ocultos consertado com ícone novo, campo "Search".
- **Clouds**: Send to AI no botão direito e Share › Send Next Download To; ícones novos
  do Google Drive.
- **Social**: WhatsApp com a coluna de botões à direita e mensagens apagadas guardadas
  (`~/Library/Application Support/iMax IA/WhatsApp Archive`); Instagram e X com
  Download to Mac e Send to AI em fotos e vídeos; **Gmail** adicionado.
- Menu Window sem "About iMax IA" e "iMax IA Help".

## Assinatura (para o Keychain parar de pedir senha)

Rode **uma vez** `./make-signing-identity.sh`. Ele cria o certificado pessoal
"iMax IA Signing" no seu Keychain, e o `build.sh` passa a assinar sempre com ele.
Na primeira abertura depois disso o macOS pergunta uma última vez — digite a senha e
clique em **Always Allow**. Sem isso, cada build tem assinatura nova e o macOS volta a
pedir a senha (WhatsApp, senhas salvas).

## Como compilar

```bash
cd "iMax IA"
chmod +x build.sh
./build.sh                # ou ./build.sh --universal
open "iMax IA.app"
```

Se a compilação falhar, mande as primeiras linhas do erro:

```bash
./build.sh 2>&1 | head -40
```

Requisitos: macOS 13 ou mais novo e as Command Line Tools (`xcode-select --install`).
O script compila, gera o ícone `.icns` e monta o `.app` — não precisa de projeto no Xcode.

Na primeira execução o macOS pode avisar que o app é de um desenvolvedor não
identificado (assinatura ad-hoc): botão direito no app → **Abrir**, ou Ajustes do
Sistema → Privacidade e Segurança → **Abrir mesmo assim**.

## Novidades desta versão

- Nome **iMax IA**, ícone próprio, About e Help dedicados (menus ⌘? e iMax IA › About).
- **Modo escuro**: Preferences › Appearance → Light / Dark / Match system.
- **Ícones das IAs na sidebar**: PNGs 128 px embutidos no app (`Resources/icons`),
  em três variantes por serviço — light, dark e color. Nada é baixado em tempo de
  execução. Preferences › Appearance › Sidebar icons alterna entre "Match system"
  (claro/escuro automático) e "Colorful".
- **Trademarks** no About e no Help: cada assistente com a empresa dona da marca, mais
  o aviso de que as logos são marcas registradas usadas só para identificar os serviços
  e de que o iMax IA é um cliente independente, sem vínculo com essas empresas.
- **Painel de erro** sobre a área web quando uma página não carrega, com Reload,
  Open sign-in page, Open in browser e troca de user agent.
- **Preferences › Compatibility**: escolher a identidade de navegador por serviço.

## O Gemini não carregava — o que mudou

O Google recusa login quando a webview se identifica como Safari embarcado
(`disallowed_useragent`), e a página fica em branco sem avisar nada. Agora:

1. O Gemini usa por padrão o user agent do **Chrome**; os outros continuam no Safari.
2. Toda falha de carregamento aparece em tela, com a mensagem real do WebKit, em vez
   de página branca.
3. O botão **Open sign-in page** manda para `accounts.google.com` com retorno para o
   Gemini — às vezes o Google só aceita entrar por ali primeiro.
4. Se ainda assim travar: Preferences › Sessions › "Sign out / clear data" no Gemini e
   tente de novo; ou alterne o user agent no próprio painel de erro.

Se nenhuma das opções passar, me avise — aí o caminho é fazer o login do Google por
`ASWebAuthenticationSession` (navegador do sistema) e devolver a sessão para o app.

## Sidebar

Seis seções; a ordem muda em Preferences › Sidebar (arraste) ou pelo botão direito no
título da seção (Move Section Up/Down):

- **iMax AI's** — ChatGPT, Claude, Gemini, Grok. Solte um arquivo em cima para enviar.
- **Pin** — conversas fixadas (⌘D), arrastáveis, em
  `~/Library/Application Support/iMax IA/pins.json`.
- **Locations** — começa em **Computer** (raiz, discos primeiro). Fundo branco como o
  Finder, quatro modos como o Finder (Icons / List / Columns / Gallery), breadcrumb clicável, **Quick Look**,
  **busca por Spotlight** (pasta atual ou o Mac inteiro) e as ações do Finder: New
  Folder, Rename, Duplicate, Copy, Paste, Move to Bin, Reveal in Finder, Copy Path.
- **Cloud** — Google Drive, OneDrive, MEGA e Dropbox como abas web (iCloud removido).
- **Browser** — navegador com abas (⌘T / ⌘W) abaixo da barra de endereço, bookmarks
  (estrela, ⌥⌘B para a barra, janela de gerenciamento com import/export em HTML ou
  JSON) e toolbar reordenável arrastando um botão sobre o outro.
- **Social** — WhatsApp, Instagram e X.

### Ícones de Cloud e Social

O app usa PNGs em `Resources/icons` quando existem, no mesmo esquema das IAs:
`<id>_light.png`, `<id>_dark.png`, `<id>_color.png`. Ids: `gdrive`, `onedrive`,
`mega`, `dropbox`, `whatsapp`, `instagram`, `x`. Sem o arquivo, desenha um símbolo
do sistema (o X usa a letra 𝕏). Me mande os PNGs e eu embuto, como fiz com as IAs.

## Gemini / Google e passkeys

O Google recusa login que ele julga estar dentro de um app. Na ordem do que tentar:

1. **Firefox** como identidade de navegador (padrão do Gemini) — é a que mais passa,
   porque Firefox e WebKit expõem o mesmo conjunto de APIs.
2. **Chrome**, que agora vem com `navigator.userAgentData` e `window.chrome`
   injetados para combinar com a string anunciada.
3. **"Always open in my browser"** (painel de erro ou Preferences › Compatibility):
   a aba passa a abrir no navegador padrão, onde passkey e o app Passwords funcionam.

Passkey (Touch ID) **não funciona em webview de app nenhum** que não seja navegador:
a Apple exige um entitlement concedido só a navegadores aprovados. O mesmo vale para o
preenchimento automático do app Passwords. Por isso o iMax IA tem o Keychain próprio.

## Senhas (Keychain)

Preferences › Passwords guarda usuário e senha por aba no **Keychain de login** deste
Mac (via Security framework, entradas `com.machyavelly.imaxia.<tab>`). ⌥⌘P preenche a
aba atual; há opção de preencher sozinho quando uma página de login aparece e de exigir
Touch ID antes. O app preenche o formulário mas **nunca envia** — você clica em entrar.

Senhas salvas no Safari ficam no app Passwords, que apps de terceiros não leem; por
isso existe o botão "Open Passwords" para copiar de lá.

## Enviar páginas e downloads para as IAs

O avião de papel nas barras do Browser, Cloud e Social tem:
- **Send Link** — título e endereço da página no campo de mensagem da IA (sem enviar).
- **Send Page Text** — o texto da página anexado como .txt (bom para páginas logadas,
  documentos privados, posts).
- **Send Download** — o último arquivo baixado naquela aba (Drive, OneDrive, Dropbox,
  MEGA). Downloads vão para a pasta Downloads.

## Atalhos## Gemini / Google e passkeys

O Google recusa login que ele julga estar dentro de um app. Na ordem do que tentar:

1. **Firefox** como identidade de navegador (padrão do Gemini) — é a que mais passa,
   porque Firefox e WebKit expõem o mesmo conjunto de APIs.
2. **Chrome**, que agora vem com `navigator.userAgentData` e `window.chrome`
   injetados para combinar com a string anunciada.
3. **"Always open in my browser"** (painel de erro ou Preferences › Compatibility):
   a aba passa a abrir no navegador padrão, onde passkey e o app Passwords funcionam.

Passkey (Touch ID) **não funciona em webview de app nenhum** que não seja navegador:
a Apple exige um entitlement concedido só a navegadores aprovados. O mesmo vale para o
preenchimento automático do app Passwords. Por isso o iMax IA tem o Keychain próprio.

## Senhas (Keychain)

Preferences › Passwords guarda usuário e senha por aba no **Keychain de login** deste
Mac (via Security framework, entradas `com.machyavelly.imaxia.<tab>`). ⌥⌘P preenche a
aba atual; há opção de preencher sozinho quando uma página de login aparece e de exigir
Touch ID antes. O app preenche o formulário mas **nunca envia** — você clica em entrar.

Senhas salvas no Safari ficam no app Passwords, que apps de terceiros não leem; por
isso existe o botão "Open Passwords" para copiar de lá.

## Enviar páginas e downloads para as IAs

O avião de papel nas barras do Browser, Cloud e Social tem:
- **Send Link** — título e endereço da página no campo de mensagem da IA (sem enviar).
- **Send Page Text** — o texto da página anexado como .txt (bom para páginas logadas,
  documentos privados, posts).
- **Send Download** — o último arquivo baixado naquela aba (Drive, OneDrive, Dropbox,
  MEGA). Downloads vão para a pasta Downloads.

## Atalhos

| Atalho | Ação |
|---|---|
| ⌘1 … ⌘4 | ChatGPT / Claude / Gemini / Grok |
| ⌘R | Recarregar |
| ⇧⌘W | Descarregar o assistente atual (libera RAM) |
| ⌘D | Fixar / desafixar a conversa atual |
| ⌥⌘P | Preencher a senha salva |
| ⌘T / ⌘W | Nova aba / fechar aba no Browser |
| ⌥⌘T | Mostrar ou ocultar a toolbar |
| ⌃1 … ⌃4 | Locations: envia o arquivo selecionado ao ChatGPT / Claude / Gemini / Grok |
| ⌘, | Preferences |
| ⌘? | Help |

## Como ele economiza memória

- **WhatsApp sempre ligado**: abre junto com o app e nunca é descarregado, para as
  mensagens continuarem chegando; não conta no limite de páginas.
- **Cache até 1 GB** (500 MB / 1 GB / 2 GB em Preferences): esvazia primeiro o cache
  dos sites que você não está usando. Cookies e dados de login nunca são apagados.

- **No máximo 2 páginas carregadas** (configurável em Preferences › General › Memory):
  abrir uma terceira descarrega a usada há mais tempo.
- **Pressão de memória do macOS**: ao primeiro aviso do sistema, tudo exceto a página
  da frente é descarregado.
- Página que sai da tela pausa áudio e vídeo.


- A webview de cada serviço só é criada quando você abre aquele serviço.
- Assistente parado é descarregado automaticamente (padrão: 5 min, configurável);
  o processo de conteúdo web morre e a RAM volta. O login continua salvo.
- Um único `WKProcessPool` e um único `WKWebsiteDataStore` para todos.
- Áudio/vídeo só toca com clique do usuário.

## Estrutura

```
Sources/AIService.swift     os 4 serviços (URL, ícones, user agent, domínios)
Sources/IconStore.swift     estilo de ícone + carregamento dos PNGs locais
Sources/WebViewPool.swift   webviews, popups de login, erros, políticas de link
Sources/ServiceStore.swift  seleção atual, tema, timer de descarte
Sources/ContentView.swift   sidebar + área web + painel de erro
Sources/SettingsView.swift  Preferences (aparência, memória, compatibilidade, sessões)
Sources/AboutView.swift     janela About
Sources/HelpView.swift      janela Help
Sources/SidebarModel.swift  itens da sidebar, pins (JSON), locations, clouds
Sources/WebTarget.swift     alvos web (assistentes, cloud, social, browser)
Sources/BrowserView.swift   aba Browser e abas de site (cloud/social)
Sources/FileBrowserView.swift  navegador de arquivos (Icons/List/Details) + Send to
Sources/KeychainStore.swift senhas no Keychain + script de preenchimento
Sources/PasswordsView.swift aba Passwords das Preferences
Sources/AppLog.swift        log de exceções em ~/Library/Logs/iMax IA
Sources/iMaxIAApp.swift     entrada do app, menus e atalhos
Resources/AppIcon.icns      ícone do app (usado direto no bundle)
Resources/AppIcon.png       mesma arte em PNG 1024 (fallback do build)
Resources/logo-imax.png     logo "M" 512 px, copiada para o bundle
Resources/icons/*.png       ícones dos assistentes (light / dark / color)
build.sh                    compila e monta o .app
```

Para adicionar outra IA (Perplexity, DeepSeek, Mistral…), basta um item novo em
`AIService.all`.
