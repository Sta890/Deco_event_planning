# Stack Docker de développement (MySQL + backend) — Design

Date : 2026-12-11

## Intent et pourquoi

Aujourd'hui la base MySQL et le backend Spring Boot se lancent depuis les
configurations d'IntelliJ. L'objectif est de tout lancer en une commande Docker,
sans dépendre de l'IDE. La configuration suit la logique du backend
`medexys` (`/home/mosil/medexys/backend/infras/`) : un `compose.yml` avec un
service par conteneur, des variables avec valeurs de repli, un réseau commun et
des volumes nommés.

## Goals

- Démarrer MySQL et le backend avec `docker compose up`.
- Conserver un mode développement : le code source est monté, pas besoin de
  reconstruire l'image à chaque modification Java.
- Fournir Adminer pour consulter la base sans IntelliJ.
- Garder les données entre les arrêts (`docker compose down`).

## Non-goals

- Conteneuriser le frontend Angular.
- Importer les données du MySQL Windows existant.
- Modifier l'image de production ni `render.yaml`.
- Conteneuriser les tests (ils utilisent H2 en mémoire).

## Anti-goals

- Une image figée qui oblige à reconstruire pour chaque changement de code.
- Publier le port 3306 et entrer en conflit avec le MySQL local.
- Un démarrage du backend qui échoue parce que MySQL n'est pas prêt.

## Contraintes

- Windows + Docker Desktop (Compose v2.40).
- Spring Boot 3.5, Java 17, Maven, MySQL 8.
- Profil Spring `local`, base `decoevent`, `root` / `1234`.
- Le port backend reste `8070` pour que le proxy Angular existant continue de
  fonctionner.
- L'API et Adminer ne sont publiés que sur `127.0.0.1` (pas d'exposition au
  réseau local).

## Approches considérées

1. **Dev avec code monté (retenue).** Image Maven + `mvn spring-boot:run`,
   bind mount `../:/app`, Adminer, volume MySQL. Fidèle à medexys.
2. Image de production exécutée telle quelle. Simple et rapide, mais rebuild
   obligatoire à chaque changement de code.

L'approche 2 a été écartée pour la boucle de développement quotidienne.

## Décisions

- Fichiers dans `Backend/infras/` : `Dockerfile` (cible `dev`), `compose.yml`,
  `.env.example`, `README.md`.
- Services : `api`, `db`, `adminer` sur le réseau `app_network`.
- MySQL 8.0, base `decoevent`, `root/1234`, volume `database_data`.
- Volume `maven_data` sur `/root/.m2` pour conserver les dépendances Maven entre
  les recréations du conteneur `api`.
- Healthcheck MySQL + `depends_on: condition: service_healthy`.
- Port 3306 non publié ; API et Adminer liés à `127.0.0.1` ; Adminer sur `8031`
  (8030 est occupé par la stack medexys déjà lancée sur la machine).
- L'utilisateur MySQL est `root` (pas de compte applicatif séparé en dev). Le
  mot de passe n'est appliqué qu'à la première initialisation du volume.
- Le backend est joignable sur `8070` (hôte).
- `DataInitializer` remplit la base au premier démarrage.
- `Backend/Dockerfile` (production, Render) reste inchangé.
- Rechargement : `docker compose restart api` (fiable sous Windows/Docker
  Desktop). `docker compose exec api mvn -q compile` peut ne pas déclencher
  devtools sur un bind mount Windows.

## Ce qui reste au builder

Détails d'implémentation (contenu exact des fichiers, commandes de vérification)
dans le plan : `docs/superpowers/plans/2026-12-11-docker-dev-stack.md`.
