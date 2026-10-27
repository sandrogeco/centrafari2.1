#!/bin/bash

set -euo pipefail

ROOT="$(cd "$(dirname "$0")"; pwd)"
cd "$ROOT"

SERVER="https://topauto.syel-service.it/aggiornamenti"

USERNAME_MACCHINA="1000abcd"
PASSWORD_MACCHINA="123456"

# ------------------------------------------------------------------------
# Autenticazione macchina

# Ottieni il refresh token
REFRESH_TOKEN="$(curl -X POST "$SERVER/auth_machine" \
  -H 'Content-Type: application/x-www-form-urlencoded' \
  -d "username=$USERNAME_MACCHINA" \
  -d "password=$PASSWORD_MACCHINA" 2>/dev/null)"

echo
echo "Refresh token:"
echo "$REFRESH_TOKEN"

if [[ "$REFRESH_TOKEN" != eyJ* ]]; then
  echo "Autenticazione fallita (1)"
  exit 1
fi

# Scambia il refresh token con l'access token
ACCESS_TOKEN="$(curl -X POST "$SERVER/freshen_token" \
  --data "$REFRESH_TOKEN" 2>/dev/null)"

echo
echo "Access token:"
echo "$ACCESS_TOKEN"

if [[ "$ACCESS_TOKEN" != eyJ* ]]; then
  echo "Autenticazione fallita (2)"
  exit 1
fi

# ------------------------------------------------------------------------
# Controlla la presenza dell'aggiornamento

echo
echo "Risposta json:"

curl "$SERVER/check" \
  -H "Authorization: Bearer $ACCESS_TOKEN"

echo

echo
echo "Risposta txt:"

curl "$SERVER/check?format=txt&fields=presente,vers,msg,script&sep=,&delim=<<<" \
  -H "Authorization: Bearer $ACCESS_TOKEN"

echo

# ------------------------------------------------------------------------
# Scarica l'aggiornamento (se presente)

echo

presente="$(curl "$SERVER/check?format=txt&fields=presente" \
  -H "Authorization: Bearer $ACCESS_TOKEN" 2>/dev/null)"

if [ "$presente" = "True" ]; then
  echo "AGGIORNAMENTO PRESENTE"

  script="$(curl "$SERVER/check?format=txt&fields=script" \
    -H "Authorization: Bearer $ACCESS_TOKEN" 2>/dev/null)"

  echo "Nome del file script dell'aggiornamento: $script"

  curl "https://topauto.syel-service.it/aggiornamenti/download?file=$script" \
    -H "Authorization: Bearer $ACCESS_TOKEN" \
    -o "$script" 2>/dev/null
else
  echo "AGGIORNAMENTO NON PRESENTE"
fi

