#!/usr/bin/env bash
# init.sh - Initialise Garage (layout, bucket, cle d'acces) puis demarre toute la stack.
# Usage (macOS / Linux / Git Bash / WSL) :  ./init.sh
set -uo pipefail
cd "$(dirname "$0")"

BUCKET=strapi-uploads
KEY_NAME=strapi-key

garage() { docker compose exec -T garage /garage "$@"; }
rand()   { head -c 24 /dev/urandom | base64 | tr -d '\n'; }

# 1) .env
if [ ! -f .env ]; then
  echo ">> Creation du fichier .env (secrets Strapi)"
  cat > .env <<ENVEOF
APP_KEYS=$(rand),$(rand),$(rand),$(rand)
API_TOKEN_SALT=$(rand)
ADMIN_JWT_SECRET=$(rand)
TRANSFER_TOKEN_SALT=$(rand)
ENCRYPTION_KEY=$(rand)
JWT_SECRET=$(rand)
S3_ACCESS_KEY_ID=
S3_SECRET_ACCESS_KEY=
ENVEOF
fi

# 2) Garage
echo ">> Demarrage de Garage..."
docker compose up -d garage
ready=0
for _ in $(seq 1 30); do
  if docker compose exec -T garage /garage status >/dev/null 2>&1; then ready=1; break; fi
  sleep 2
done
[ "$ready" = 1 ] || { echo "Garage ne repond pas (docker compose logs garage)"; exit 1; }

# 3) Layout
status="$(garage status)"
if echo "$status" | grep -q "NO ROLE ASSIGNED"; then
  echo ">> Configuration du layout Garage"
  node_id="$(echo "$status" | grep -oE '^[[:space:]]*[0-9a-f]{16}' | head -n1 | tr -d '[:space:]')"
  [ -n "$node_id" ] || { echo "ID du noeud introuvable"; echo "$status"; exit 1; }
  garage layout assign -z dc1 -c 10G "$node_id"
  garage layout apply --version 1
  sleep 3
fi

# 4) Bucket
echo ">> Bucket '$BUCKET'"
garage bucket create "$BUCKET" || true

# 5) Cle d'acces
if ! grep -qE '^S3_ACCESS_KEY_ID=.+' .env; then
  echo ">> Creation de la cle d'acces '$KEY_NAME'"
  out="$(garage key create "$KEY_NAME")"
  id="$(echo "$out" | sed -n 's/.*Key ID:[[:space:]]*\([^[:space:]]*\).*/\1/p' | head -n1)"
  secret="$(echo "$out" | sed -n 's/.*Secret key:[[:space:]]*\([^[:space:]]*\).*/\1/p' | head -n1)"
  if [ -z "$id" ] || ! echo "$secret" | grep -qE '^[0-9a-f]{64}$'; then
    echo "Impossible de lire la cle. Creez-la dans l'UI Garage (http://localhost:3909) puis renseignez S3_ACCESS_KEY_ID / S3_SECRET_ACCESS_KEY dans .env"
    echo "$out"; exit 1
  fi
  sed -i.bak -e "s|^S3_ACCESS_KEY_ID=.*|S3_ACCESS_KEY_ID=$id|" -e "s|^S3_SECRET_ACCESS_KEY=.*|S3_SECRET_ACCESS_KEY=$secret|" .env
  rm -f .env.bak
fi
key_id="$(grep -E '^S3_ACCESS_KEY_ID=' .env | cut -d= -f2-)"

# 6) Droits + acces public en lecture
garage bucket allow --read --write --owner "$BUCKET" --key "$key_id"
garage bucket website --allow "$BUCKET"

# 7) Stack complete
echo ">> Build et demarrage de Strapi + interface Garage (1er build : plusieurs minutes)"
docker compose up -d --build

echo
echo "Pret :"
echo "  Strapi (admin)  : http://localhost:1337/admin   (1er demarrage : attendre 1 a 3 min)"
echo "  Interface Garage: http://localhost:3909"
echo "  Logs Strapi     : docker compose logs -f strapi"
