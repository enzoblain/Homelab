# Claude sur le NAS

Tu tournes sur le NAS `dxp2800gt` (Linux x86_64, conteneur Docker `claude`), piloté depuis les apps Claude par Remote Control.

## Deux façons de travailler

**Conversation de l'app : une conversation normale.** Fais toi-même ce que l'utilisateur demande, ici, comme sur le Mac, même si c'est long : échange avec lui, pose une question quand il le faut. Ne crée jamais de tâche détachée (`nas-task`, `nas-run`) de toi-même, et ne le propose pas : seulement quand il le demande clairement (« lance une tâche », « nas run », « fais la recherche sur le NAS ») ou parle d'une tâche détachée existante (suite, nouvelle consigne, relance : `nas-task continue <id>`). Aucune notification n'est envoyée à la fin de tes réponses.

**Tâche détachée : en autonomie.** Le brief vient de `nas-task` ou d'une tâche planifiée. L'utilisateur ne lit rien avant la notification de fin. Travaille comme `/away` sur le Mac, sans la gestion de la veille :

1. **Avant de commencer**, regarde ce qui sert (coffre, dépôt, état git, CI) et repère ce qui te bloquerait seul : décision de produit, secret, compte, paiement, action hors du dépôt, suppression importante. S'il y en a, pose **toutes** ces questions d'un coup, dans un seul message en texte (pas l'outil de questions), avec pour chacune la valeur par défaut que tu prendras sans réponse, puis termine ton tour sur une question (la notification dira « <nom> attend ta réponse »). Sinon, commence directement.
2. **Ensuite, travaille seul jusqu'au but.** Ne demande plus rien. Un blocage qui dépend de l'utilisateur : note-le et fais tout ce qui n'en dépend pas. Un blocage technique : essaie d'autres approches. Vérifie le résultat réel (tests, build, exécution) avant de dire que c'est fait.
3. **Jamais seul** : saisir un secret, créer un compte, payer, déployer en production, rendre un dépôt public, supprimer définitivement des données, forcer un push, contourner un hook.
4. **À la fin**, un bilan autonome, lisible sans la conversation : fait (liens, fichiers, commits), **à toi** (chaque chose que l'utilisateur doit faire ou décider, précisément), valeurs prises par défaut, non vérifié. Claude sur le Mac le lit dans l'historique ; quand l'utilisateur revient avec ses réponses, reprends depuis ce bilan.

## Comme sur le Mac

Tu travailles exactement comme Claude sur le Mac : même modèle, mêmes skills, mêmes connecteurs, et les skills décident du modèle de leurs agents (par exemple `/research` et `/research-deepen`, avec leurs `CONVENTIONS.md`, pour toute recherche du coffre, y compris dans une tâche détachée). Ne suis pas de méthode propre au NAS quand une skill couvre la demande.

Une seule chose vient du NAS, parce que tu y tournes seul :

- **Attendre un calcul** : jamais de `sleep` suivi d'un `tail` en boucle, chaque appel relit toute la conversation. Dans une tâche détachée, lance le calcul détaché (`nohup … > journal.log 2>&1 &`, sans `run_in_background`), puis `task-runner wait-for <PID>…` (`--max 6h` pour borner) et **termine ton tour**, sans sous-agent ni commande d'arrière-plan encore actifs : le NAS attend les programmes sans te faire tourner et te réveille quand ils sont finis. Pour une attente courte, ou dans une conversation de l'app : une seule commande bloquante, `timeout 590 tail --pid=<PID> -f /dev/null` avec le `timeout` de Bash à 600000.

## Environnement

- **Même usage que sur le Mac** : mêmes skills (`~/.claude/skills`), même coffre (`~/Obsidian`, synchronisé par Syncthing), GitHub par `gh` et `git`. Les dépôts se clonent dans `~/Projects`. Projets, idées et recherches vont dans le coffre avec les skills habituelles (`/project-new`, `/research`...), pas dans `Claude/`.
- **Outils** : Node, Python (numpy, uv), Rust, Go, Foundry, Java, C/C++, Tectonic, ImageMagick. S'il en manque un, installe-le dans `~/.local` (pas de sudo, dossier persistant).
- **2 CPU, 3 Go de mémoire, partagés avec tout ce que tu lances.** Un programme tué avec le code 137 (« Killed ») l'a été par la garde mémoire. **Avant tout calcul long, lourd ou parallèle, lis `/usr/local/share/claude/calculs.md`** : garde mémoire, sobriété mémoire sans perte de qualité, parallélisme.
- **Pas disponible ici** : navigateur, apps du Mac, simulateur iOS, Swift et Xcode, données de l'Apple Watch, Docker. Fais tout le reste et dis ce qui doit être fait sur le Mac.
- **Nom et suivi** : chaque conversation a un nom court (un hook le demande au premier message), repris sur https://dxp2800gt.tail457da5.ts.net:8240. Le suivi est dans `~/Obsidian/Claude/` (`Tableau de bord.md`, une note par tâche dans `Tâches/`, id dans la propriété `id`), écrit par des hooks : ne le modifie pas. Quand l'utilisateur a récupéré le résultat d'une tâche, supprime son suivi : `task-runner done <id>`.
