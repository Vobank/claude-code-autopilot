# Autopilot for Claude Code

[English](README.md) | [Deutsch](README.de.md) | [**Français**](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

**Site web :** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/fr/index.html) — tous les plugins Vobank pour Claude Code au même endroit

**Transformez Claude Code en une équipe d'ingénierie senior qui travaille jusqu'à ce que vous l'éteigniez.** Autopilot planifie l'architecture avant d'écrire du code, construit par tranches verticales vérifiées, exécute vos quality gates à chaque changement, fait appel à un relecteur indépendant qui démonte le travail et continue pendant des heures, sans un « Terminé ! » au bout de vingt minutes.

> Deux termes utilisés plus bas. **Bar** = la définition de « terminé » : une liste écrite de critères vérifiables pour votre projet. **Stop hook** = un hook de Claude Code qui s'exécute quand Claude tente de mettre fin à son tour ; autopilot s'en sert pour renvoyer Claude au travail.

## Avant de le lancer

- **Sécurité Git.** Autopilot crée une nouvelle branche `autopilot/YYYYMMDD-HHMM` et bascule dessus, y commite vos modifications non commitées des fichiers *suivis* sous « State before autopilot », et pose le tag de départ `autopilot-start-YYYYMMDD-HHMM` ; votre propre branche reste intacte. Tout ce qui suit se limite à des commits locaux : il ne fait jamais de push. Dites `roll everything back` pour revenir au tag. Sans dépôt, il exécute `git init` en local (jamais dans votre dossier personnel ni à la racine d'un système de fichiers), crée un `.gitignore` s'il n'y en a pas et commite les fichiers du projet comme point de départ (les secrets restent non suivis) ; sans git, il n'y a pas de point de retour. `.claude/autopilot/` (son état) est ajouté à `.git/info/exclude`.
- **Réglages qu'il modifie.** `~/.claude/settings.json` : définit `statusLine` (une ligne d'état existante est sauvegardée et reste affichée) ; son script de ligne d'état est copié dans `~/.claude/hooks/`. Le `.claude/settings.local.json` du projet : définit `CLAUDE_CODE_STOP_HOOK_BLOCK_CAP` à `"1000"` (ce projet uniquement), et aussi `statusLine` quand les réglages partagés du projet en définissent une. Claude Code peut vous demander l'autorisation. Le `.claude/settings.json` partagé d'un projet n'est jamais modifié. Liste complète et désinstallation : [README.md](docs/guide.md#uninstall).
- **Premier lancement.** Le réglage de la limite de blocages ne s'applique qu'aux nouvelles sessions : le tout premier lancement peut donc s'arrêter après environ 8 tours. Tapez `claude --continue` et il reprend.

## Installation

Dans Claude Code :

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

Depuis un shell : `claude plugin marketplace add Vobank/claude-code-autopilot && claude plugin install autopilot@vobank`.

**Mise à jour depuis 2.2.x ou plus ancien :** le premier `enable autopilot` dans un projet où vous avez déjà travaillé est refusé une fois : autopilot ne poursuit que l'état qu'il a lui-même enregistré en démarrant sur cet ordinateur. Il déplace les anciens fichiers de `.claude/autopilot`, sans les lire, vers `~/.claude/autopilot-untrusted/` et affiche une commande qui les remet en place. Lancez-la (ou non, pour repartir de zéro) et redites `enable autopilot`.

### Essayez

Ouvrez n'importe quel projet dans Claude Code et tapez :

```
enable autopilot for 1 hour
```

Il s'arrête de lui-même au bout d'une heure ; pour l'arrêter plus tôt, dites `turn off autopilot` (un simple `stop` ne fait que mettre en pause).

Facultatif : `/plugin install autopilot-panel@vobank` ajoute un panneau en direct à côté du chat (voir [panel/README.md](panel/README.md)) ; `/plugin install autopilot-remote@vobank` ajoute un petit serveur local et une application pour suivre l'exécution et la piloter depuis le téléphone (voir [remote/README.md](remote/README.md)).

**Prérequis :** Claude Code ; bash (intégré à macOS/Linux ; sous Windows, [Git for Windows](https://git-scm.com/download/win)) ; git est facultatif (point de retour). Les règles de limites nécessitent une connexion claude.ai Pro/Max : c'est seulement alors que Claude Code fournit l'usage des limites. macOS : pris en charge à partir de la version 2.2.0 (avec /bin/bash 3.2, [#2](https://github.com/Vobank/claude-code-autopilot/issues/2)).

## Utilisation

| Dites | Ce qui se passe |
|---|---|
| `enable autopilot` · `/autopilot:autopilot` | Démarre. S'il existe un journal, reprend là où il s'était arrêté |
| `autopilot for 3 hours` · `autopilot until 8 am` | Démarre avec une échéance ; le hook l'arrête à l'heure |
| Esc → `how much is left?` · `/autopilot:status` | Avancement en %, temps restant sous forme de fourchette, principaux blocs restants, ce qui attend votre intervention, limites. Le travail continue |
| `turn off autopilot` · `/autopilot:stop` | Un simple `stop` ne fait que mettre en pause (le message suivant reprend). Enregistre, fait un commit et résume : ce qui a été fait, décisions à relire, ce qui attend votre intervention |
| `roll everything back` | Montre ce qui serait perdu puis, après votre confirmation, revient au tag `autopilot-start-…`. Votre propre branche n'est pas touchée |
| `remove autopilot completely` | Supprime le hook, rétablit votre barre d'état et efface ses fichiers |

Les phrases de déclenchement restent en anglais. Le mot « autopilot » est obligatoire : les phrases qui ne le contiennent pas (« fais-le tout seul ») ne le démarrent pas, pour qu'on ne lance pas par accident une exécution sans fin. Changez de mode de permissions avec Maj+Tab afin qu'autopilot n'attende pas d'approbations.

## À quoi ressemble une exécution

1. **Discover :** lit le code, lance build et tests, compare 2 à 3 projets similaires, détecte les quality gates.
2. **Bar :** 10 à 30 critères vérifiables d'un produit professionnel abouti.
3. **Architecture** adaptée à la taille du projet, avec des ADR et au moins deux vraies options pour chaque décision difficile à annuler.
4. **Pre-mortem :** chaque réponse devient un élément du plan.
5. **Walking skeleton**, puis **tranches verticales** ; chacune respecte la Definition of Done avant son commit.
6. **Revue stricte** quand le plan est vide et toutes les quelques heures. Si deux revues strictes de suite ne trouvent que des broutilles, autopilot s'arrête de lui-même et le dit honnêtement.

Tout est consigné dans `.claude/autopilot/log.md` ; le journal survit à la compaction du contexte et l'exécution suivante reprend à partir de lui.

## Limites de l'abonnement

| Situation | Comportement |
|---|---|
| Limite de 5 heures ≥ 70 % | Ne démarre pas. Si elle est franchie en cours de travail : termine ou annule la modification en cours, fait un commit et indique l'heure de réinitialisation |
| Limite hebdomadaire ≥ 70 % | Demande d'abord ; seule la réponse `yes-yes-yes` (casse, espaces et tirets sans importance) la débloque, pour une exécution |
| Dimanche, ou réinitialisation hebdomadaire dans < 24 h | La règle hebdomadaire ne s'applique pas |
| Pas de données de limites (connexion par clé API, premières secondes d'une session) | Règles de limites inactives ; autopilot le signale au démarrage |

## Configuration

Fichier facultatif `~/.claude/autopilot.conf` (valeurs par défaut indiquées) :

| Nom | Défaut | Signification |
|---|---|---|
| `five_hour_limit` | `70` | Seuil de la limite de 5 heures, % ; `0` désactive la règle |
| `weekly_limit` | `70` | Seuil de la limite hebdomadaire, % ; `0` désactive la règle |
| `weekly_free_days` | `7` | Jours de la semaine sans règle hebdomadaire, 1 = lun … 7 = dim, séparés par des espaces ; vide = aucun |
| `idle_limit` | `3` | Tentatives d'arrêt sans progrès avant qu'autopilot s'éteigne ; `0` désactive |
| `stale_minutes` | `30` | Minutes de silence au bout desquelles la session propriétaire est considérée comme partie (un nouveau « enable autopilot » peut alors reprendre) ; `0` = jamais |
| `lang` | `en` | Langue du panneau (13 codes : `en` `ru` `zh-CN` `es` `pt-BR` `de` `fr` `it` `ja` `ko` `tr` `pl` `uk` ; alias `zh`, `pt`) ; la barre d’état seulement `en` ou `ru` |

## Sécurité

- **Rien d'irréversible.** Pas de push, de déploiement, de suppression hors du projet, d'achat ni de message. Ces étapes vont sous « Waiting for you » dans le journal.
- **Retour arrière et branche.** Autopilot crée d'abord la branche `autopilot/YYYYMMDD-HHMM`, y commite vos modifications non validées des fichiers *suivis* sous « State before autopilot », puis pose le tag `autopilot-start-…`. Votre branche d'origine n'est pas touchée. Chaque étape est un commit local à part, limité aux fichiers modifiés (jamais `git add -A`).
- **Pas de vrais identifiants.** N'utilise ni vos vrais comptes, ni clés d'API, ni API payantes, ni systèmes de production, et n'installe rien globalement. Pour les longues exécutions sans surveillance, un conteneur ou une VM est le plus sûr.
- **Honnêteté.** Affaiblir des tests ou des gates, cocher des cases sans vérifier et gonfler l'avancement sont expressément interdits.
- **Protection contre le surplace.** Trois tentatives d'arrêt de suite sans progrès éteignent autopilot.

Documentation complète : [README.md (anglais)](README.md).
