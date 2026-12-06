# Autopilot Remote — l'application autopilot pour téléphone

[English](README.md) | [Deutsch](README.de.md) | [**Français**](README.fr.md) | [Italiano](README.it.md) | [Español](README.es.md) | [Polski](README.pl.md) | [Türkçe](README.tr.md) | [Русский](README.ru.md) | [Português (Brasil)](README.pt-BR.md) | [Українська](README.uk.md) | [日本語](README.ja.md) | [简体中文](README.zh-CN.md) | [한국어](README.ko.md)

Suivez ce que fait [autopilot](../README.md) et pilotez-le depuis votre téléphone : étape en cours, avancement, échéance, limites d'abonnement, ce qui attend votre intervention, le journal complet, et en plus **envoyez une instruction à Claude** ou **arrêtez l'exécution**.

- **Application Android** (APK sur [GitHub Releases](https://github.com/Vobank/claude-code-autopilot/releases)) ou **n'importe quel navigateur mobile** (ajoutable à l'écran d'accueil ; sur iPhone l'icône d'écran d'accueil a son propre stockage, collez donc le lien d'appairage dedans une fois).
- **Pas de cloud, pas de compte :** un petit serveur sur votre ordinateur (Python 3.9+, bibliothèque standard uniquement) sert l'application et ne répond qu'aux téléphones appairés.
- **Gère l'absence de connexion :** quand l'ordinateur est injoignable, l'application garde les dernières données, indique leur dernière mise à jour, réessaie avec des pauses croissantes (le bouton Réessayer le fait aussitôt), et un message envoyé reste « en attente » jusqu'à ce que Claude l'ait reçu, puis « remis ».
- Chaque réponse de l'ordinateur est aussi signée ; une réponse qui échoue à la vérification n'est pas affichée (« réponse non authentique »).
- Interface en **13 langues**, thème clair et sombre.

## Installation

```text
/plugin marketplace add Vobank/claude-code-autopilot
/plugin install autopilot-remote@vobank
```

Ensuite, dans le projet où tourne autopilot, demandez à Claude **« start the autopilot phone app »** (ou lancez `/autopilot-remote:start`). Claude démarre le serveur en arrière-plan.

Sans plugins Claude Code : `python3 remote/server/autopilot_remote.py --project /path/to/project` (Windows : `py remote\server\autopilot_remote.py --project C:\path\to\project`).

## Appairer le téléphone

1. Le serveur ouvre de lui-même une **page d'appairage** dans le navigateur de l'ordinateur. C'est un fichier local privé, `<config>/autopilot-remote/pair.html`, pas une adresse web : le serveur n'a pas d'URL d'appairage. Utilisez `--no-browser` pour ne pas l'ouvrir. Avec `--local` et sans `--host`, les QR codes pointent vers 127.0.0.1 ; définissez donc `--host` si le téléphone doit les scanner.
2. Scannez le QR code du **navigateur** (le premier) avec l'appareil photo du téléphone et ouvrez le lien dans le navigateur (ne le recherchez pas) ; *Ajouter à l'écran d'accueil* donne une icône. Le code de l'**application Android** est replié sous « J'ai installé l'appli Android » : installez d'abord l'APK (page Releases → `autopilot-remote-<version>.apk`), sinon il ouvre une recherche web.
3. Le téléphone et l'ordinateur doivent être sur le même réseau. Sous Windows, autorisez Python dans le pare-feu pour les **réseaux privés** quand on vous le demande.

Pour désappairer tous les téléphones, arrêtez le serveur et relancez-le avec `--new-token`.

## Ce que vous pouvez faire

| Sur le téléphone | Ce qui se passe sur l'ordinateur |
|---|---|
| Voir l'état | Lit `.claude/autopilot/on` et `log.md` ; limites issues de `~/.claude/autopilot-usage`, comparées à `five_hour_limit` / `weekly_limit` de `autopilot.conf` |
| Envoyer une instruction | Écrit un fichier, `<config>/autopilot-remote/inbox/<owner session id>/<time>-<rand>.msg` (hors du projet, écrit de façon atomique ; 20 non remises au plus, de 2000 caractères chacune). À son prochain arrêt, le hook Stop de la session propriétaire les remet toutes à Claude, dans l'ordre et en entier, comme un message de vous, les renomme en `.sent` et les supprime au prochain arrêt du tour qu'elles ont lancé (si ce motif s'est perdu, un nouveau tour les reçoit à nouveau, marquées « renvoyé », dans la journée qui suit la remise). |
| Arrêter | Écrit `.claude/autopilot/stop` (le même fichier que celui du Stop du panneau autopilot). Claude termine l'étape en cours, commit et résume. |
| Pause / Reprendre | Écrit ou supprime `.claude/autopilot/paused-user`. Claude termine l'étape en cours et attend ; Reprendre supprime le fichier. Si Claude est déjà inactif, tapez n'importe quel message sur l'ordinateur. |
| Ouvrir le journal | Affiche `log.md` (jusqu'aux 64 derniers Ko) |

Pour parler à une session qui n'est **pas** en autopilot, utilisez Remote Control dans l'application officielle Claude. Autopilot Remote le complète par un tableau de bord d'un coup d'œil et fonctionne sans compte Claude sur le téléphone.

## Hors de chez soi

Le serveur parle en HTTP simple sur votre réseau local. Pour l'atteindre de n'importe où, mettez les deux appareils sur [Tailscale](https://tailscale.com) (gratuit pour un usage personnel, chiffré de bout en bout) :

```bash
tailscale serve --bg 8787                                          # HTTPS at https://<pc>.<tailnet>.ts.net
python3 remote/server/autopilot_remote.py --project . --local --host https://<pc>.<tailnet>.ts.net
```

`--local` n'écoute que sur cet ordinateur (Tailscale serve y redirige). `--host` est mémorisé et place cette adresse dans les QR codes d'appairage. N'exposez **pas** le serveur à l'Internet public par redirection de ports ; si vous utilisez un tunnel (p. ex. Cloudflare Tunnel), protégez-le aussi par le contrôle d'accès du tunnel.

## Allumer le PC quand il est éteint (optionnel, vobank-wake)

Un ordinateur éteint ne peut pas répondre au téléphone. [vobank-wake](https://github.com/Vobank/vobank-wake) (`/plugin install wake@vobank`) est un programme à part : un petit assistant toujours allumé à la maison (Raspberry Pi, vieux téléphone Android, NAS) envoie le paquet Wake-on-LAN. Ouvrez son lien d’appairage (`vobank-wake://pair?...`, il affiche un QR code) dans l’appli Android et l’écran « Ordinateur injoignable » reçoit un bouton **Allumer le PC** qui ouvre la page propre du relais, où la requête signée est faite ; **Oublier le relais de réveil** le retire. La PWA ne fait que le mentionner (c’est le PC qui sert la PWA) ; si vous ne l’utilisez pas, rien ne change. Tant qu’un relais est enregistré, le bandeau que la page principale affiche quand l’ordinateur ne répond pas affiche aussi **Ordinateur éteint ? Allumez-le**, qui ouvre cet écran. Pas d’appareil toujours allumé à la maison ? Le mode check-in de vobank-wake (le PC se met en veille au lieu de s’éteindre) n’en a pas besoin ; son propre bouton pour le téléphone vient de `checkin enable`.

## Options du serveur

| Option | Signification |
|---|---|
| `--project DIR` | Projet à surveiller ; répétable. **Remplace** la liste mémorisée dans `~/.claude/autopilot-remote.json`. Par défaut : la liste mémorisée, sinon le dossier courant |
| `--add-project DIR` | Ajoute un projet à la liste mémorisée en conservant les autres (utilisé par le skill de démarrage) |
| `--port N` | Port (8787 par défaut, mémorisé) |
| `--local` | N'écoute que sur 127.0.0.1 (derrière Tailscale serve ou un tunnel ; mémorisé) ; sans `--host`, les QR codes pointent vers 127.0.0.1 |
| `--lan` | Écoute de nouveau sur le réseau local (annule un `--local` mémorisé) |
| `--stop` | Arrête le serveur qui tourne sur cet ordinateur ; relancez-le pour ajouter un projet |
| `--host NAME` | Adresse des liens d'appairage : un nom/IP ou une origine complète comme `https://pc.tailnet.ts.net` (mémorisée) |
| `--new-token` | Émet un nouveau jeton ; chaque téléphone appairé doit se réappairer |
| `--no-browser` | N'ouvre pas la page d'appairage automatiquement (le fichier est tout de même écrit) |
| `--autostart on\|off\|status` | Démarrer le serveur à l'ouverture de session, pour que la page du téléphone fonctionne dès que le PC est allumé (`on`, sans droits d'administrateur) ; `off` le retire, `status` l'affiche. Il faut avoir démarré un projet une fois (`/autopilot-remote:start`) |

## Sécurité

- **Le jeton ne circule jamais sur le réseau.** Un jeton aléatoire de 256 bits (`~/.claude/autopilot-remote.json`, mode 600) est partagé une seule fois via le QR code d'appairage (dans le fragment de l'URL, que les navigateurs n'envoient ni ne journalisent). Ensuite, chaque appel d'API est signé : en-têtes `X-AR-Time`, `X-AR-Nonce` et `X-AR-Sig` (HMAC-SHA256). Une requête est valable 120 s après sa signature et chaque nonce n'est accepté qu'une fois ; quelqu'un qui écoute le Wi-Fi voit des signatures, pas le jeton, et ne peut ni rejouer ni modifier les requêtes.
- **Non chiffré : à savoir.** L'état, le texte du journal et vos instructions circulent en HTTP simple sur le LAN et peuvent être lus par quelqu'un qui écoute le Wi-Fi. Sur des réseaux de confiance douteuse, utilisez Tailscale (chiffré).
- **Sur des réseaux que vous ne contrôlez pas, préférez l'application Android au navigateur.** L'application Android embarque sa propre copie de l'application web et garde le jeton dans son stockage privé ; la version navigateur/écran d'accueil charge son code depuis l'adresse de l'ordinateur et garde le jeton dans le stockage du navigateur pour cette adresse : si le téléphone rejoint plus tard un autre réseau où une autre machine répond à la même adresse (Wi-Fi d'hôtel), ou si quelqu'un usurpe votre ordinateur sur votre Wi-Fi, cette machine peut servir sa propre page et lire le jeton. Pour la version navigateur hors de chez soi, utilisez HTTPS via `tailscale serve` ; sur des réseaux non fiables, révoquez avec `--new-token` en cas de doute.
- **Aucun point d'accès d'appairage.** Le serveur écrit `<config>/autopilot-remote/pair.html` comme fichier local privé et l'ouvre ; `/pair` et `/pair/info` n'existent pas, donc un reverse proxy ou un tunnel ne peut pas divulguer le jeton.
- **Limitation :** seules les signatures invalides sont comptées (20 par adresse par tranche de 10 minutes) ; une signature valide n'est jamais bloquée. 32 connexions au plus (8 par adresse), corps de requête jusqu'à 16 Ko.
- **Les instructions vivent hors du projet :** `<config>/autopilot-remote/inbox/<session id>/*.msg`, un fichier par message, écrit de façon atomique ; 20 non remises au plus, de 2000 caractères. Rien dans le projet n'est traité comme un message du téléphone, donc un dépôt cloné ne peut pas en planter un.
- **Surface d'écriture étroite :** le serveur n'écrit que ces fichiers de messages et `stop`, `paused-user` (dans les projets que vous avez listés, seulement tant qu'autopilot tourne). Il n'exécute jamais de commandes et ne lit pas d'autres fichiers.
- **Les instructions sont une entrée de confiance par conception :** quiconque détient le jeton peut dire à Claude quoi faire, exactement comme en tapant dans le chat. Traitez la page d'appairage et `~/.claude/autopilot-remote.json` comme un mot de passe ; `--new-token` révoque tous les téléphones.

Documentation complète : [README.md (anglais)](README.md)

**Vue de la session** : la section en lecture seule « Session (en direct) » de chaque projet (`GET /api/session`, actualisée toutes les 3 s) montre ce que Claude fait dans le terminal : vos messages, ses réponses et une ligne par appel d’outil (nom et description). Les sorties de commandes, le contenu des fichiers et les entrées des outils ne sont volontairement jamais affichés, car c’est là que se trouvent les secrets ; les clés évidentes sont masquées. Au mieux : les réponses de Claude peuvent citer le contenu de fichiers. En cas de gros retard (plus de 400 nouvelles entrées), le serveur ne renvoie que les 400 plus récentes, sans autres pages, et la page affiche la ligne « (entrées précédentes ignorées) ».
