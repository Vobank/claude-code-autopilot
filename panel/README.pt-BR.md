# Autopilot Panel

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [**Português (Brasil)**](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

Um painel ao vivo para o plugin [autopilot](../README.md), desenhado pelo Claude Code ao lado do chat: no terminal, no app desktop, no VS Code e no app móvel do Claude (via Remote Control).

Ele mostra:

- se o autopilot está ligado neste projeto, qual sessão é dona da execução e o tempo restante até o prazo;
- o objetivo, no que a execução trabalha agora, o último passo concluído e a prontidão, lidos de `.autopilot/log.md` (numa execução iniciada por uma versão anterior do plugin, de `.claude/autopilot/log.md`);
- os limites de assinatura de 5 horas e semanal como barras, com o limiar em que o autopilot para e o tempo até o reinício;
- botões para alterar os limiares (`five_hour_limit`, `weekly_limit`, `idle_limit`), salvos direto em `~/.claude/autopilot.conf` (comentários e demais linhas são preservados);
- um botão **Stop autopilot** (só na sessão dona da execução): grava o arquivo separado `.claude/autopilot/stop` (`stop=1`). Na próxima parada da sessão, o Stop hook desliga a execução; ela conclui o passo atual, faz commit e resume. Nada é cortado no meio de uma edição;
- uma notificação quando a execução para sozinha ou adiciona um item em «Waiting for you» (com o Remote Control conectado, chega ao seu celular).

O painel abre sozinho quando uma sessão começa em um projeto com o autopilot ligado. Abra quando quiser com `/autopilot-panel`. Os rótulos seguem `lang=` em `autopilot.conf` (`en`, `ru`, `zh-CN`, `es`, `pt-BR`, `de`, `fr`, `it`, `ja`, `ko`, `tr`, `pl`, `uk`; aliases `zh`, `pt`; qualquer outro valor vira `en`).

## Instalação

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-panel@vobank
```

Exige uma versão do Claude Code com plugins de function hooks (2.1.330 ou superior); funciona junto com o plugin `autopilot` ou com uma instalação independente do autopilot. Só lê os arquivos de `.claude/autopilot/` e `.autopilot/` do projeto e grava exatamente três coisas: `autopilot.conf` quando você aperta um botão de limiar; `.claude/autopilot/stop` quando você aperta Stop; e `~/.claude/autopilot-usage` após cada turno, a partir dos números de limites que o Claude Code informa para esta sessão. Assim os dados de limites do hook ficam atualizados onde não há linha de status no terminal (app desktop, VS Code, celular). Não faz chamadas de rede.

## Desenvolvimento

```
claude plugin validate panel
claude plugin test panel
```

Documentação completa: [README.md (inglês)](README.md).
