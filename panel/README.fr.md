# Autopilot Panel

[English](README.md) | [Deutsch](README.de.md) | [**Français**](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

Un panneau en direct pour le plugin [autopilot](../README.md), affiché par Claude Code à côté du chat : dans le terminal, l'application de bureau, VS Code et l'application mobile Claude (via Remote Control).

Il montre :

- si autopilot est actif dans ce projet, quelle session possède l'exécution et le temps restant avant l'échéance ;
- l'objectif, ce sur quoi l'exécution travaille maintenant, la dernière étape terminée et l'avancement, lus dans `.autopilot/log.md` (pour une exécution lancée par une version antérieure du plugin, dans `.claude/autopilot/log.md`) ;
- les limites d'abonnement de 5 heures et hebdomadaire sous forme de barres, avec le seuil auquel autopilot s'arrête et le temps avant la réinitialisation ;
- des boutons pour modifier les seuils (`five_hour_limit`, `weekly_limit`, `idle_limit`), enregistrés directement dans `~/.claude/autopilot.conf` (commentaires et autres lignes conservés) ;
- un bouton **Stop autopilot** (uniquement dans la session propriétaire) : il écrit un fichier séparé `.claude/autopilot/stop` (`stop=1`). À l'arrêt suivant de la session, le Stop hook éteint l'exécution ; elle termine l'étape en cours, fait un commit et résume. Rien n'est coupé en pleine modification ;
- une notification quand l'exécution s'arrête d'elle-même ou ajoute un élément sous « Waiting for you » (avec Remote Control connecté, elle arrive sur votre téléphone).

Le panneau s'ouvre tout seul au démarrage d'une session dans un projet où autopilot est actif. Ouvrez-le à tout moment avec `/autopilot-panel`. Les libellés suivent `lang=` dans `autopilot.conf` (`en`, `ru`, `zh-CN`, `es`, `pt-BR`, `de`, `fr`, `it`, `ja`, `ko`, `tr`, `pl`, `uk` ; alias `zh`, `pt` ; toute autre valeur donne `en`).

## Installation

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-panel@vobank
```

Nécessite une version de Claude Code avec les plugins à function hooks (2.1.330 ou plus récente) ; fonctionne avec le plugin `autopilot` ou avec une installation autonome d'autopilot. Il ne lit que les fichiers de `.claude/autopilot/` et `.autopilot/` du projet et n'écrit que trois choses : `autopilot.conf` quand vous appuyez sur un bouton de seuil ; `.claude/autopilot/stop` quand vous appuyez sur Stop ; et `~/.claude/autopilot-usage` après chaque tour, à partir des chiffres de limites que Claude Code fournit pour cette session. Les données de limites du hook restent ainsi à jour là où il n'y a pas de barre d'état de terminal (application de bureau, VS Code, mobile). Il ne fait aucun appel réseau.

## Développement

```
claude plugin validate panel
claude plugin test panel
```

Documentation complète : [README.md (anglais)](README.md).
