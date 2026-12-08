# Autopilot Remote — l'application autopilot pour téléphone

[English](README.md) | [Deutsch](README.de.md) | [**Français**](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

Suivez ce que fait [autopilot](../README.md) et pilotez-le depuis votre téléphone : étape en cours, avancement, échéance, limites d'abonnement, ce qui attend votre intervention, le journal complet, et en plus **envoyez une instruction à Claude** ou **arrêtez l'exécution**.

## Démarrage rapide

1. Installez, dans Claude Code :

   ```text
   /plugin marketplace add Vobank/claude-code-autopilot
   /plugin install autopilot-remote@vobank
   ```

2. Dans le projet où tourne autopilot, dites **« démarre l’application mobile autopilot »** (ou lancez `/autopilot-remote:start`).
3. Une page de couplage s’ouvre sur l’ordinateur. Scannez son code QR avec l’appareil photo du téléphone.

Le téléphone doit être sur le même Wi-Fi que l’ordinateur, ou les deux sur [Tailscale](https://tailscale.com) quand vous êtes loin de chez vous.
Utilisez l’application Android (APK dans les [Releases](https://github.com/Vobank/claude-code-autopilot/releases)) ou n’importe quel navigateur mobile.

## Ce que vous pouvez faire

- **Suivre** l’étape en cours, l’avancement, l’échéance, les limites, ce qui vous attend, le journal et la session en direct (`/api/session`).
- **Piloter :** envoyer une instruction à Claude, mettre en pause, reprendre ou arrêter l’exécution.
- **Décider :** approuver, refuser ou questionner les choix qu’autopilot a faits seul.
- **Réveiller le PC** quand il est éteint, avec le module optionnel [vobank-wake](https://github.com/Vobank/vobank-wake).
- Interface en **13 langues**, thème clair et sombre. Pas de cloud, pas de compte : un petit serveur sur votre ordinateur.

## Sécurité

Chaque requête est signée avec un jeton qui ne circule jamais sur le réseau : elle ne peut donc être ni rejouée ni modifiée. Sur
le réseau local, le trafic lui-même n’est pas chiffré ; hors de chez vous, utilisez Tailscale. Détails : [docs/security.md](docs/security.md).

## Documentation

- [Guide](docs/guide.md) (anglais): couplage, toutes les fonctions, hors de chez soi, options du serveur, compilation de l’application Android, tests
- [Sécurité](docs/security.md) (anglais): modèle de menaces, flux de données, toutes les règles

Documentation complète : [README.md (anglais)](README.md)
