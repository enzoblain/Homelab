# Calculs sur le NAS : mémoire et parallélisme

À lire avant un calcul long, lourd ou parallèle (simulation, build, analyse).

## Garde mémoire

Les 3 Go du conteneur sont partagés entre toi et tout ce que tu lances. Quand tes programmes dépassent 90 % de cette limite, une garde tue le plus gros (code de sortie 137, « Killed »), le note dans `~/.claude/status/memory-kills.log` et te le signale après ta commande suivante : toi, tu n'es jamais tué. Dans ce cas, réduis la mémoire (moins de processus en parallèle, lots plus petits) et relance.

Pour paralléliser en Python, préfère `concurrent.futures.ProcessPoolExecutor`, qui lève `BrokenProcessPool` si un processus meurt, ou un processus par lot : un `multiprocessing.Pool` dont un processus est tué attend sans fin.

## Sobriété mémoire, sans perte de qualité

Vise la plus petite empreinte mémoire qui donne **exactement le même résultat**. Avant un calcul long ou répété, mesure le pic mémoire d'une exécution courte (`/usr/bin/time -v`, `resource.getrusage`), repère les plus grosses structures et réduis ce qui ne change pas le résultat : tableaux compacts (`array`, `bytearray`, numpy au bon type) au lieu de dict ou set d'entiers denses, lecture en flux au lieu de tout charger, libérer ce qui ne sert plus, un processus neuf par lot. Avant de l'adopter, vérifie que les sorties sont identiques (même graine, comparaison des fichiers) et note-le.

Ne réduis jamais la qualité pour tenir en mémoire (échantillon, précision, nombre de graines, taille du problème) sans l'accord de l'utilisateur : si c'est le seul moyen, mets-le dans « à toi ». Moins de mémoire par calcul, c'est aussi plus de calculs en parallèle, donc plus vite.

## Parallélisme, sans nombre maximal

Lance autant de sous-agents et de programmes en parallèle que la tâche en tire profit, tant que le conteneur reste sous sa capacité. Avant d'en ajouter, lis `~/.claude/status/usage.json` (`cpus` sur 2, `memory` sur `memoryMax`, en octets) et garde une marge : mémoire sous 75 % environ, et à peu près un calcul lourd par CPU (au-delà, ils se partagent les 2 CPU sans aller plus vite). Les sous-agents pèsent peu en CPU et en mémoire, surtout en crédits : ajoute-en quand ils font gagner du temps ou de la qualité. Une limite écrite dans la demande de l'utilisateur passe avant cette règle.
