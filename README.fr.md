# Autopilot for Claude Code

[English](README.md) | [Deutsch](README.de.md) | [**Français**](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

**Site web :** [vobank.github.io/vobank-site](https://vobank.github.io/vobank-site/fr/index.html) — tous les plugins Vobank pour Claude Code au même endroit

**Faites travailler Claude Code sur votre projet jusqu'à ce que vous l'arrêtiez.**
Autopilot planifie l'architecture avant d'écrire du code, construit en tranches verticales vérifiées,
lance vos contrôles qualité à chaque changement, fait appel à un relecteur indépendant qui passe le travail
au crible, et continue pendant des heures, sans annoncer « Terminé ! » au bout de vingt minutes.

[Comment il a été construit](docs/how-it-was-built.md) (en anglais) : qui a fait quoi, et ce qui a mal tourné.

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

<p align="center"><img src="remote/docs/screenshots/phone-demo.gif" alt="L'application mobile d'autopilot pendant une exécution de démonstration : la progression passe de 30 % à 100 % pendant que l'étape en cours et le dernier élément terminé changent" width="300"></p>
<p align="center"><sub>Suivez l'exécution depuis votre téléphone ; l'<a href="remote/README.md">application mobile</a> permet aussi d'envoyer des instructions et de l'arrêter (projet de démonstration).</sub></p>

## Ce que ça fait

- **Travaille jusqu'à ce que vous l'arrêtiez.** Un hook Stop renvoie Claude au travail. L'exécution se termine sur votre ordre, à une échéance, à une limite d'utilisation, ou quand deux revues indépendantes d'affilée ne trouvent que des détails. Si sa session meurt (plantage, redémarrage), la ligne d'état le signale et indique comment la reprendre.
- **Planifie avant de construire.** D'abord l'architecture et un cahier des charges écrit de critères vérifiables, puis des tranches verticales vérifiées.
- **Prouve son travail.** Vos contrôles qualité à chaque changement, un relecteur indépendant et un reçu de ce qui a réellement été exécuté.
- **Protège votre code.** Sa propre branche avec un tag de retour arrière, des commits locaux uniquement, jamais de push. Sauf si vous activez `deliver=pr` : il pousse alors seulement cette branche et ouvre une pull request en brouillon à relire. Une clé de signature qui demande une phrase secrète ou un contact ne le bloque pas : avec `sign=auto` (par défaut), les commits de l'exécution sont alors faits sans signature, votre configuration git reste intacte, et il vous dit comment les signer lors de la fusion. Chaque démarrage vérifie d'abord que ses protections fonctionnent.
- **Respecte vos limites.** S'arrête aux seuils des 5 heures et de la semaine que vous fixez (70 % par défaut ; le seuil hebdomadaire ne s'applique pas le dimanche par défaut ni dans les 24 heures avant la remise à zéro hebdomadaire), ou à un chiffre que vous indiquez pour une exécution ; il répartit aussi sa consommation pour qu'une fenêtre ne s'épuise pas bien avant sa remise à zéro (le message "use it all" lève cela pour la fenêtre en cours).

## Installation

Dans Claude Code :

```
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot@vobank
```

Redémarrez ensuite Claude Code et lancez `/autopilot:try` : une vérification de deux minutes pour s'assurer que tout fonctionne. Un installateur guidé est aussi
disponible ([install.sh / install.ps1](https://github.com/Vobank/claude-code-autopilot/releases/latest), [détails](install/README.md)).

Après le premier `enable autopilot`, lancez `/autopilot:doctor` : il vérifie que les données de limites et le hook Stop sont en place et indique une correction pour chaque problème. Un avertissement « pas encore de données de limites » est normal tant que la ligne d'état n'a pas tourné une fois.

**Prérequis :** Claude Code avec prise en charge des plugins, bash (sous Windows : [Git for Windows](https://git-scm.com/download/win)),
git pour le point de retour arrière, Python 3 (le démarrage s'en sert pour enregistrer la ligne d'état qui relève vos limites et pour fixer le plafond de blocages ; sans lui, les limites ne sont pas appliquées) et une connexion claude.ai Pro ou Max pour les règles de limites. Windows, Linux et macOS. La session principale tourne sur Opus (Sonnet et Haiku fonctionnent, moins bien) ; il ne démarre pas sur Fable ou Mythos : passez à `/model opus`.

**Mise à jour depuis 2.2.x :** le premier démarrage dans un projet déjà utilisé est refusé une fois. Autopilot met l'ancien
état de côté et affiche une commande qui le remet en place.

## Utilisation

| Dites | Ce qui se passe |
|---|---|
| `enable autopilot` | Démarre, ou reprend à partir de son journal |
| `enable autopilot for 3 hours` | Démarre avec une échéance |
| `enable autopilot until 14% of the weekly limit` | S'arrête quand la limite hebdomadaire atteint 14 % |
| Échap, puis `how much is left?` | Progression, temps restant, ce qui vous attend |
| `turn off autopilot` · `/autopilot:stop` | Commit, rédige un rapport et un résumé. Un simple `stop` ne fait que mettre en pause |
| `/autopilot:task <goal>` | Une tâche dans un monde parallèle isolé, puis un rapport ([mode tâche](docs/task-mode.md)) |
| `/autopilot:doctor` | Vérifie l'installation et propose un correctif pour chaque problème |

Suivez une exécution depuis votre téléphone avec l'[application mobile](remote/README.md), ou à côté du chat avec le [panneau](panel/README.md).

Autorisez les commandes courantes ou changez de mode d'autorisation (Shift+Tab), sinon autopilot attend vos validations. Les longues exécutions consomment beaucoup de tokens : c'est le rôle des règles de limites. Pour le retirer : [Uninstall](docs/guide.md#uninstall).

## FAQ

**Que fait-il quand un test échoue sans cesse ?**
Il essaie une autre approche et annule ce qui n'a pas aidé. Après 3 tentatives ratées, il note l'élément sous « Stuck » avec la raison et passe à autre chose. Il n'affaiblit ni ne supprime jamais un test ou un contrôle qualité pour passer au vert. Les éléments bloqués figurent dans le journal et dans le rapport final. S'il ne progresse pas pendant plusieurs arrêts de suite (`idle_limit`, 3 par défaut), le hook Stop éteint l'autopilot.

## Documentation

- [Guide](docs/guide.md) (en anglais) : configuration, limites, leçons, sécurité, dépannage, désinstallation, développement
- [Fonctionnement](docs/how-it-works.md) · [Architecture](docs/architecture.md) · [Mode tâche](docs/task-mode.md)
- [Sécurité](SECURITY.md) · [Journal des modifications](CHANGELOG.md) · [Contribuer](CONTRIBUTING.md)

## Licence

[MIT](LICENSE)
