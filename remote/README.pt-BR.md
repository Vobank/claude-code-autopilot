# Autopilot Remote — o app do autopilot para o celular

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [**Português (Brasil)**](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

Acompanhe o que o [autopilot](../README.md) está fazendo e controle-o pelo celular: etapa atual, prontidão, prazo, limites da assinatura, o que aguarda você, o log completo, além de **enviar uma instrução ao Claude** ou **parar a execução**.

## Início rápido

1. Instale, no Claude Code:

   ```text
   /plugin marketplace add Vobank/claude-code-autopilot
   /plugin install autopilot-remote@vobank
   ```

2. No projeto em que o autopilot roda, diga **«inicie o app do autopilot no celular»** (ou execute `/autopilot-remote:start`).
3. Uma página de pareamento abre no computador. Escaneie o QR code dela com a câmera do celular.

O celular precisa estar na mesma rede Wi-Fi do computador, ou os dois no [Tailscale](https://tailscale.com) quando você estiver fora de casa.
Use o app Android (APK em [Releases](https://github.com/Vobank/claude-code-autopilot/releases)) ou qualquer navegador do celular.

## O que você pode fazer

- **Acompanhar** a etapa atual, o progresso, o prazo, os limites, o que espera por você, o log e a sessão ao vivo (`/api/session`).
- **Conduzir:** enviar uma instrução ao Claude, pausar, retomar ou parar a execução.
- **Decidir:** aprovar, vetar ou questionar as escolhas que o autopilot fez por conta própria.
- **Acordar o PC** quando ele está desligado, com o opcional [vobank-wake](https://github.com/Vobank/vobank-wake).
- Interface em **13 idiomas**, tema claro e escuro. Sem nuvem, sem conta: um pequeno servidor no seu computador.

## Segurança

O servidor fala HTTP puro (sem TLS) e, por padrão, escuta em todas as interfaces de rede (`0.0.0.0`), então qualquer pessoa na mesma rede pode alcançá-lo. Cada requisição é assinada com um token que só aparece no seu computador (QR code) e nunca trafega pela rede, por isso quem está na rede não consegue enviar comandos nem repetir ou alterar requisições. Mas **nada é criptografado**: status, texto do log, a sessão ao vivo e suas instruções podem ser lidos por quem espionar a rede, e no navegador do celular (não no app Android) o código da página não é autenticado, então um man-in-the-middle poderia substituí-lo e roubar o token. Configurações seguras: uma rede doméstica confiável, ou `--local` (somente 127.0.0.1) atrás do [Tailscale](https://tailscale.com) (`tailscale serve`) ou de outro túnel/VPN. Nunca exponha o servidor à internet. Detalhes: [docs/security.md](docs/security.md).

## Documentação

- [Guia](docs/guide.md) (inglês): pareamento, todos os recursos, fora de casa, opções do servidor, compilação do app Android, testes
- [Segurança](docs/security.md) (inglês): modelo de ameaças, fluxo de dados, todas as regras

Documentação completa: [README.md (inglês)](README.md)
