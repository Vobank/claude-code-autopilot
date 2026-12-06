# Autopilot Remote — o app do autopilot para o celular

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [**Português (Brasil)**](README.pt-BR.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Українська](README.uk.md)

Acompanhe o que o [autopilot](../README.md) está fazendo e controle-o pelo celular: etapa atual, prontidão, prazo, limites da assinatura, o que aguarda você, o log completo, além de **enviar uma instrução ao Claude** ou **parar a execução**.

- **App Android** (APK em [GitHub Releases](https://github.com/Vobank/claude-code-autopilot/releases)) ou **qualquer navegador do celular** (pode ser adicionado à tela inicial; no iPhone o ícone da tela inicial tem armazenamento próprio, então cole o link de pareamento nele uma vez).
- **Sem nuvem, sem conta:** um pequeno servidor no seu computador (Python 3.9+, só biblioteca padrão) serve o app e responde apenas a celulares pareados.
- **Ciente de conexão:** quando o computador não pode ser alcançado, o app mantém os últimos dados, mostra quando foram atualizados pela última vez, tenta de novo com pausas crescentes (o botão Tentar de novo age na hora) e uma mensagem enviada aparece como «na fila» até o Claude recebê-la, depois como «entregue».
- Toda resposta do computador também é assinada; uma resposta que falha na verificação não é exibida («resposta não autêntica»).
- Interface em **13 idiomas**, tema claro e escuro.

## Instalação

```text
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-remote@vobank
```

Depois, no projeto em que o autopilot roda, peça ao Claude **«start the autopilot phone app»** (ou execute `/autopilot-remote:start`). O Claude inicia o servidor em segundo plano.

Sem plugins do Claude Code: `python3 remote/server/autopilot_remote.py --project /path/to/project` (Windows: `py remote\server\autopilot_remote.py --project C:\path\to\project`).

## Parear o celular

1. O servidor abre sozinho uma **página de pareamento** no navegador do computador. É um arquivo local privado, `<config>/autopilot-remote/pair.html`, não um endereço web: o servidor não tem URL de pareamento. Use `--no-browser` para não abri-la. Com `--local` e sem `--host`, os QR codes apontam para 127.0.0.1; defina `--host` se o celular precisar escaneá-los.
2. Escaneie o QR code do **navegador** (o primeiro) com a câmera do celular e abra o link no navegador (não o pesquise); use *Adicionar à tela inicial* para ter um ícone. O código do **app Android** fica recolhido em “Tenho o app Android instalado”: instale primeiro o APK (página de Releases → `autopilot-remote-<version>.apk`); sem ele abre uma busca na web.
3. Celular e computador precisam estar na mesma rede. No Windows, permita o Python no firewall para **redes privadas** quando for solicitado.

Para desparear todos os celulares, pare o servidor e inicie-o de novo com `--new-token`.

## O que você pode fazer

| No celular | O que acontece no computador |
|---|---|
| Ver o status | Lê `.claude/autopilot/on` e `log.md`; os limites vêm de `~/.claude/autopilot-usage`, comparados com `five_hour_limit` / `weekly_limit` de `autopilot.conf` |
| Enviar uma instrução | Escreve um arquivo, `<config>/autopilot-remote/inbox/<owner session id>/<time>-<rand>.msg` (fora do projeto, gravado de forma atômica; no máximo 20 não entregues, de 2000 caracteres cada). Na próxima parada, o hook Stop da sessão dona as entrega todas ao Claude, em ordem e inteiras, como uma mensagem sua, as renomeia para `.sent` e as apaga na próxima parada do turno que elas iniciaram (se esse motivo se perdeu, um turno novo as recebe de novo, marcadas como «reenviado», até um dia após a entrega). |
| Parar | Escreve `.claude/autopilot/stop` (o mesmo arquivo que o Stop do painel do autopilot usa). O Claude termina a etapa atual, faz commit e resume. |
| Pausar / Retomar | Grava ou remove `.claude/autopilot/paused-user`. O Claude termina a etapa atual e espera; Retomar remove o arquivo. Se o Claude já estiver parado, digite qualquer mensagem no computador. |
| Abrir o log | Mostra `log.md` (até os últimos 64 KB) |

Para conversar com uma sessão que **não** está em autopilot, use o Remote Control no app oficial do Claude. O Autopilot Remote o complementa com um painel de relance e funciona sem conta do Claude no celular.

## Fora de casa

O servidor fala HTTP simples na sua rede local. Para alcançá-lo de qualquer lugar, coloque os dois dispositivos no [Tailscale](https://tailscale.com) (grátis para uso pessoal, criptografado de ponta a ponta):

```bash
tailscale serve --bg 8787                                          # HTTPS at https://<pc>.<tailnet>.ts.net
python3 remote/server/autopilot_remote.py --project . --local --host https://<pc>.<tailnet>.ts.net
```

`--local` escuta somente neste computador (o Tailscale serve encaminha para ele). `--host` é lembrado e coloca esse endereço nos QR codes de pareamento. **Não** exponha o servidor à internet pública com redirecionamento de portas; se usar um túnel (p. ex. Cloudflare Tunnel), proteja-o também com o controle de acesso do túnel.

## Ligar o PC quando ele está desligado (opcional, vobank-wake)

Um computador desligado não consegue responder ao celular. O [vobank-wake](https://github.com/Vobank/vobank-wake) (`/plugin install wake@vobank`) é um programa à parte: um pequeno auxiliar sempre ligado em casa (Raspberry Pi, celular Android antigo, NAS) envia o pacote Wake-on-LAN. Abra o link de pareamento dele (`vobank-wake://pair?...`, ele imprime um QR code) no app Android e a tela “Não foi possível alcançar o computador” ganha um botão **Ligar o PC** que abre a página do próprio relay, onde o pedido assinado é feito; **Esquecer o relay de ativação** o remove. A PWA apenas o menciona (quem serve a PWA é o PC); se você não usar, nada muda. Enquanto houver um relé salvo, o aviso que a página principal mostra quando o computador não responde também mostra **Computador desligado? Ligue-o**, que abre essa tela. Sem um dispositivo sempre ligado em casa? O modo check-in do vobank-wake (o PC suspende em vez de desligar) não precisa de um; o próprio botão para o celular vem de `checkin enable`.

## Opções do servidor

| Opção | Significado |
|---|---|
| `--project DIR` | Projeto a observar; repita para vários. **Substitui** a lista lembrada em `~/.claude/autopilot-remote.json`. Padrão: a lista lembrada, senão a pasta atual |
| `--add-project DIR` | Adiciona um projeto à lista lembrada, mantendo os outros (a skill de início usa isso) |
| `--port N` | Porta (padrão 8787, lembrada) |
| `--local` | Escuta somente em 127.0.0.1 (atrás do Tailscale serve ou de um túnel; lembrado); sem `--host`, os QR codes apontam para 127.0.0.1 |
| `--lan` | Volta a escutar na rede local (desfaz um `--local` lembrado) |
| `--stop` | Para o servidor em execução neste computador; inicie-o de novo para adicionar um projeto |
| `--host NAME` | Endereço dos links de pareamento: um nome/IP ou uma origem completa como `https://pc.tailnet.ts.net` (lembrado) |
| `--new-token` | Emite um token novo; todos os celulares pareados precisam parear de novo |
| `--no-browser` | Não abre a página de pareamento automaticamente (o arquivo ainda é gravado) |
| `--autostart on\|off\|status` | Iniciar o servidor ao entrar no sistema, para que a página do celular funcione sempre que o PC estiver ligado (`on`, sem direitos de administrador); `off` remove, `status` mostra. Exige um projeto iniciado uma vez (`/autopilot-remote:start`) |

## Segurança

- **O token nunca trafega pela rede.** Um token aleatório de 256 bits (`~/.claude/autopilot-remote.json`, modo 600) é compartilhado uma única vez pelo QR code de pareamento (no fragmento da URL, que os navegadores nunca enviam nem registram). Depois disso, toda chamada de API é assinada: cabeçalhos `X-AR-Time`, `X-AR-Nonce` e `X-AR-Sig` (HMAC-SHA256). Uma requisição vale 120 s após ser assinada e cada nonce é aceito uma só vez, então quem escuta o Wi-Fi vê assinaturas, não o token, e não consegue repetir nem alterar requisições.
- **Não é criptografado: fique atento.** Status, texto do log e suas instruções trafegam em HTTP simples na LAN e podem ser lidos por alguém que esteja farejando o Wi-Fi. Em redes em que você não confia, use o Tailscale (criptografado).
- **Use o app Android em vez do navegador em redes que você não controla.** O app Android traz a sua própria cópia do app web e guarda o token no armazenamento privado; a versão de navegador/tela inicial carrega o código a partir do endereço do computador e guarda o token no armazenamento do navegador para esse endereço: se o celular depois entrar em outra rede em que outra máquina responde nesse mesmo endereço (Wi-Fi de hotel), ou alguém na sua rede falsificar o computador, essa máquina pode servir a própria página e ler o token. Para a versão de navegador fora de casa, use HTTPS via `tailscale serve`; em redes não confiáveis, revogue com `--new-token` em caso de dúvida.
- **Sem endpoint de pareamento.** O servidor grava `<config>/autopilot-remote/pair.html` como arquivo local privado e o abre; `/pair` e `/pair/info` não existem, então um proxy reverso ou túnel não consegue vazar o token.
- **Limitação de taxa:** só assinaturas inválidas são contadas (20 por endereço a cada 10 minutos); uma assinatura válida nunca é bloqueada. No máximo 32 conexões (8 por endereço), corpo de requisição de até 16 KB.
- **As instruções ficam fora do projeto:** `<config>/autopilot-remote/inbox/<session id>/*.msg`, um arquivo por mensagem, gravado de forma atômica; no máximo 20 não entregues, de 2000 caracteres. Nada dentro do projeto é tratado como mensagem do celular, então um repositório clonado não consegue plantar uma.
- **Superfície de escrita estreita:** o servidor grava apenas esses arquivos de mensagem e `stop`, `paused-user` (nos projetos que você listou, somente enquanto o autopilot roda). Ele nunca executa comandos nem lê outros arquivos.
- **As instruções são entrada confiável por design:** quem tem o token pode dizer ao Claude o que fazer, exatamente como digitando no chat. Trate a página de pareamento e `~/.claude/autopilot-remote.json` como uma senha; `--new-token` revoga todos os celulares.

Documentação completa: [README.md (inglês)](README.md)

**Visão da sessão**: a seção somente leitura «Sessão (ao vivo)» de cada projeto (`GET /api/session`, atualizada a cada 3 s) mostra o que o Claude faz no terminal: suas mensagens, as respostas e uma linha por chamada de ferramenta (nome e descrição). De propósito não mostra saídas de comandos, conteúdo de arquivos nem entradas de ferramentas, pois é onde ficam os segredos; chaves óbvias são mascaradas. É o melhor esforço: as próprias respostas do Claude podem citar conteúdo de arquivos. Com um grande atraso (mais de 400 entradas novas), o servidor devolve só as 400 mais recentes, sem mais páginas, e a página mostra a linha «(entradas anteriores omitidas)».
