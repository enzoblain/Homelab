# Recherche par simulation : le banc d'attaque

À lire avant une recherche qui cherche des failles ou valide un mécanisme par simulation (protocole, consensus, algorithme, système). Le but est le même résultat qu'en cherchant à la main, pour beaucoup moins de crédits : le programme cherche, toi tu comprends et tu corriges.

## Principe

Ne cherche pas les failles toi-même, une attaque et un script à la fois. Construis une seule fois un **banc** qui les cherche seul, pendant des heures, sans te faire tourner. Tu n'interviens que lorsqu'il trouve quelque chose. Tes crédits dépendent alors du nombre de failles trouvées, plus du temps passé à chercher. Pas de scripts jetables (`diag_…`, `dbg_…`) : une question nouvelle devient une option ou un attaquant du banc.

## Le banc, dans un dossier `banc/` de la recherche

1. **Le mécanisme**, en une seule implémentation paramétrée par sa version (règles activées, constantes), pas une copie du code par version.
2. **Les propriétés**, écrites comme des vérifications exécutables : sûreté, vivacité, et ce que la spécification promet. Une propriété fausse s'arrête avec un message clair.
3. **Les attaquants**, une bibliothèque paramétrable : omission, retard, réordonnancement, votes contradictoires, coalitions de taille variable, adaptation à l'état observé... Chaque attaque imaginée en cours de route s'y ajoute, au lieu d'un script à part.
4. **L'exploration** :
   - d'abord **tous les petits cas** jusqu'à une taille donnée (nœuds, tours, attaquants) : la plupart des failles d'un protocole y apparaissent déjà, et l'exploration exhaustive ne dépend pas de ce que tu as pensé à tester ;
   - puis des tirages aléatoires sur de plus grandes tailles, avec graine notée, pour ce qui ne tient pas dans l'exhaustif.
5. **La réduction automatique** : une faille trouvée est réduite au plus petit scénario qui casse encore (moins de nœuds, de tours, d'attaquants, de messages), puis écrite dans `banc/failles/<nom>.json` avec la graine et la propriété violée, et une trace lisible d'une vingtaine de lignes.
6. **La non-régression** : chaque faille corrigée reste dans `banc/failles/` et le banc les rejoue toutes contre chaque nouvelle version, avant toute nouvelle exploration.
7. **Le résumé** : une commande sort l'état en quelques lignes (versions, propriétés, cas couverts, failles ouvertes et corrigées). C'est tout ce que tu lis.

Construire le banc demande du soin : fais concevoir les propriétés et la liste d'attaquants par un sous-agent Opus, et vérifie le banc sur des failles déjà connues (il doit les retrouver seul) avant de lui faire confiance.

## Un tour

1. Lance l'exploration en détaché, puis `task-runner wait-for <PID>` et termine ton tour : le banc travaille sans toi.
2. Au réveil, lis le résumé. Rien de trouvé : élargis l'exploration (tailles, attaquants) ou arrête selon le critère de la recherche. Des failles trouvées : passe-les **toutes ensemble** à un sous-agent Opus, avec leurs traces réduites, pour un seul correctif qui les couvre (la règle la plus simple qui respecte les contraintes de la recherche).
3. Le correctif devient une nouvelle version du mécanisme dans le banc ; les failles rejoignent la non-régression ; mets `État.md` à jour.

## Critère d'arrêt

Écris-le dans `État.md` dès le départ, par exemple : « l'exploration exhaustive jusqu'à N nœuds et T tours plus X heures de tirages ne trouvent plus rien sur la version courante ». Une recherche sans critère d'arrêt n'en finit pas, et ses crédits non plus.
