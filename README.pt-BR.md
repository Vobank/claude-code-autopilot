# Autopilot for Claude Code

[English](README.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [**Português (Brasil)**](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

**Site:** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/pt-BR/index.html) — todos os plugins Vobank para Claude Code em um só lugar

**Transforme o Claude Code em uma equipe de engenharia sênior que trabalha até você desligá-lo.** O Autopilot planeja a arquitetura antes de escrever código, constrói em fatias verticais verificadas, roda seus quality gates a cada mudança, chama um revisor independente para desmontar o trabalho e continua por horas, sem um «Pronto!» depois de vinte minutos.

> Dois termos usados abaixo. **Bar** = a definição de «pronto»: uma lista escrita de critérios verificáveis para o seu projeto. **Stop hook** = um hook do Claude Code que roda quando o Claude tenta encerrar o turno; o autopilot o usa para mandar o Claude de volta ao trabalho.

## Antes de executar

- **Segurança do Git.** O autopilot cria e muda para uma nova branch `autopilot/YYYYMMDD-HHMM`, faz commit nela das suas alterações não commitadas em arquivos *rastreados* como «State before autopilot» e marca o início com a tag `autopilot-start-YYYYMMDD-HHMM`; a sua própria branch não é tocada. Tudo depois disso são apenas commits locais: nunca faz push. Diga `roll everything back` para voltar à tag. Sem repositório, ele executa `git init` localmente (nunca no diretório pessoal nem na raiz do sistema de arquivos), cria um `.gitignore` se não houver e faz commit dos arquivos do projeto como ponto de partida (segredos continuam não rastreados); sem git não há ponto de reversão. `.claude/autopilot/` (seu estado) é adicionado a `.git/info/exclude`.
- **Configurações que ele altera.** `~/.claude/settings.json`: define `statusLine` (uma existente é salva e continua sendo exibida); o script da linha de status é copiado para `~/.claude/hooks/`. O `.claude/settings.local.json` do projeto: define `CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` como `"1000"` (somente neste projeto) e também `statusLine` quando as configurações compartilhadas do projeto definem a sua própria. O Claude Code pode pedir a sua permissão. O `.claude/settings.json` compartilhado do projeto nunca é editado. Lista completa e desinstalação: [README.md](docs/guide.md#uninstall).
- **Primeira execução.** A configuração do limite de bloqueios só vale para sessões novas, então a primeira execução pode parar após cerca de 8 rodadas: digite `claude --continue` e ela segue.

## Instalação

No Claude Code:

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

Em um shell: `claude plugin marketplace add Vobank/claude-code-autopilot && claude plugin install autopilot@vobank`.

**Atualizando da 2.2.x ou anterior:** o primeiro `enable autopilot` em um projeto onde você já trabalhou é recusado uma vez: o autopilot só continua o estado que ele mesmo registrou ao iniciar neste computador. Ele move os arquivos antigos de `.claude/autopilot`, sem lê-los, para `~/.claude/autopilot-untrusted/` e mostra um comando que os devolve. Execute-o (ou não, para começar do zero) e diga `enable autopilot` de novo.

### Experimente

Abra qualquer projeto no Claude Code e digite:

```
enable autopilot for 1 hour
```

Ele para sozinho após uma hora; para encerrar antes, diga `turn off autopilot` (um simples `stop` apenas pausa).

Opcional: `/plugin install autopilot-panel@vobank` adiciona um painel ao vivo ao lado do chat (veja [panel/README.md](panel/README.md)); `/plugin install autopilot-remote@vobank` adiciona um pequeno servidor local e um app para acompanhar a execução e controlá-la pelo celular (veja [remote/README.md](remote/README.md)).

**Requisitos:** Claude Code; bash (nativo no macOS/Linux; no Windows, [Git for Windows](https://git-scm.com/download/win)); git é opcional (ponto de reversão). As regras de limites exigem login claude.ai Pro/Max: só assim o Claude Code informa o uso dos limites. macOS: compatível a partir da versão 2.2.0 (com /bin/bash 3.2, [#2](https://github.com/Vobank/claude-code-autopilot/issues/2)).

## Uso

| Diga | O que acontece |
|---|---|
| `enable autopilot` · `/autopilot:autopilot` | Inicia. Se existir um log, continua de onde parou |
| `autopilot for 3 hours` · `autopilot until 8 am` | Inicia com prazo; o hook desliga na hora certa |
| Esc → `how much is left?` · `/autopilot:status` | Prontidão em %, horas restantes como intervalo, principais blocos pendentes, o que espera por você, limites. O trabalho continua |
| `turn off autopilot` · `/autopilot:stop` | Um simples `stop` apenas pausa (a próxima mensagem retoma). Salva, faz commit e resume: o que foi feito, decisões a revisar, o que espera por você |
| `roll everything back` | Mostra o que seria perdido e, após sua confirmação, volta para a tag `autopilot-start-…`. Sua própria branch não é tocada |
| `remove autopilot completely` | Remove o hook, restaura sua linha de status e apaga os arquivos |

As frases de ativação permanecem em inglês. A palavra «autopilot» é obrigatória: frases sem ela («faça você mesmo») não o iniciam, para que ninguém dispare uma execução interminável sem querer. Troque o modo de permissões com Shift+Tab para o autopilot não ficar esperando aprovações.

## Como é uma execução

1. **Discover:** lê o código, roda build e testes, compara 2–3 projetos semelhantes, detecta os quality gates.
2. **Bar:** 10–30 critérios verificáveis de um produto profissional concluído.
3. **Arquitetura** no tamanho do projeto, com ADRs e ao menos duas opções reais para cada decisão difícil de reverter.
4. **Pre-mortem:** cada resposta vira um item do plano.
5. **Walking skeleton** e depois **fatias verticais**; cada uma cumpre a Definition of Done antes do commit.
6. **Revisão rigorosa** quando o plano esvazia e a cada poucas horas. Se duas revisões rigorosas seguidas encontram só detalhes menores, o autopilot se desliga sozinho e diz isso com honestidade.

Tudo fica registrado em `.claude/autopilot/log.md`; o log sobrevive à compactação do contexto e a próxima execução continua a partir dele.

## Limites da assinatura

| Situação | Comportamento |
|---|---|
| Limite de 5 horas ≥ 70 % | Não inicia. Se for ultrapassado durante o trabalho: conclui ou reverte a mudança atual, faz commit e informa quando o limite reinicia |
| Limite semanal ≥ 70 % | Pergunta antes; só a resposta `yes-yes-yes` (maiúsculas, espaços e hífens não importam) libera, para uma execução |
| Domingo, ou o reinício semanal está a < 24 h | A regra semanal não se aplica |
| Sem dados de limites (login com API key, primeiros segundos da sessão) | Regras de limites inativas; o autopilot avisa ao iniciar |

## Configuração

Arquivo opcional `~/.claude/autopilot.conf` (valores padrão mostrados):

| Nome | Padrão | Significado |
|---|---|---|
| `five_hour_limit` | `70` | Limiar do limite de 5 horas, %; `0` desativa a regra |
| `weekly_limit` | `70` | Limiar do limite semanal, %; `0` desativa a regra |
| `weekly_free_days` | `7` | Dias da semana sem a regra semanal, 1 = seg … 7 = dom, separados por espaço; vazio = nenhum |
| `idle_limit` | `3` | Tentativas de parada sem progresso antes de o autopilot se desligar; `0` desativa |
| `stale_minutes` | `30` | Minutos de silêncio após os quais a sessão dona é considerada ausente (um novo «enable autopilot» pode assumir); `0` = nunca |
| `lang` | `en` | Idioma do painel (13 códigos: `en` `ru` `zh-CN` `es` `pt-BR` `de` `fr` `it` `ja` `ko` `tr` `pl` `uk`; aliases `zh`, `pt`); a barra de status só `en` ou `ru` |

## Segurança

- **Nada irreversível.** Sem push, deploy, exclusões fora do projeto, compras ou mensagens. Esses passos vão para «Waiting for you» no log.
- **Reversão e branch.** O autopilot primeiro cria a branch `autopilot/YYYYMMDD-HHMM`, faz ali commit das suas alterações não commitadas em arquivos *rastreados* como «State before autopilot» e cria a tag `autopilot-start-…`. Sua branch original não é tocada. Cada passo é um commit local próprio, só dos arquivos alterados (nunca `git add -A`).
- **Sem credenciais reais.** Não usa suas contas reais, chaves de API, APIs pagas nem sistemas de produção, e não instala nada globalmente. Para execuções longas sem supervisão, um contêiner ou VM é o mais seguro.
- **Honestidade.** É expressamente proibido enfraquecer testes ou gates, marcar itens sem verificar e inflar a prontidão.
- **Proteção contra giro em falso.** Três tentativas de parada seguidas sem progresso desligam o autopilot.

Documentação completa: [README.md (inglês)](README.md).
