# Stack Docker de développement

Depuis `Backend/` :

```bash
docker compose -f infras/compose.yml up -d --build   # démarrer
docker compose -f infras/compose.yml logs -f api     # suivre le backend
docker compose -f infras/compose.yml down            # arrêter (données conservées)
docker compose -f infras/compose.yml down -v         # arrêter et effacer base + cache Maven
```

- API : <http://localhost:8070> (Swagger : `/swagger-ui/index.html`)
- Adminer : <http://localhost:8031> — serveur `db`, utilisateur `root`,
  mot de passe `1234`, base `decoevent`
- API et Adminer sont exposés uniquement sur `127.0.0.1` (pas d'accès depuis
  le réseau local).
- La base est initialisée avec les données de démonstration au premier démarrage
  (admin / prestataire / client, mot de passe `1234`, et le catalogue d'articles).

Les ports et le secret JWT de développement se personnalisent dans `infras/.env`
(copier `infras/.env.example`). Sans ce fichier, les valeurs par défaut du compose
s'appliquent. Le mot de passe root `DB_PASSWORD` est appliqué à la première
initialisation de la base ; le changer ensuite nécessite
`docker compose -f infras/compose.yml down -v`.

En production, `JWT_SECRET` est obligatoire : l'application refuse de démarrer
sans lui (aucune valeur de repli).

## Développer

Le dossier `Backend/` est monté dans le conteneur. Après une modification Java :

```bash
docker compose -f infras/compose.yml restart api
```

Le rechargement automatique de devtools ne se déclenche pas de façon fiable sur
un bind mount Windows. L'alternative `docker compose -f infras/compose.yml exec api mvn -q compile`
reste disponible.

Après une modification de `pom.xml` ou du Dockerfile :

```bash
docker compose -f infras/compose.yml up -d --build
```

## Démonstration

Les scripts de préparation et de vérification sont dans `scripts/` :

```powershell
.\scripts\demo-reset.ps1
.\scripts\demo-smoke.ps1
```

Voir [`../scripts/README.md`](../scripts/README.md) pour le détail
(réinitialisation, parcours de bout en bout, backup/restore).
