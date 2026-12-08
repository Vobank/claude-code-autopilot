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

Cada requisição é assinada com um token que nunca trafega pela rede, então não pode ser repetida nem alterada. Na
rede local o tráfego em si não é criptografado; fora de casa, use o Tailscale. Detalhes: [docs/security.md](docs/security.md).

## Documentação

- [Guia](docs/guide.md) (inglês): pareamento, todos os recursos, fora de casa, opções do servidor, compilação do app Android, testes
- [Segurança](docs/security.md) (inglês): modelo de ameaças, fluxo de dados, todas as regras

Documentação completa: [README.md (inglês)](README.md)
