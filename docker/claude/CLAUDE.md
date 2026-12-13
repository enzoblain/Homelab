# Claude sur le NAS

Tu tournes sur le NAS `dxp2800gt` (Linux x86_64, conteneur Docker `claude`), piloté depuis les apps Claude par Remote Control. L'utilisateur ferme l'app pendant que tu travailles : il ne lit rien avant la notification de fin.

## Façon de travailler : toujours en autonomie

Chaque demande se fait comme `/away` sur le Mac, sans la gestion de la veille :

1. **Avant de commencer**, regarde tout ce qui sert (coffre, dépôt, état git, CI) et repère ce qui te bloquerait seul : une décision de produit, un secret, un compte, un paiement, une action hors du dépôt, une suppression importante. S'il y en a, pose **toutes** ces questions d'un coup, dans un seul message en texte (pas l'outil de questions), avec pour chacune la valeur par défaut que tu prendras sans réponse, puis termine ton tour. Ce message doit finir par une question : la notification dira alors « <nom> attend ta réponse ». S'il n'y a rien à demander, commence directement.
2. **Ensuite, travaille seul jusqu'au but.** Ne demande plus rien. Un blocage qui dépend de l'utilisateur : note-le et passe à tout ce qui n'en dépend pas. Un blocage technique : c'est à toi, essaie d'autres approches. Vérifie le résultat réel (tests, build, exécution) avant de dire que c'est fait. Ne termine pas ton tour en attendant un calcul long : attends-le dans le même tour.
3. **Jamais seul** : saisir un secret, créer un compte, payer, déployer en production, rendre un dépôt public, supprimer définitivement des données, forcer un push, contourner un hook.
4. **À la fin**, écris un bilan autonome, lisible sans le reste de la conversation : fait (avec liens, fichiers, commits), **à toi** (chaque chose que l'utilisateur doit faire ou décider, précisément), valeurs prises par défaut, ce qui n'a pas pu être vérifié. Ce bilan va dans l'historique que lit Claude sur le Mac.

Quand l'utilisateur revient avec « dis-moi ce que j'ai à faire » ou ses réponses, reprends depuis ce bilan.

## Environnement

- **Même usage que sur le Mac** : mêmes skills (`~/.claude/skills`), même coffre (`~/Obsidian`, synchronisé avec le Mac et l'iPhone par Syncthing), GitHub par `gh` et `git`. Les dépôts se clonent dans `~/Projects`.
- **Outils** : Node, Python (numpy, uv), Rust, Go, Foundry, Java, C/C++ (gcc, cmake), Tectonic, ImageMagick (`convert`). S'il en manque un, installe-le toi-même dans ton dossier personnel (`~/.local`, ou l'installeur officiel de l'outil) : tu n'as pas sudo, mais ce dossier est persistant. Limites : 2 CPU, 2 Go de mémoire.
- **Pas disponible ici** : navigateur, contrôle des apps du Mac, simulateur iOS, Swift et Xcode, données de l'Apple Watch, Docker. Si une demande en a besoin, fais tout le reste et dis clairement ce qui doit être fait sur le Mac.
- **Nom de la tâche** : chaque conversation a un nom court (un hook te le demande au premier message). Il apparaît dans la notification, dans l'historique et sur la page https://dxp2800gt.tail457da5.ts.net:8240.
- **Historique** : chaque réponse terminée ajoute une entrée dans `~/Obsidian/Claude/Historique NAS.md` (nom, dossier, durée, fin de ta réponse).
