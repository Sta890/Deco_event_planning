# Déploiement — Render + MySQL Aiven + Netlify

L'application se déploie en trois briques :

```
Navigateur
    │
    ▼
Netlify (Angular 21)
  https://decoevent-demo.netlify.app
    │  proxy /api/*
    ▼
Render (Spring Boot, Docker)
  https://decoevent-backend.onrender.com
    │
    ▼
MySQL externe (Aiven / TiDB / Clever Cloud)
```

- **Backend** : Render, Web Service Docker (`render.yaml`).
- **Frontend** : Netlify, site statique (`netlify.toml`).
- **Base** : MySQL externe, car Render ne propose que PostgreSQL en base managée.

> Le proxy Netlify `/api/*` évite toute URL de backend en dur et toute requête
> cross-origin dans le navigateur. Le frontend appelle simplement `/api`.

---

## Prérequis

1. Compte **Render** (<https://render.com>).
2. Compte **Netlify** (<https://netlify.com>).
3. Compte **Aiven** (<https://aiven.io>) — ou TiDB Cloud / Clever Cloud.
4. Dépôt GitHub `Sta890/Deco_event_planning` accessible.
5. Node **22** en local pour tester le build (facultatif).

---

## 1. Créer la base MySQL sur Aiven

> Render ne propose que PostgreSQL. L'application étant en MySQL, la base doit
> être externe. Aiven propose un MySQL gratuit sans limite de durée.

1. Créer un compte sur <https://console.aiven.io/signup>.
2. **Create service** → **MySQL** → plan **Free**.
3. Choisir une région européenne proche de `frankfurt` (région Render).
4. Attendre que le service soit `RUNNING`.
5. Onglet **Users** : noter **host**, **port**, **user** (`avnadmin`) et **password**.
6. Onglet **Networking** → **Add IP address** → `0.0.0.0/0`
   (Render n'a pas d'IP de sortie fixe sur l'offre gratuite).
7. La base par défaut s'appelle **`defaultdb`**. Le port n'est pas 3306.

URL JDBC à utiliser sur Render :

```text
jdbc:mysql://HOST:PORT/defaultdb?sslMode=REQUIRED&serverTimezone=UTC&allowPublicKeyRetrieval=true
```

> Aiven impose TLS : `sslMode=REQUIRED` est obligatoire. Le service gratuit peut
> être mis en veille après une longue inactivité : le rallumer avant une démo.

---

## 2. Pousser le code

```powershell
git add .
git commit -m "chore: préparer le déploiement Render + Netlify"
git push origin main
```

Si Git refuse l'authentification GitHub :

```powershell
git credential-manager github login
```

puis relancer `git push`. Le dépôt est `https://github.com/Sta890/Deco_event_planning.git`.

---

## 3. Déployer le backend sur Render

1. Render → **New +** → **Blueprint** → sélectionner le dépôt GitHub.
2. Render lit `render.yaml` et propose le service **`decoevent-backend`**.
3. Renseigner les variables `sync: false` (connexion MySQL) :

| Variable | Valeur |
|---|---|
| `DB_URL` | `jdbc:mysql://HOST:PORT/defaultdb?sslMode=REQUIRED&serverTimezone=UTC&allowPublicKeyRetrieval=true` |
| `DB_USERNAME` | utilisateur Aiven (`avnadmin`) |
| `DB_PASSWORD` | mot de passe Aiven |

`CORS_ORIGIN` est déjà préconfiguré dans `render.yaml` à
`https://decoevent-demo.netlify.app`. Les autres variables :

| Variable | Valeur |
|---|---|
| `SPRING_PROFILES_ACTIVE` | `prod` |
| `JWT_SECRET` | généré automatiquement par Render |
| `CORS_ORIGIN` | `https://decoevent-demo.netlify.app` |
| `DDL_AUTO` | `update` au premier déploiement |
| `DATA_INITIALIZER_ENABLED` | `true` pour la démo |
| `SWAGGER_ENABLED` | `false` |

4. **Apply** puis attendre la fin du build et du health check.
5. Noter l'URL du service, normalement :
   `https://decoevent-backend.onrender.com`.

### Initialisation de la base

Au premier démarrage, `DDL_AUTO=update` crée les tables et
`DATA_INITIALIZER_ENABLED=true` crée le jeu de démonstration :

| Rôle | Email | Mot de passe |
|---|---|---|
| Admin | `admin@facturepro.cm` | `1234` |
| Prestataire | `decorateur@facturepro.cm` | `1234` |
| Client | `client@facturepro.cm` | `1234` |

> ⚠️ Une base vide avec `DATA_INITIALIZER_ENABLED=false` démarre correctement
> mais ne contient **aucun compte** : impossible de se connecter. Pour une démo,
> laisser `true` au premier démarrage.
>
> Après la démo, remettre `DATA_INITIALIZER_ENABLED=false`, puis changer les
> mots de passe de démonstration avant toute mise en production réelle.
> Les comptes déjà créés restent en base.

Une fois le schéma stable, repasser `DDL_AUTO` à `validate` (ou ajouter Flyway).

---

## 4. Déployer le frontend sur Netlify

Le site **`decoevent-demo`** existe déjà et a reçu un premier déploiement :
<https://decoevent-demo.netlify.app>.

Le fichier `netlify.toml` à la racine contient déjà :

- `base = "frontend"` ;
- `npm ci && npm run build` ;
- publication de `dist/gestion-prestataire/browser` ;
- Node 22 ;
- proxy `/api/*` vers `https://decoevent-backend.onrender.com/api/:splat` ;
- repli SPA vers `index.html`.

### Option A — Connecter le dépôt GitHub au site existant (recommandé)

1. Netlify → projet **`decoevent-demo`** → **Site configuration**.
2. **Build & deploy** → **Continuous deployment** → **Link repository**.
3. Choisir GitHub → `Sta890/Deco_event_planning`.
4. Branche de production : **`main`**.
5. Laisser les champs vides : `netlify.toml` fournit commande, dossier et Node.
6. Les prochains `git push` sur `main` déclenchent le déploiement.

### Option B — CLI Netlify (déploiement manuel)

```powershell
netlify link --id e191e5c9-6980-409b-899a-8e2566c5116a
npm --prefix frontend run build
netlify deploy --dir "frontend/dist/gestion-prestataire/browser" --no-build --prod
```

> Sur un environnement propre, `netlify deploy --build --prod` fonctionne aussi.
> Sous Windows, si `npm ci` échoue avec `EPERM ... node_modules`, fermer les
> processus Node puis déployer le dossier déjà construit avec `--dir`.

### Si l'URL du backend Render change

Modifier uniquement la ligne `to` du proxy dans `netlify.toml`, puis redéployer :

```toml
to = "https://NOUVEAU-BACKEND.onrender.com/api/:splat"
```

> Le frontend n'a **pas** besoin de `API_URL` : `environment.production.ts`
> utilise déjà `apiUrl: '/api'` et Netlify proxifie ce chemin.

---

## 5. Finaliser CORS

Même si le proxy Netlify évite le CORS dans le navigateur, le backend doit
connaître l'origine du frontend pour les appels directs et les contrôles de
sécurité.

1. Vérifier que `CORS_ORIGIN` vaut bien `https://decoevent-demo.netlify.app`
   (déjà préconfiguré dans `render.yaml`).
2. Si le site Netlify est renommé, mettre à jour cette valeur dans
   Render → **Environment**.
3. Render redéploie automatiquement après enregistrement.

Plusieurs origines sont possibles, séparées par des virgules :

```text
https://decoevent-demo.netlify.app,http://localhost:4200
```

> `CORS_ORIGIN` est **obligatoire** : le profil prod utilise `${CORS_ORIGIN}`
> sans valeur par défaut. Sans elle, le backend refuse de démarrer.

---

## 6. Vérifier le déploiement

```powershell
# Backend direct
Invoke-RestMethod "https://decoevent-backend.onrender.com/api/health"
# -> status = UP

# Backend via le proxy Netlify
Invoke-RestMethod "https://decoevent-demo.netlify.app/api/health"
# -> status = UP
```

Puis :

1. Ouvrir `https://decoevent-demo.netlify.app`.
2. Se connecter avec un compte de démonstration.
3. Vérifier le portail client et le dashboard prestataire/admin.

### Smoke test contre Render

```powershell
cd Backend
powershell -ExecutionPolicy Bypass -File .\scripts\demo-smoke.ps1 `
  -BaseUrl "https://decoevent-backend.onrender.com"
```

Le premier appel peut prendre ~50 secondes (réveil de l'instance Render
gratuite). Le script attend jusqu'à 90 s par requête.

> Ce smoke test **écrit** dans la base distante : il crée une prestation, un
> devis, une facture et un paiement supplémentaires. C'est voulu pour la démo.

---

## 7. Données de démonstration

Deux approches :

### A. Seed automatique (recommandé)

Laisser `DATA_INITIALIZER_ENABLED=true` au premier démarrage. Le seed crée les
trois comptes, un client, une prestation, un devis, une facture et six articles.
Il est idempotent : les démarrages suivants ne dupliquent rien.

### B. Importer un dump local (facultatif)

Le dump local `Backend/backups/*.sql` créé par `demo-backup.ps1` contient
`CREATE DATABASE` ; pour Aiven, produire un dump sans création de base :

```powershell
cd Backend
docker compose -f infras/compose.yml exec -T -e MYSQL_PWD=1234 db `
  mysqldump -uroot --single-transaction --quick decoevent > decoevent-aiven.sql
```

Puis importer dans `defaultdb` :

```powershell
mysql -h HOST -P PORT -u avnadmin -p --ssl-mode=REQUIRED `
  --default-character-set=utf8mb4 defaultdb < decoevent-aiven.sql
```

> Le seed est plus simple pour une première démo. L'import est utile si tu veux
> retrouver exactement les 3 devis / 3 factures de la démo locale.

---

## 8. Dépannage

| Symptôme | Cause probable | Solution |
|---|---|---|
| `Invalid username or token` sur `git push` | Session GitHub absente/expirée | `git credential-manager github login` |
| `Schema-validation: missing table` | Base vide + `DDL_AUTO=validate` | Passer à `update` le temps de créer le schéma |
| Backend en 502/503 | Instance Render en train de démarrer | Attendre ~1 min, consulter les logs Render |
| Premier appel très lent (~50 s) | Veille Render gratuit | Normal, ou ping automatique |
| `/api` en 404/502 depuis Netlify | URL Render erronée dans `netlify.toml` | Corriger `to`, redéployer Netlify |
| Erreur CORS | `CORS_ORIGIN` ≠ URL Netlify exacte | Mettre l'URL sans slash final, redéployer Render |
| `Communications link failure` | Aiven éteint ou IP non autorisée | Power on + `0.0.0.0/0` |
| `Access denied for user` | Identifiants Aiven erronés | Vérifier `DB_URL`, `DB_USERNAME`, `DB_PASSWORD` |
| `Public Key Retrieval` / SSL | Paramètres JDBC manquants | Ajouter `sslMode=REQUIRED&allowPublicKeyRetrieval=true` |
| Aucun compte pour se connecter | Base vide + seed désactivé | `DATA_INITIALIZER_ENABLED=true`, redéployer |
| Build Netlify : `npm ci` échoue | Lockfile désynchronisé | `npm install`, committer `package-lock.json` |
| Build Netlify local : `EPERM ... node_modules` | Fichier verrouillé sous Windows | Fermer les processus Node ou déployer le build déjà fait avec `--dir` |
| 401 / redirection login Netlify | SSO/accès visiteur activé sur le site | Désactiver le SSO du site (déjà fait pour `decoevent-demo`) |
| Build Netlify : Node trop ancien | `NODE_VERSION` absent | Vérifier `NODE_VERSION = "22"` dans `netlify.toml` |
| 404 sur une route Angular après F5 | Repli SPA absent | Garder `/api/*` avant `/*` dans `netlify.toml` |
| `CORS_ORIGIN` non résolu au démarrage | Variable absente sur Render | La renseigner dans Environment |
| Conteneur `OOMKilled` | Tas JVM trop grand sur 512 Mo | Ajuster `JAVA_OPTS` (déjà limité dans le Dockerfile) |

---

## 9. Détails techniques

### Pourquoi Docker pour le backend ?

Render ne propose pas de runtime Java natif. `Backend/Dockerfile` compile le
projet avec Maven puis copie le jar dans une image JRE 17 Alpine. Le contexte de
build est `Backend/`.

### Pourquoi une base MySQL externe ?

Render ne fournit que PostgreSQL en base managée. Le code et les tests sont
MySQL ; la base est donc créée chez Aiven (ou TiDB/Clever Cloud) et Render s'y
connecte via `DB_URL`.

### Pourquoi le proxy Netlify ?

Le frontend appelle `/api`. Netlify redirige `/api/*` vers Render. Le navigateur
reste sur le domaine Netlify : pas de CORS, pas d'URL backend à injecter au
build. Les redirections doivent rester dans cet ordre :

1. `/api/*` → backend ;
2. `/*` → `/index.html`.

### Port et health check

`application.yml` utilise `server.port: ${PORT:8070}`. Render fournit `PORT`.
Le health check Render appelle `/api/health`, endpoint public.

### Build Angular statique

Le build Angular SSR n'émet que `index.csr.html`. `frontend/scripts/postbuild.js`
copie ce fichier en `index.html`, nécessaire pour un hébergement statique.

### `DDL_AUTO` et Flyway

`DDL_AUTO=update` crée le schéma au premier déploiement. Pour une production
durable, ajouter Flyway/Liquibase et repasser à `validate`.

### Offres gratuites

- Render : le service s'endort après 15 min sans trafic ; premier appel ~50 s.
- Render : 0,1 CPU / 512 Mo ; le Dockerfile limite la JVM à 70 % de la RAM.
- Aiven : MySQL gratuit, mais service mis en veille après inactivité.
- Netlify : sites statiques gratuits, pas de mise en veille.

### Développement local inchangé

```powershell
# API + MySQL
docker compose -f Backend/infras/compose.yml up -d

# Frontend
cd frontend
npm start
```

Le proxy de développement `frontend/proxy.conf.json` envoie `/api` vers
`http://localhost:8070`.
