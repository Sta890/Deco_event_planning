# Stack Docker de développement (MySQL + backend) — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Lancer MySQL, le backend Spring Boot en mode développement et Adminer avec `docker compose`, sans IntelliJ.

**Architecture:** Une image de développement Maven qui exécute `mvn spring-boot:run` sur le code monté, une base MySQL 8 persistée par un volume nommé et Adminer comme client web, tous reliés par le réseau `app_network`. L'image de production et `render.yaml` ne changent pas.

**Tech Stack:** Docker Compose v2, Maven 3.9 / JDK 17, Spring Boot 3.5, MySQL 8.0, Adminer.

**Spec:** `docs/superpowers/specs/2026-12-11-docker-dev-stack-design.md`

## Global Constraints

- Environnement cible : Windows + Docker Desktop, commandes lancées depuis `Backend/`.
- Port backend hôte : `8070` (le proxy Angular existant pointe dessus).
- Base : `decoevent`, utilisateur `root`, mot de passe `1234`, MySQL 8.0.
- Le port `3306` ne doit **pas** être publié sur l'hôte.
- Profil Spring : `local`; `ddl-auto: update`; `DataInitializer` actif.
- `Backend/Dockerfile` et `render.yaml` restent inchangés.
- Les tests du projet (H2) ne dépendent pas de cette stack.

## Review Focus

- **Connexion MySQL 8 refusée** (auth `caching_sha2_password`) : l'URL JDBC doit contenir `allowPublicKeyRetrieval=true`. Vérifié par le test de login de la tâche 3.
- **Port 8070 déjà occupé** par un backend lancé depuis l'IDE : vérifié avant `up` dans la tâche 3.
- **Backend démarré avant MySQL** : `depends_on: condition: service_healthy` + healthcheck MySQL, vérifié par l'état `healthy` de la tâche 3.
- **Rechargement à chaud inopérant** sur un bind mount Windows/WSL : la solution de repli `docker compose restart api` est documentée et testée (tâche 3).
- **Perte de données involontaire** : `down` conserve le volume, `down -v` l'efface ; le README le précise et la persistance est testée (tâche 3).

---

### Task 1: Image Docker de développement

**Files:**
- Create: `Backend/infras/Dockerfile`

**Interfaces:**
- Consumes: `Backend/pom.xml` (dépendances et plugin Spring Boot).
- Produces: image Docker avec la cible `dev`, `WORKDIR /app`, `EXPOSE 8070`, commande `mvn -B spring-boot:run`; les dépendances Maven sont cachées dans `/root/.m2` de l'image.

- [ ] **Step 1: Vérifier que le build échoue (fichier absent)**

Depuis `Backend/` :

```bash
docker build -f infras/Dockerfile --target dev -t decoevent-backend-dev .
```

Expected: FAIL avec `Cannot locate specified Dockerfile: infras/Dockerfile`.

- [ ] **Step 2: Créer `Backend/infras/Dockerfile`**

```dockerfile
# syntax=docker/dockerfile:1

# Image de développement uniquement : le code source est monté par compose,
# seules les dépendances Maven sont mises en cache dans l'image.
FROM maven:3.9-eclipse-temurin-17 AS dev

WORKDIR /app

# Le montage de compose couvre /app mais pas /root/.m2 : les dépendances
# téléchargées ici restent disponibles au démarrage.
COPY pom.xml ./
RUN mvn -B -q dependency:go-offline

EXPOSE 8070

# spring-boot-devtools (déjà dans le pom) redémarre l'application dès que
# des classes compilées changent dans target/classes.
CMD ["mvn", "-B", "spring-boot:run"]
```

- [ ] **Step 3: Vérifier que le build passe**

```bash
docker build -f infras/Dockerfile --target dev -t decoevent-backend-dev .
```

Expected: PASS (exit 0). Le premier build télécharge les dépendances Maven et peut prendre plusieurs minutes.

- [ ] **Step 4: Committer**

```bash
git add Backend/infras/Dockerfile
git commit -m "build: add development Docker image for backend"
```

---

### Task 2: Fichier Compose (api + db + adminer)

**Files:**
- Create: `Backend/infras/compose.yml`
- Create: `Backend/infras/.env.example`
- Modify: `Backend/.gitignore` (ajouter `infras/.env`)

**Interfaces:**
- Consumes: l'image de la tâche 1 (`target: dev`, Dockerfile `infras/Dockerfile`), le profil Spring `local`, les variables `DB_URL`/`DB_USERNAME`/`DB_PASSWORD` déjà lues par `application-local.yml`.
- Produces: services `api` (8070), `db` (MySQL 8.0, non publié), `adminer` (8031) sur `app_network`; volumes nommés `database_data` et `maven_data`; variables d'environnement `HTTP_PORT`, `ADMINER_PORT`, `ALWAYS_START`, `DB_NAME`, `DB_PASSWORD` (utilisateur MySQL fixé à `root`).

- [ ] **Step 1: Vérifier que la configuration échoue (fichier absent)**

Depuis `Backend/` :

```bash
docker compose -f infras/compose.yml config --quiet
```

Expected: FAIL avec `no configuration file provided` / fichier introuvable.

- [ ] **Step 2: Créer `Backend/infras/compose.yml`**

```yaml
name: decoevent-backend

services:
  api:
    build:
      context: ..
      dockerfile: infras/Dockerfile
      target: dev
    ports:
      - "127.0.0.1:${HTTP_PORT:-8070}:8070"
    depends_on:
      db:
        condition: service_healthy
    restart: ${ALWAYS_START:-no}
    environment:
      SPRING_PROFILES_ACTIVE: local
      DB_URL: "jdbc:mysql://db:3306/${DB_NAME:-decoevent}?createDatabaseIfNotExist=true&useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC"
      DB_USERNAME: root
      DB_PASSWORD: ${DB_PASSWORD:-1234}
    volumes:
      - ../:/app
      - maven_data:/root/.m2
    tty: true
    networks:
      - app_network

  db:
    image: mysql:8.0
    restart: ${ALWAYS_START:-no}
    environment:
      MYSQL_ROOT_PASSWORD: ${DB_PASSWORD:-1234}
      MYSQL_DATABASE: ${DB_NAME:-decoevent}
    volumes:
      - database_data:/var/lib/mysql:rw
    healthcheck:
      test: ["CMD-SHELL", "mysqladmin ping -h 127.0.0.1 -uroot -p$$MYSQL_ROOT_PASSWORD --silent"]
      interval: 5s
      timeout: 5s
      retries: 20
      start_period: 30s
    networks:
      - app_network

  adminer:
    image: adminer:latest
    restart: ${ALWAYS_START:-no}
    ports:
      - "127.0.0.1:${ADMINER_PORT:-8031}:8080"
    networks:
      - app_network

volumes:
  database_data:
  maven_data:

networks:
  app_network:
```

- [ ] **Step 3: Créer `Backend/infras/.env.example`**

```dotenv
# Copier en .env pour personnaliser. Sans .env, les valeurs de repli du
# compose s'appliquent (8070 / 8031 / decoevent / root / 1234).
HTTP_PORT=8070
ADMINER_PORT=8031
ALWAYS_START=no
DB_NAME=decoevent
# Mot de passe root, appliqué à la première initialisation ; le changer
# ensuite nécessite `docker compose down -v`.
DB_PASSWORD=1234
```

- [ ] **Step 4: Ignorer le fichier `.env` local**

Ajouter sous la section VS Code de `Backend/.gitignore` :

```gitignore
### Docker ###
infras/.env
```

- [ ] **Step 5: Vérifier que la configuration est valide**

```bash
docker compose -f infras/compose.yml config --quiet
```

Expected: PASS (exit 0, aucune sortie).

- [ ] **Step 6: Vérifier les valeurs résolues**

```bash
docker compose -f infras/compose.yml config
```

Expected, dans la sortie :
- `api` publie `127.0.0.1:8070`, `db` ne publie aucun port, `adminer` publie `127.0.0.1:8031` ;
- `DB_URL` contient `jdbc:mysql://db:3306/decoevent` et `allowPublicKeyRetrieval=true` ;
- `db` contient un `healthcheck` et un volume `database_data` ;
- le réseau est `app_network`.

- [ ] **Step 7: Committer**

```bash
git add Backend/infras/compose.yml Backend/infras/.env.example Backend/.gitignore
git commit -m "build: add docker compose stack for mysql and backend"
```

---

### Task 3: Démarrer, vérifier et documenter la stack

**Files:**
- Create: `Backend/infras/README.md`

**Interfaces:**
- Consumes: `compose.yml` et le Dockerfile de développement des tâches 1 et 2.
- Produces: procédure de démarrage/arrêt documentée, stack vérifiée (santé, seed, persistance).

- [ ] **Step 1: Vérifier que le port 8070 est libre**

```powershell
Get-NetTCPConnection -LocalPort 8070 -State Listen -ErrorAction SilentlyContinue
```

Expected: aucune ligne. Si un processus écoute (backend lancé depuis IntelliJ), l'arrêter avant de continuer.

- [ ] **Step 2: Démarrer la stack**

Depuis `Backend/` :

```bash
docker compose -f infras/compose.yml up -d --build
```

Expected: `db`, `api` et `adminer` créés/démarrés.

- [ ] **Step 3: Vérifier l'état des conteneurs**

```bash
docker compose -f infras/compose.yml ps
```

Expected: `db` en `healthy`, `api` et `adminer` en `running` (ou `Up`). Si `api` redémarre en boucle, lire `docker compose -f infras/compose.yml logs api`.

- [ ] **Step 4: Vérifier la santé de l'API**

```bash
curl.exe -s http://localhost:8070/api/health
```

Expected: `{"status":"UP"}`.

- [ ] **Step 5: Vérifier les données de démonstration (connexion MySQL 8 OK)**

```bash
curl.exe -s -X POST http://localhost:8070/api/auth/login -H "Content-Type: application/json" -d '{"email":"admin@facturepro.cm","motDePasse":"1234"}'
```

Expected: HTTP 200, JSON contenant `"token":"..."` et `"role":"ADMIN"`. Un échec ici signifie que `allowPublicKeyRetrieval=true` manque ou que la base n'est pas initialisée.

- [ ] **Step 6: Vérifier la persistance des données**

```bash
docker compose -f infras/compose.yml down
docker compose -f infras/compose.yml up -d
```

Puis relancer le login du Step 5. Expected: le token est toujours retourné (les données ont survécu à `down`).

- [ ] **Step 7: Vérifier le rechargement du code**

```bash
docker compose -f infras/compose.yml exec api mvn -q compile
```

Expected: exit 0. Constaté sous Windows/Docker Desktop : `mvn compile` ne déclenche pas devtools à travers le bind mount. La méthode fiable est `docker compose -f infras/compose.yml restart api` (l'application redémarre et recompile).

- [ ] **Step 8: Écrire `Backend/infras/README.md`**

````markdown
# Stack Docker de développement

Depuis `Backend/` :

```bash
docker compose -f infras/compose.yml up -d --build   # démarrer
docker compose -f infras/compose.yml logs -f api     # suivre le backend
docker compose -f infras/compose.yml down            # arrêter (données conservées)
docker compose -f infras/compose.yml down -v         # arrêter et effacer la base
```

- API : <http://localhost:8070> (Swagger : `/swagger-ui/index.html`)
- Adminer : <http://localhost:8031> — serveur `db`, utilisateur `root`,
  mot de passe `1234`, base `decoevent`
- La base est initialisée avec les données de démonstration au premier démarrage.

## Développer

Le dossier `Backend/` est monté dans le conteneur. Après une modification Java :

```bash
docker compose -f infras/compose.yml restart api
```

(Le rechargement automatique de devtools ne se déclenche pas de façon fiable
sur un bind mount Windows ; `docker compose -f infras/compose.yml exec api mvn -q compile`
reste disponible si tu veux tenter le rechargement à chaud.)

Après une modification de `pom.xml` ou du Dockerfile :

```bash
docker compose -f infras/compose.yml up -d --build
```
````

- [ ] **Step 9: Committer**

```bash
git add Backend/infras/README.md
git commit -m "docs: document the docker development stack"
```
