# Autopilot for Claude Code

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [**Português (Brasil)**](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

**Site:** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/pt-BR/index.html) — todos os plugins Vobank para Claude Code em um só lugar

**Faça o Claude Code continuar trabalhando no seu projeto até você desligar.**
O Autopilot planeja a arquitetura antes de escrever código, constrói em fatias verticais verificadas,
roda seus controles de qualidade a cada mudança, chama um revisor independente para desmontar o trabalho
e continua por horas, sem dizer "Pronto!" depois de vinte minutos.

[Como foi feito](docs/how-it-was-built.md) (em inglês): quem fez o quê e o que deu errado.

https://github.com/user-attachments/assets/1572c118-cd64-4423-b9dd-48fb04c12352

```
> enable autopilot
Autopilot is on. To pause: Esc, then "stop". To switch off: "turn off autopilot". To ask how much is left: Esc and ask.

  ● Discover   read code, ran tests: 3 failing, no CI, no lint config
  ● Bar        22 criteria for a finished product (benchmarked against 3 similar projects)
  ● Architect  docs/architecture.md · ADR 0001 storage: SQLite vs JSON files · ADR 0002 CLI framework
  ● Skeleton   one command builds, tests and lints · CI on Linux/macOS/Windows
  ● Slice 1/9  import with validation · micro-design → tests → gates green → commit
  ● Review     independent reviewer: 2 major, 5 minor → added to the plan
  ...
  Readiness 64% (14/22) · about 3–5 h left · 5h limit: 41%
```

<p align="center"><img src="remote/docs/screenshots/phone-demo.gif" alt="O app de celular do autopilot durante uma execução de demonstração: a prontidão sobe de 30% para 100% enquanto a etapa atual e o último item concluído mudam" width="300"></p>
<p align="center"><sub>Acompanhe a execução pelo celular; o <a href="remote/README.md">app de celular</a> também envia instruções e pode interrompê-la (projeto de demonstração).</sub></p>

## O que ele faz

- **Trabalha até você parar.** Um hook Stop manda o Claude de volta ao trabalho. A execução termina quando você disser, em um prazo, em um limite de uso ou quando duas revisões independentes seguidas encontram apenas detalhes. Se a sessão dele morrer (uma falha, um reinício), a linha de status avisa e diz como retomá-la.
- **Planeja antes de construir.** Primeiro a arquitetura e uma régua escrita de critérios verificáveis, depois fatias verticais verificadas.
- **Prova o próprio trabalho.** Seus controles de qualidade a cada mudança, um revisor independente e um recibo do que foi realmente executado.
- **Mantém seu código seguro.** Branch própria com tag de reversão, apenas commits locais, nunca um push, a menos que você ative `deliver=pr`: aí ele envia só essa branch e abre um pull request em rascunho para você revisar. Uma chave de assinatura que pede senha ou um toque não o trava: com `sign=auto` (padrão) os commits da execução são feitos sem assinatura, sua configuração do git fica intacta, e ele diz como assiná-los no merge. Cada início verifica primeiro se as proteções funcionam.
- **Respeita seus limites.** Para nos limiares de 5 horas e semanal que você definir (70% por padrão; o semanal não vale aos domingos por padrão nem nas 24 horas antes do reset semanal), ou em um valor que você indicar para uma execução; além disso, distribui o consumo para que uma janela não se esgote muito antes do reset (a mensagem "use it all" suspende isso para a janela atual).

## Instalação

No Claude Code:

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

Depois reinicie o Claude Code e execute `/autopilot:try`: uma verificação de dois minutos de que tudo funciona. Também há um instalador
guiado ([install.sh / install.ps1](https://github.com/Vobank/claude-code-autopilot/releases/latest), [detalhes](install/README.md)).

Depois do primeiro `enable autopilot`, execute `/autopilot:doctor`: ele verifica se os dados de limite e o hook Stop estão configurados e indica uma correção para cada problema. Um aviso de que ainda não há dados de limite é normal até a linha de status rodar uma vez.

**Requisitos:** Claude Code com suporte a plugins, bash (no Windows: [Git for Windows](https://git-scm.com/download/win)),
git para o ponto de reversão, Python 3 (o início o usa para registrar a linha de status que anota seus limites e para definir o teto de bloqueios; sem ele os limites não são aplicados) e um login claude.ai Pro ou Max para as regras de limite. Windows, Linux e macOS. A sessão principal roda no Opus (Sonnet e Haiku funcionam, pior); no Fable ou Mythos ele não inicia — troque com `/model opus`.

**Atualização a partir da 2.2.x:** a primeira inicialização em um projeto que você já usou é recusada uma vez. O Autopilot guarda o
estado antigo de lado e imprime um comando que o coloca de volta.

## Uso

| Diga | O que acontece |
|---|---|
| `enable autopilot` | Inicia ou continua a partir do seu log |
| `enable autopilot for 3 hours` | Inicia com um prazo |
| `enable autopilot until 14% of the weekly limit` | Para quando o limite semanal chegar a 14% |
| Esc, depois `how much is left?` | Prontidão, tempo restante, o que espera por você |
| `turn off autopilot` · `/autopilot:stop` | Faz commit, escreve um relatório e um resumo. Um simples `stop` só pausa |
| `/autopilot:task <goal>` | Um trabalho em um mundo paralelo isolado, depois um relatório ([modo tarefa](docs/task-mode.md)) |
| `/autopilot:doctor` | Verifica a instalação e indica uma correção para cada problema |

Acompanhe uma execução pelo celular com o [app de celular](remote/README.md), ou ao lado do chat com o [painel](panel/README.md).

Permita os comandos de rotina ou mude o modo de permissões (Shift+Tab); caso contrário, o autopilot fica esperando suas aprovações. Execuções longas consomem muitos tokens: é para isso que existem as regras de limite. Para remover: [Uninstall](docs/guide.md#uninstall).

## FAQ

**O que ele faz quando um teste continua falhando?**
Tenta outra abordagem e reverte o que não ajudou. Após 3 tentativas fracassadas, registra o item em "Stuck" com o motivo e segue para outro trabalho. Nunca enfraquece nem apaga um teste ou uma barreira de qualidade para ficar verde. Os itens travados aparecem no log e no relatório final. Se não avançar durante várias paradas seguidas (`idle_limit`, padrão 3), o hook Stop desliga o autopilot.

## Documentação

- [Guia](docs/guide.md) (em inglês): configuração, limites, lições, segurança, solução de problemas, desinstalação, desenvolvimento
- [Como funciona](docs/how-it-works.md) · [Arquitetura](docs/architecture.md) · [Modo tarefa](docs/task-mode.md)
- [Segurança](SECURITY.md) · [Changelog](CHANGELOG.md) · [Contribuindo](CONTRIBUTING.md)

## Licença

[MIT](LICENSE)
