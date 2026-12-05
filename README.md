# Strapi 5 + Garage (S3) en local avec Docker

Trois briques, lancées par Docker Compose :

| Service | Rôle | URL |
|---|---|---|
| `garage` | Stockage S3 (volume Docker `garage_data`) | API S3 : http://localhost:3900 |
| `garage-webui` | Interface web de Garage (buckets, clés, navigation dans les fichiers) | http://localhost:3909 |
| `strapi` | Strapi 5, fichiers envoyés vers Garage via le provider `aws-s3` | http://localhost:1337/admin |

## Démarrage

Prérequis : Docker Desktop lancé. Dans un terminal ouvert dans ce dossier (VS Code : *Terminal > Nouveau terminal*) :

- Windows (PowerShell) : `.\init.ps1`
  (si l'exécution est bloquée : `powershell -ExecutionPolicy Bypass -File .\init.ps1`)
- macOS / Linux / Git Bash : `./init.sh`

Le script : génère `.env` (secrets Strapi), démarre Garage, configure le cluster, crée le bucket
`strapi-uploads` et une clé d'accès (écrite dans `.env`), active la lecture publique, puis lance Strapi et l'UI.
Le premier build de Strapi prend plusieurs minutes. Suivre : `docker compose logs -f strapi`.

## Test

1. Ouvrir http://localhost:1337/admin et créer le compte administrateur.
2. *Media Library* > *Add new assets* : déposer un PDF, un .docx, un .xlsx...
3. Ouvrir http://localhost:3909 > *Buckets* > `strapi-uploads` : le fichier y apparaît.
4. Un type de contenu **Document** (titre, description, fichier) est fourni : *Content Manager > Document*.
   Pour l'exposer en API : *Settings > Users & Permissions > Roles > Public* (ou via un API token), puis `GET /api/documents?populate=file`.

## Points à connaître

- **HTTP, pas HTTPS** : Garage ne gère pas TLS nativement. Strapi parle à Garage en HTTP sur le réseau Docker interne
  (`http://garage:3900`), rien ne sort de la machine. Pour du vrai HTTPS, il faut ajouter un reverse proxy (Caddy / Traefik) devant Garage.
- **Accès aux fichiers** : l'URL publique des documents est `http://strapi-uploads.web.garage.localhost:3902/<fichier>`
  (Chrome, Edge et Firefox résolvent `*.localhost` vers 127.0.0.1). Tout fichier du bucket est lisible par qui connaît l'URL.
- **Données** : stockées dans les volumes Docker `garage_data`, `garage_meta` (documents) et `strapi_data` (base SQLite de Strapi).
  `docker compose down` les conserve ; `docker compose down -v` les **supprime**.
- **Secrets** : `garage.toml` contient des secrets de développement, acceptables car les ports sont liés à 127.0.0.1.
  À régénérer avant tout usage hors machine locale.
- **Mode développement** : Strapi tourne en `develop` (Content-Type Builder disponible), le dossier `strapi/` est monté dans le conteneur.
  Ajouter un plugin : `docker compose exec strapi npm install <paquet>`.

## Commandes utiles

```
docker compose ps
docker compose logs -f strapi
docker compose exec garage /garage status
docker compose exec garage /garage bucket list
docker compose down
```
